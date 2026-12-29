#!/bin/sh
# Create or reattach the tmux workspace of a project (default: cwd).
# Window "editor" runs nvim; nvim opens window "claude" (lua/plugins/agent.lua).
dir=$(cd "${1:-.}" && pwd -P) || exit 1
base=$(basename "$dir" | tr -c 'A-Za-z0-9_\n-' '_') # tmux 3.8a keeps '.' and ':' in names, which break -t targets
conf=${XDG_CONFIG_HOME:-$HOME/.config}/${NVIM_APPNAME:-nvim}/tmux/tmux.conf
editor='nvim; exec "${SHELL:-/bin/sh}"' # after :qa the window keeps a shell: type nvim to restart
# the workspace session (it has an "editor" window) already started in this directory wins, whatever its name
id=$(tmux list-windows -a -F '#{window_name}|#{session_id}|#{session_path}' 2>/dev/null |
  D="$dir" awk -F'|' '$1 == "editor" { id = $2; sub(/^[^|]*\|[^|]*\|/, ""); if ($0 == ENVIRON["D"]) { print id; exit } }')
# otherwise the basename; a same-named directory elsewhere gets a path checksum
for name in "$base" "${base}_$(printf %s "$dir" | cksum | cut -d' ' -f1)"; do
  [ -n "$id" ] && break
  if tmux has-session -t "=$name" 2>/dev/null; then
    [ "$(tmux display-message -p -t "=$name:" '#{session_path}')" = "$dir" ] && id=$(tmux display-message -p -t "=$name:" '#{session_id}')
  else
    id=$(tmux -f "$conf" new-session -dP -F '#{session_id}' -s "$name" -c "$dir" -n editor "$editor")
  fi
done
[ -n "$id" ] || exit 1
tmux list-windows -t "$id" -F '#W' | grep -qx editor || tmux new-window -t "$id:" -c "$dir" -n editor "$editor"
tmux source-file "$conf" # -f is ignored when a server was already running
[ -n "$TMUX" ] && exec tmux switch-client -t "$id"
exec tmux attach -t "$id"
