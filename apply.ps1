# Writes glass.json into the settings of the Windhawk mods it names, and tells them to reload.
# Per mod: "settings" holds plain options; "theme" / "styleConstants" / "controlStyles"
# are the styler lists (a mod with "theme" is treated as a styler, and its old lists are replaced).
# A mod that is not installed is skipped (exit code 3). The settings live in HKLM, so the
# script elevates itself.
# Usage: apply.ps1 [-Json <path>]
param(
    [string]$Json = (Join-Path $PSScriptRoot 'glass.json'),
    [string]$Log  # internal: where the elevated copy of this script writes its output
)
$ErrorActionPreference = 'Stop'
$Json = (Resolve-Path $Json).Path
$script:code = 0

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $logFile = [IO.Path]::GetTempFileName()
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Json', "`"$Json`"", '-Log', "`"$logFile`"")
    Get-Content $logFile -Encoding UTF8
    Remove-Item $logFile
    exit $p.ExitCode
}

function Main {
    $cfg = Get-Content $Json -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($mod in $cfg.PSObject.Properties) {
        $root = "HKLM:\SOFTWARE\Windhawk\Engine\Mods\$($mod.Name)"
        $key = "$root\Settings"
        $m = $mod.Value
        if (-not (Test-Path $root)) { "SKIPPED $($mod.Name): not installed"; $script:code = 3; continue }
        if (-not (Test-Path $key)) { New-Item $key | Out-Null }

        if ($m.settings) {
            foreach ($s in $m.settings.PSObject.Properties) {
                $type = if ($s.Value -is [string]) { 'String' } else { 'DWord' }
                Set-ItemProperty $key -Name $s.Name -Value $s.Value -Type $type
            }
        }

        if ($m.PSObject.Properties['theme']) {
            # drop every old list entry, keep the mod's other options
            # (.NET call: Remove-ItemProperty reads the [ ] in these names as wildcards and deletes nothing)
            $reg = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SOFTWARE\Windhawk\Engine\Mods\$($mod.Name)\Settings", $true)
            $reg.GetValueNames() |
                Where-Object { $_ -match '^(styleConstants|controlStyles|themeResourceVariables)\[' } |
                ForEach-Object { $reg.DeleteValue($_) }
            $reg.Close()
            Set-ItemProperty $key -Name theme -Value $m.theme
            Set-ItemProperty $key -Name 'themeResourceVariables[0]' -Value ''

            $i = 0
            foreach ($c in $m.styleConstants) { Set-ItemProperty $key -Name "styleConstants[$i]" -Value $c; $i++ }
            $i = 0
            foreach ($cs in $m.controlStyles) {
                Set-ItemProperty $key -Name "controlStyles[$i].target" -Value $cs.target
                $j = 0
                foreach ($s in $cs.styles) { Set-ItemProperty $key -Name "controlStyles[$i].styles[$j]" -Value $s; $j++ }
                $i++
            }
        }

        Set-ItemProperty $root -Name SettingsChangeTime -Value ([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -Type DWord
        "applied $($mod.Name)"
    }
}

$run = { try { Main } catch { "ERROR: $_"; $script:code = 1 } }
if ($Log) { & $run *>&1 | Out-File $Log -Encoding utf8 } else { & $run }
exit $script:code
