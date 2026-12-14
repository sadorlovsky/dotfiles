# =========================================================
# Aliases
# =========================================================

# eza
alias ls='eza --group-directories-first'
alias ll='eza -lah --git --group-directories-first'
alias lt='eza --tree'

# bat as a quiet, cat-like replacement (no pager, no line numbers/border)
alias cat='bat --paging=never --style=plain'

# colima: nuke stuck lima sockets/pids and start fresh. Colima keeps its state
# under $XDG_CONFIG_HOME/colima when XDG_CONFIG_HOME is set (it is, in .zshenv),
# not ~/.colima — so resolve the home the same way colima does. Containers and
# volumes live on a separate data disk and survive this.
colima-fix() {
  local home="${COLIMA_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/colima}"
  [[ -d $home ]] || home="$HOME/.colima"
  pkill -9 -f "colima|lima" 2>/dev/null
  rm -rf "$home/_lima/_networks" "$home"/_lima/*/*.sock(N) "$home"/_lima/*/*.pid(N)
  colima start
}
