#!/usr/bin/env python3

import os
import json
import re
import time
import hashlib
import threading
import subprocess
import shutil
import requests
import concurrent.futures

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import Gtk, Gdk, GdkPixbuf, GLib

# 🚀 Pilot HUD — Hydra-Omega Hub (v1.5.0)
# Animated GIFs • Klipy Stickers • Local Vault • Dynamic Emojis

SECRETS_FILE = os.path.expanduser("~/.secrets.sh")
STICKER_DIR  = os.path.expanduser("~/Pictures/Stickers")
CACHE_DIR    = "/tmp/pilot-hydra"


def redact_secrets(value):
    """Strip API credentials from URLs before logging."""
    return re.sub(r"(?i)((?:api_key|key)=)[^&\s\"']+", r"\1***", str(value))

os.makedirs(CACHE_DIR, exist_ok=True)
EMOJI_CACHE = os.path.join(os.path.expanduser("~/.cache/pilot-hydra"), "emojis.cache")


def get_capture_dir():
    """Return a capture dir readable by sandboxed (Flatpak) chat/browser apps.

    Flatpak apps can see XDG user dirs like ~/Downloads, but not ~/.cache or
    private /tmp, so files handed over via text/uri-list must live there.
    """
    base = None
    try:
        out = subprocess.run(
            ["xdg-user-dir", "DOWNLOAD"],
            capture_output=True, text=True, timeout=2
        ).stdout.strip()
        if out and os.path.isdir(out):
            base = out
    except Exception:
        pass
    if not base:
        base = os.path.expanduser("~/Downloads")
    path = os.path.join(base, "media-hub")
    os.makedirs(path, exist_ok=True)
    return path

# ─── THEME ENGINE (Pywal Integrated) ──────────────────────────────────────────

def load_theme():
    """Load wallpaper-first Pywal color tokens with Catppuccin Mocha fallback."""
    theme = {
        "bg": "#11111b",
        "surface": "#1e1e2e",
        "hover": "#313244",
        "border": "#45475a",
        "accent": "#94e2d5",
        "accent_alt": "#89b4fa",
        "fg": "#cdd6f4",
        "fg_muted": "#a6adc8",
    }
    wal_json = os.path.expanduser("~/.cache/wal/colors.json")
    if os.path.exists(wal_json):
        try:
            with open(wal_json, "r", encoding="utf-8") as f:
                data = json.load(f)
            special = data.get("special", {})
            colors = data.get("colors", {})

            bg = special.get("background", theme["bg"])
            fg = special.get("foreground", theme["fg"])
            accent = colors.get("color2", colors.get("color4", theme["accent"]))
            accent_alt = colors.get("color6", theme["accent_alt"])

            def hex_to_rgb(h):
                h = h.lstrip("#")
                return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

            def blend(c1, c2, factor):
                r1, g1, b1 = hex_to_rgb(c1)
                r2, g2, b2 = hex_to_rgb(c2)
                r = int(r1 + (r2 - r1) * factor)
                g = int(g1 + (g2 - g1) * factor)
                b = int(b1 + (b2 - b1) * factor)
                return f"#{r:02x}{g:02x}{b:02x}"

            surface = blend(bg, fg, 0.08)
            hover = blend(bg, accent, 0.22)
            border = blend(bg, fg, 0.20)
            fg_muted = blend(fg, bg, 0.40)

            theme.update({
                "bg": bg,
                "surface": surface,
                "hover": hover,
                "border": border,
                "accent": accent,
                "accent_alt": accent_alt,
                "fg": fg,
                "fg_muted": fg_muted,
            })
        except Exception as e:
            print(f"[Hydra/Theme] Palette read error: {e}")

    css = f"""
window {{
    background-color: {theme['bg']};
    border: 2px solid {theme['accent']};
    border-radius: 12px;
}}
entry {{
    background-color: {theme['surface']};
    color: {theme['fg']};
    border: 1px solid {theme['border']};
    border-radius: 8px;
    padding: 10px;
    margin: 8px 10px;
    font-size: 14px;
}}
entry:focus {{
    border-color: {theme['accent']};
}}
button {{
    background-color: {theme['surface']};
    border-radius: 6px;
    border: 1px solid {theme['border']};
    padding: 2px;
}}
button:hover {{
    background-color: {theme['hover']};
    border-color: {theme['accent']};
}}
.emoji-btn {{
    font-size: 28px;
    padding: 4px;
    background: none;
    border: none;
}}
.emoji-btn:hover {{
    background-color: {theme['hover']};
    border-radius: 6px;
}}
notebook tab {{
    background-color: {theme['bg']};
    color: {theme['fg_muted']};
    padding: 8px 14px;
    font-size: 13px;
}}
notebook tab:checked {{
    background-color: {theme['surface']};
    color: {theme['accent']};
    border-bottom: 2px solid {theme['accent']};
}}
flowbox {{
    background-color: {theme['bg']};
    padding: 6px;
}}
scrolledwindow {{
    background-color: {theme['bg']};
}}
""".encode("utf-8")
    return css, theme

