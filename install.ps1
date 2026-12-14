[CmdletBinding()]
param(
    [switch]$InstallCli,
    [switch]$SyncWsl,
    [string]$WslDistro = '',
    [switch]$SkipWslCli,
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

$HerdrDir = if ($env:APPDATA) { Join-Path $env:APPDATA 'herdr' } else { Join-Path $HOME 'AppData\Roaming\herdr' }
$Targets = [ordered]@{
    WezTerm     = Join-Path $HOME '.wezterm.lua'
    HerdrCfg    = Join-Path $HerdrDir 'config.toml'
    Drawer      = Join-Path $HerdrDir 'right_drawer.py'
    AgentsTree  = Join-Path $HerdrDir 'agents_tree.py'
    AgentHelper = Join-Path $HerdrDir 'herdr_agents.py'
    Starship    = Join-Path $HOME '.config\starship.toml'
    PwshProf    = Resolve-PwshProfilePath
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
    Write-Host ("  {0,-10}: {1}" -f $k, $Targets[$k])
}
Write-Host ("  {0,-10}: {1}" -f 'Python3', $PythonForHerdr)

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
        foreach ($pair in @(
            @{ Src = $Targets.WezTerm;     Dst = 'wezterm.lua' },
            @{ Src = $Targets.HerdrCfg;    Dst = 'herdr-config.toml' },
            @{ Src = $Targets.Drawer;      Dst = 'right_drawer.py' },
            @{ Src = $Targets.AgentsTree;  Dst = 'agents_tree.py' },
            @{ Src = $Targets.AgentHelper; Dst = 'herdr_agents.py' },
            @{ Src = $Targets.Starship;    Dst = 'starship.toml' },
            @{ Src = $Targets.PwshProf;    Dst = 'Microsoft.PowerShell_profile.ps1' }
        )) {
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
    Replace('{{RIGHT_DRAWER_PY}}', (Quote-CmdArg $Targets.Drawer)).
    Replace('{{AGENTS_TREE_PY}}', (Quote-CmdArg $Targets.AgentsTree))

if ($DryRun) {
    Write-Host "  [DryRun] Copy wezterm\.wezterm.lua -> $($Targets.WezTerm)"
    Write-Host "  [DryRun] Render herdr\config.toml -> $($Targets.HerdrCfg)"
    Write-Host "  [DryRun] Copy herdr\right_drawer.py -> $($Targets.Drawer)"
    Write-Host "  [DryRun] Copy herdr\agents_tree.py -> $($Targets.AgentsTree)"
    Write-Host "  [DryRun] Copy herdr\herdr_agents.py -> $($Targets.AgentHelper)"
    Write-Host "  [DryRun] Copy starship\starship.toml -> $($Targets.Starship)"
    Write-Host "  [DryRun] Copy powershell\Microsoft.PowerShell_profile.ps1 -> $($Targets.PwshProf)"
} else {
    foreach ($t in $Targets.Values) {
        $parent = Split-Path -Parent $t
        if ($parent -and -not (Test-Path $parent)) {
            $null = New-Item -ItemType Directory -Path $parent -Force
        }
    }

    Copy-Item -Path (Join-Path $RepoRoot 'wezterm\.wezterm.lua') -Destination $Targets.WezTerm -Force
    Copy-Item -Path (Join-Path $RepoRoot 'herdr\right_drawer.py') -Destination $Targets.Drawer -Force
    Copy-Item -Path (Join-Path $RepoRoot 'herdr\agents_tree.py') -Destination $Targets.AgentsTree -Force
    Copy-Item -Path (Join-Path $RepoRoot 'herdr\herdr_agents.py') -Destination $Targets.AgentHelper -Force
    Copy-Item -Path (Join-Path $RepoRoot 'starship\starship.toml') -Destination $Targets.Starship -Force
    Copy-Item -Path (Join-Path $RepoRoot 'powershell\Microsoft.PowerShell_profile.ps1') -Destination $Targets.PwshProf -Force
    [System.IO.File]::WriteAllText($Targets.HerdrCfg, $renderedHerdrCfg, [System.Text.UTF8Encoding]::new($false))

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
    & $PythonExe -m py_compile $Targets.Drawer
    Write-Host ("  drawer py_compile : " + $(if ($LASTEXITCODE -eq 0) { 'OK' } else { "FAILED ($LASTEXITCODE)" }))
}
$tokens = $null; $errs = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($Targets.PwshProf, [ref]$tokens, [ref]$errs)
Write-Host ("  pwsh profile parse: " + $(if ($errs.Count -eq 0) { 'OK (0 errors)' } else { "FAILED ($($errs.Count) errors)" }))

Write-Host "`nDone! Open a new WezTerm window / tab (or run 'herdr server reload-config') to apply." -ForegroundColor Green
