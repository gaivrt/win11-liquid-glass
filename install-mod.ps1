# Compiles a Windhawk mod from its source and installs it the way the Windhawk UI does
# (extension.js: compileMod / installMod / compileEditedMod / deleteMod), without the UI.
# Id, version, include, exclude, architecture and compilerOptions all come from the
# source's "// ==WindhawkMod==" block.
#
#   install-mod.ps1 -Source <file.wh.cpp>               a mod from the Windhawk repository, under its own id
#   install-mod.ps1 -Source <file.wh.cpp> -Local        a mod of your own, as local@<id> (how the UI stores local mods)
#   install-mod.ps1 -Source <file.wh.cpp> [-Local] -Uninstall
#   install-mod.ps1 -Source <file.wh.cpp> [-Local] -CompileOnly    just check that it compiles; touches nothing
#
# Elevates itself (except -CompileOnly). Nothing is touched unless every target compiles.
# After enabling the mod it watches explorer for 20 s: if explorer exits, the mod is
# disabled again and the script ends with exit code 2 (1 = any other failure).
#
# Not done: the defaults in "// ==WindhawkModSettings==" are not written (the Windhawk UI
# writes them). A new mod gets an empty Settings key, where a missing number reads as 0;
# write the settings it needs yourself (apply.ps1 does that for the mods in glass.json).
# Do not use it as-is for a mod with "@include *": enabling it injects it into every process.
param(
    [Parameter(Mandatory)][string]$Source,
    [switch]$Local,
    [switch]$Uninstall,
    [switch]$CompileOnly,
    [string]$Log  # internal: where the elevated copy of this script writes its output
)
$ErrorActionPreference = 'Stop'
$Source = (Resolve-Path $Source).Path
$script:code = 0

