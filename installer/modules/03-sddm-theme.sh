#!/bin/bash
# ==============================================================================
# MODULE: 03-sddm-theme.sh
# Purpose: Deploys the Astronaut SDDM theme and configuring cinematic movies.
#          Hardened for Garuda Linux and Arch-based variety.
# ==============================================================================

source "$INSTALLER_DIR/scripts/utils.sh"

print_step "Engaging SDDM Cinematic Protocol..."

# --- 1. THEME DETECTION ---
# Some users install 'sddm-astronaut-theme', others 'sddm-theme-astronaut'
POSSIBLE_THEMES=(
    "/usr/share/sddm/themes/sddm-astronaut-theme"
    "/usr/share/sddm/themes/sddm-theme-astronaut"
)

THEME_DIR=""
for dir in "${POSSIBLE_THEMES[@]}"; do
    if [ -d "$dir" ]; then
        THEME_DIR="$dir"
        break
    fi
done

if [ -z "$THEME_DIR" ]; then
    print_warning "Astronaut SDDM Theme not found in system directories. Attempting to install via AUR..."
    aur_install "sddm-astronaut-theme"
    
    # Re-check possible paths after installation
    for dir in "${POSSIBLE_THEMES[@]}"; do
        if [ -d "$dir" ]; then
            THEME_DIR="$dir"
            break
        fi
    done
    
    if [ -z "$THEME_DIR" ]; then
        print_error "Failed to install or locate Astronaut SDDM theme. Aborting."
        exit 1
    fi
fi

print_success "Theme located at: $THEME_DIR"

# --- 2. THE SWITCH (Priority Override) ---
# We use '00-theme.conf' to ensure it lexicographically overrides 
# 'garuda.conf' or 'default.conf' which usually start with higher numbers.
print_step ">> Linking sddm.conf override (High Priority)..."
sudo mkdir -p /etc/sddm.conf.d

# Find existing configs and warn if they might conflict
CONFLICTS=$(ls /etc/sddm.conf.d/ | grep -v "00-theme.conf")
if [ -n "$CONFLICTS" ]; then
    print_warning "Found existing SDDM configs: $CONFLICTS"
    print_warning "These may be overridden by our 00-theme.conf."
fi

# Use the Global Master Control to engage the override (with fallback)
if [[ -x "$HOME/.local/bin/pilot-control" ]]; then
    "$HOME/.local/bin/pilot-control" sddm --engage
else
    # Fallback: direct symlink if pilot-control isn't stowed yet
    print_warning "pilot-control not found, using direct symlink..."
    sudo mkdir -p /etc/sddm.conf.d
    sudo ln -sf "$DOTFILES_DIR/sddm/sddm.conf.d/00-theme.conf" "/etc/sddm.conf.d/00-theme.conf"
fi

# --- 3. THE VIDEO ---
print_step ">> Deploying Cinematic Title Screen..."
sudo mkdir -p "$THEME_DIR/Movies"
LOCAL_VIDEO="$DOTFILES_DIR/sddm/astronaut/Movies/titanfall_intro_cinematic.mp4"

if [ ! -f "$LOCAL_VIDEO" ]; then
    print_warning "SDDM video not found locally. Attempting to fetch media pack..."
    if [ -x "$INSTALLER_DIR/scripts/fetch-media.sh" ]; then
        "$INSTALLER_DIR/scripts/fetch-media.sh" --download || true
    fi
fi

if [ -f "$LOCAL_VIDEO" ]; then
    sudo cp -u "$LOCAL_VIDEO" "$THEME_DIR/Movies/titanfall_intro_cinematic.mp4"
    print_success "Cinematic title screen deployed."
else
    print_warning "Cinematic video not available. SDDM will fall back to static theme."
fi

# --- 4. THE HUD (Dual Deployment) ---
# We copy to BOTH potential locations to support all theme versions (v1.x and v2.x)
print_step ">> Applying Theme Override Preferences (Dual-Path)..."

# Target A: Root folder (Standard)
sudo cp "$DOTFILES_DIR/sddm/astronaut/theme.conf.user" "$THEME_DIR/theme.conf.user"

# Target B: Themes subfolder (Specific Astronaut structure)
if [ -d "$THEME_DIR/Themes" ]; then
    sudo cp "$DOTFILES_DIR/sddm/astronaut/theme.conf.user" "$THEME_DIR/Themes/astronaut.conf.user"
fi

# --- 4b. OVERLAY HOST-VAULT BACKGROUND ---
# The tracked template stays at its shipped default. A user's chosen background
# is stored privately in hosts/$TARGET/sddm-background and overlaid here so it
# survives redeploys without polluting the repository.
HOST_BG_STATE="$DOTFILES_DIR/hosts/$TARGET/sddm-background"
if [ -f "$HOST_BG_STATE" ]; then
    HOST_BG_SRC=$(sed -n '1p' "$HOST_BG_STATE" | tr -d '\r')
    if [ -n "$HOST_BG_SRC" ] && [ -f "$HOST_BG_SRC" ]; then
        print_step ">> Restoring saved SDDM background from host vault..."
        HOST_BG_DEST="$THEME_DIR/Movies/$(basename "$HOST_BG_SRC")"
        sudo mkdir -p "$THEME_DIR/Movies"
        sudo cp -f "$HOST_BG_SRC" "$HOST_BG_DEST"
        for target in "$THEME_DIR/theme.conf.user" "$THEME_DIR/Themes/astronaut.conf.user"; do
            [ -f "$target" ] && sudo sed -i -E "s|^Background=.*|Background=\"$HOST_BG_DEST\"|" "$target"
        done
        print_success "Restored login background: $(basename "$HOST_BG_SRC")."
    else
        print_warning "Saved SDDM background in host vault is missing; using shipped default."
    fi
fi

# --- 5. Permissions ---
print_step ">> Securing file permissions for sddm user..."
sudo chown -R sddm:sddm "$THEME_DIR/Movies"
[ -f "$THEME_DIR/theme.conf.user" ] && sudo chown sddm:sddm "$THEME_DIR/theme.conf.user"
[ -f "$THEME_DIR/Themes/astronaut.conf.user" ] && sudo chown sddm:sddm "$THEME_DIR/Themes/astronaut.conf.user"

[ -f "$THEME_DIR/Movies/titanfall_intro_cinematic.mp4" ] && sudo chmod 644 "$THEME_DIR/Movies/titanfall_intro_cinematic.mp4"
[ -f "$THEME_DIR/theme.conf.user" ] && sudo chmod 644 "$THEME_DIR/theme.conf.user"
[ -f "$THEME_DIR/Themes/astronaut.conf.user" ] && sudo chmod 644 "$THEME_DIR/Themes/astronaut.conf.user"

print_success "SDDM Astronaut Configuration Deployed."
