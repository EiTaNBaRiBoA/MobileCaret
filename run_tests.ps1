<#
Runs every MobileCaret test.

Layout: this repository folder sits inside a Godot project used for
development, so the addon is at res://<repo folder>/addons/MobileCaret. The script creates that outer
project when it is missing, imports it, checks that every script compiles under the strict warnings
(an untyped or inferred variable is an error), and runs the test scenes in a window (handles,
dragging and the toolbar need one).

A suite passes only with "0 failures" and no script error: a script that does not compile never
runs its checks, so its suite could otherwise still say "0 failures". An engine error or warning
the run prints (ERROR: and WARNING: lines) fails it too.

  .\run_tests.ps1                   every suite
  .\run_tests.ps1 -Vsync            every suite with vertical sync ($NoVsyncSuites run without it)
  .\run_tests.ps1 -Suite toolbar    one suite: readme, scripts, custom, toolbar, carets, multicaret,
                                    bidi, setups, viewports, focus, keyboard

Godot: -Godot <path to its console exe> or the GODOT environment variable.
#>
param(
	[string]$Suite = "all",
	[string]$Godot = $env:GODOT,
	[int]$TimeoutSeconds = 300,
	[switch]$Vsync
)

$ErrorActionPreference = "Stop"

# These suites run without vertical sync (-Vsync keeps it): they wait for frames, not for time, and
# at the screen's 60 frames a second the waits took most of the run (the bidi suite took 147 s, 13 s without).
# Only suites where nothing tested depends on time: without vsync a frame takes a millisecond, so a
# toolbar that opens after a delay, a long press or a clipboard read every half second would see
# too little time pass (MobileCaret's toolbar suites failed that way), and a check that something
# has not happened yet could pass whatever the code does. A new suite runs with vsync until it is
# known to be such a suite.
$NoVsyncSuites = @("bidi", "setups")
function Get-FrameArgs([string]$Name) {
	if (-not $Vsync -and $NoVsyncSuites -contains $Name) { return @("--disable-vsync") }
	return @()
}
$Repo = $PSScriptRoot
$Project = Split-Path $Repo -Parent
$RepoName = Split-Path $Repo -Leaf

if (-not $Godot -or -not (Test-Path $Godot)) {
	throw "Godot not found at '$Godot'. Pass -Godot <path> or set the GODOT environment variable."
}

function Write-Step([string]$Text) {
	Write-Host ""
	Write-Host "=== $Text" -ForegroundColor Cyan
}

# Runs Godot (stopped after $TimeoutSeconds), returns @{ Code; Text; TimedOut }.
function Invoke-Godot([string[]]$Arguments) {
	$out = [System.IO.Path]::GetTempFileName()
	$err = [System.IO.Path]::GetTempFileName()
	$quoted = $Arguments | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }
	$process = Start-Process -FilePath $Godot -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
	# read the handle now: without it PowerShell reports no exit code after WaitForExit
	$null = $process.Handle
	$timedOut = -not $process.WaitForExit($TimeoutSeconds * 1000)
	if ($timedOut) { $process.Kill() }
	$text = (Get-Content $out -Raw) + (Get-Content $err -Raw)
	Remove-Item $out, $err -ErrorAction SilentlyContinue
	return @{ Code = $process.ExitCode; Text = "$text"; TimedOut = $timedOut }
}

$Addon = "res://$RepoName/addons/MobileCaret"

# 1. The outer development project.
if (-not (Test-Path (Join-Path $Project "project.godot"))) {
	Write-Step "Creating the development project at $Project"
	@"
; Development project for MobileCaret. Not part of the git repo (the repo is the $RepoName/ folder
; inside this one). $RepoName/run_tests.ps1 recreates this file when it is missing.

config_version=5

[application]

config/name="MobileCaret Dev"
config/features=PackedStringArray("4.7", "Forward Plus")

[autoload]

MobileCaret="*$Addon/CaretsController/carets_controller.tscn"
MobileCaretToolbar="*$Addon/Toolbar/caret_toolbar.tscn"

[debug]

gdscript/warnings/untyped_declaration=2
gdscript/warnings/inferred_declaration=2

[display]

window/size/viewport_width=720
window/size/viewport_height=1280
window/size/window_width_override=450
window/size/window_height_override=800
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"

[editor_plugins]

enabled=PackedStringArray("$Addon/plugin.cfg")
"@ | ForEach-Object { [System.IO.File]::WriteAllText((Join-Path $Project "project.godot"), $_, [System.Text.UTF8Encoding]::new($false)) }
}

$Results = [System.Collections.Generic.List[object]]::new()
$AllPassed = $true

function Add-Result([string]$Name, [bool]$Passed, [string]$Detail) {
	$script:Results.Add([pscustomobject]@{ Suite = $Name; Result = $(if ($Passed) { "PASS" } else { "FAIL" }); Detail = $Detail })
	if (-not $Passed) { $script:AllPassed = $false }
}

# The addon folder's README is made from the repository's README (tests/readme_copy.ps1).
if ($Suite -eq "all" -or $Suite -eq "readme") {
	Write-Step "Checking the addon folder's README"
	$readme = @(& (Join-Path $Repo "tests/readme_copy.ps1"))
	$readmeOk = $LASTEXITCODE -eq 0
	$readme | ForEach-Object { Write-Host $_ }
	Add-Result "readme" $readmeOk $(if ($readmeOk) { "addons/MobileCaret/README.md up to date" } else { "stale: run .\tests\readme_copy.ps1 -Write" })
}

