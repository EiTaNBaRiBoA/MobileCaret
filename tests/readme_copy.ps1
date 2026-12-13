<#
The addon folder's README (addons/MobileCaret/README.md, the one an installed copy of the addon
carries) is the repository's README without its Screenshots section, with its links made to work
from the addon folder. Edited by hand, it fell behind: a whole section and five toolbar options
were missing. This script makes it from the repository's README, or checks that it is up to date.

  .\tests\readme_copy.ps1           check: exit code 1 and the first difference when it is stale
  .\tests\readme_copy.ps1 -Write    write it

run_tests.ps1 runs the check as its "readme" suite.
#>
param([switch]$Write)

$ErrorActionPreference = "Stop"
$Repo = Split-Path $PSScriptRoot -Parent
$AddonDir = Join-Path $Repo "addons/MobileCaret"
$Target = Join-Path $AddonDir "README.md"
$Utf8 = [System.Text.UTF8Encoding]::new($false)

$text = [System.IO.File]::ReadAllText((Join-Path $Repo "README.md"), $Utf8)
# the Screenshots section: up to the next heading of the same level
$text = [regex]::Replace($text, "(?ms)^## Screenshots\r?\n.*?(?=^## )", "")
# a relative link points from the repository's top; from the addon folder it goes up two levels,
# unless the addon folder has that file itself (its LICENSE)
$evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
	param($m)
	$link = $m.Groups[1].Value
	if (Test-Path (Join-Path $AddonDir $link)) { return "]($link)" }
	return "](../../$link)"
}
$text = [regex]::Replace($text, "\]\((?!https?:|mailto:|#)([^)\s]+)\)", $evaluator)

if ($Write) {
	[System.IO.File]::WriteAllText($Target, $text, $Utf8)
	Write-Host "wrote $Target"
	exit 0
}
$current = if (Test-Path $Target) { [System.IO.File]::ReadAllText($Target, $Utf8) } else { "" }
if ($current -eq $text) {
	Write-Host "addons/MobileCaret/README.md is up to date"
	exit 0
}
$want = $text -split "`n"
$have = $current -split "`n"
for ($i = 0; $i -lt [Math]::Max($want.Count, $have.Count); $i++) {
	if ($i -ge $want.Count -or $i -ge $have.Count -or $want[$i] -ne $have[$i]) {
		Write-Host "addons/MobileCaret/README.md is stale from line $($i + 1); run .\tests\readme_copy.ps1 -Write"
		Write-Host "  expected: $(if ($i -lt $want.Count) { $want[$i] } else { '(end)' })"
		Write-Host "  found:    $(if ($i -lt $have.Count) { $have[$i] } else { '(end)' })"
		break
	}
}
exit 1
