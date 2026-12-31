#!/usr/bin/env python3
"""Generates a razor-clean, pure-circular flat/two-tone Android Adaptive icon set
matching the user's real Legion Tab (Vulcan Launcher / Material You circular style).
Zero glossy gradients, zero inner bevel rims, zero squircles."""

import os, shutil, subprocess, sys

HOME_DIR = os.environ.get("HOME", "/home/oma")
OUT_SVG = f"{HOME_DIR}/.local/share/icons/legion-os/svg"
OUT_PNG = f"{HOME_DIR}/.local/share/icons/legion-os/png"
os.makedirs(OUT_SVG, exist_ok=True)
os.makedirs(OUT_PNG, exist_ok=True)
HAS_MAGICK = shutil.which("magick") is not None

def circle_icon(bg, inner):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
  <circle cx="64" cy="64" r="60" fill="{bg}"/>
  {inner}
</svg>
'''

ICONS = {
    # 1. Browser — clean sky-teal circle + crisp white globe/compass
    "browser": circle_icon("#2563EB", '''
      <circle cx="64" cy="64" r="34" fill="none" stroke="#FFFFFF" stroke-width="7"/>
      <ellipse cx="64" cy="64" rx="16" ry="34" fill="none" stroke="#FFFFFF" stroke-width="6"/>
      <line x1="30" y1="64" x2="98" y2="64" stroke="#FFFFFF" stroke-width="6"/>
    '''),

    # 2. AI Agent — clean periwinkle-blue circle + crisp white 4-point star
    "ai-agent": circle_icon("#5A8BEE", '''
      <path d="M64 26 C66 47, 81 62, 102 64 C81 66, 66 81, 64 102 C62 81, 47 66, 26 64 C47 62, 62 47, 64 26 Z" fill="#FFFFFF"/>
    '''),

    # 3. Camera — pure crisp white circle + Material two-tone blue camera (matches Files, Gallery & Settings)
    "camera": circle_icon("#FFFFFF", '''
      <path d="M46 43 L52 34 L76 34 L82 43 Z" fill="#1D74F5"/>
      <rect x="28" y="42" width="72" height="50" rx="12" fill="#4C9AFF"/>
      <circle cx="64" cy="67" r="16" fill="#E6F0FF"/>
      <circle cx="64" cy="67" r="10.5" fill="#1D74F5"/>
      <circle cx="64" cy="67" r="5" fill="#1E293B"/>
      <circle cx="88" cy="52" r="3.4" fill="#E6F0FF"/>
    '''),

    # 4. Files — pure crisp white circle + Material two-tone blue folder
    "files": circle_icon("#FFFFFF", '''
      <path d="M29 44 C29 38, 34 34, 40 34 L55 34 L63 42 L88 42 C94 42, 99 47, 99 53 L99 84 C99 90, 94 95, 88 95 L40 95 C34 95, 29 90, 29 84 Z" fill="#1D74F5"/>
      <rect x="29" y="51" width="70" height="44" rx="10" fill="#B6D4FE"/>
    '''),

    # 5. Terminal — pure jet-black circle + crisp pure-white >_
    "terminal": circle_icon("#050608", '''
      <path d="M35 45 L61 64 L35 83" fill="none" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>
      <line x1="65" y1="84" x2="92" y2="84" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round"/>
    '''),

    # 6. Photos — pure crisp white circle + minimal two-tone blue mountain
    "photos": circle_icon("#FFFFFF", '''
      <rect x="28" y="34" width="72" height="60" rx="12" fill="#DCEBFF"/>
      <circle cx="80" cy="50" r="7" fill="#60A5FA"/>
      <path d="M28 84 L52 56 L69 75 L79 65 L100 88 L100 84 C100 90, 95 94, 88 94 L40 94 C33 94, 28 90, 28 84 Z" fill="#1D74F5"/>
      <path d="M58 94 L79 67 L100 88 C99 92, 94 94, 88 94 Z" fill="#124BA8"/>
    '''),

    # 7. Maps — clean mint-teal circle + crisp white geometric pin
    "maps": circle_icon("#3CC496", '''
      <path d="M64 28 C48 28, 36 40, 36 55 C36 74, 64 100, 64 100 C64 100, 92 74, 92 55 C92 40, 80 28, 64 28 Z" fill="#FFFFFF"/>
      <circle cx="64" cy="54" r="11" fill="#3CC496"/>
    '''),

    # 8. Media — pure crisp white circle + clean vibrant pink music note
    "media": circle_icon("#FFFFFF", '''
      <path d="M52 82 L52 40 L90 33 L90 75" fill="none" stroke="#EC4899" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="43" cy="83" r="12" fill="#EC4899"/>
      <circle cx="81" cy="76" r="12" fill="#EC4899"/>
    '''),

    # 9. Settings — pure crisp white circle + clean Material sky-blue gear
    "settings": circle_icon("#FFFFFF", '''
      <g transform="translate(64,64)">
        <rect x="-8" y="-39" width="16" height="78" rx="6" fill="#4C9AFF"/>
        <rect x="-8" y="-39" width="16" height="78" rx="6" fill="#4C9AFF" transform="rotate(60)"/>
        <rect x="-8" y="-39" width="16" height="78" rx="6" fill="#4C9AFF" transform="rotate(120)"/>
        <circle cx="0" cy="0" r="27" fill="#4C9AFF"/>
        <circle cx="0" cy="0" r="13" fill="#E6F0FF"/>
        <circle cx="0" cy="0" r="6" fill="#1E293B"/>
      </g>
    '''),

    # 10. Updates — clean Material cobalt-blue circle + crisp white download mark
    "updates": circle_icon("#1D6CE0", '''
      <path d="M64 34 L64 76" stroke="#FFFFFF" stroke-width="9.5" stroke-linecap="round"/>
      <path d="M46 60 L64 78 L82 60" fill="none" stroke="#FFFFFF" stroke-width="9.5" stroke-linecap="round" stroke-linejoin="round"/>
      <line x1="42" y1="92" x2="86" y2="92" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round"/>
    '''),

    # 11. Notes / Text Editor — clean crimson-red circle + crisp white lines
    "editor": circle_icon("#C82323", '''
      <rect x="38" y="34" width="52" height="60" rx="8" fill="none" stroke="#FFFFFF" stroke-width="7"/>
      <line x1="49" y1="52" x2="79" y2="52" stroke="#FFFFFF" stroke-width="6" stroke-linecap="round"/>
      <line x1="49" y1="66" x2="79" y2="66" stroke="#FFFFFF" stroke-width="6" stroke-linecap="round"/>
      <line x1="49" y1="80" x2="68" y2="80" stroke="#FFFFFF" stroke-width="6" stroke-linecap="round"/>
    '''),
}

def icon_out(name):
    return f"{OUT_PNG}/{name}.png" if HAS_MAGICK else f"{OUT_SVG}/{name}.svg"

for name, svg in ICONS.items():
    svg_path = f"{OUT_SVG}/{name}.svg"
    png_path = f"{OUT_PNG}/{name}.png"
    with open(svg_path, "w") as f:
        f.write(svg)
    if HAS_MAGICK:
        res = subprocess.run(
            ["magick", "-background", "none", "-density", "288", svg_path, "-resize", "192x192", png_path],
            capture_output=True, text=True
        )
        if res.returncode != 0:
            print(f"[icons] warning: magick failed for {name}: {res.stderr.strip()}", file=sys.stderr)

APP_MAP = {
    "chromium.desktop": ("Browser", icon_out("browser")),
    "omamobile-agent.desktop": ("AI Agent", icon_out("ai-agent")),
    "omacam.desktop": ("Camera", icon_out("camera")),
    "org.gnome.Nautilus.desktop": ("Files", icon_out("files")),
    "foot.desktop": ("Terminal", icon_out("terminal")),
    "org.gnome.Loupe.desktop": ("Gallery", icon_out("photos")),
    "org.gnome.Maps.desktop": ("Maps", icon_out("maps")),
    "mpv.desktop": ("Media", icon_out("media")),
    "org.omamobile.Settings.desktop": ("Settings", icon_out("settings")),
    "omamobile-update.desktop": ("Updates", icon_out("updates")),
    "org.gnome.TextEditor.desktop": ("Notes", icon_out("editor")),
}

USER_APPS = f"{HOME_DIR}/.local/share/applications"
SYS_APPS = "/usr/share/applications"
os.makedirs(USER_APPS, exist_ok=True)

for desktop, (clean_name, icon_path) in APP_MAP.items():
    src = f"{USER_APPS}/{desktop}" if os.path.exists(f"{USER_APPS}/{desktop}") else f"{SYS_APPS}/{desktop}"
    if not os.path.exists(src):
        continue
    with open(src) as f:
        lines = f.read().splitlines()
    # Skip Hidden=true user overrides
    if any(l.strip() == "Hidden=true" for l in lines):
        continue
    out = []
    in_main = False
    replaced_icon = False
    replaced_name = False
    inserted_missing = False
    for line in lines:
        if line.startswith("["):
            if in_main and not inserted_missing:
                if not replaced_icon:
                    out.append(f"Icon={icon_path}")
                if not replaced_name:
                    out.append(f"Name={clean_name}")
                inserted_missing = True
            in_main = (line.strip() == "[Desktop Entry]")
        if in_main and line.startswith("Icon="):
            out.append(f"Icon={icon_path}")
            replaced_icon = True
            continue
        if in_main and line.startswith("Name="):
            out.append(f"Name={clean_name}")
            replaced_name = True
            continue
        out.append(line)
    if in_main and not inserted_missing:
        if not replaced_icon:
            out.append(f"Icon={icon_path}")
        if not replaced_name:
            out.append(f"Name={clean_name}")
    tmp_path = f"{USER_APPS}/.{desktop}.tmp"
    with open(tmp_path, "w") as f:
        f.write("\n".join(out) + "\n")
    os.replace(tmp_path, f"{USER_APPS}/{desktop}")

print(f"[icons] Generated {len(ICONS)} pure-circular flat/two-tone Material icons (magick={HAS_MAGICK})!")