# 2. Import (builds the class cache so class_name types resolve).
Write-Step "Importing the development project"
$import = Invoke-Godot @("--headless", "--path", $Project, "--import")
if ($import.Code -ne 0) {
	# the first import after a change sometimes crashes; the second one completes
	$import = Invoke-Godot @("--headless", "--path", $Project, "--import")
}

# 3. Every script must compile under the strict warnings.
if ($Suite -eq "all" -or $Suite -eq "scripts") {
	Write-Step "Checking every script"
	# one Godot process compiles them all (tests/check_warnings.ps1 -ErrorsOnly: the project's own
	# strict typing, no other warnings); a Godot start per script took most of a minute
	$scripts = Get-ChildItem $Repo -Recurse -Filter *.gd
	$paths = @($scripts | ForEach-Object { "res://" + $_.FullName.Substring($Project.Length + 1).Replace("\", "/") })
	$previous = $ErrorActionPreference
	$ErrorActionPreference = "Continue"
	$env:GODOT = $Godot
	$bad = @(& (Join-Path $Repo "tests/check_warnings.ps1") -Project $Project -Scripts $paths -ErrorsOnly)
	$ErrorActionPreference = $previous
	$bad | ForEach-Object { Write-Host $_ }
	Add-Result "scripts" ($bad.Count -eq 0) "$($scripts.Count) scripts, $($bad.Count) errors"
	# A test file runs the test functions its own list calls: one that nothing calls never runs, and never fails.
	$uncalled = @()
	foreach ($file in Get-ChildItem (Join-Path $Repo "tests") -Recurse -Filter *.gd | Where-Object { $_.FullName -notlike "*tests\output*" }) {
		$text = Get-Content -Raw $file.FullName
		# its name must be used outside comments and strings, not only in its definition: a name in a comment or a
		# string counted as a call before, so a test mentioned there and never run passed
		$code = [regex]::Replace($text, '"""[\s\S]*?"""|"(?:[^"\\\n]|\\.)*"|''(?:[^''\\\n]|\\.)*''|#[^\n]*', '')
		foreach ($m in [regex]::Matches($text, '(?m)^\s*(?:static\s+)?func\s+(_?test_\w+)\s*\(')) {
			if ([regex]::Matches($code, "(?<!func\s+)\b$($m.Groups[1].Value)\b").Count -lt 1) { $uncalled += "$($file.Name): $($m.Groups[1].Value)" }
		}
	}
	Add-Result "called" ($uncalled.Count -eq 0) $(if ($uncalled.Count) { "never called: " + ($uncalled -join ", ") } else { "every test function is called" })
}

# 4. Test scenes (in a window).
$scenes = @("custom", "toolbar", "carets", "multicaret", "bidi", "setups", "viewports", "focus", "keyboard")
foreach ($name in $scenes) {
	if ($Suite -ne "all" -and $Suite -ne $name) { continue }
	Write-Step "Suite: $name"
	$attempt = 0
	do {
		$attempt += 1
		$run = Invoke-Godot (@("--path", $Project) + (Get-FrameArgs $name) + @("res://$RepoName/tests/test_$name.tscn"))
		$lines = $run.Text -split "`r?`n"
		$errors = @($lines | Where-Object { $_ -match "SCRIPT ERROR|Parse Error|^ERROR:|^WARNING:" })
		# Another program (a clipboard manager, a remote desktop) can hold the Windows clipboard for a
		# moment, and Godot then prints "Unable to open clipboard." A suite whose only engine errors are
		# that line is run once more, and its result says so; a second time fails it.
		$locked = $errors.Count -gt 0 -and @($errors | Where-Object { $_ -notmatch "Unable to open clipboard" }).Count -eq 0
		if ($locked -and $attempt -lt 2) { Write-Host "Another program held the clipboard: running $name again." -ForegroundColor Yellow }
	} while ($locked -and $attempt -lt 2)
	foreach ($line in $lines) {
		if ($line -match "FAIL|SCRIPT ERROR|Parse Error|^ERROR:|^WARNING:") { Write-Host $line -ForegroundColor Red }
	}
	$summary = $lines | Where-Object { $_ -match "\d+ checks, \d+ failures" } | Select-Object -Last 1
	if ($run.TimedOut) {
		Add-Result $name $false "stopped after $TimeoutSeconds s"
		continue
	}
	if (-not $summary) {
		Write-Host $run.Text
		Add-Result $name $false "no summary line (crashed?)"
		continue
	}
	$checks = [regex]::Match($summary, "(\d+) checks, (\d+) failures")
	$passed = ($checks.Groups[2].Value -eq "0") -and ($errors.Count -eq 0)
	$again = if ($attempt -gt 1) { " (run twice: the clipboard was held)" } else { "" }
	Add-Result $name $passed "$($checks.Groups[1].Value) checks, $($checks.Groups[2].Value) failures, $($errors.Count) errors$again"
}

# A -Suite name that matches no suite ran nothing: that is not a pass (a misspelled name printed
# "All suites passed", 2026-12-16).
if ($Results.Count -eq 0) {
	Write-Host "No suite is named '$Suite': nothing was run." -ForegroundColor Red
	exit 1
}

Write-Host ""
foreach ($r in $Results) {
	$color = if ($r.Result -eq "PASS") { "Green" } else { "Red" }
	Write-Host ("{0,-12} {1,-6} {2}" -f $r.Suite, $r.Result, $r.Detail) -ForegroundColor $color
}
Write-Host ""
if ($AllPassed) {
	Write-Host "All suites passed." -ForegroundColor Green
	exit 0
}
Write-Host "Some suites failed." -ForegroundColor Red
exit 1
