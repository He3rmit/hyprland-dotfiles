#!/usr/bin/env bash
# ==============================================================================
# INSTALLER FIRST-RUN REGRESSION TESTS (TASK-016)
# Validates the base Waybar fallback position and that the interactive
# first-run wizard references only existing layouts/styles, stays TTY-gated,
# and persists its choices — all without requiring a TTY, gum, or a network.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

INSTALL_SH="installer/install.sh"
STOW_SH="installer/modules/01-stow-configs.sh"
COMMON="core/waybar/common.jsonc"

fail() { echo "❌ $1"; exit 1; }

echo "▶ Testing installer first-run configuration..."

# 1. Base fallback position must be 'top'
grep -qE '^[[:space:]]*"position":[[:space:]]*"top"' "$COMMON" \
    || fail "common.jsonc base position is not 'top'"
echo "  ✅ Base Waybar fallback position is 'top'."

# 2. Interactive prompts must be TTY-gated so automated runs never block
grep -qF '[[ ! -t 0 ]]' "$INSTALL_SH" || fail "install.sh configure_waybar lacks non-TTY guard"
grep -qF '[[ -t 0 ]]' "$STOW_SH"    || fail "01-stow-configs.sh wallpaper picker lacks TTY guard"
grep -qF 'SELECTED_WALL="$DEFAULT_WALL"' "$STOW_SH" \
    || fail "wallpaper picker lacks default wallpaper fallback"
echo "  ✅ Interactive prompts are TTY-gated with sane defaults."

# 3. Every layout offered by the wizard must map to an existing config file
for l in 1-Sidebar-Compact 2-Topbar-Detailed 3-Topbar-Minimal 4-Bottom-Dock 5-Sidebar-Minimal; do
    grep -qF "\"$l\"" "$INSTALL_SH"            || fail "wizard is missing layout '$l'"
    [[ -f "core/waybar/layouts/$l.jsonc" ]]    || fail "layout '$l' has no config file"
done
echo "  ✅ All 5 wizard layouts map to existing configs."

# 4. Every style label must map to an existing CSS file
for s in 1-Titan-Glass 2-Flat-Material 3-Neon-Border 4-Cyberpunk-Glitch 5-Glass-Pill; do
    grep -qF "\"$s\"" "$INSTALL_SH"         || fail "wizard is missing style '$s'"
    [[ -f "core/waybar/styles/$s.css" ]]    || fail "style '$s' has no CSS file"
done
echo "  ✅ All 5 wizard styles map to existing CSS files."

# 5. Choices must be persisted to the host profile
grep -qF 'WAYBAR_LAYOUT='   "$INSTALL_SH" || fail "Waybar layout is not persisted"
grep -qF 'WAYBAR_POSITION=' "$INSTALL_SH" || fail "Waybar position is not persisted"
grep -qF 'WAYBAR_STYLE='    "$INSTALL_SH" || fail "Waybar style is not persisted"
echo "  ✅ Waybar layout/position/style are persisted to the profile."

# 6. The full installer must fail fast (never hang) when stdin is not a TTY
set +e
noninteractive_out=$(bash "$INSTALL_SH" </dev/null 2>&1)
noninteractive_rc=$?
set -e
[[ "$noninteractive_rc" -ne 0 ]] || fail "install.sh should refuse a non-TTY run, but it exited 0"
printf '%s' "$noninteractive_out" | grep -qF 'interactive-only' \
    || fail "non-TTY install.sh did not print a clear interactive-only message"
# Guard against malformed lines (e.g. a '--#' typo) executing as commands
# before the TTY guard is reached, even where ShellCheck is unavailable.
if printf '%s' "$noninteractive_out" | grep -qF 'command not found'; then
    fail "non-TTY install.sh emitted an unexpected 'command not found' error"
fi
echo "  ✅ Non-TTY full-installer run fails fast with a clear message."

echo "  🎉 Installer first-run tests passed."
