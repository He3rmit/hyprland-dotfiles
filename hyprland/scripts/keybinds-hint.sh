#!/bin/bash
# ==============================================================================
# SCRIPT: keybinds-hint.sh [THIN CLIENT]
# PURPOSE: A refined, searchable Tactical Briefing for all HUD keybinds.
#          Sources intelligence from lib-bind-engine.sh and handles display.
#          Enter on a row executes that bind's action live (Esc = exit).
# ==============================================================================

# Source the Tactical Intelligence Engine
# Use absolute paths for reliability within Hyprland env
LIB_PATH="$HOME/.config/hypr/scripts/lib-bind-engine.sh"

if [[ -f "$LIB_PATH" ]]; then
    source "$LIB_PATH"
else
    # Tactical Fallback if lib is missing
    notify-send "Tactical Error" "Briefing Engine Library Not Found" -u critical
    exit 1
fi

# Define Search Paths
GLOBAL_BINDS="$HOME/.config/hypr/modules/keybinds.lua"
HOST_BINDS="$HOME/.config/hypr/host.lua"
USER_BINDS="$HOME/.config/hypr/user-keybinds.lua"
MAIN_CONFIG="$HOME/.config/hypr/hyprland.lua"

# Generate Briefing data (category, key, hint, raw_action)
raw_list=$(
    parse_bind_file "$GLOBAL_BINDS"
    parse_bind_file "$HOST_BINDS"
    parse_bind_file "$USER_BINDS"
    print_bind_list
)

# Build a lookup map: <padded display line> <TAB> <raw action>
map_file=$(mktemp)
trap 'rm -f "$map_file"' EXIT

echo "$raw_list" | awk -F '\t' '
function short(cat) {
    if (cat == "UI SWITCHERS & THEMING") return "THEMING"
    if (cat == "CAPTURE & MEDIA TOOLS")  return "CAPTURE"
    if (cat == "SPECIAL WORKSPACES")    return "SPECIAL"
    if (cat == "SYSTEM CONTROLS")       return "SYS CTRL"
    if (cat == "MOUSE & WINDOW")        return "MOUSE"
    if (cat == "WINDOW STATE")          return "WINDOW"
    if (cat == "SYSTEM HUBS")           return "SYS HUBS"
    if (cat == "USER WORKFLOW")         return "USER"
    return cat
}
BEGIN {c_max=10; k_max=16; count=0} {
    cat = short($1)
    c[count] = cat; k[count] = $2; d[count] = $3; a[count] = $4
    if (length(cat) > c_max) c_max = length(cat)
    if (length($2) > k_max) k_max = length($2)
    count++
} END {
    for (i = 0; i < count; i++) {
        printf "%-*s %-*s 󰁔  %s\t%s\n", (c_max + 2), "[" c[i] "]", k_max, k[i], d[i], a[i]
    }
}' > "$map_file"

# Only the formatted display column is shown to Rofi
selection=$(cut -f1 "$map_file" | rofi -dmenu -i -p "Tactical Briefing" \
    -theme-str 'window {width: 1000px; height: 600px;}
                listview {columns: 1; lines: 15; spacing: 2px; scrollbar: true;}
                element {padding: 4px 10px;}
                element-text {font: "ShureTechMono Nerd Font 11";}')

# Cancelled or empty selection -> exit cleanly
[[ -z "$selection" ]] && exit 0

# Recover the raw action by exact-matching the chosen display line
raw_action=$(awk -F '\t' -v sel="$selection" '$1 == sel {print $2; exit}' "$map_file")
[[ -z "$raw_action" ]] && exit 0

# Resolve simple Lua variables (e.g. terminal, fileManager, menu) declared in
# hyprland.lua, so exec_cmd(terminal) launches Kitty instead of the literal token.
resolve_var() {
    local token="$1"
    [[ "$token" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || { echo "$token"; return; }
    local value
    value=$(grep -E "^[[:space:]]*${token}[[:space:]]*=[[:space:]]*\"" "$MAIN_CONFIG" 2>/dev/null \
        | head -n1 | sed -E 's/^[^=]*=[[:space:]]*"([^"]*)".*/\1/')
    echo "${value:-$token}"
}

# Execute the action
if [[ "$raw_action" =~ hl\.dsp\.exec_cmd\((.*)\) ]]; then
    inner="${BASH_REMATCH[1]}"
    inner="${inner#"${inner%%[![:space:]]*}"}"
    inner="${inner%"${inner##*[![:space:]]}"}"
    if [[ "$inner" == \"*\" ]]; then
        inner="${inner#\"}"
        inner="${inner%\"}"
    else
        inner=$(resolve_var "$inner")
    fi
    [[ -n "$inner" ]] && hyprctl dispatch exec "$inner" >/dev/null
else
    # Native hl.dsp.* dispatchers (window / focus / workspace / layout / ...)
    hyprctl dispatch "$raw_action" >/dev/null
fi
