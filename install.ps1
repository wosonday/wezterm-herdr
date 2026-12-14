[CmdletBinding()]
param(
    [switch]$InstallCli,
    [switch]$SyncWsl,
    [string]$WslDistro = '',
    [switch]$SkipWslCli,
    [switch]$SkipHerdrApp,
    [switch]$InstallHerdrAppKeys,
    [switch]$NoBackup,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Resolve-PythonExe {
    $pyLauncher = Get-Command py -ErrorAction SilentlyContinue
    if ($pyLauncher) {
        try {
            $exe = (& py -3 -c "import sys; print(sys.executable)" 2>$null | Select-Object -First 1)
            if ($LASTEXITCODE -eq 0 -and $exe -and (Test-Path $exe)) {
                return $exe.Trim()
            }
        } catch {}
    }
    foreach ($name in @('python', 'python3')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source -and ($cmd.Source -notmatch 'WindowsApps\\python3?\.exe$')) {
            return $cmd.Source
        }
    }
    return $null
}

function Resolve-PwshProfilePath {
    $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($pwshCmd) {
        try {
            $prof = (& pwsh -NoProfile -Command '$PROFILE' 2>$null | Select-Object -First 1)
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($prof)) {
                return $prof.Trim()
            }
        } catch {}
    }
    return (Join-Path $HOME 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1')
}

function Quote-CmdArg {
    param([string]$Value)
    if ($Value -match '\s') { return '"' + $Value + '"' }
    return $Value
}

function Resolve-HerdrAppDir {
    if (-not [string]::IsNullOrWhiteSpace($env:HERDR_APP_HOME)) {
        return $env:HERDR_APP_HOME.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($env:XDG_CONFIG_HOME)) {
        return (Join-Path $env:XDG_CONFIG_HOME.Trim() 'herdr-app')
    }
    return (Join-Path $HOME '.config\herdr-app')
}

function ConvertTo-OrderedMap {
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $map = [ordered]@{}
        foreach ($k in $Value.Keys) {
            $map[$k] = ConvertTo-OrderedMap $Value[$k]
        }
        return $map
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $map = [ordered]@{}
        foreach ($p in $Value.PSObject.Properties) {
            $map[$p.Name] = ConvertTo-OrderedMap $p.Value
        }
        return $map
    }
    if (($Value -is [System.Collections.IEnumerable]) -and -not ($Value -is [string])) {
        $arr = New-Object System.Collections.Generic.List[object]
        foreach ($item in $Value) {
            $arr.Add((ConvertTo-OrderedMap $item))
        }
        return , ([object[]]$arr.ToArray())
    }
    return $Value
}

function Merge-OrderedMap {
    param(
        [System.Collections.IDictionary]$Base,
        [System.Collections.IDictionary]$Overlay
    )
    $result = [ordered]@{}
    if ($Base) {
        foreach ($k in $Base.Keys) {
            $result[$k] = $Base[$k]
        }
    }
    foreach ($k in $Overlay.Keys) {
        if ($result.Contains($k) -and ($result[$k] -is [System.Collections.IDictionary]) -and ($Overlay[$k] -is [System.Collections.IDictionary])) {
            $result[$k] = Merge-OrderedMap -Base $result[$k] -Overlay $Overlay[$k]
        } else {
            $result[$k] = $Overlay[$k]
        }
    }
    return $result
}

function Format-Json2Space {
    param(
        $Value,
        [int]$Depth = 0
    )
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [bool]) { return $(if ($Value) { 'true' } else { 'false' }) }
    if ($Value -is [string]) { return (ConvertTo-Json -InputObject $Value -Compress) }
    if ($Value -is [DateTime] -or $Value -is [DateTimeOffset]) {
        return (ConvertTo-Json -InputObject $Value.ToString('o') -Compress)
    }
    if ($Value -is [byte] -or $Value -is [sbyte] -or $Value -is [int16] -or $Value -is [uint16] -or
        $Value -is [int32] -or $Value -is [uint32] -or $Value -is [int64] -or $Value -is [uint64] -or
        $Value -is [single] -or $Value -is [double] -or $Value -is [decimal]) {
        return [Convert]::ToString($Value, [System.Globalization.CultureInfo]::InvariantCulture)
    }

    $pad = '  ' * $Depth
    $childPad = '  ' * ($Depth + 1)

    if ($Value -is [System.Collections.IDictionary]) {
        if ($Value.Count -eq 0) { return '{}' }
        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($k in $Value.Keys) {
            $kJson = ConvertTo-Json -InputObject ([string]$k) -Compress
            $vJson = Format-Json2Space -Value $Value[$k] -Depth ($Depth + 1)
            $lines.Add("$childPad${kJson}: $vJson")
        }
        return "{`n" + ($lines -join ",`n") + "`n$pad}"
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = @($Value)
        if ($items.Count -eq 0) { return '[]' }
        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($item in $items) {
            $lines.Add($childPad + (Format-Json2Space -Value $item -Depth ($Depth + 1)))
        }
        return "[`n" + ($lines -join ",`n") + "`n$pad]"
    }
    return (ConvertTo-Json -InputObject $Value -Depth 10 -Compress)
}

