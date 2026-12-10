#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export WSM_STOCK_ROOT="${1:-/usr/share/omarchy}"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export XDG_STATE_HOME="$fixture/state"
export HOME="$fixture/home"
export PATH="$fixture/bin:$WSM_STOCK_ROOT/bin:$PATH"

state="$XDG_STATE_HOME/omarchy/monitors"
mkdir -p "$state" "$HOME/.config/hypr" "$fixture/bin"
cat >"$fixture/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'monitors all -j') cat "$XDG_STATE_HOME/outputs.json" ;;
  'eval '*) ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$fixture/bin/hyprctl"

printf '1|1||Work||\n22|0||Project||\n23|F1||Reference||\n' >"$HOME/.config/hypr/workspaces.conf"
printf '0\tDP-2\tExample Portrait P001\n2\tDP-3\tExample Twin #2\n1\tHDMI-A-1\tExample Twin\n3\tDP-7\tExample Wide W007\n' >"$state/workspaces"
printf '[{"name":"DP-4"}]\n' >"$XDG_STATE_HOME/outputs.json"

# Let the real Display writer create the profile keys. Include a four-column
# profile from before stock Display persisted rotation.
omarchy-hyprland-monitor-persist DP-2 1.25 2560x1440@120 -1440x0 1
omarchy-hyprland-monitor-persist DP-3 1.5 1920x1080@60 0x0 0
omarchy-hyprland-monitor-persist DP-4 2
printf '1920x1080@60\t1920x0\t1\tExample Twin\n' >>"$state/settings"

"${LUA:-lua}" tests/stock-display-compatibility.lua