function Quote-Arg([string]$a) {
    if ($a -ne '' -and $a -notmatch '[\s"]') { return $a }
    '"' + ($a -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# Same splitting as the UI: whitespace separates, '...' and "..." group and are dropped.
function Split-Options([string]$s) {
    $out = @(); $cur = New-Object Text.StringBuilder; $single = $false; $double = $false
    foreach ($ch in $s.ToCharArray()) {
        if ($ch -eq "'" -and -not $double) { $single = -not $single }
        elseif ($ch -eq '"' -and -not $single) { $double = -not $double }
        elseif (-not $single -and -not $double -and [char]::IsWhiteSpace($ch)) {
            if ($cur.Length) { $out += $cur.ToString(); [void]$cur.Clear() }
        }
        else { [void]$cur.Append($ch) }
    }
    if ($cur.Length) { $out += $cur.ToString() }
    , $out
}

function Read-Metadata {
    $text = [IO.File]::ReadAllText($Source)
    if ($text -notmatch '(?ms)^//[ \t]+==WindhawkMod==[ \t]*\r?$(.+?)^//[ \t]+==/WindhawkMod==[ \t]*\r?$') {
        throw "No // ==WindhawkMod== block in $Source"
    }
    $meta = @{}
    foreach ($line in $Matches[1] -split "`n") {
        if ($line.TrimEnd() -match '^//[ \t]+@(_?[a-zA-Z]+)(?::[a-z]{2}(?:-[A-Z]{2})?)?[ \t]+(.*)$') {
            $meta[$Matches[1]] = @(@($meta[$Matches[1]]) + $Matches[2] | Where-Object { $_ })  # always an array
        }
    }
    if ("$($meta.id)" -notmatch '^[0-9a-z-]+$') { throw "Missing or invalid @id in $Source" }
    $meta
}

# Mods\<subfolder> -> clang target, as compilationTargetsFromArchitecture does on x64.
function Get-Targets($architecture) {
    $targets = [ordered]@{}
    if (-not $architecture) { $architecture = 'x86', 'x86-64' }
    foreach ($a in $architecture) {
        switch ($a) {
            'x86' { $targets['32'] = 'i686-w64-mingw32' }
            { $_ -in 'x86-64', 'amd64' } { $targets['64'] = 'x86_64-w64-mingw32' }
            'arm64' { }
            default { throw "Unsupported architecture: $a" }
        }
    }
    if (-not $targets.Count) { throw 'The current architecture is not supported' }
    $targets
}

# Same command line as the UI's compileModInternal (source on stdin, cwd = compiler folder).
function Invoke-Compile($target, $lib, $outDll, $options) {
    $argv = @('-std=c++23', '-O2', '-shared', '-DUNICODE', '-D_UNICODE', '-DWINVER=0x0A00', '-D_WIN32_WINNT=0x0A00',
        '-D_WIN32_IE=0x0A00', '-DNTDDI_VERSION=0x0A000008', '-D__USE_MINGW_ANSI_STDIO=0', '-DWH_MOD',
        "-DWH_MOD_ID=L`"$modId`"", "-DWH_MOD_VERSION=L`"$version`"", $lib, '-x', 'c++', '-',
        '-include', 'windhawk_api.h', '-target', $target, '-Wl,--export-all-symbols', '-o', $outDll) + $options
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $compiler 'bin\clang++.exe'
    $psi.WorkingDirectory = $compiler
    $psi.Arguments = ($argv | ForEach-Object { Quote-Arg $_ }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $stdout = $p.StandardOutput.ReadToEndAsync(); $stderr = $p.StandardError.ReadToEndAsync()
    $bytes = [IO.File]::ReadAllBytes($Source)
    $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $p.StandardInput.Close()
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { throw "Compilation failed for $target (exit $($p.ExitCode)):`n$($stdout.Result)$($stderr.Result)" }
}

function Get-LoadedPids {
    Get-ChildItem (Join-Path $data 'Engine\ModsWritable\mod-status') -ErrorAction SilentlyContinue |
        ForEach-Object { if ($_.Name -match "^\d+_\d+_(\d+)_$([regex]::Escape($modId))$") { [int]$Matches[1] } }
}

function Remove-ModDlls($keep) {
    $left = @()
    foreach ($sub in '32', '64', 'arm64') {
        Get-ChildItem (Join-Path $data "Engine\Mods\$sub") -Filter '*.dll' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne $keep -and $_.Name -match "^$([regex]::Escape($modId))_(.*_)?\d+\.dll$" } |
            ForEach-Object { $file = $_.FullName; try { Remove-Item $file } catch { $left += $file } }
    }
    $left
}

function Uninstall-Mod {
    if (Test-Path $key) {
        Set-ItemProperty $key Disabled 1 -Type DWord
        for ($i = 0; $i -lt 20 -and (Get-LoadedPids); $i++) { Start-Sleep -Milliseconds 250 }  # let it unload
        Remove-Item $key -Recurse
        "removed $key"
    } else { "not installed: $key" }
    if (Test-Path $writableKey) { Remove-Item $writableKey -Recurse }
    Remove-Item (Join-Path $data "Engine\ModsWritable\mod-storage\$modId") -Recurse -ErrorAction SilentlyContinue
    Remove-Item $sourceCopy -ErrorAction SilentlyContinue
    $left = Remove-ModDlls $null
    if ($left) { "still in use, delete later: $($left -join ', ')" }
    "uninstalled $modId"
}

function Install-Mod($tmp, $dll, $targets) {
    foreach ($sub in $targets.Keys) {
        Copy-Item (Join-Path $tmp "$sub\$dll") (Join-Path $data "Engine\Mods\$sub\$dll")
    }
    if ($Source -ne $sourceCopy) { Copy-Item $Source $sourceCopy -Force }

    # Written disabled first, so the engine never loads a half-written config.
    $fresh = -not (Test-Path $key)
    if ($fresh) { New-Item $key | Out-Null }
    Set-ItemProperty $key Disabled 1 -Type DWord
    Set-ItemProperty $key LibraryFileName $dll
    Set-ItemProperty $key Include (@($meta.include) -join '|')
    Set-ItemProperty $key Exclude (@($meta.exclude) -join '|')
    Set-ItemProperty $key Architecture (@($meta.architecture) -join '|')
    Set-ItemProperty $key Version $version
    if ($fresh) {
        New-Item "$key\Settings" | Out-Null
        Set-ItemProperty $key SettingsChangeTime ([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -Type DWord
    }

    $explorers = @(Get-Process explorer -ErrorAction SilentlyContinue | ForEach-Object Id)
    Set-ItemProperty $key Disabled 0 -Type DWord
    "enabled $modId ($dll); watching explorer (PID $($explorers -join ', ')) for 20 s"
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
        $now = @(Get-Process explorer -ErrorAction SilentlyContinue | ForEach-Object Id)
        $gone = @($explorers | Where-Object { $_ -notin $now })
        if ($gone) {
            Set-ItemProperty $key Disabled 1 -Type DWord
            "ERROR: explorer (PID $($gone -join ', ')) exited after the mod was enabled -> mod disabled again"
            $script:code = 2
            return
        }
    }

    $left = Remove-ModDlls $dll
    if ($left) { "old DLL still in use, left in place: $($left -join ', ')" }
    $loaded = @(Get-LoadedPids)
    if ($loaded) { "installed; loaded in PID $($loaded -join ', ')" }
    else { "installed, but no process reports it loaded (fine if none of its target processes is running)" }
}

function Main {
    if ($Uninstall) { Uninstall-Mod; return }

    $targets = Get-Targets $meta.architecture
    $options = if ($meta.compilerOptions) { Split-Options $meta.compilerOptions[0] } else { @() }
    do { $dll = "${modId}_${version}_$(Get-Random -Minimum 100000 -Maximum 1000000).dll" } while (
        $targets.Keys | Where-Object { Test-Path (Join-Path $data "Engine\Mods\$_\$dll") })

    $tmp = Join-Path $env:TEMP "windhawk-install-$(Get-Random)"
    try {
        foreach ($sub in $targets.Keys) {
            New-Item (Join-Path $tmp $sub) -ItemType Directory | Out-Null
            Invoke-Compile $targets[$sub] (Join-Path $engine "$sub\windhawk.lib") (Join-Path $tmp "$sub\$dll") $options
            "compiled $modId $version for $($targets[$sub])"
        }
        if (-not $CompileOnly) { Install-Mod $tmp $dll $targets }
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Windhawk's own paths, from windhawk.ini.
$wh = Join-Path $env:ProgramFiles 'Windhawk'
$ini = @{}
Get-Content (Join-Path $wh 'windhawk.ini') | ForEach-Object { if ($_ -match '^(\w+)=(.*)$') { $ini[$Matches[1]] = $Matches[2] } }
$engine = Join-Path $wh $ini.EnginePath
$compiler = Join-Path $wh $ini.CompilerPath
$data = [Environment]::ExpandEnvironmentVariables($ini.AppDataPath)
$regRoot = 'Registry::' + ($ini.RegistryKey -replace '^HKLM\\', 'HKEY_LOCAL_MACHINE\')

$meta = Read-Metadata
$modId = "$(if ($Local) { 'local@' })$($meta.id)"
$version = "$($meta.version)"
$key = "$regRoot\Engine\Mods\$modId"
$writableKey = "$regRoot\Engine\ModsWritable\$modId"
$sourceCopy = Join-Path $data "ModsSource\$modId.wh.cpp"

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $CompileOnly -and -not $isAdmin) {
    $logFile = [IO.Path]::GetTempFileName()
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Source', "`"$Source`"", '-Log', "`"$logFile`"")
    if ($Local) { $argList += '-Local' }
    if ($Uninstall) { $argList += '-Uninstall' }
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList $argList
    Get-Content $logFile -Encoding UTF8
    Remove-Item $logFile
    exit $p.ExitCode
}

$run = { try { Main } catch { "ERROR: $_"; $script:code = 1 } }
if ($Log) { & $run *>&1 | Out-File $Log -Encoding utf8 } else { & $run }
exit $script:code
