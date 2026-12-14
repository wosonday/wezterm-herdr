local wezterm = require 'wezterm'
local act = wezterm.action
local config = wezterm.config_builder()

local IS_WINDOWS = wezterm.target_triple:find('windows') ~= nil
local IS_LINUX = wezterm.target_triple:find('linux') ~= nil

-- =========================================================
-- 0. PALETTE & HELPERS (Graphite)
-- =========================================================

local C = {
    base = '#1c1d21', mantle = '#16171a', crust = '#111214',
    surface0 = '#26282e', surface1 = '#32353d', tab_active = '#2c2f36',
    overlay0 = '#525663', text = '#e4e6eb', subtext0 = '#989da8',
    accent = '#c4cad4', blue = '#8aa6c9', green = '#86b89a',
    yellow = '#d4b87c', peach = '#cf9c78', red = '#d97c82',
    magenta = '#b39bc8', cyan = '#7fb5b5',
}

-- Safe Nerd Font lookup: falls back to plain text if a glyph name is missing
local function icon(name, fallback)
    local ok, glyph = pcall(function() return wezterm.nerdfonts[name] end)
    return (ok and glyph) or fallback
end

local function basename(path)
    local name = (string.gsub(path or '', '(.*[/\\])(.*)', '%2'))
    return (name:gsub('%.exe$', ''))
end

-- =========================================================
-- 1. SHELL CONFIGURATION
-- =========================================================

if IS_WINDOWS then
    config.default_prog = { 'pwsh.exe', '-NoLogo' }

    local wsl_distro = os.getenv('WEZTERM_WSL_DISTRO')

    config.launch_menu = {
        { label = 'Herdr Workspace',       args = { 'herdr.exe' } },
        { label = 'AGM TUI',               args = { 'agm.exe', 'tui' } },
        { label = 'PowerShell 7',           args = { 'pwsh.exe', '-NoLogo' } },
        { label = 'Windows PowerShell 5.1', args = { 'powershell.exe', '-NoLogo' } },
        { label = 'Command Prompt',         args = { 'cmd.exe' } },
        { label = 'Git Bash',               args = { 'C:/Program Files/Git/bin/bash.exe', '-l' } },
        {
            label = wsl_distro and ('WSL ' .. wsl_distro) or 'WSL (Default)',
            args = wsl_distro and { 'wsl.exe', '-d', wsl_distro } or { 'wsl.exe' },
        },
    }
else
    local user_shell = os.getenv('SHELL') or '/bin/bash'
    config.launch_menu = {
        { label = 'Herdr Workspace', args = { 'herdr' } },
        { label = 'AGM TUI',         args = { 'agm', 'tui' } },
        { label = 'Default Shell',   args = { user_shell, '-l' } },
        { label = 'Bash',            args = { '/bin/bash', '-l' } },
        { label = 'Zsh',             args = { 'zsh', '-l' } },
    }
end

-- =========================================================
-- 2. FONT CONFIGURATION (Terminal: JetBrains Mono, UI/Bar: Geist)
-- =========================================================

if IS_WINDOWS then
    -- Load Microsoft Office CloudFonts (Aptos & Aptos Mono; omit Aptos Display to avoid family name collision with Aptos)
    local cloud_fonts = wezterm.home_dir:gsub('\\', '/') .. '/AppData/Local/Microsoft/FontCache/4/CloudFonts'
    config.font_dirs = {
        cloud_fonts .. '/Aptos',
        cloud_fonts .. '/Aptos Mono',
    }
elseif IS_LINUX then
    config.font_dirs = { wezterm.home_dir .. '/.local/share/fonts' }
end

config.font = wezterm.font_with_fallback({
    'JetBrains Mono',
    'Symbols Nerd Font Mono',
})
config.font_size = 9.0
config.line_height = 1.0
config.cell_width = 1.0
config.adjust_window_size_when_changing_font_size = false

config.font_rules = {
    {
        intensity = 'Bold',
        font = wezterm.font_with_fallback({
            { family = 'JetBrains Mono', weight = 'Bold' },
            'Symbols Nerd Font Mono',
        }),
    },
    {
        italic = true,
        intensity = 'Normal',
        font = wezterm.font_with_fallback({
            { family = 'JetBrains Mono', style = 'Italic' },
            'Symbols Nerd Font Mono',
        }),
    },
}

