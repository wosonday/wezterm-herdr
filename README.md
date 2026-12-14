# WezTerm + Herdr TUI + Herdr Desktop + Graphite Terminal Setup

Portable, zero-bloat terminal configuration for **Windows 11 + WSL** and **Native Linux (X11 / Wayland, `x86_64` & `aarch64`)** featuring:

- **WezTerm (`wezterm/.wezterm.lua`)**: Cross-platform config with Graphite palette (`#1c1d21` / `#16171a`), transparency (`0.92` + Windows 11 Acrylic), `JetBrains Mono` (`10.0pt`) terminal grid, **`Geist`** (`Medium`, `9.5pt`) fixed-size Fancy Tab Bar, borderless right icon status bar (battery, date, time + active key table pill) next to window buttons, collision-free `host_pane` key table (`Ctrl+Shift+A`), and OS-aware defaults (Windows `pwsh.exe` / `Windows` buttons / `notepad.exe` vs Linux `$SHELL` / `Gnome` buttons + Wayland / `xdg-open`).
- **Herdr TUI (`herdr/config.toml`, `herdr/right_drawer.py`, `herdr/herdr_agents.py`)**: Graphite theme, compact 1-row `SPACES` & `AGENTS` sidebar (`agent_panel_sort = "spaces"`, `status_indicators = "symbols"`), bottom tab bar, synchronized non-overlapping keybindings, and a lightweight mouse-interactive right-docked **Files + Git Changes** drawer (`Ctrl+B f` / `Ctrl+B d`) with inline green/red diff & Windows/WSL UNC support.
- **Herdr Desktop App (`herdr-app/settings.json`, `herdr-app/keys.json`)**: Native GPU desktop client (`herdr-app` + `herdr-core` / `hc`) with built-in Spaces, Agents (and sub-agent helpers), Files, and Changes panels. Portable preferences are deep-merged into `~/.config/herdr-app/settings.json` (preserving machine-specific `wsl`, `core`, and `worktrees`), while `keys.json` deployment is opt-in (`-InstallHerdrAppKeys` / `--install-herdr-app-keys`) so upstream default keybinding updates keep auto-upgrading.
- **Starship (`starship/starship.toml`)**: Fast 1-line Graphite prompt shared identically across PowerShell 7, WSL Bash, and Native Linux Bash/Zsh (`300ms` timeout, subtle `wsl` badge inside WSL).
- **PowerShell 7 (`powershell/Microsoft.PowerShell_profile.ps1`)**: Fast startup with cached `starship`/`zoxide` init scripts, Graphite PSReadLine syntax colors & `InlineView` predictions, and zero-bloat `fzf` (`Ctrl+R` / `Ctrl+T`) without heavy PowerShell modules.
- **Linux & WSL (`install-linux.sh`, `wsl/install-wsl.sh`, `wsl/bashrc-graphite.sh`, `shell/zshrc-graphite.sh`)**: Rootless CLI installers into `~/.local/bin` (plus `--install-fonts` on native Linux) and interactive-only `.bashrc` / `.zshrc` blocks.

---

## Prerequisites (Target Machine)

