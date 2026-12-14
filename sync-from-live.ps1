[CmdletBinding()]
param(
    [switch]$IncludeDrawer
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$HerdrDir = if ($env:APPDATA) { Join-Path $env:APPDATA 'herdr' } else { Join-Path $HOME 'AppData\Roaming\herdr' }

function Write-Utf8Lf {
    param([string]$Path, [string]$Content)
    $lf = $Content -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($Path, $lf, [System.Text.UTF8Encoding]::new($false))
}

# 1. WezTerm (.wezterm.lua) -> sanitize CloudFonts home path & WSL distro
$liveWez = Join-Path $HOME '.wezterm.lua'
if (Test-Path $liveWez) {
    $wezText = Get-Content -Path $liveWez -Raw -Encoding UTF8
    $wezText = [regex]::Replace(
        $wezText,
        "(?m)^(\s*)\{\s*label\s*=\s*'WSL [^']+'\s*,\s*args\s*=\s*\{\s*'wsl\.exe'\s*,\s*'-d'\s*,\s*'[^']+'\s*\}\s*\}\s*,?",
        @"
`$1{
`$1    label = wsl_distro and ('WSL ' .. wsl_distro) or 'WSL (Default)',
`$1    args = wsl_distro and { 'wsl.exe', '-d', wsl_distro } or { 'wsl.exe' },
`$1},
"@.TrimEnd()
    )
    if ($wezText -match 'wsl_distro' -and $wezText -notmatch 'local wsl_distro\s*=') {
        $wezText = $wezText -replace '(config\.launch_menu\s*=\s*\{)', "local wsl_distro = os.getenv('WEZTERM_WSL_DISTRO')`n`n`$1"
    }
    $homeFwd = ($HOME -replace '\\', '/')
    $wezText = [regex]::Replace(
        $wezText,
        "(?s)config\.font_dirs\s*=\s*\{.*?\}",
        @"
local cloud_fonts = wezterm.home_dir:gsub('\\', '/') .. '/AppData/Local/Microsoft/FontCache/4/CloudFonts'
config.font_dirs = {
    cloud_fonts .. '/Aptos',
    cloud_fonts .. '/Aptos Mono',
}
"@.TrimEnd()
    )
    $wezText = $wezText.Replace($homeFwd, '~')
    if ($wezText -notmatch 'IS_WINDOWS') {
        Write-Warning 'Live .wezterm.lua lacks cross-platform IS_WINDOWS/IS_LINUX guard; skipping overwrite of portable repo copy. Review diff manually.'
    } else {
        Write-Utf8Lf -Path (Join-Path $RepoRoot 'wezterm\.wezterm.lua') -Content $wezText
        Write-Host 'Synced wezterm/.wezterm.lua'
    }
}

# 2. Herdr config.toml -> replace machine-specific drawer command paths with placeholders
$liveHerdrCfg = Join-Path $HerdrDir 'config.toml'
if (Test-Path $liveHerdrCfg) {
    $cfgText = Get-Content -Path $liveHerdrCfg -Raw -Encoding UTF8
    $cfgText = [regex]::Replace(
        $cfgText,
        "(?m)^default_shell\s*=\s*""[^""]+""\s*$",
        'default_shell = "{{DEFAULT_SHELL}}"'
    )
    $cfgText = [regex]::Replace(
        $cfgText,
        "(?m)^command\s*=\s*'.*?right_drawer\.py(?:`"|')?\s+toggle\s+(changes|files)'\s*$",
        "command = '{{PYTHON_EXE}} {{RIGHT_DRAWER_PY}} toggle `$1'"
    )
    $cfgText = [regex]::Replace(
        $cfgText,
        "(?m)^command\s*=\s*'.*?agents_tree\.py(?:`"|')?\s+(toggle|view --auto-close)'\s*$",
        "command = '{{PYTHON_EXE}} {{AGENTS_TREE_PY}} `$1'"
    )
    Write-Utf8Lf -Path (Join-Path $RepoRoot 'herdr\config.toml') -Content $cfgText
    Write-Host 'Synced herdr/config.toml'
}

# 3. Starship & PowerShell profile (already portable via $HOME)
$liveStarship = Join-Path $HOME '.config\starship.toml'
if (Test-Path $liveStarship) {
    $stText = Get-Content -Path $liveStarship -Raw -Encoding UTF8
    Write-Utf8Lf -Path (Join-Path $RepoRoot 'starship\starship.toml') -Content $stText
    Write-Host 'Synced starship/starship.toml'
}

$liveProf = Join-Path $HOME 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1'
if (Test-Path $liveProf) {
    Copy-Item -Path $liveProf -Destination (Join-Path $RepoRoot 'powershell\Microsoft.PowerShell_profile.ps1') -Force
    Write-Host 'Synced powershell/Microsoft.PowerShell_profile.ps1'
}

# 4. right_drawer.py (optional, preserves portable header check)
if ($IncludeDrawer) {
    $liveDrawer = Join-Path $HerdrDir 'right_drawer.py'
    if (Test-Path $liveDrawer) {
        $dText = Get-Content -Path $liveDrawer -Raw -Encoding UTF8
        if ($dText -match '_default_herdr_dir') {
            Write-Utf8Lf -Path (Join-Path $RepoRoot 'herdr\right_drawer.py') -Content $dText
            Write-Host 'Synced herdr/right_drawer.py'
        } else {
            Write-Warning 'Live right_drawer.py uses hardcoded local paths; skipping overwrite of portable repo copy. Review diff manually.'
        }
    }
}

Write-Host 'Sync complete. Run git diff to verify changes.' -ForegroundColor Green
