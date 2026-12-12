#!/bin/bash
# ==============================================================================
# TITANFALL PILOT HUD — DEPLOYMENT TERMINAL
# ==============================================================================

cd "$(dirname "$0")" || exit 1
INSTALLER_DIR=$(pwd)
DOTFILES_DIR=$(dirname "$INSTALLER_DIR")
export INSTALLER_DIR DOTFILES_DIR

source "$INSTALLER_DIR/scripts/utils.sh"

--# ── 0b. FIRST-TIMER WAYBAR SETUP ───────────────────────────────────────────────
# Prompt (interactive only) for the initial Waybar layout, screen edge, and style,
# then persist the choices into the host profile. When stdin is not a TTY this
# helper is a no-op (its guard returns immediately), so it never blocks. Note: the
# full installer itself is interactive-only (see the top-level guard below);
# automated deployments run installer/modules/*.sh directly, which keep the
# 2-Topbar-Detailed + top defaults.
configure_waybar() {
    local conf="$1"
    local force="${2:-false}"

    # Only prompt in an interactive terminal with gum available.
    if [[ ! -t 0 ]] || ! command -v gum >/dev/null 2>&1; then
        return 0
    fi

    # Leave existing profiles that already chose a layout untouched unless forced.
    if [[ "$force" != "true" && -n "${WAYBAR_LAYOUT:-}" ]]; then
        return 0
    fi

    echo ""
    gum style --foreground 214 --bold "Waybar Layout:"
    local layout_choice
    layout_choice=$(printf '%s\n' \
        "2-Topbar-Detailed" \
        "1-Sidebar-Compact" \
        "3-Topbar-Minimal" \
        "4-Bottom-Dock" \
        "5-Sidebar-Minimal" | gum choose)
    layout_choice=${layout_choice:-2-Topbar-Detailed}

    # Derive a sensible default screen edge from the chosen layout.
    local default_pos="top"
    case "$layout_choice" in
        1-Sidebar-Compact|5-Sidebar-Minimal) default_pos="left" ;;
        4-Bottom-Dock) default_pos="bottom" ;;
    esac

    echo ""
    gum style --foreground 214 --bold "Waybar Position:"
    local pos_items=("$default_pos")
    local p
    for p in top bottom left right; do
        [[ "$p" != "$default_pos" ]] && pos_items+=("$p")
    done
    local pos_choice
    pos_choice=$(printf '%s\n' "${pos_items[@]}" | gum choose)
    pos_choice=${pos_choice:-$default_pos}

    echo ""
    gum style --foreground 214 --bold "Waybar Style:"
    local style_labels=(
        "Glass Pill — rounded translucent"
        "Titan Glass — glassy edge bar"
        "Flat Material — solid, minimal"
        "Neon Border — cyan glow"
        "Cyberpunk Glitch — blocky magenta/cyan"
    )
    local style_files=(
        "5-Glass-Pill"
        "1-Titan-Glass"
        "2-Flat-Material"
        "3-Neon-Border"
        "4-Cyberpunk-Glitch"
    )
    local style_label
    style_label=$(printf '%s\n' "${style_labels[@]}" | gum choose)
    local style_choice="5-Glass-Pill"
    local i
    for i in "${!style_labels[@]}"; do
        if [[ "${style_labels[$i]}" == "$style_label" ]]; then
            style_choice="${style_files[$i]}"
            break
        fi
    done

    # Persist (value-only edit preserves inline comments from the template).
    if grep -q '^WAYBAR_LAYOUT=' "$conf" 2>/dev/null; then
        sed -i -E "s|^(WAYBAR_LAYOUT=)\"[^\"]*\"|\1\"$layout_choice\"|" "$conf"
    else
        printf 'WAYBAR_LAYOUT="%s"\n' "$layout_choice" >> "$conf"
    fi
    if grep -q '^WAYBAR_POSITION=' "$conf" 2>/dev/null; then
        sed -i -E "s|^(WAYBAR_POSITION=)\"[^\"]*\"|\1\"$pos_choice\"|" "$conf"
    else
        printf 'WAYBAR_POSITION="%s"\n' "$pos_choice" >> "$conf"
    fi
    if grep -q '^WAYBAR_STYLE=' "$conf" 2>/dev/null; then
        sed -i -E "s|^(WAYBAR_STYLE=)\"[^\"]*\"|\1\"$style_choice\"|" "$conf"
    else
        printf 'WAYBAR_STYLE="%s"\n' "$style_choice" >> "$conf"
    fi

    WAYBAR_LAYOUT="$layout_choice"
    WAYBAR_POSITION="$pos_choice"
    WAYBAR_STYLE="$style_choice"
    export WAYBAR_LAYOUT WAYBAR_POSITION WAYBAR_STYLE

    print_success "Waybar configured: $layout_choice @ $pos_choice, $style_choice style."
}