function Write-Utf8NoBomAtomic {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        $null = New-Item -ItemType Directory -Path $parent -Force
    }
    $lf = ($Content -replace "`r`n", "`n").TrimEnd("`n") + "`n"
    $tmp = "$Path.tmp.$PID"
    [System.IO.File]::WriteAllText($tmp, $lf, [System.Text.UTF8Encoding]::new($false))
    if (Test-Path -LiteralPath $Path) {
        [System.IO.File]::Replace($tmp, $Path, $null)
    } else {
        Move-Item -LiteralPath $tmp -Destination $Path -Force
    }
}

$HerdrDir = if ($env:APPDATA) { Join-Path $env:APPDATA 'herdr' } else { Join-Path $HOME 'AppData\Roaming\herdr' }
$HerdrAppDir = Resolve-HerdrAppDir
$Targets = [ordered]@{
    WezTerm     = Join-Path $HOME '.wezterm.lua'
    HerdrCfg    = Join-Path $HerdrDir 'config.toml'
    Drawer      = Join-Path $HerdrDir 'right_drawer.py'
    AgentHelper = Join-Path $HerdrDir 'herdr_agents.py'
    Starship    = Join-Path $HOME '.config\starship.toml'
    PwshProf    = Resolve-PwshProfilePath
}
if (-not $SkipHerdrApp) {
    $Targets['HerdrAppCfg'] = Join-Path $HerdrAppDir 'settings.json'
    if ($InstallHerdrAppKeys) {
        $Targets['HerdrAppKeys'] = Join-Path $HerdrAppDir 'keys.json'
    }
}

$PythonExe = Resolve-PythonExe
if (-not $PythonExe) {
    Write-Warning 'Python 3 not found on PATH; Herdr drawer bindings will reference "python" until Python 3 is installed.'
    $PythonForHerdr = 'python'
} else {
    $PythonForHerdr = $PythonExe
}

Write-Step "Target paths resolved"
foreach ($k in $Targets.Keys) {
    Write-Host ("  {0,-12}: {1}" -f $k, $Targets[$k])
}
if (-not $SkipHerdrApp -and -not $InstallHerdrAppKeys) {
    Write-Host ("  {0,-12}: (skipped by default; pass -InstallHerdrAppKeys to deploy)" -f 'HerdrAppKeys')
}
Write-Host ("  {0,-12}: {1}" -f 'Python3', $PythonForHerdr)

if ($InstallCli) {
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        throw 'winget not found. Install App Installer / winget before using -InstallCli.'
    }
    $pkgIds = @(
        'Starship.Starship',
        'ajeetdsouza.zoxide',
        'junegunn.fzf',
        'eza-community.eza',
        'sharkdp.bat',
        'BurntSushi.ripgrep.MSVC',
        'sharkdp.fd'
    )
    Write-Step 'Installing Windows CLI tools via winget (skipping git-delta)'
    foreach ($id in $pkgIds) {
        if ($DryRun) {
            Write-Host "  [DryRun] winget install --exact --id $id"
            continue
        }
        Write-Host "  Installing $id..."
        & winget install --exact --id $id --accept-package-agreements --accept-source-agreements --silent
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "winget exited $LASTEXITCODE for $id (may already be installed or require shell restart)."
        }
    }
    if (-not $DryRun) {
        $env:Path = [System.Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [System.Environment]::GetEnvironmentVariable('Path', 'User')
    }
}