1. **Apps:** [WezTerm](https://wezfurlong.org/wezterm/) (`20240203+`), [Herdr TUI](https://herdr.dev/) (`0.9.5+`), [Herdr Desktop](https://github.com/herdrdev/herdr-app) (`herdr-app` + `herdr-core` / `hc`), PowerShell 7 (`pwsh.exe`), Python `3.10+`, Git.
2. **Fonts:** Install `JetBrains Mono`, `Geist`, and `Symbols Nerd Font Mono` (or Nerd Font symbols fallback; WezTerm includes built-in `Symbols Nerd Font Mono`).
3. **Optional CLI Tools:** Installed automatically when passing `-InstallCli` (via `winget` on Windows and GitHub releases into `~/.local/bin` on WSL): `starship`, `zoxide`, `fzf`, `eza`, `bat`, `ripgrep` (`rg`), `fd`.
   *(Note: `git-delta` is intentionally omitted to avoid conflicting with existing `delta` binaries.)*

---

## Quick Install on a New Machine

### Windows 11 (+ Optional WSL Sync)

Clone the repository and run PowerShell (`pwsh` or Windows PowerShell):

```powershell
git clone <your-repo-url> wezterm-herdr
cd wezterm-herdr

# Preview resolved paths without making changes:
.\install.ps1 -DryRun

# Full install on Windows + install 7 CLI tools + sync default WSL distro:
.\install.ps1 -InstallCli -SyncWsl

# Also deploy reference herdr-app/keys.json (opts out of automatic default key upgrades):
.\install.ps1 -InstallHerdrAppKeys

# Skip Herdr Desktop App settings.json merge:
.\install.ps1 -SkipHerdrApp

# Or specify a specific WSL distro:
.\install.ps1 -InstallCli -SyncWsl -WslDistro "<YourDistro>"
```

### Native Linux (Ubuntu / Debian / Arch / Fedora — X11 & Wayland)

```bash
git clone <your-repo-url> wezterm-herdr
cd wezterm-herdr
chmod +x install-linux.sh wsl/install-wsl.sh

# Preview resolved XDG paths without making changes:
./install-linux.sh --dry-run

# Full rootless install + 7 CLI tools (~/.local/bin) + JetBrains Mono & Geist fonts (~/.local/share/fonts):
./install-linux.sh --install-cli --install-fonts

# Optional: also deploy reference herdr-app/keys.json (or pass --skip-herdr-app to skip Desktop config):
./install-linux.sh --install-herdr-app-keys
```

On Linux, `wezterm.lua` automatically switches shell (`$SHELL`), font directory (`~/.local/share/fonts`), window button style (`Gnome` + Wayland enabled), and `Ctrl+,` config opener (`xdg-open`).

Existing configs are automatically backed up to `~/.wezterm-herdr-backups/<timestamp>/`.

### Optional WSL Launch Menu Entry in WezTerm

Set the user environment variable `WEZTERM_WSL_DISTRO` (e.g. `<YourDistro>`) so WezTerm's Launch Menu entry targets that distro directly; otherwise it opens `wsl.exe` default distro.

---

## Updating the Repo from Live Configs

After tuning configs on your machine, pull changes back into the repo (auto-sanitizing machine-specific paths and filtering `herdr-app/settings.json` to portable keys while leaving runtime state untracked):

```powershell
.\sync-from-live.ps1
git diff
```

> **Herdr Desktop notes (`~/.config/herdr-app` or `$HERDR_APP_HOME`):** `settings.json` and `keys.json` reload live when edited. By default installers merge `herdr-app/settings.json` without touching `keys.json`, because `herdr-app` only auto-upgrades default shortcuts when `keys.json` matches its bundled default byte-for-byte. Validate anytime with `herdr-app status` (`errors: []`).

---

## Cheat Sheet

Full Vietnamese + English reference: [`docs/SHORTCUTS.md`](docs/SHORTCUTS.md)

| Context | Key / Command | Action |
|---|---|---|
| **WezTerm** | `Ctrl+Shift+A` → `\|` / `-` / `h j k l` / `z` / `x` | Host pane split / focus / zoom / close |
| **WezTerm** | `Ctrl+Shift+L` / `T` / `W` / `E` / `O` | Launcher / new tab / close / rename / opacity |
| **Herdr TUI** | `Ctrl+B` prefix, `Alt+1..9` | Switch Herdr tabs |
| **Herdr TUI** | `Ctrl+Alt+Arrows` / `Z` / `P` / `N` | Focus panes / zoom / prev & next agent |
| **Herdr TUI** | `Ctrl+Shift+Alt+Arrows` | Resize panes |
| **Herdr Drawer** | `Ctrl+B f` / `Ctrl+B d` | Toggle right-docked Files & Changes drawer |
| **Herdr Drawer** | Click file, `d` / `[File]`, `n`/`N` | View green/red diff, toggle full file gutter, jump hunks |
| **Herdr Drawer** | `[+]`/`[-]` (`s`/`S`), `c`, `u`, `f`, `g`, `q`/`[x]` | Stage/unstage, commit, discard (`y/N`), fetch, log, close |
| **Herdr Agents** | `python herdr_agents.py sync` / `subagent set <name>` | Attach brand logos (`✦ agy`, `❁ codex`, `✺ claude`, `▣ opencode`, `✧ gemini`, `󰇀 cursor`) & indented subagent rows |
| **Herdr Desktop** | `Alt+1..9` / `Ctrl+1..9` | Switch Space / switch Tab (direct keys, no prefix) |
| **Herdr Desktop** | `Alt+H/J/K/L`, `Ctrl+Shift+O/E/Z/X` | Focus pane / split right & down / zoom / close pane |
| **Herdr Desktop** | `Ctrl+Shift+B/K/L/P`, `Ctrl+,`, `Ctrl+Alt+Shift+Esc` | Toggle sidebar / Picker / Layout / Palette / Settings / emergency reset |
| **Shell** | `z <dir>`, `Ctrl+R`, `Ctrl+T` | Smart jump (`zoxide`), history/file fuzzy finder (`fzf`) |
| **Shell** | `l`, `ll`, `la`, `lt`, `bat`, `rg`, `fd`, `gs`, `gl`, `..` | Modern `eza` listings, highlighting, search, Git shortcuts |