-- Interface font for the Fancy Tab Bar, status areas, Command Palette, and CharSelect
local BASE_BAR_FONT_SIZE = 10.5

local BAR_FONT = wezterm.font_with_fallback({
    { family = 'Geist', weight = 'Medium' },
    'Symbols Nerd Font Mono',
})

local function make_window_frame(size)
    return {
        font = BAR_FONT,
        font_size = size,

        active_titlebar_bg = C.mantle,
        inactive_titlebar_bg = C.crust,
        active_titlebar_fg = C.text,
        inactive_titlebar_fg = C.subtext0,

        button_fg = C.subtext0,
        button_bg = C.mantle,
        button_hover_fg = C.text,
        button_hover_bg = C.surface0,
    }
end

config.window_frame = make_window_frame(BASE_BAR_FONT_SIZE)

-- =========================================================
-- 3. COLOR SCHEME (Graphite)
-- =========================================================

config.colors = {
    foreground = C.text,
    background = C.base,
    cursor_bg = C.text,
    cursor_fg = C.base,
    cursor_border = C.text,
    selection_fg = C.text,
    selection_bg = C.surface1,
    split = C.overlay0,
    visual_bell = C.surface0,
    ansi = {
        C.mantle, C.red, C.green, C.yellow,
        C.blue, C.magenta, C.cyan, '#c8ccd4',
    },
    brights = {
        C.overlay0, '#e69399', '#9cc9ae', '#e2c994',
        '#a3bce0', '#c7b2d9', '#96c9c9', '#f2f4f8',
    },
    tab_bar = {
        background = C.mantle,
        inactive_tab_edge = C.surface1,

        active_tab = {
            bg_color = C.tab_active,
            fg_color = C.text,
            intensity = 'Bold',
        },

        inactive_tab = {
            bg_color = C.base,
            fg_color = C.subtext0,
        },

        inactive_tab_hover = {
            bg_color = C.surface0,
            fg_color = C.text,
        },

        new_tab = {
            bg_color = C.base,
            fg_color = C.subtext0,
        },

        new_tab_hover = {
            bg_color = C.surface0,
            fg_color = C.text,
        },
    },
}

-- Dim panes that do not have focus
config.inactive_pane_hsb = { saturation = 0.85, brightness = 0.7 }

-- =========================================================
-- 4. WINDOW CONFIGURATION
-- =========================================================

config.initial_cols = 120
config.initial_rows = 32

config.window_padding = { left = 6, right = 6, top = 4, bottom = 4 }

-- Draw integrated window controls inside the right edge of the tab bar
config.window_decorations = 'INTEGRATED_BUTTONS|RESIZE'
config.integrated_title_button_alignment = 'Right'
config.integrated_title_buttons = { 'Hide', 'Maximize', 'Close' }

-- Translucent background (Acrylic on Windows 11; toggle with Ctrl+Shift+O)
config.window_background_opacity = 0.92
config.use_ime = true
config.enable_kitty_keyboard = false
if IS_WINDOWS then
    config.integrated_title_button_style = 'Windows'
    config.win32_system_backdrop = 'Acrylic'
    config.allow_win32_input_mode = false  -- prevent ConPTY Win32 input mode from breaking EVKey/UniKey Vietnamese IME in Herdr
elseif IS_LINUX then
    config.integrated_title_button_style = 'Gnome'
    config.enable_wayland = true
end

-- =========================================================
-- 5. TAB BAR & RESPONSIVE SCALING
-- =========================================================

config.enable_tab_bar = true
config.hide_tab_bar_if_only_one_tab = false  -- keep title buttons accessible with one tab
config.use_fancy_tab_bar = true              -- render top tab bar & status bar with window_frame.font (Geist)
config.tab_bar_at_bottom = false
config.tab_max_width = 32
config.switch_to_last_active_tab_when_closing_tab = true

-- Cache logical widths by mux window ID (format-tab-title must stay synchronous)
local widths = {}

local function logical_width(window)
    local d = window:get_dimensions()
    if not d or (d.pixel_width or 0) <= 0 then
        return
    end
    local dpi = (d.dpi or 0) > 0 and d.dpi or 96
    local w = d.pixel_width * 96 / dpi
    widths[window:window_id()] = w
    return w
