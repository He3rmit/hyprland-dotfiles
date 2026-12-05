# Project Context: Hyprland Dotfiles

## Architecture (CRITICAL)

- **Core vs Hosts:** `core/` is hardware-agnostic. `hosts/` is machine-specific and Git-ignored.
- **Deployment:** Never use raw `stow`. Only deploy via `./installer/install.sh`.
- **Symlinks:** The installer handles `--no-folding` and atomic `mv -T` replacements.

## Stack & Commands

- Languages: Hyprland Lua, Bash (installer), Python (Hydra).
- Deploy: `./installer/install.sh`
- Test environment: `./installer/test-env.sh`

## Key Paths

- Main Config: `hyprland.lua`
- Keybinds: `user-keybinds.lua`
- Installer: `installer/install.sh`
- UI Components: `core/waybar/`, `core/swaync/`, `core/rofi/`

## Local Guardrails

- NEVER edit `~/.config/` directly. All patches must go to the repo.
- Follow existing design patterns. Do not introduce new paradigms without permission

## CI/CD Pipeline

- Tests are run via GitHub Actions (`.github/workflows/test.yml`).
- The local equivalent is `./tests/run-local-ci.sh`.
- Do not modify `.github/workflows/` files unless it is outdated or does not follow the architecture set by the dotfiles themselves
