# Project Context: Hyprland Dotfiles

## Architecture (CRITICAL)

- **Core vs Hosts:** `core/` is hardware-agnostic. `hosts/` is machine-specific and Git-ignored.
- **Deployment:** Never use raw `stow`. Only deploy via `./installer/install.sh`.
- **Symlinks:** The installer handles `--no-folding` and atomic `mv -T` replacements.

## Stack & Commands

- Languages: Hyprland Lua, Bash (installer), Python (Hydra).
- Deploy: `./installer/install.sh`

## Key Paths

- Main Config: `hyprland/hyprland.lua`
- Keybinds: `hyprland/modules/keybinds.lua`, `hosts/<profile>/user-keybinds.lua`
- Installer: `installer/install.sh`
- UI Components: `core/waybar/`, `core/swaync/`, `core/rofi/`

## Local Guardrails

- NEVER edit `~/.config/` directly. All patches must go to the repo.
- Follow existing design patterns. Do not introduce new paradigms without permission

## CI/CD Pipeline

- Tests are run via GitHub Actions (`.github/workflows/ci.yml`).
- The local equivalent is `./tests/run-local-ci.sh` (13-point sanity check).
- Do not modify `.github/workflows/` files unless it is outdated or does not follow the architecture set by the dotfiles themselves.

## Runtime & Architecture Quirks

- **Hyprland `0.57+` Lua:** Use `hl.*`, `hl.dsp.*`, and `hyprctl eval "hl.config({...})"`. Never use deprecated `hyprctl keyword` or legacy `.conf` stubs.
- **Rofi Theme Split:** `core/rofi/themes/runner.rasi` remaps `Return` to `kb-accept-custom`. All `rofi -dmenu` switchers must use `core/rofi/themes/selector.rasi`.
- **Link-Break & Runtime State:** `waybar-switcher.sh` intentionally breaks Stow symlinks on `~/.config/swaync/config.json`. `hyprland/modules/colors.lua`, `~/.cache/wal/`, and `~/.config/wallpapers/.current_wallpaper` are runtime-generated and Git-ignored.
- **Hardware & Power:** `hypridle.conf` uses `*::kbd_backlight` wildcard matching. Live wallpapers (`.mp4`) use `mpvpaper` with per-monitor IPC sockets in `$XDG_RUNTIME_DIR/mpvpaper-*.sock` (`wallpaper-power-watcher.sh`).

## `.ai/` Workflow

- Tasks: `.ai/tasks/TASK_XXX.md` (completed tasks move to `.ai/tasks/archive/`).
- Skills: `.ai/skills/bugfix.md`, `.ai/skills/feature.md`, `.ai/skills/research.md`.
- Handoffs: `.ai/handoffs/TASK-XXX.md`.

## NOTE ##
- **Whoever has the last handoff or the current task file model will put it on the tasks/archive if it was completed (like no issues left)

### 6. The Triage Protocol (Automatic Handoffs)
At the end of a task, evaluate the state of the code. If the task is not 100% complete, generate a handoff for the next *Role*:

- **Handoff to [QA/Tester]:** If code is written but not tested, hand off to the QA role.
- **Handoff to [Architect/Researcher]:** If blocked by a new dependency or unknown API, hand off to the Architect role.
- **Handoff to [Builder/Coder]:** If a plan is approved but code is missing, hand off to the Builder role.