end

local function bar_metrics(w)
    if w >= 2100 then
        return 12.0, 40
    elseif w >= 1700 then
        return 11.0, 36
    elseif w >= 1050 then
        return BASE_BAR_FONT_SIZE, 32
    elseif w >= 950 then
        return 10.0, 28
    elseif w >= 640 then
        return 9.5, 24
    end
    return 9.5, 16
end

-- Preserve unrelated overrides (opacity, terminal font) and avoid reload recursion
local function sync_bar_scale(window)
    local w = logical_width(window)
    if not w then return end

    local size, cap = bar_metrics(w)
    local o = window:get_config_overrides() or {}
    local frame = o.window_frame or {}

    if frame.font_size == size
        and o.tab_max_width == cap
        and o.command_palette_font_size == size then
        return
    end

    for k, v in pairs(make_window_frame(size)) do
        if frame[k] == nil then
            frame[k] = v
        end
    end
    frame.font_size = size

    o.window_frame = frame
    o.tab_max_width = cap
    o.command_palette_font_size = size
    window:set_config_overrides(o)
end

wezterm.on('window-resized', sync_bar_scale)
wezterm.on('window-config-reloaded', sync_bar_scale)

-- Shared layout policy for tab titles and status density
local function bar_layout(w, n)
    local room = w - 110 * n
    if w >= 1200 and room >= 660 then
        return 4, 640
    elseif w >= 950 and room >= 520 then
        return 3, 510
    elseif w >= 640 and room >= 350 then
        return 2, 340
    elseif w >= 400 and room >= 270 then
        return 1, 260
    end
    return 0, 220
end

local function shorten(s, limit)
    if limit <= 0 then return '' end
    if wezterm.column_width(s) <= limit then return s end
    if limit == 1 then return '…' end
    return wezterm.truncate_right(s, limit - 1) .. '…'
end

local PROCESS_ICONS = {
    herdr = icon('md_view_dashboard_outline', 'H'),
    agm = icon('md_robot_outline', 'A'),
    pwsh = icon('md_powershell', '>'),
    powershell = icon('md_powershell', '>'),
    cmd = icon('cod_terminal_cmd', '>'),
    bash = icon('cod_terminal_bash', '$'),
    wsl = icon('linux_ubuntu', '$'),
    wslhost = icon('linux_ubuntu', '$'),
    nvim = icon('linux_neovim', 'v'),
    vim = icon('dev_vim', 'v'),
    python = icon('dev_python', 'py'),
    node = icon('md_nodejs', 'js'),
    git = icon('dev_git', 'git'),
    ssh = icon('md_server_network', '@'),
}

local terminal = icon('dev_terminal', '>')
local magnify = icon('md_magnify', 'Z')

