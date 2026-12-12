#!/usr/bin/env python3
"""Regression coverage for the completed TASK_003 implementation."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parents[1]
CLIPHIST_SCRIPT = REPO_ROOT / "hyprland/scripts/cliphist-rofi.sh"
PILOT_CONTROL = REPO_ROOT / "home/.local/bin/pilot-control"


class ClipboardPinTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.home = self.root / "home"
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        self.history = self.root / "history.tsv"
        self.history.write_text("10\tfirst text\n20\tsecond text\n30\tthird text\n", encoding="utf-8")
        self._write_stub(
            "cliphist",
            """#!/bin/bash
case "$1" in
    list) cat "$CLIPHIST_HISTORY" ;;
    decode) awk -F '\\t' -v id="$2" '$1 == id { print $2; exit }' "$CLIPHIST_HISTORY" ;;
    delete) cat >/dev/null ;;
    wipe) : ;;
esac
""",
        )
        self._write_stub(
            "rofi",
            """#!/bin/bash
cat > "$ROFI_INPUT_FILE"
countf="${ROFI_INPUT_FILE}.count"
n=$(cat "$countf" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$countf"
if [ "$n" -eq 1 ]; then
    printf '%s' "$ROFI_SELECTION"
    exit "$ROFI_EXIT_CODE"
fi
printf '%s' ""
exit 0
""",
        )
        self._write_stub("pgrep", "#!/bin/bash\nexit 1\n")
        self._write_stub("hyprctl", "#!/bin/bash\nexit 0\n")
        self._write_stub("notify-send", "#!/bin/bash\nexit 0\n")

    def tearDown(self):
        self.temp_dir.cleanup()

    def _write_stub(self, name, content):
        stub = self.bin_dir / name
        stub.write_text(content, encoding="utf-8")
        stub.chmod(0o755)

    def _run_clipboard(self, selection="", exit_code=0):
        rofi_input = self.root / f"rofi-input-{os.getpid()}-{len(list(self.root.glob('rofi-input-*')))}"
        env = os.environ.copy()
        env.update(
            {
                "HOME": str(self.home),
                "PATH": f"{self.bin_dir}:/usr/bin:/bin",
                "CLIPHIST_HISTORY": str(self.history),
                "ROFI_INPUT_FILE": str(rofi_input),
                "ROFI_SELECTION": selection,
                "ROFI_EXIT_CODE": str(exit_code),
            }
        )
        result = subprocess.run(
            ["bash", str(CLIPHIST_SCRIPT)],
            capture_output=True,
            check=False,
            env=env,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return rofi_input.read_bytes()

    def test_pins_are_listed_first_and_missing_or_empty_files_are_safe(self):
        pins_file = self.home / ".local/share/cliphist-pins"
        pins_file.parent.mkdir(parents=True)
        pins_file.write_text("30\n", encoding="utf-8")
        pinned_output = self._run_clipboard()
        pinned_text = pinned_output.decode("utf-8")
        pinned_rows = pinned_text.splitlines()
        self.assertEqual([row.split("\t", 1)[0] for row in pinned_rows], ["30", "10", "20"])
        self.assertIn("󰐃 ", pinned_rows[0])

        pins_file.unlink()
        missing_output = self._run_clipboard().decode("utf-8")
        self.assertEqual(
            [row.split("\t", 1)[0] for row in missing_output.splitlines()],
            ["10", "20", "30"],
        )
        self.assertTrue(pins_file.is_file())

        pins_file.write_text("", encoding="utf-8")
        empty_output = self._run_clipboard().decode("utf-8")
        self.assertNotIn("󰐃 ", empty_output)

    def test_alt_s_adds_then_removes_selected_pin(self):
        pins_file = self.home / ".local/share/cliphist-pins"
        self._run_clipboard("20\tsecond text", exit_code=15)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "20\n")

        self._run_clipboard("20\tsecond text", exit_code=15)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "")

    def test_delete_and_wipe_update_pins(self):
        pins_file = self.home / ".local/share/cliphist-pins"
        pins_file.parent.mkdir(parents=True)
        pins_file.write_text("10\n20\n30\n", encoding="utf-8")

        self._run_clipboard("20\tsecond text", exit_code=10)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "10\n30\n")

        self._run_clipboard("10\tfirst text", exit_code=10)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "30\n")

        self._run_clipboard("30\tthird text", exit_code=10)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "")

        pins_file.write_text("10\n30\n", encoding="utf-8")
        self._run_clipboard("10\tfirst text", exit_code=11)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "")


class ConfigAndWallpaperTests(unittest.TestCase):
    def test_swaync_toggleable_actions_expose_state(self):
        config_path = REPO_ROOT / "core/swaync/config.json"
        config = json.loads(config_path.read_text(encoding="utf-8"))
        actions = config["widget-config"]["buttons-grid"]["actions"]
        by_label = {action.get("label"): action for action in actions}

        expected_updates = {
            "󰊖": "gamemode-status",
            "󰌵": "sunset-status",
            "󰝟": "mute-status",
            "": "presentation-mode-status",
        }
        for label, suffix in expected_updates.items():
            with self.subTest(label=label):
                action = by_label[label]
                self.assertEqual(action.get("type"), "toggle")
                self.assertIn(suffix, action.get("update-command", ""))

        mute = by_label["󰝟"]
        self.assertEqual(mute["command"], "~/.config/swaync/scripts/pilot-control.sh mute")

        pres = by_label[""]
        self.assertEqual(pres["command"], "~/.config/swaync/scripts/pilot-control.sh presentation-mode")

    def test_swaync_buttons_grid_order_and_mic_toggle(self):
        config_path = REPO_ROOT / "core/swaync/config.json"
        config = json.loads(config_path.read_text(encoding="utf-8"))
        actions = config["widget-config"]["buttons-grid"]["actions"]
        commands = [action.get("command", "") for action in actions]
        expected_order = [
            "~/.config/swaync/scripts/pilot-control.sh wifi",
            "~/.config/swaync/scripts/pilot-control.sh bluetooth",
            "wihotspot-gui",
            "~/.config/swaync/scripts/pilot-control.sh mute",
            "~/.config/swaync/scripts/pilot-control.sh mic-mute",
            "~/.config/swaync/scripts/pilot-control.sh presentation-mode",
            "~/.config/swaync/scripts/pilot-control.sh sunset",
            "~/.config/hypr/scripts/mirror-hotplug.sh",
            "~/.config/swaync/scripts/pilot-control.sh gamemode",
            "~/.config/hypr/scripts/cliphist-rofi.sh",
            "thunar",
            "~/.config/hypr/scripts/screenshot-swappy.sh",
        ]
        self.assertEqual(commands, expected_order)

        mic = next(a for a in actions if a.get("command", "") == "~/.config/swaync/scripts/pilot-control.sh mic-mute")
        self.assertEqual(mic.get("type"), "toggle")
        self.assertEqual(mic["command"], "~/.config/swaync/scripts/pilot-control.sh mic-mute")
        self.assertEqual(
            mic["update-command"],
            "~/.config/swaync/scripts/pilot-control.sh mic-mute-status",
        )

    def _write_stub(self, directory, name, content):
        stub = directory / name
        stub.write_text(content, encoding="utf-8")
        stub.chmod(0o755)

    def test_wallpaper_command_updates_deployed_confs_and_writes_state(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            repo = root / "repo"
            theme = root / "theme"
            bin_dir = root / "bin"
            asset = root / "new-wallpaper.jpg"
            script = repo / "home/.local/bin/pilot-control"
            repo_conf = repo / "sddm/astronaut/theme.conf.user"
            deployed_conf = theme / "theme.conf.user"
            nested_conf = theme / "Themes/astronaut.conf.user"
            state_file = root / "hosts/demo/sddm-background"
            for path in (script.parent, repo_conf.parent, theme / "Themes", bin_dir, state_file.parent):
                path.mkdir(parents=True, exist_ok=True)
            shutil.copy2(PILOT_CONTROL, script)
            asset.write_bytes(b"wallpaper fixture")
            for config_path in (repo_conf, deployed_conf, nested_conf):
                config_path.write_text('Background="old.jpg"\n', encoding="utf-8")
            self._write_stub(bin_dir, "sudo", "#!/bin/bash\nexec \"$@\"\n")

            env = os.environ.copy()
            env.update(
                {
                    "PATH": f"{bin_dir}:/usr/bin:/bin",
                    "PILOT_SDDM_THEME_DIR": str(theme),
                    "PILOT_SDDM_STATE": str(state_file),
                }
            )
            result = subprocess.run(
                ["bash", str(script), "sddm", "--wallpaper", str(asset)],
                capture_output=True,
                check=False,
                env=env,
                text=True,
                timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            expected = f'Background="{theme / "Movies/new-wallpaper.jpg"}"'
            for config_path in (deployed_conf, nested_conf):
                self.assertEqual(config_path.read_text(encoding="utf-8").strip(), expected)
            # The repository template must stay pristine (local-first design).
            self.assertEqual(repo_conf.read_text(encoding="utf-8").strip(), 'Background="old.jpg"')
            # The personal choice is persisted to the host vault instead.
            self.assertEqual(state_file.read_text(encoding="utf-8").strip(), str(asset))
            self.assertEqual((theme / "Movies/new-wallpaper.jpg").read_bytes(), asset.read_bytes())

            missing = subprocess.run(
                ["bash", str(script), "sddm", "--wallpaper", str(root / "missing.jpg")],
                capture_output=True,
                check=False,
                env=env,
                text=True,
                timeout=10,
            )
            self.assertNotEqual(missing.returncode, 0)
            self.assertIn("File not found", missing.stderr + missing.stdout)

    def test_wallpaper_prunes_previous_override_but_keeps_defaults(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            repo = root / "repo"
            theme = root / "theme"
            movies = theme / "Movies"
            bin_dir = root / "bin"
            asset = root / "fresh.jpg"
            script = repo / "home/.local/bin/pilot-control"
            repo_conf = repo / "sddm/astronaut/theme.conf.user"
            deployed_conf = theme / "theme.conf.user"
            stale = movies / "stale.jpg"
            default_video = movies / "titanfall_intro_cinematic.mp4"
            state_file = root / "hosts/demo/sddm-background"
            for path in (script.parent, repo_conf.parent, bin_dir, movies, state_file.parent):
                path.mkdir(parents=True, exist_ok=True)
            shutil.copy2(PILOT_CONTROL, script)
            asset.write_bytes(b"fresh")
            stale.write_bytes(b"stale")
            default_video.write_bytes(b"default")
            deployed_conf.write_text(f'Background="{stale}"\n', encoding="utf-8")
            repo_conf.write_text('Background="/usr/share/default.mp4"\n', encoding="utf-8")
            self._write_stub(bin_dir, "sudo", "#!/bin/bash\nexec \"$@\"\n")

            env = os.environ.copy()
            env.update(
                {
                    "PATH": f"{bin_dir}:/usr/bin:/bin",
                    "PILOT_SDDM_THEME_DIR": str(theme),
                    "PILOT_SDDM_STATE": str(state_file),
                }
            )
            result = subprocess.run(
                ["bash", str(script), "sddm", "--wallpaper", str(asset)],
                capture_output=True,
                check=False,
                env=env,
                text=True,
                timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(stale.exists(), "previous managed override should be pruned")
            self.assertTrue(default_video.exists(), "shipped default must be preserved")
            self.assertEqual((movies / "fresh.jpg").read_bytes(), asset.read_bytes())
            self.assertEqual(
                deployed_conf.read_text(encoding="utf-8").strip(),
                f'Background="{movies / "fresh.jpg"}"',
            )
            # Repository template untouched; choice persisted to the host vault.
            self.assertEqual(
                repo_conf.read_text(encoding="utf-8").strip(),
                'Background="/usr/share/default.mp4"',
            )
            self.assertEqual(state_file.read_text(encoding="utf-8").strip(), str(asset))

    @unittest.skipUnless(shutil.which("shellcheck"), "shellcheck is not installed")
    def test_cliphist_script_passes_shellcheck(self):
        result = subprocess.run(
            ["shellcheck", str(CLIPHIST_SCRIPT)],
            capture_output=True,
            check=False,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