# ── 0. INTERACTIVE-ONLY GUARD ──────────────────────────────────────────────────
# The full installer is a guided TUI. For automated / non-interactive runs, invoke
# the module scripts directly (installer/modules/*.sh), which are TTY-safe. Fail fast
# instead of hanging on a gum prompt when stdin is not a terminal.
if [[ ! -t 0 ]]; then
    print_error "installer/install.sh is interactive-only. Run it from a terminal,"
    print_error "or run installer/modules/*.sh directly for automated deployments."
    exit 1
fi

# ── 0. ENSURE GUM ──────────────────────────────────────────────────────────────
if ! command -v gum &> /dev/null; then
    echo "Installing 'gum' for Deployment UI..."
    aur_install gum
fi

clear

# ── 1. SPLASH SCREEN ───────────────────────────────────────────────────────────
gum style \
    --border double \
    --border-foreground 51 \
    --foreground 51 \
    --bold \
    --margin "1 4" \
    --padding "1 8" \
    "████████╗██╗████████╗ █████╗ ███╗   ██╗███████╗ █████╗ ██╗     ██╗" \
    "╚══██╔══╝██║╚══██╔══╝██╔══██╗████╗  ██║██╔════╝██╔══██╗██║     ██║" \
    "   ██║   ██║   ██║   ███████║██╔██╗ ██║█████╗  ███████║██║     ██║" \
    "   ██║   ██║   ██║   ██╔══██║██║╚██╗██║██╔══╝  ██╔══██║██║     ██║" \
    "   ██║   ██║   ██║   ██║  ██║██║ ╚████║██║     ██║  ██║███████╗███████╗" \
    "   ╚═╝   ╚═╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═══╝╚═╝     ╚═╝  ╚═╝╚══════╝╚══════╝"

gum style \
    --foreground 244 \
    --align center \
    --margin "0 4" \
    "PILOT HUD  //  DEPLOYMENT TERMINAL  //  v2.1"

echo ""

# ── 2. AUTHORIZATION ───────────────────────────────────────────────────────────
gum style --foreground 214 --bold "[ PILOT AUTHORIZATION ]"
keep_sudo_alive

# ── 3. HOST PROFILE SELECTION ──────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Select Deployment Profile:"