wezterm.on('format-tab-title', function(tab, tabs, _, _, _, max_width)
    local pane = tab.active_pane or {}
    local proc = basename((pane.foreground_process_name or ''):lower())
    local title = (pane.title or ''):gsub('%c', ' ')
    local custom = (tab.tab_title or ''):gsub('%c', ' ')

    local herdr = proc == 'herdr' or title:match('^herdr:')
    local glyph = PROCESS_ICONS[herdr and 'herdr' or proc] or terminal

    local label = custom ~= '' and custom or title
    label = label:gsub('^herdr:%s*', '')
    label = label:match('^%s*(.-)%s*$')
    if label == '' then
        label = proc ~= '' and proc or 'Shell'
    end

    local w = widths[tab.window_id]
    local limit = max_width
    if w then
        local n = math.max(1, #tabs)
        local _, reserve = bar_layout(w, n)
        local per_tab = (w - reserve) / n
        limit = math.min(limit, math.max(3, math.floor((per_tab - 36) / 9)))
    end

    local index = tostring(tab.tab_index + 1)
    local zoom = pane.is_zoomed and (' ' .. magnify) or ''
    local head = glyph .. '  ' .. index

    if wezterm.column_width(head .. zoom) > limit then
        head = index
    end

    local room = limit - wezterm.column_width(head .. zoom)
    if room < 0 then
        return wezterm.truncate_right(index, limit)
    end
    if room < 3 then
        return head .. zoom
    end

    return head .. '  ' .. shorten(label, room - 2) .. zoom
end)

-- =========================================================
-- 6. CURSOR & ANIMATION
-- =========================================================

config.default_cursor_style = 'BlinkingBar'
config.cursor_blink_rate = 500
config.animation_fps = 60
config.max_fps = 120

-- =========================================================
-- 7. SCROLLBACK
-- =========================================================

config.scrollback_lines = 10000
config.enable_scroll_bar = false

-- =========================================================
-- 8. MOUSE
-- =========================================================

config.selection_word_boundary = ' \t\n{}[]()"\':,;<>`'
config.bypass_mouse_reporting_modifiers = 'SHIFT'  -- Shift+click/drag bypasses Herdr capture

config.mouse_bindings = {
    -- Plain click only selects; Ctrl+click opens links
    {
        event = { Up = { streak = 1, button = 'Left' } },
        mods = 'NONE',
        action = act.CompleteSelection 'ClipboardAndPrimarySelection',
    },
    {
        event = { Up = { streak = 1, button = 'Left' } },
        mods = 'CTRL',
        action = act.OpenLinkAtMouseCursor,
    },
    {
        event = { Down = { streak = 1, button = 'Left' } },
        mods = 'CTRL',
        action = act.Nop,
    },
    -- Right click: copy if text is selected, otherwise paste (Windows Terminal style)
    {
        event = { Down = { streak = 1, button = 'Right' } },
        mods = 'NONE',
        action = wezterm.action_callback(function(window, pane)
            local sel = window:get_selection_text_for_pane(pane)
            if sel and sel ~= '' then
                window:perform_action(act.CopyTo 'Clipboard', pane)
                window:perform_action(act.ClearSelection, pane)
            else
                window:perform_action(act.PasteFrom 'Clipboard', pane)
            end
        end),
    },
}

-- =========================================================
-- 9. STATUS BAR
-- =========================================================

config.status_update_interval = 250  -- responsive KEY badge for the 2s host_pane table

local STATUS = {
    key  = '#f38ba8',
    high = '#a6e3a1',
    mid  = '#f9e2af',
    low  = '#f38ba8',
    date = '#89dceb',
    time = '#cba6f7',
}

local function update_bar_status(window)
    local w = logical_width(window)
    if not w then return end

    local mux = window:mux_window()
    local tabs_count = (mux and #mux:tabs()) or 1
    local level = bar_layout(w, tabs_count)

    -- Match the actual focused or unfocused titlebar
    local bg = window:is_focused() and C.mantle or C.crust

    -- LEFT STATUS (compact workspace tag only on spacious windows when non-default)
    local workspace = window:active_workspace()
    local left = ''
    if level == 4 and workspace ~= '' and workspace ~= 'default' then
        left = wezterm.format({
            { Background = { Color = bg } },
            { Foreground = { Color = C.subtext0 } },
            { Text = '  ' .. shorten(workspace:gsub('%c', ' '), 12) .. '  ·  ' },
        })
    end
    window:set_left_status(left)

    -- RIGHT STATUS (flat Graphite badges with titlebar-colored gaps)
    local items = {}
    local function segment(fill, fg, text)
        table.insert(items, { Background = { Color = fill } })
        table.insert(items, { Foreground = { Color = fg } })
        table.insert(items, { Text = text })
    end

    local pad = level >= 3 and '  ' or ' '
    local function badge(fg, text, fill)
        segment(bg, bg, ' ')
        segment(fill or C.surface0, fg, pad .. text .. pad)
    end

    local key = window:active_key_table()
    if key then
        local label = level >= 3 and ('KEY  ' .. shorten(key, 10)) or 'KEY'
        badge(C.crust, label, STATUS.key)
    end

    if level >= 2 then
        local battery
        for _, b in ipairs(wezterm.battery_info()) do
            if not battery or b.state_of_charge < battery.state_of_charge then
                battery = b
            end
        end
        if battery then
            local pct = math.floor(battery.state_of_charge * 100 + 0.5)
            local fg = pct >= 70 and STATUS.high or pct >= 30 and STATUS.mid or STATUS.low
            local charging = battery.state == 'Charging' and '+' or ''
            badge(fg, charging .. pct .. '%')
        end
    end

    if level >= 3 then
        badge(STATUS.date, wezterm.strftime('%a %d/%m'))
    end

    if level >= 1 and (level > 1 or not key) then
        badge(STATUS.time, wezterm.strftime('%H:%M'))
    end

    if #items > 0 then
        segment(bg, bg, '  ')
    end

    window:set_right_status(#items > 0 and wezterm.format(items) or '')
end

wezterm.on('update-status', update_bar_status)
wezterm.on('window-focus-changed', update_bar_status)

-- =========================================================
-- 10. COMMAND PALETTE & BELL
-- =========================================================

config.command_palette_bg_color = C.mantle
config.command_palette_fg_color = C.text
config.command_palette_font_size = BASE_BAR_FONT_SIZE

config.audible_bell = 'Disabled'
config.visual_bell = {
    fade_in_function = 'EaseIn', fade_in_duration_ms = 75,
    fade_out_function = 'EaseOut', fade_out_duration_ms = 150,
}

-- =========================================================
-- 11. KEYBINDINGS
-- =========================================================

local function prompt(label, on_line)
    return act.PromptInputLine {
        description = wezterm.format({
            { Foreground = { Color = C.accent } },
            { Attribute = { Intensity = 'Bold' } },
            { Text = label },
        }),
        action = wezterm.action_callback(function(window, pane, line)
            if line and line ~= '' then on_line(window, pane, line) end
        end),
    }
end

config.keys = {
    -- Launcher / tabs
    { key = 'L', mods = 'CTRL|SHIFT', action = act.ShowLauncher },
    { key = 'T', mods = 'CTRL|SHIFT', action = act.SpawnTab 'DefaultDomain' },
    { key = 'W', mods = 'CTRL|SHIFT', action = act.CloseCurrentTab { confirm = true } },
    { key = 'E', mods = 'CTRL|SHIFT', action = prompt('Tên tab mới:', function(window, _, line)
        window:active_tab():set_title(line)
    end) },

    -- Window
    { key = 'F11', action = act.ToggleFullScreen },
    { key = 'O', mods = 'CTRL|SHIFT', action = wezterm.action_callback(function(window)
        local o = window:get_config_overrides() or {}
        o.window_background_opacity = (o.window_background_opacity == nil) and 1.0 or nil
        window:set_config_overrides(o)
    end) },

    -- Font size
    { key = '=', mods = 'CTRL', action = act.IncreaseFontSize },
    { key = '-', mods = 'CTRL', action = act.DecreaseFontSize },
    { key = '0', mods = 'CTRL', action = act.ResetFontSize },

    -- Toggle JetBrains Mono / JetBrains Mono NL (moved off Ctrl+Shift+F, which is Search)
    { key = 'F', mods = 'CTRL|SHIFT|ALT', action = wezterm.action_callback(function(window)
        local o = window:get_config_overrides() or {}
        o.font = (o.font == nil) and wezterm.font_with_fallback({ 'JetBrains Mono NL', 'Symbols Nerd Font Mono' }) or nil
        window:set_config_overrides(o)
    end) },

    -- Open this config file
    { key = ',', mods = 'CTRL', action = wezterm.action_callback(function()
        local opener = IS_WINDOWS and 'notepad.exe' or (IS_LINUX and 'xdg-open' or 'open')
        wezterm.background_child_process({ opener, wezterm.config_file })
    end) },

    -- Host pane mode: explicit WezTerm mux actions live in key_tables.host_pane
    { key = 'A', mods = 'CTRL|SHIFT', action = act.ActivateKeyTable {
        name = 'host_pane',
        one_shot = false,
        timeout_milliseconds = 2000,
        until_unknown = true,
    } },

    -- Free Ctrl+Shift+Z/z/-/_/\/|/arrows for Herdr and AI CLIs
    { key = 'Z', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = 'z', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = '-', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = '_', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = '\\', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = '|', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = 'LeftArrow', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = 'RightArrow', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = 'UpArrow', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },
    { key = 'DownArrow', mods = 'CTRL|SHIFT', action = act.DisableDefaultAssignment },

    -- Free shifted-minus font-size default
    { key = '_', mods = 'CTRL', action = act.DisableDefaultAssignment },

    -- Free Ctrl+Alt+"/%/arrows for Herdr
    { key = '"', mods = 'CTRL|ALT', action = act.DisableDefaultAssignment },
    { key = '%', mods = 'CTRL|ALT', action = act.DisableDefaultAssignment },
    { key = 'LeftArrow', mods = 'CTRL|ALT', action = act.DisableDefaultAssignment },
    { key = 'RightArrow', mods = 'CTRL|ALT', action = act.DisableDefaultAssignment },
    { key = 'UpArrow', mods = 'CTRL|ALT', action = act.DisableDefaultAssignment },
    { key = 'DownArrow', mods = 'CTRL|ALT', action = act.DisableDefaultAssignment },

    -- Free Ctrl+Shift+Alt+"/'/%/5/arrows for Herdr resize + AI CLIs
    { key = '"', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = '\'', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = '%', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = '5', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = 'LeftArrow', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = 'RightArrow', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = 'UpArrow', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },
    { key = 'DownArrow', mods = 'CTRL|SHIFT|ALT', action = act.DisableDefaultAssignment },

    -- Free Alt+Enter for multiline prompts (F11 toggles fullscreen)
    { key = 'Enter', mods = 'ALT', action = act.DisableDefaultAssignment },
}

-- Explicit host pane mode (Ctrl+Shift+A). Actions pop the table first so modal
-- interactions (prompts, launcher, confirmations) start with the host table cleared.
config.key_tables = {
    host_pane = {
        -- Split panes
        { key = '|', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.SplitHorizontal { domain = 'CurrentPaneDomain' } } },
        { key = '|', mods = 'SHIFT', action = act.Multiple { act.PopKeyTable, act.SplitHorizontal { domain = 'CurrentPaneDomain' } } },
        { key = '\\', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.SplitHorizontal { domain = 'CurrentPaneDomain' } } },
        { key = '-', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.SplitVertical { domain = 'CurrentPaneDomain' } } },

        -- Focus (vim-style + arrows)
        { key = 'h', mods = 'NONE', action = act.ActivatePaneDirection 'Left' },
        { key = 'j', mods = 'NONE', action = act.ActivatePaneDirection 'Down' },
        { key = 'k', mods = 'NONE', action = act.ActivatePaneDirection 'Up' },
        { key = 'l', mods = 'NONE', action = act.ActivatePaneDirection 'Right' },
        { key = 'LeftArrow', mods = 'NONE', action = act.ActivatePaneDirection 'Left' },
        { key = 'DownArrow', mods = 'NONE', action = act.ActivatePaneDirection 'Down' },
        { key = 'UpArrow', mods = 'NONE', action = act.ActivatePaneDirection 'Up' },
        { key = 'RightArrow', mods = 'NONE', action = act.ActivatePaneDirection 'Right' },

        -- Resize
        { key = 'H', mods = 'SHIFT', action = act.AdjustPaneSize { 'Left', 5 } },
        { key = 'J', mods = 'SHIFT', action = act.AdjustPaneSize { 'Down', 3 } },
        { key = 'K', mods = 'SHIFT', action = act.AdjustPaneSize { 'Up', 3 } },
        { key = 'L', mods = 'SHIFT', action = act.AdjustPaneSize { 'Right', 5 } },

        -- Zoom / close / pick pane / workspace launcher / new workspace
        { key = 'z', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.TogglePaneZoomState } },
        { key = 'x', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.CloseCurrentPane { confirm = true } } },
        { key = 'p', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.PaneSelect { alphabet = '1234567890' } } },
        { key = 's', mods = 'NONE', action = act.Multiple { act.PopKeyTable, act.ShowLauncherArgs { flags = 'FUZZY|WORKSPACES' } } },
        { key = 'n', mods = 'NONE', action = act.Multiple { act.PopKeyTable, prompt('Tên workspace mới:', function(window, pane, line)
            window:perform_action(act.SwitchToWorkspace { name = line }, pane)
        end) } },

        -- Exit host pane mode
        { key = 'Escape', mods = 'NONE', action = act.PopKeyTable },
        { key = 'g', mods = 'CTRL', action = act.PopKeyTable },
    },
}

-- =========================================================
-- 12. MISCELLANEOUS
-- =========================================================

config.exit_behavior = 'Close'
config.warn_about_missing_glyphs = true

return config