# ─── HYDRA HUB ───────────────────────────────────────────────────────────────

class HydraHub(Gtk.Window):
    def __init__(self):
        super().__init__(title="Hydra Hub")
        self.set_default_size(600, 640)
        self.set_keep_above(True)
        self.set_position(Gtk.WindowPosition.CENTER)
        self.css_data, self.theme = load_theme()
        self.api_keys     = self._load_api_keys()
        self.debounce_id  = None
        self.current_query = None
        self.search_gen   = 0

        # Layout
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.add(root)

        # Search bar
        self.search = Gtk.Entry()
        self.search.set_placeholder_text("🔍  Search GIFs, Stickers, Emojis…")
        self.search.connect("changed", self._on_search_changed)
        root.pack_start(self.search, False, False, 0)

        # Notebook
        self.notebook = Gtk.Notebook()
        self.notebook.connect("switch-page", self._on_tab_switched)
        root.pack_start(self.notebook, True, True, 0)

        # Tabs
        self.gif_grid     = self._make_tab("GIFs",           animated=True)
        self.sticker_grid = self._make_tab("Stickers",      animated=True)
        self.vault_grid   = self._make_tab("Local Vault",    animated=False)
        self.emoji_grid   = self._make_tab("Emojis",         animated=False)

        # CSS
        provider = Gtk.CssProvider()
        provider.load_from_data(self.css_data)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self.connect("destroy", Gtk.main_quit)
        self.show_all()

        # Background loaders
        self._cleanup_cache()
        self._load_vault()
        threading.Thread(target=self._load_emojis, daemon=True).start()
        GLib.idle_add(self._dispatch_page, "", 0)

    # ─── SETUP ───────────────────────────────────────────────────────────────

    def _load_api_keys(self):
        keys = {"klipy": None, "giphy": None}
        if os.path.exists(SECRETS_FILE):
            for line in open(SECRETS_FILE):
                if "KLIPY_API_KEY" in line and '"' in line:
                    keys["klipy"] = line.split('"')[1]
                if "GIPHY_API_KEY" in line and '"' in line:
                    keys["giphy"] = line.split('"')[1]
        if not keys["klipy"] and not keys["giphy"]:
            print("[Hydra] WARNING: No API key found in ~/.secrets.sh")
        return keys

    def _make_tab(self, title, animated=False):
        scrolled = Gtk.ScrolledWindow()
        scrolled.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        fb = Gtk.FlowBox()
        fb.set_valign(Gtk.Align.START)
        fb.set_max_children_per_line(5)
        fb.set_column_spacing(4)
        fb.set_row_spacing(4)
        fb.set_homogeneous(False)
        fb.set_selection_mode(Gtk.SelectionMode.NONE)
        scrolled.add(fb)
        self.notebook.append_page(scrolled, Gtk.Label(label=title))

        # Setup Emoji Filter if it's the emoji grid
        if title == "Emojis":
            fb.set_filter_func(self._emoji_filter_func)

        return fb

    # ─── SEARCH DISPATCH ─────────────────────────────────────────────────────

    def _on_search_changed(self, entry):
        if self.debounce_id:
            GLib.source_remove(self.debounce_id)
        self.debounce_id = GLib.timeout_add(450, self._dispatch, entry.get_text().strip())

    def _on_tab_switched(self, notebook, page, page_num):
        """Re-fire the search when switching tabs so the grid is never stale."""
        query = self.search.get_text().strip()
        if self.debounce_id:
            GLib.source_remove(self.debounce_id)
        self.debounce_id = GLib.timeout_add(100, self._dispatch_page, query, page_num)

    def _dispatch_page(self, query, page):
        self.debounce_id = None
        self.search_gen += 1
        gen = self.search_gen
        self.current_query = query

        if page == 0:
            threading.Thread(target=self._fetch_gifs, args=(query, gen), daemon=True).start()
        elif page == 1:
            threading.Thread(target=self._fetch_stickers, args=(query, gen), daemon=True).start()
        elif page == 3:
            self.emoji_grid.invalidate_filter()
        return False

    def _dispatch(self, query):
        self.debounce_id = None
        self.search_gen += 1
        gen = self.search_gen
        self.current_query = query

        page = self.notebook.get_current_page()
        if page == 0:
            threading.Thread(target=self._fetch_gifs, args=(query, gen), daemon=True).start()
        elif page == 1:
            threading.Thread(target=self._fetch_stickers, args=(query, gen), daemon=True).start()
        elif page == 3:
            self.emoji_grid.invalidate_filter()
        return False

    # ─── KLIPY GIFs & STICKERS ────────────────────────────────────────────────

    def _fetch_gifs(self, query, gen):
        if self.api_keys["giphy"]:
            if query:
                url = f"https://api.giphy.com/v1/gifs/search?q={query}&api_key={self.api_keys['giphy']}&limit=30"
            else:
                url = f"https://api.giphy.com/v1/gifs/trending?api_key={self.api_keys['giphy']}&limit=30"
            provider = "GIPHY"
        elif self.api_keys["klipy"]:
            if query:
                url = f"https://api.klipy.co/v2/search?q={query}&key={self.api_keys['klipy']}&limit=30"
            else:
                url = f"https://api.klipy.co/v2/featured?key={self.api_keys['klipy']}&limit=30"
            provider = "KLIPY"
        else:
            return

        self._fetch_media_grid(url, provider, self.gif_grid, query, gen, is_sticker=False)

    def _fetch_stickers(self, query, gen):
        if self.api_keys["giphy"]:
            if query:
                url = f"https://api.giphy.com/v1/stickers/search?q={query}&api_key={self.api_keys['giphy']}&limit=30"
            else:
                url = f"https://api.giphy.com/v1/stickers/trending?api_key={self.api_keys['giphy']}&limit=30"
            provider = "GIPHY"
        elif self.api_keys["klipy"]:
            if query:
                url = f"https://api.klipy.co/v2/search?q={query}&searchfilter=sticker&key={self.api_keys['klipy']}&limit=30"
            else:
                url = f"https://api.klipy.co/v2/featured?searchfilter=sticker&key={self.api_keys['klipy']}&limit=30"
            provider = "KLIPY"
        else:
            return

        self._fetch_media_grid(url, provider, self.sticker_grid, query, gen, is_sticker=True)

    def _show_empty_message(self, grid, query):
        self._clear(grid)
        lbl = Gtk.Label()
        msg = f"No items found for '<b>{query}</b>'" if query else "No items available."
        fg_col = self.theme.get("fg_muted", "#a6adc8")
        lbl.set_markup(f"<span color='{fg_col}'>{msg}</span>")
        lbl.set_padding(20, 20)
        grid.add(lbl)
        grid.show_all()

    def _fetch_media_grid(self, url, provider, grid, query, gen, is_sticker=False):
        if self.search_gen != gen:
            return

        print(f"[Hydra/Media] ({gen}) {provider} request")
        try:
            r = requests.get(url, timeout=6)
            if self.search_gen != gen or r.status_code != 200:
                return

            data_key = "data" if provider == "GIPHY" else "results"
            items = r.json().get(data_key, [])

            if self.search_gen != gen:
                return

            if not items:
                GLib.idle_add(self._show_empty_message, grid, query)
                return

            GLib.idle_add(self._clear, grid)

            download_targets = []
            for item in items:
                try:
                    if provider == "GIPHY":
                        thumb = item["images"]["fixed_width_small"]["url"]
                        full  = item["images"]["original"]["url"]
                    else:
                        mf = item.get("media_formats", {})
                        if is_sticker:
                            thumb = (mf.get("tinygif_transparent", {}).get("url")
                                  or mf.get("nanogif_transparent", {}).get("url")
                                  or mf.get("tinygif", {}).get("url")
                                  or mf.get("nanogif", {}).get("url")
                                  or mf.get("gif", {}).get("url"))
                            full  = (mf.get("gif_transparent", {}).get("url")
                                  or mf.get("gif", {}).get("url")
                                  or mf.get("webp_transparent", {}).get("url")
                                  or mf.get("webp", {}).get("url"))
                        else:
                            thumb = mf.get("nanogif", {}).get("url") or mf.get("tinygif", {}).get("url") or mf.get("gif", {}).get("url")
                            full  = mf.get("gif", {}).get("url") or mf.get("mediumgif", {}).get("url")

                    if thumb and full:
                        download_targets.append((thumb, full))
                except Exception:
                    pass

            def worker(pair):
                if self.search_gen != gen:
                    return
                thumb_url, full_url = pair
                url_hash = hashlib.md5(thumb_url.encode()).hexdigest()[:12]
                cache_file = os.path.join(CACHE_DIR, f"thumb_{url_hash}")

                img_bytes = None
                if os.path.exists(cache_file):
                    try:
                        with open(cache_file, "rb") as f:
                            img_bytes = f.read()
                    except Exception:
                        pass

                if not img_bytes:
                    try:
                        img_bytes = requests.get(thumb_url, timeout=5).content
                        with open(cache_file, "wb") as f:
                            f.write(img_bytes)
                    except Exception:
                        return

                if self.search_gen == gen and img_bytes:
                    GLib.idle_add(self._add_animated, grid, img_bytes, full_url)

            with concurrent.futures.ThreadPoolExecutor(max_workers=8) as executor:
                executor.map(worker, download_targets)

            if self.search_gen == gen:
                GLib.idle_add(grid.show_all)
        except Exception as e:
            print(f"[Hydra/Media] fetch error: {redact_secrets(e)}")

    # ─── LOCAL VAULT ─────────────────────────────────────────────────────────

    def _load_vault(self):
        os.makedirs(STICKER_DIR, exist_ok=True)
        files = [f for f in os.listdir(STICKER_DIR)
                 if f.lower().endswith((".png", ".gif", ".jpg", ".jpeg", ".webp"))]
        if not files:
            lbl = Gtk.Label()
            fg_col = self.theme.get("fg_muted", "#a6adc8")
            lbl.set_markup(f"<span color='{fg_col}'>Vault is empty.\nDrop images into ~/Pictures/Stickers/</span>")
            lbl.set_justify(Gtk.Justification.CENTER)
            self.vault_grid.add(lbl)
            self.vault_grid.show_all()
        else:
            for f in sorted(files):
                path = os.path.join(STICKER_DIR, f)
                GLib.idle_add(self._add_local, path)
            GLib.idle_add(self.vault_grid.show_all)

    def _add_local(self, path):
        btn = Gtk.Button()
        btn.connect("clicked", self._on_click_local, path)
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_size(path, 130, 110)
            btn.add(Gtk.Image.new_from_pixbuf(pb))
            self.vault_grid.add(btn)
        except Exception as e:
            print(f"[Hydra/VLT] {e}")

    # ─── DYNAMIC EMOJIS ──────────────────────────────────────────────────────

    def _load_emojis(self):
        core = ["😀","😂","🤣","😊","😍","🤩","🥳","😭","😤","🤔",
                "😎","🥺","😜","🤯","🙄","😴","🤠","👍","❤️","🔥",
                "🚀","🛡️","🦾","✨","💎","🎯","🎉","👀","💀","🫡"]
        for e in core:
            GLib.idle_add(self._add_emoji, e)
        GLib.idle_add(self.emoji_grid.show_all)

        # 1. Check for cached emojis (refresh once every 30 days)
        cached_data = None
        try:
            if os.path.exists(EMOJI_CACHE):
                with open(EMOJI_CACHE, "r") as f:
                    first_line = f.readline()
                    # If the cache is old (no colon mapping), delete it
                    if first_line and ":" not in first_line:
                        os.remove(EMOJI_CACHE)
                    else:
                        mtime = os.path.getmtime(EMOJI_CACHE)
                        if (time.time() - mtime) < (86400 * 30):
                            f.seek(0)
                            cached_data = f.read()
        except Exception:
            pass

        if cached_data:
            lines = cached_data.strip().split("\n")
            for i, line in enumerate(lines):
                if ":" in line:
                    e, n = line.split(":", 1)
                    if e not in core:
                        GLib.idle_add(self._add_emoji, e, n)
                # Refresh UI every 100 emojis so it feels progressive
                if i % 100 == 0:
                    GLib.idle_add(self.emoji_grid.show_all)
        else:
            # 2. Fetch from web and save to cache
            try:
                r = requests.get("https://unicode.org/Public/emoji/15.0/emoji-test.txt", timeout=10)
                seen = set(core)
                cache_lines = []
                for line in r.text.splitlines():
                    if "; fully-qualified" in line:
                        try:
                            # 1F600 ; fully-qualified # 😀 E1.0 grinning face
                            parts = line.split("#")[1].strip().split(" ")
                            e = parts[0]
                            n = " ".join(parts[2:]) # Skip the version number like E1.0
                            if e not in seen:
                                seen.add(e)
                                cache_lines.append(f"{e}:{n}")
                                GLib.idle_add(self._add_emoji, e, n)
                                # Refresh UI periodically during initial download
                                if len(cache_lines) % 100 == 0:
                                    GLib.idle_add(self.emoji_grid.show_all)
                        except Exception:
                            pass
                # Save results to cache
                os.makedirs(os.path.dirname(EMOJI_CACHE), exist_ok=True)
                with open(EMOJI_CACHE, "w") as f:
                    f.write("\n".join(cache_lines))
            except Exception as e:
                print(f"[Hydra/EMJ] {e}")

        GLib.idle_add(self.emoji_grid.show_all)

    def _emoji_filter_func(self, child):
        query = self.search.get_text().strip().lower()
        if not query:
            return True
        btn = child.get_child()
        if hasattr(btn, 'emoji_name'):
             return query in btn.emoji_name
        return False

    def _add_emoji(self, emoji, name=""):
        btn = Gtk.Button(label=emoji)
        btn.get_style_context().add_class("emoji-btn")
        btn.connect("clicked", lambda b, x=emoji: self._copy_text(x))
        btn.emoji_name = name.lower()
        if name:
            btn.set_tooltip_text(name.title())
        self.emoji_grid.add(btn)

    # ─── GTK GRID HELPERS ────────────────────────────────────────────────────

    def _add_animated(self, grid, img_data, full_url):
        """Add an animated or static image button to a FlowBox grid."""
        btn = Gtk.Button()
        btn.connect("clicked", self._on_click_media, full_url)
        try:
            loader = GdkPixbuf.PixbufLoader()
            loader.write(img_data)
            loader.close()

            anim = loader.get_animation()
            if anim and not anim.is_static_image():
                # 🎞️ Animated GIF — display looping animation
                widget = Gtk.Image.new_from_animation(anim)
            else:
                # Static fallback — preserve aspect ratio in a 150×120 box
                pb = anim.get_static_image() if anim else loader.get_pixbuf()
                w, h = pb.get_width(), pb.get_height()
                ratio = min(150 / w, 120 / h)
                pb = pb.scale_simple(max(1, int(w * ratio)),
                                     max(1, int(h * ratio)),
                                     GdkPixbuf.InterpType.BILINEAR)
                widget = Gtk.Image.new_from_pixbuf(pb)

            btn.add(widget)
            grid.add(btn)
        except Exception as e:
            print(f"[Hydra] pixbuf error: {e}")

    def _clear(self, grid):
        for child in grid.get_children():
            grid.remove(child)

    # ─── CAPTURE ─────────────────────────────────────────────────────────────

    def _on_click_media(self, btn, url):
        threading.Thread(target=self._capture_url, args=(url,), daemon=True).start()

    def _capture_url(self, url):
        try:
            url_hash = hashlib.md5(url.encode()).hexdigest()[:12]
            cache_dir = get_capture_dir()

            def _is_valid(path):
                try:
                    if os.path.getsize(path) < 64:
                        return False
                    with open(path, "rb") as f:
                        head = f.read(12)
                    return (head[:3] == b"GIF"
                            or head[:8] == b"\x89PNG\r\n\x1a\n"
                            or (head[:4] == b"RIFF" and head[8:12] == b"WEBP"))
                except OSError:
                    return False

            ext = ".gif"
            url_clean = url.lower().split("?")[0]
            if url_clean.endswith(".webp"):
                ext = ".webp"
            elif url_clean.endswith(".png"):
                ext = ".png"

            cache_file = os.path.join(cache_dir, f"ck_{url_hash}{ext}")

            # 1. Download full animated GIF or Sticker (only if a valid file is missing)
            if not _is_valid(cache_file):
                r = requests.get(url, timeout=15)
                data = r.content
                if r.status_code != 200 or len(data) < 64:
                    print(f"[Hydra] capture failed: HTTP {r.status_code}, {len(data)} bytes")
                    self._notify("Upload Failed", f"Download error ({r.status_code})")
                    return
                if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
                    ext = ".webp"
                elif data[:8] == b"\x89PNG\r\n\x1a\n":
                    ext = ".png"
                elif data[:3] == b"GIF":
                    ext = ".gif"
                else:
                    print(f"[Hydra] capture failed: unexpected response {data[:8]!r}")
                    self._notify("Upload Failed", "Unsupported media response")
                    return
                cache_file = os.path.join(cache_dir, f"ck_{url_hash}{ext}")
                with open(cache_file, "wb") as f:
                    f.write(data)

            # 2. Copy as a File URI (The "Attachment Protocol")
            # This makes Ctrl+V trigger a file upload in Discord/Telegram/Browsers
            file_uri = f"file://{cache_file}"
            subprocess.run(
                ["wl-copy", "--type", "text/uri-list"],
                input=file_uri.encode()
            )

            self._notify(
                "Payload Ready",
                "Media cached → Ctrl+V to Upload"
            )
        except Exception as e:
            print(f"[Hydra] capture error: {redact_secrets(e)}")

    def _cleanup_cache(self):
        """Purge stale capture files (24h) and emoji cache (30d)."""
        try:
            now = time.time()
            for d in (get_capture_dir(), os.path.expanduser("~/.cache/pilot-hydra")):
                if not os.path.isdir(d):
                    continue
                for f in os.listdir(d):
                    if f == "emojis.cache":
                        continue
                    path = os.path.join(d, f)
                    if os.path.isfile(path) and os.stat(path).st_mtime < now - 86400:
                        os.remove(path)
            emoji = os.path.expanduser("~/.cache/pilot-hydra/emojis.cache")
            if os.path.exists(emoji) and os.path.getmtime(emoji) < now - (86400 * 30):
                os.remove(emoji)
        except Exception as e:
            print(f"[Hydra] cleanup error: {e}")


    def _on_click_local(self, btn, path):
        def _worker():
            try:
                # Stage into the capture dir so sandboxed apps (Flatpak) can read it
                capture_dir = get_capture_dir()
                digest = hashlib.md5(os.path.abspath(path).encode()).hexdigest()[:12]
                ext = os.path.splitext(path)[1].lower() or ".gif"
                staged = os.path.join(capture_dir, f"ck_local_{digest}{ext}")
                if not os.path.exists(staged) or os.path.getsize(staged) != os.path.getsize(path):
                    shutil.copy2(path, staged)
                file_uri = f"file://{staged}"
                subprocess.run(
                    ["wl-copy", "--type", "text/uri-list"],
                    input=file_uri.encode()
                )
                self._notify("Captured", "Vault item ready — Ctrl+V to upload.")
            except Exception as e:
                print(f"[Hydra] local capture error: {redact_secrets(e)}")
                self._notify("Upload Failed", "Could not prepare vault item")
        threading.Thread(target=_worker, daemon=True).start()

    def _copy_text(self, text):
        def _worker():
            subprocess.run(["wl-copy"], input=text.encode())
            self._notify("Captured", f"Emoji {text} copied.")
        threading.Thread(target=_worker, daemon=True).start()

    def _notify(self, title, body):
        subprocess.Popen(
            ["notify-send", "-t", "2000", "-a", "Hydra Hub", title, body],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL
        )


# ─── LAUNCH ──────────────────────────────────────────────────────────────────

if __name__ == "__main__":
    HydraHub()
    Gtk.main()