# Build profile list dynamically from hosts/ (exclude _template)
PROFILES=()
for dir in "$DOTFILES_DIR"/hosts/*/; do
    name=$(basename "$dir")
    [[ "$name" == "_template" ]] && continue
    # Read profile.conf for description if it exists
    if [[ -f "$dir/profile.conf" ]]; then
        source "$dir/profile.conf"
        PROFILES+=("$name  ($HOST_TYPE)")
    else
        PROFILES+=("$name")
    fi
done
PROFILES+=("+ Create New Profile")

SELECTION=$(printf '%s\n' "${PROFILES[@]}" | gum choose)

if [[ "$SELECTION" == "+ Create New Profile" ]]; then
    echo ""
    gum style --foreground 214 --bold "[ NEW PROFILE SETUP ]"
    
    PROFILE_TYPE=$(gum choose "laptop" "desktop")
    PROFILE_NAME=$(gum input --placeholder "Enter a name for this profile (e.g., thinkpad-garuda)")
    
    if [[ -z "$PROFILE_NAME" ]]; then
        print_error "Profile name cannot be empty."
        exit 1
    fi

    # Keyboard Layout Selection
    print_step ">> Configuring Input Methods..."
    KB_LAYOUT=$(gum input --placeholder "Enter Keyboard Layout (e.g. us, or us,de)" --value "us")
    KB_VARIANT=$(gum input --placeholder "Enter Keyboard Variant (optional, e.g. mac, dvorak)")
    KB_OPTIONS=$(gum input --placeholder "Enter Keyboard Options (e.g. grp:alt_shift_toggle,caps:escape)" --value "")
    
    NEW_DIR="$DOTFILES_DIR/hosts/$PROFILE_NAME"
    if [[ -d "$NEW_DIR" ]]; then
        print_error "Profile '$PROFILE_NAME' already exists."
        exit 1
    fi
    
    cp -r "$DOTFILES_DIR/hosts/_template/$PROFILE_TYPE" "$NEW_DIR"
    
    # Rename .example files recursively (including waybar, etc.)
    find "$NEW_DIR" -name "*.example" -exec bash -c 'mv "$1" "${1%.example}"' _ {} \;
    
    # Update the profile.conf with keyboard settings
    sed -i "s/KB_LAYOUT=.*/KB_LAYOUT=\"$KB_LAYOUT\"/" "$NEW_DIR/profile.conf"
    sed -i "s/KB_VARIANT=.*/KB_VARIANT=\"$KB_VARIANT\"/" "$NEW_DIR/profile.conf"
    sed -i "s/KB_OPTIONS=.*/KB_OPTIONS=\"$KB_OPTIONS\"/" "$NEW_DIR/profile.conf"
    
    # --- Monitor & Scaling Wizard ---
    echo ""
    gum style --foreground 214 --bold "Display Calibration:"
    
    # Try to detect monitor name
    DETECTED_MONITOR=$(hyprctl monitors -j | jq -r '.[0].name' 2>/dev/null || echo "auto")
    MONITOR_NAME=$(gum input --placeholder "Monitor Name (e.g. eDP-1, DP-1 or auto)" --value "$DETECTED_MONITOR")
    
    # Scaling factor
    echo "Select Scaling Factor (1.0 = Default, 1.25+ = High DPI):"
    SCALE=$(gum choose "1.0" "1.25" "1.5" "2.0")
    
    sed -i "s/MONITOR_NAME=.*/MONITOR_NAME=\"$MONITOR_NAME\"/" "$NEW_DIR/profile.conf"
    sed -i "s/SCALE=.*/SCALE=\"$SCALE\"/" "$NEW_DIR/profile.conf"

    # Synchronize choices directly into monitor.lua
    if [[ -f "$NEW_DIR/monitor.lua" ]]; then
        [[ -n "$MONITOR_NAME" && "$MONITOR_NAME" != "auto" ]] && sed -i -E "s/output = \"[^\"]*\"/output = \"$MONITOR_NAME\"/" "$NEW_DIR/monitor.lua"
        sed -i -E "s/scale = \"[^\"]*\"/scale = \"$SCALE\"/" "$NEW_DIR/monitor.lua"
    fi
    
    print_success "Display Profile configured: $MONITOR_NAME at ${SCALE}x scaling."

    # First-timer Waybar layout/position picker (persists into the new profile)
    configure_waybar "$NEW_DIR/profile.conf" true
    
    print_success "Profile '$PROFILE_NAME' created from $PROFILE_TYPE template."
    gum style --foreground 214 "You can customize files in: hosts/$PROFILE_NAME/"
    TARGET="$PROFILE_NAME"
