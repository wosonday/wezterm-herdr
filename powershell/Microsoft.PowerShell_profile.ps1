# PowerShell 7 Graphite Profile (fast, zero-bloat)
if ($Host.Name -ne 'ConsoleHost' -or [Console]::IsOutputRedirected) {
    return
}

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $utf8NoBom
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom
$env:PYTHONUTF8 = '1'
$env:PYTHONIOENCODING = 'utf-8'
$env:LESSCHARSET = 'utf-8'

$env:STARSHIP_CONFIG = "$HOME\.config\starship.toml"
$env:BAT_THEME = 'TwoDark'
$env:FZF_DEFAULT_COMMAND = 'fd --type f --strip-cwd-prefix --hidden --follow --exclude .git'
$env:FZF_DEFAULT_OPTS = '--height=45% --layout=reverse --border=rounded --color=bg+:#26282e,bg:-1,spinner:#cba6f7,hl:#8aa6c9,fg:#e4e6eb,header:#989da8,info:#d4b87c,pointer:#cba6f7,marker:#86b89a,fg+:#e4e6eb,prompt:#8aa6c9,hl+:#89dceb,border:#32353d'

if (Get-Module -ListAvailable PSReadLine) {
    Set-PSReadLineOption `
        -EditMode Windows `
        -PredictionSource History `
        -PredictionViewStyle InlineView `
        -HistoryNoDuplicates `
        -BellStyle None `
        -Colors @{
            Command          = '#8aa6c9'
            Parameter        = '#c4cad4'
            String           = '#86b89a'
            Variable         = '#cba6f7'
            Number           = '#cf9c78'
            Operator         = '#989da8'
            Comment          = '#525663'
            Keyword          = '#b39bc8'
            Type             = '#7fb5b5'
            Error            = '#d97c82'
            InlinePrediction = '#525663'
        }

    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete

    if (Get-Command fzf -ErrorAction SilentlyContinue) {
        Set-PSReadLineKeyHandler -Chord 'Ctrl+r' -BriefDescription 'FzfHistorySearch' -ScriptBlock {
            $line = $null
            $cursor = $null
            [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
            $histPath = (Get-PSReadLineOption).HistorySavePath
            $selected = $null
            if ($histPath -and (Test-Path $histPath)) {
                $all = [System.IO.File]::ReadAllLines($histPath)
                $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
                $rev = [System.Collections.Generic.List[string]]::new()
                for ($i = $all.Length - 1; $i -ge 0; $i--) {
                    $entry = $all[$i]
                    if (-not [string]::IsNullOrWhiteSpace($entry) -and $seen.Add($entry)) {
                        $rev.Add($entry)
                    }
                }
                $rev.Reverse()
                $selected = $rev | & fzf --no-sort --tac --query="$line"
            }
            [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrEmpty($selected)) {
                [Microsoft.PowerShell.PSConsoleReadLine]::Replace(0, $line.Length, [string]($selected | Select-Object -First 1))
            }
        }

        Set-PSReadLineKeyHandler -Chord 'Ctrl+t' -BriefDescription 'FzfFileInsert' -ScriptBlock {
            $picked = $null
            if (Get-Command fd -ErrorAction SilentlyContinue) {
                $picked = & fd --type f --strip-cwd-prefix --hidden --follow --exclude .git | & fzf
            } else {
                $picked = & fzf
            }
            [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrEmpty($picked)) {
                $val = ($picked | Select-Object -First 1).Trim()
                if ($val -match '\s') {
                    $val = "'" + ($val -replace "'", "''") + "'"
                }
                [Microsoft.PowerShell.PSConsoleReadLine]::Insert($val)
            }
        }
    }
}

$cacheDir = Join-Path $HOME '.cache\pwsh-init'
if (-not (Test-Path $cacheDir)) {
    $null = New-Item -ItemType Directory -Path $cacheDir -Force
}

function Initialize-CachedTool {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$CacheFile,
        [Parameter(Mandatory)][scriptblock]$Generator
    )
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if (-not $cmd) { return }
    $exeTime = (Get-Item $cmd.Source).LastWriteTimeUtc
    $needsRefresh = -not (Test-Path $CacheFile) -or ((Get-Item $CacheFile).LastWriteTimeUtc -lt $exeTime)
    if ($needsRefresh) {
        & $Generator | Out-File -FilePath $CacheFile -Encoding utf8NoBOM
    }
    if (Test-Path $CacheFile) {
        . $CacheFile
    }
}

Initialize-CachedTool -Name 'starship' -CacheFile (Join-Path $cacheDir 'starship.ps1') -Generator {
    starship init powershell --print-full-init
}
Initialize-CachedTool -Name 'zoxide' -CacheFile (Join-Path $cacheDir 'zoxide.ps1') -Generator {
    zoxide init powershell
}
Remove-Item Function:\Initialize-CachedTool -ErrorAction SilentlyContinue

if (Get-Command eza -ErrorAction SilentlyContinue) {
    function l  { eza --icons=auto --group-directories-first @args }
    function ll { eza -l --icons=auto --git --group-directories-first @args }
    function la { eza -la --icons=auto --git --group-directories-first @args }
    function lt { eza --tree --level=2 --icons=auto --group-directories-first @args }
}

function gs { git status -sb @args }
Remove-Item Alias:gl -Force -ErrorAction SilentlyContinue
function gl { git log --oneline --graph --decorate -n 20 @args }
function .. { Set-Location .. }
