# >>> graphite-terminal-sync >>>
case $- in
    *i*)
        export PATH="$HOME/.local/bin:$PATH"
        export STARSHIP_CONFIG="$HOME/.config/starship.toml"
        export BAT_THEME="TwoDark"
        export FZF_DEFAULT_COMMAND='fd --type f --strip-cwd-prefix --hidden --follow --exclude .git'
        export FZF_DEFAULT_OPTS='--height=45% --layout=reverse --border=rounded --color=bg+:#26282e,bg:-1,spinner:#cba6f7,hl:#8aa6c9,fg:#e4e6eb,header:#989da8,info:#d4b87c,pointer:#cba6f7,marker:#86b89a,fg+:#e4e6eb,prompt:#8aa6c9,hl+:#89dceb,border:#32353d'

        command -v starship >/dev/null 2>&1 && eval "$(starship init bash)"
        command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init bash)"
        command -v fzf >/dev/null 2>&1 && eval "$(fzf --bash)"

        if command -v eza >/dev/null 2>&1; then
            alias l='eza --icons=auto --group-directories-first'
            alias ll='eza -l --icons=auto --git --group-directories-first'
            alias la='eza -la --icons=auto --git --group-directories-first'
            alias lt='eza --tree --level=2 --icons=auto --group-directories-first'
        fi
        alias gs='git status -sb'
        alias gl='git log --oneline --graph --decorate -n 20'
        alias ..='cd ..'
        ;;
esac
# <<< graphite-terminal-sync <<<