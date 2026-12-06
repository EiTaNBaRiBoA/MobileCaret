<#
Lists every problem the GDScript compiler finds in the scripts of a project: errors, and every
warning Godot enables by default (the ones the editor shows in the Errors tab). Godot's --check-only
prints errors but not warnings, so for the duration of the check an override.cfg next to
project.godot turns those warnings into errors; it is removed again afterwards.

All scripts are compiled by one Godot process (a small script written next to project.godot for the
check, removed afterwards): starting Godot once per script took about 0.6 s each, half a minute for
an addon's 57 scripts, and the scripts were compiled twice (once for errors, once for warnings).

  .\check_warnings.ps1 -Project <folder with project.godot> -Scripts <res:// paths> [-ErrorsOnly]
Returns (prints) one line per problem: "path:line: message". A warning's message ends with
"(Warning treated as error.)"; a script that does not load at all gives "path: does not load".
Exit code 1 when there are any.
#>
param(
	[Parameter(Mandatory = $true)][string]$Project,
	[Parameter(Mandatory = $true)][string[]]$Scripts,
	[string]$Godot = $env:GODOT,
	# only errors and the warnings the project itself treats as errors (no override.cfg)
	[switch]$ErrorsOnly
)

$Warnings = @(
	"unassigned_variable", "unassigned_variable_op_assign", "unused_variable", "unused_local_constant",
	"unused_private_class_variable", "unused_parameter", "unused_signal", "shadowed_variable",
	"shadowed_variable_base_class", "shadowed_global_identifier", "unreachable_code", "unreachable_pattern",
	"standalone_expression", "standalone_ternary", "incompatible_ternary", "unsafe_void_return",
	"static_called_on_instance", "missing_tool", "redundant_static_unload", "redundant_await",
	"assert_always_true", "assert_always_false", "integer_division", "narrowing_conversion",
	"int_as_enum_without_cast", "int_as_enum_without_match", "enum_variable_without_default", "empty_file",
	"deprecated_keyword", "confusable_identifier", "confusable_local_declaration", "confusable_local_usage",
	"confusable_capture_reassignment", "confusable_temporary_modification", "property_used_as_function",
	"constant_used_as_function", "function_used_as_property"
)

$Override = Join-Path $Project "override.cfg"
$Checker = Join-Path $Project "_check_scripts.gd"
$List = Join-Path $Project "_check_scripts.txt"
foreach ($f in @($Override, $Checker, $List)) {
	if ($f -eq $Override -and $ErrorsOnly) { continue }
	if (Test-Path $f) { throw "$f already exists; not touching it." }
}
$Utf8 = [System.Text.UTF8Encoding]::new($false)
$lines = @("[debug]", "")
foreach ($w in $Warnings) { $lines += "gdscript/warnings/$w=2" }
if (-not $ErrorsOnly) { [System.IO.File]::WriteAllText($Override, ($lines -join "`n") + "`n", $Utf8) }
# Loads each listed script without the cache (a script compiled before as another one's dependency
# is compiled again, so its problems are printed for it too), and names the ones that do not load.
$checkerText = @'
extends SceneTree


func _init() -> void:
	var paths: PackedStringArray = FileAccess.get_file_as_string("res://_check_scripts.txt").split("\n", false)
	var checked: int = 0
	for path: String in paths:
		var loaded: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if loaded == null or (loaded is GDScript and not (loaded as GDScript).can_instantiate() and not (loaded as GDScript).is_abstract()):
			print("CHECK FAILED: ", path)
		checked += 1
	print("CHECKED ", checked)
	quit(0)
'@
[System.IO.File]::WriteAllText($Checker, $checkerText.Replace("`r`n", "`n") + "`n", $Utf8)
[System.IO.File]::WriteAllText($List, ($Scripts -join "`n") + "`n", $Utf8)

$found = [System.Collections.Generic.List[string]]::new()
try {
	$previous = $ErrorActionPreference
	$ErrorActionPreference = "Continue"
	$out = @(& $Godot --path $Project --headless -s "res://_check_scripts.gd" 2>&1 | ForEach-Object { "$_" })
	$ErrorActionPreference = $previous
	$checked = -1
	for ($i = 0; $i -lt $out.Count; $i++) {
		if ($out[$i] -match "Parse Error: (.*)") {
			$message = $Matches[1]
			$where = "?"
			for ($k = $i + 1; $k -lt [Math]::Min($i + 3, $out.Count); $k++) {
				if ($out[$k] -match "\((res://[^)]*:\d+)\)") { $where = $Matches[1]; break }
			}
			# the checker's own lines are where it loaded the script, not where the problem is
			if ($where -notlike "res://_check_scripts.gd*") { $found.Add("${where}: $message") }
		} elseif ($out[$i] -match "^CHECK FAILED: (.*)") {
			$found.Add("$($Matches[1].Trim()): does not load")
		} elseif ($out[$i] -match "^CHECKED (\d+)") {
			$checked = [int]$Matches[1]
		}
	}
	if ($checked -ne $Scripts.Count) {
		$out | ForEach-Object { Write-Host $_ }
		$found.Add("the check stopped: $checked of $($Scripts.Count) scripts checked")
	}
} finally {
	foreach ($f in @($Checker, $List)) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
	if (-not $ErrorsOnly) { Remove-Item $Override -Force -ErrorAction SilentlyContinue }
}
$found | Sort-Object -Unique | ForEach-Object { Write-Output $_ }
if ($found.Count -gt 0) { exit 1 }
exit 0
