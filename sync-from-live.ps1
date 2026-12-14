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
    $lf = ($Content -replace "`r`n", "`n").TrimEnd("`n") + "`n"
    [System.IO.File]::WriteAllText($Path, $lf, [System.Text.UTF8Encoding]::new($false))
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
    if ($wezText -notmatch 'local cloud_fonts\s*=') {
        $wezText = [regex]::Replace(
            $wezText,
            "(?s)config\.font_dirs\s*=\s*\{[^}]*CloudFonts[^}]*\}",
            @"
local cloud_fonts = wezterm.home_dir:gsub('\\', '/') .. '/AppData/Local/Microsoft/FontCache/4/CloudFonts'
config.font_dirs = {
    cloud_fonts .. '/Aptos',
    cloud_fonts .. '/Aptos Mono',
}
"@.TrimEnd()
        )
    }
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

# 5. Herdr Desktop App (~/.config/herdr-app -> herdr-app/)
$HerdrAppDir = Resolve-HerdrAppDir
$RepoHerdrAppDir = Join-Path $RepoRoot 'herdr-app'
if (-not (Test-Path $RepoHerdrAppDir)) {
    $null = New-Item -ItemType Directory -Path $RepoHerdrAppDir -Force
}

$liveAppSettings = Join-Path $HerdrAppDir 'settings.json'
if (Test-Path $liveAppSettings) {
    $rawAppSettings = Get-Content -Path $liveAppSettings -Raw -Encoding UTF8
    $parsedAppSettings = ConvertTo-OrderedMap ($rawAppSettings | ConvertFrom-Json)
    if ($parsedAppSettings -is [System.Collections.IDictionary]) {
        $portableKeys = @(
            'layouts', 'zoom', 'sounds', 'font', 'font_size', 'font_weight',
            'font_weight_bold', 'ui_font', 'font_ligatures', 'terminal_rtl',
            'terminal_line_height', 'terminal_cell_width', 'terminal_scroll_speed',
            'terminal_padding', 'terminal_opacity', 'minimum_contrast',
            'appearance', 'theme', 'colors', 'pane_scrollbars',
            'copy_on_select', 'clipboard_write'
        )
        $filtered = [ordered]@{}
        foreach ($key in $portableKeys) {
            if (-not $parsedAppSettings.Contains($key)) { continue }
            $val = $parsedAppSettings[$key]
            if ($key -eq 'zoom' -and ($val -is [ValueType])) {
                $val = [math]::Round([double]$val, 2)
            } elseif ($key -eq 'sounds' -and ($val -is [System.Collections.IDictionary])) {
                $cleanSounds = [ordered]@{}
                foreach ($sk in $val.Keys) {
                    $sv = $val[$sk]
                    if (($sk -in @('done', 'blocked')) -and ($sv -is [string]) -and [System.IO.Path]::IsPathRooted($sv)) {
                        continue
                    }
                    $cleanSounds[$sk] = $sv
                }
                $val = $cleanSounds
            }
            $filtered[$key] = $val
        }
        Write-Utf8Lf -Path (Join-Path $RepoHerdrAppDir 'settings.json') -Content (Format-Json2Space -Value $filtered)
        Write-Host 'Synced herdr-app/settings.json'
    }
}

$liveAppKeys = Join-Path $HerdrAppDir 'keys.json'
if (Test-Path $liveAppKeys) {
    $rawAppKeys = Get-Content -Path $liveAppKeys -Raw -Encoding UTF8
    $null = $rawAppKeys | ConvertFrom-Json
    Write-Utf8Lf -Path (Join-Path $RepoHerdrAppDir 'keys.json') -Content $rawAppKeys
    Write-Host 'Synced herdr-app/keys.json'
}

Write-Host 'Sync complete. Run git diff to verify changes.' -ForegroundColor Green
