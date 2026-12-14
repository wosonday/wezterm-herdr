# WezTerm + Herdr TUI + Graphite Terminal Setup

Portable, zero-bloat terminal configuration for **Windows 11 + WSL** and **Native Linux (X11 / Wayland, `x86_64` & `aarch64`)** featuring:

- **WezTerm (`wezterm/.wezterm.lua`)**: Cross-platform config with Graphite palette (`#1c1d21` / `#16171a`), transparency (`0.92` + Windows 11 Acrylic), `JetBrains Mono` (`9.0pt`) terminal grid, **`Geist`** (`Medium`) Fancy Tab Bar with auto-scaling across monitor widths & DPIs, flat Graphite status badges (key table alert, battery, date, time), collision-free `host_pane` key table (`Ctrl+Shift+A`), and OS-aware defaults (Windows `pwsh.exe` / `Windows` buttons / `notepad.exe` vs Linux `$SHELL` / `Gnome` buttons + Wayland / `xdg-open`).
- **Herdr TUI (`herdr/config.toml`, `herdr/right_drawer.py`)**: Graphite theme, compact 1-row `SPACES` & `AGENTS` sidebar (`agent_panel_sort = "spaces"`), bottom tab bar, synchronized non-overlapping keybindings, and a lightweight mouse-interactive right-docked **Files + Git Changes** drawer (`Ctrl+B f` / `Ctrl+B d`) with inline green/red diff & Windows/WSL UNC support.
- **Starship (`starship/starship.toml`)**: Fast 1-line Graphite prompt shared identically across PowerShell 7, WSL Bash, and Native Linux Bash/Zsh (`300ms` timeout, subtle `wsl` badge inside WSL).
- **PowerShell 7 (`powershell/Microsoft.PowerShell_profile.ps1`)**: Fast startup with cached `starship`/`zoxide` init scripts, Graphite PSReadLine syntax colors & `InlineView` predictions, and zero-bloat `fzf` (`Ctrl+R` / `Ctrl+T`) without heavy PowerShell modules.
- **Linux & WSL (`install-linux.sh`, `wsl/install-wsl.sh`, `wsl/bashrc-graphite.sh`, `shell/zshrc-graphite.sh`)**: Rootless CLI installers into `~/.local/bin` (plus `--install-fonts` on native Linux) and interactive-only `.bashrc` / `.zshrc` blocks.

---

## Prerequisites (Target Machine)

1. **Apps:** [WezTerm](https://wezfurlong.org/wezterm/) (`20240203+`), [Herdr](https://herdr.dev/) (`0.9.5+`), PowerShell 7 (`pwsh.exe`), Python `3.10+`, Git.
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
```

On Linux, `wezterm.lua` automatically switches shell (`$SHELL`), font directory (`~/.local/share/fonts`), window button style (`Gnome` + Wayland enabled), and `Ctrl+,` config opener (`xdg-open`).

Existing configs are automatically backed up to `~/.wezterm-herdr-backups/<timestamp>/`.

### Optional WSL Launch Menu Entry in WezTerm

Set the user environment variable `WEZTERM_WSL_DISTRO` (e.g. `<YourDistro>`) so WezTerm's Launch Menu entry targets that distro directly; otherwise it opens `wsl.exe` default distro.

---

## Updating the Repo from Live Configs

After tuning configs on your machine, pull changes back into the repo (auto-sanitizing machine-specific paths):

```powershell
.\sync-from-live.ps1
git diff
```

---

## Cheat Sheet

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
| **Herdr Agents** | `Ctrl+B t` / `Ctrl+B Shift+A` | Toggle collapsible Agents Tree sidebar or popup (click space to fold, click agent to focus) |
| **Herdr Agents** | `python herdr_agents.py sync` / `subagent set <name>` | Attach brand logos (`✦ agy`, `❁ codex`, `✺ claude`, `▣ opencode`, `✧ gemini`, `󰇀 cursor`) & indented subagent rows |
| **Shell** | `z <dir>`, `Ctrl+R`, `Ctrl+T` | Smart jump (`zoxide`), history/file fuzzy finder (`fzf`) |
| **Shell** | `l`, `ll`, `la`, `lt`, `bat`, `rg`, `fd`, `gs`, `gl`, `..` | Modern `eza` listings, highlighting, search, Git shortcuts |
