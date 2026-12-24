#!/bin/sh
# Create or reattach the tmux workspace of a project (default: cwd).
# Window "editor" runs nvim; nvim opens window "claude" (lua/plugins/agent.lua).
dir=$(cd "${1:-.}" && pwd -P) || exit 1
name=$(basename "$dir" | tr -c 'A-Za-z0-9_\n-' '_') # tmux 3.8a keeps '.' and ':' in names, which break -t targets
conf=${XDG_CONFIG_HOME:-$HOME/.config}/${NVIM_APPNAME:-nvim}/tmux/tmux.conf
editor='nvim; exec "${SHELL:-/bin/sh}"' # after :qa the window keeps a shell: type nvim to restart
tmux -f "$conf" has-session -t "=$name" 2>/dev/null || tmux -f "$conf" new-session -d -s "$name" -c "$dir" -n editor "$editor"
tmux list-windows -t "=$name" -F '#W' | grep -qx editor || tmux new-window -t "=$name:" -c "$dir" -n editor "$editor"
tmux source-file "$conf" # -f is ignored when a server was already running
[ -n "$TMUX" ] && exec tmux switch-client -t "=$name"
exec tmux attach -t "=$name"