if (-not $NoBackup) {
    $backupDir = Join-Path $HOME ('.wezterm-herdr-backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Write-Step "Backing up existing configs -> $backupDir"
    if (-not $DryRun) {
        $null = New-Item -ItemType Directory -Path $backupDir -Force
        $backupPairs = @(
            @{ Src = $Targets.WezTerm;     Dst = 'wezterm.lua' },
            @{ Src = $Targets.HerdrCfg;    Dst = 'herdr-config.toml' },
            @{ Src = $Targets.Drawer;      Dst = 'right_drawer.py' },
            @{ Src = $Targets.AgentHelper; Dst = 'herdr_agents.py' },
            @{ Src = $Targets.Starship;    Dst = 'starship.toml' },
            @{ Src = $Targets.PwshProf;    Dst = 'Microsoft.PowerShell_profile.ps1' }
        )
        if (-not $SkipHerdrApp) {
            $backupPairs += @{ Src = $Targets.HerdrAppCfg; Dst = 'herdr-app-settings.json' }
            if ($InstallHerdrAppKeys) {
                $backupPairs += @{ Src = $Targets.HerdrAppKeys; Dst = 'herdr-app-keys.json' }
            }
        }
        foreach ($pair in $backupPairs) {
            if (Test-Path $pair.Src) {
                Copy-Item -Path $pair.Src -Destination (Join-Path $backupDir $pair.Dst) -Force
            }
        }
    } else {
        Write-Host '  [DryRun] Would back up existing target files if present.'
    }
}

Write-Step 'Deploying dotfiles'
$herdrTemplate = Get-Content -Path (Join-Path $RepoRoot 'herdr\config.toml') -Raw -Encoding UTF8
$renderedHerdrCfg = $herdrTemplate.
    Replace('{{DEFAULT_SHELL}}', 'pwsh.exe').
    Replace('{{PYTHON_EXE}}', (Quote-CmdArg $PythonForHerdr)).
    Replace('{{RIGHT_DRAWER_PY}}', (Quote-CmdArg $Targets.Drawer))

if ($DryRun) {
    Write-Host "  [DryRun] Copy wezterm\.wezterm.lua -> $($Targets.WezTerm)"
    Write-Host "  [DryRun] Render herdr\config.toml -> $($Targets.HerdrCfg)"
    Write-Host "  [DryRun] Copy herdr\right_drawer.py -> $($Targets.Drawer)"
    Write-Host "  [DryRun] Copy herdr\herdr_agents.py -> $($Targets.AgentHelper)"
    Write-Host "  [DryRun] Copy starship\starship.toml -> $($Targets.Starship)"
    Write-Host "  [DryRun] Copy powershell\Microsoft.PowerShell_profile.ps1 -> $($Targets.PwshProf)"
    if (-not $SkipHerdrApp) {
        Write-Host "  [DryRun] Merge herdr-app\settings.json -> $($Targets.HerdrAppCfg)"
        if ($InstallHerdrAppKeys) {
            Write-Host "  [DryRun] Copy herdr-app\keys.json -> $($Targets.HerdrAppKeys)"
        }
    }
} else {
    foreach ($t in $Targets.Values) {
        $parent = Split-Path -Parent $t
        if ($parent -and -not (Test-Path $parent)) {
            $null = New-Item -ItemType Directory -Path $parent -Force
        }
    }

    Copy-Item -Path (Join-Path $RepoRoot 'wezterm\.wezterm.lua') -Destination $Targets.WezTerm -Force
    Copy-Item -Path (Join-Path $RepoRoot 'herdr\right_drawer.py') -Destination $Targets.Drawer -Force
    Copy-Item -Path (Join-Path $RepoRoot 'herdr\herdr_agents.py') -Destination $Targets.AgentHelper -Force
    Copy-Item -Path (Join-Path $RepoRoot 'starship\starship.toml') -Destination $Targets.Starship -Force
    Copy-Item -Path (Join-Path $RepoRoot 'powershell\Microsoft.PowerShell_profile.ps1') -Destination $Targets.PwshProf -Force
    [System.IO.File]::WriteAllText($Targets.HerdrCfg, $renderedHerdrCfg, [System.Text.UTF8Encoding]::new($false))

    if (-not $SkipHerdrApp) {
        $repoAppSettingsRaw = Get-Content -Path (Join-Path $RepoRoot 'herdr-app\settings.json') -Raw -Encoding UTF8
        $repoAppMap = ConvertTo-OrderedMap ($repoAppSettingsRaw | ConvertFrom-Json)
        $mergedAppMap = $repoAppMap
        if (Test-Path $Targets.HerdrAppCfg) {
            $liveAppRaw = Get-Content -Path $Targets.HerdrAppCfg -Raw -Encoding UTF8
            try {
                $liveAppMap = ConvertTo-OrderedMap ($liveAppRaw | ConvertFrom-Json)
            } catch {
                throw "Existing $($Targets.HerdrAppCfg) contains invalid JSON; aborting merge."
            }
            if (-not ($liveAppMap -is [System.Collections.IDictionary])) {
                throw "Existing $($Targets.HerdrAppCfg) must contain a JSON object at top level; aborting merge."
            }
            $mergedAppMap = Merge-OrderedMap -Base $liveAppMap -Overlay $repoAppMap
        }
        Write-Utf8NoBomAtomic -Path $Targets.HerdrAppCfg -Content (Format-Json2Space -Value $mergedAppMap)

        if ($InstallHerdrAppKeys) {
            $repoAppKeysRaw = Get-Content -Path (Join-Path $RepoRoot 'herdr-app\keys.json') -Raw -Encoding UTF8
            $null = $repoAppKeysRaw | ConvertFrom-Json
            Write-Utf8NoBomAtomic -Path $Targets.HerdrAppKeys -Content $repoAppKeysRaw
        }
    }

    $pwshCache = Join-Path $HOME '.cache\pwsh-init'
    if (Test-Path $pwshCache) {
        Remove-Item -Path (Join-Path $pwshCache '*.ps1') -Force -ErrorAction SilentlyContinue
    }
}

if ($SyncWsl) {
    $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
    if (-not $wsl) {
        throw 'wsl.exe not found.'
    }
    $winInstaller = Join-Path $RepoRoot 'wsl\install-wsl.sh'
    $wslArgs = if ($WslDistro) { @('-d', $WslDistro) } else { @() }
    $wslScriptPath = if ($winInstaller -match '^([A-Za-z]):\\(.*)$') {
        '/mnt/' + $Matches[1].ToLowerInvariant() + '/' + ($Matches[2] -replace '\\', '/')
    } else {
        throw "Cannot convert installer path to WSL /mnt path: $winInstaller"
    }
    $extraFlag = if ($SkipWslCli) { ' --skip-cli' } else { '' }
    Write-Step ("Syncing WSL" + $(if ($WslDistro) { " ($WslDistro)" } else { ' (default distro)' }))
    if ($DryRun) {
        Write-Host "  [DryRun] wsl.exe $($wslArgs -join ' ') -- bash $wslScriptPath$extraFlag"
    } else {
        & wsl.exe @wslArgs -- bash -c "bash '$wslScriptPath'$extraFlag"
        if ($LASTEXITCODE -ne 0) {
            throw "WSL installer exited with code $LASTEXITCODE"
        }
    }
}

Write-Step 'Verification'
if ($DryRun) {
    Write-Host '  [DryRun] Skipped live validation checks.'
    exit 0
}

if (Get-Command wezterm -ErrorAction SilentlyContinue) {
    $null = & wezterm show-keys 2>&1
    Write-Host ("  wezterm show-keys : " + $(if ($LASTEXITCODE -eq 0) { 'OK' } else { "FAILED ($LASTEXITCODE)" }))
}
$herdrBin = Get-Command herdr -ErrorAction SilentlyContinue
if (-not $herdrBin) {
    $rel = Join-Path $HOME '.herdr\packages\standalone\releases'
    if (Test-Path $rel) {
        $herdrBin = Get-ChildItem -Path $rel -Filter 'herdr.exe' -Recurse -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
} else {
    $herdrBin = $herdrBin.Source
}
if ($herdrBin) {
    $hcOut = (& $herdrBin config check 2>&1 | Out-String).Trim()
    Write-Host "  herdr config check: $hcOut"
}
if ($PythonExe) {
    & $PythonExe -m py_compile $Targets.Drawer $Targets.AgentHelper
    Write-Host ("  herdr py_compile  : " + $(if ($LASTEXITCODE -eq 0) { 'OK' } else { "FAILED ($LASTEXITCODE)" }))
}
if (-not $SkipHerdrApp) {
    $appJsonOk = $true
    try {
        $null = (Get-Content -Path $Targets.HerdrAppCfg -Raw -Encoding UTF8 | ConvertFrom-Json)
        if ($InstallHerdrAppKeys) {
            $null = (Get-Content -Path $Targets.HerdrAppKeys -Raw -Encoding UTF8 | ConvertFrom-Json)
        }
    } catch {
        $appJsonOk = $false
    }
    Write-Host ("  herdr-app json    : " + $(if ($appJsonOk) { 'OK' } else { 'FAILED' }))

    $herdrAppBin = Get-Command herdr-app -ErrorAction SilentlyContinue
    if (-not $herdrAppBin) {
        $candidate = Join-Path $env:LOCALAPPDATA 'Programs\herdr-app\herdr-app.exe'
        if (Test-Path $candidate) {
            $herdrAppBin = $candidate
        }
    } else {
        $herdrAppBin = $herdrAppBin.Source
    }
    if ($herdrAppBin) {
        $appStatusOut = (& $herdrAppBin status 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  herdr-app status  : OK (running)"
        } else {
            Write-Host "  herdr-app status  : not running ($appStatusOut)"
        }
    }
}
$tokens = $null; $errs = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($Targets.PwshProf, [ref]$tokens, [ref]$errs)
Write-Host ("  pwsh profile parse: " + $(if ($errs.Count -eq 0) { 'OK (0 errors)' } else { "FAILED ($($errs.Count) errors)" }))

Write-Host "`nDone! Open a new WezTerm window / tab (or run 'herdr server reload-config') to apply. Herdr Desktop reloads settings live." -ForegroundColor Green