else
    # Extract just the profile name (strip the description)
    TARGET=$(echo "$SELECTION" | awk '{print $1}')
fi

export TARGET

if [[ -z "$TARGET" ]]; then
    print_error "Host selection failed or was empty. Aborting."
    exit 1
fi

if [ ! -d "$DOTFILES_DIR/hosts/$TARGET" ]; then
    print_error "Host configuration for '$TARGET' not found."
    exit 1
fi

if [[ -f "$DOTFILES_DIR/hosts/$TARGET/profile.conf" ]]; then
    source "$DOTFILES_DIR/hosts/$TARGET/profile.conf"
    export HOST_TYPE HAS_BATTERY HAS_BACKLIGHT HAS_TOUCHPAD WAYBAR_LAYOUT WAYBAR_STYLE WAYBAR_POSITION KB_LAYOUT KB_VARIANT KB_OPTIONS MONITOR_NAME SCALE
fi

# First-timer Waybar layout/position (only prompts when not already configured)
configure_waybar "$DOTFILES_DIR/hosts/$TARGET/profile.conf" false

print_success "Target locked: $TARGET ($HOST_TYPE)"

# ── 4. MODULE SELECTION ────────────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Select Modules to Deploy:"
gum style --foreground 244 \
    "  00-dependencies   — Install all system and AUR packages" \
    "  01-stow-configs   — Symlink dotfiles into ~/.config" \
    "  02-system-identity— Configure Shell (ZSH) and Core Services" \
    "  03-sddm-theme     — Install the Astronaut SDDM login theme"
echo ""
gum style --foreground 244 "(TAB or x to toggle selection, ENTER to confirm)"
echo ""

MODULES=$(gum choose --no-limit --show-help --selected="*" \
    "00-dependencies" \
    "01-stow-configs" \
    "02-system-identity" \
    "03-sddm-theme")

if [ -z "$MODULES" ]; then
    print_warning "No modules selected. Aborting."
    exit 0
fi

# ── 5. CONFIRMATION ────────────────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Deployment Manifest:"
echo "$MODULES" | while read -r m; do
    gum style --foreground 46 "  ✓ $m"
done
echo ""

if ! gum confirm "Initiate deployment to [$TARGET]?"; then
    print_warning "Deployment aborted by Pilot."
    exit 0
fi

# Optional Live Media Pack prompt if missing
if [ "$("$INSTALLER_DIR/scripts/fetch-media.sh" --check 2>/dev/null)" == "missing" ]; then
    echo ""
    if gum confirm "Download Live Wallpaper & Cinematic Media Pack (~300MB)?"; then
        bash "$INSTALLER_DIR/scripts/fetch-media.sh" --download
    fi
fi

# ── 6. EXECUTION ───────────────────────────────────────────────────────────────
echo ""
IFS=$'\n' read -rd '' -a SELECTED_MODULES <<< "$MODULES"

for module in "${SELECTED_MODULES[@]}"; do
    module_script="$INSTALLER_DIR/modules/${module}.sh"

    if [ -f "$module_script" ]; then
        echo ""
        print_step ">> Deploying $module..."
        # Run the module directly (no 'gum spin'). gum spin swallows the module's
        # stdout/stderr, which hid the true failure cause behind a generic message.
        bash "$module_script"
        module_status=$?

        if [ "$module_status" -ne 0 ]; then
            print_error "Module '$module' failed (exit $module_status). Aborting."
            print_warning "Review the module output above for the exact failing step."
            exit 1
        fi
        print_success "$module deployed."
    else
        print_error "Module script not found: $module_script"
    fi
done

# ── 7. SIGN-OFF ────────────────────────────────────────────────────────────────
echo ""
gum style \
    --border rounded \
    --border-foreground 46 \
    --foreground 46 \
    --bold \
    --padding "1 4" \
    --margin "1 2" \
    "DEPLOYMENT COMPLETE" \
    "Welcome back, Pilot." < /dev/null

