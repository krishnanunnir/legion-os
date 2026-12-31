#!/usr/bin/env python3
"""Generates a razor-clean, pure-circular flat/two-tone Android Adaptive icon set
matching the user's real Legion Tab (Vulcan Launcher / Material You circular style).
Zero glossy gradients, zero inner bevel rims, zero squircles."""

import os, subprocess

HOME_DIR = os.environ.get("HOME", "/home/oma")
OUT_SVG = f"{HOME_DIR}/.local/share/icons/legion-os/svg"
OUT_PNG = f"{HOME_DIR}/.local/share/icons/legion-os/png"
os.makedirs(OUT_SVG, exist_ok=True)
os.makedirs(OUT_PNG, exist_ok=True)

def circle_icon(bg, inner):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
  <circle cx="64" cy="64" r="60" fill="{bg}"/>
  {inner}
</svg>
'''

ICONS = {
    # 1. AI Agent — clean periwinkle-blue circle + crisp white 4-point star (matches tablet Browser/Sparkle icon)
    "ai-agent": circle_icon("#5A8BEE", '''
      <path d="M64 26 C66 47, 81 62, 102 64 C81 66, 66 81, 64 102 C62 81, 47 66, 26 64 C47 62, 62 47, 64 26 Z" fill="#FFFFFF"/>
    '''),

    # 2. Camera — matte dark-charcoal circle + clean silver camera silhouette (matches tablet Camera icon)
    "camera": circle_icon("#282C32", '''
      <path d="M46 42 L52 34 L76 34 L82 42 Z" fill="#8C939E"/>
      <rect x="28" y="42" width="72" height="50" rx="11" fill="#8C939E"/>
      <circle cx="64" cy="67" r="15" fill="#282C32"/>
      <circle cx="64" cy="67" r="9.5" fill="#5A616D"/>
      <circle cx="88" cy="52" r="3.2" fill="#282C32"/>
    '''),

    # 3. Files — pure crisp white circle + Material two-tone blue folder (matches tablet Files icon)
    "files": circle_icon("#FFFFFF", '''
      <path d="M29 44 C29 38, 34 34, 40 34 L55 34 L63 42 L88 42 C94 42, 99 47, 99 53 L99 84 C99 90, 94 95, 88 95 L40 95 C34 95, 29 90, 29 84 Z" fill="#1D74F5"/>
      <rect x="29" y="51" width="70" height="44" rx="10" fill="#B6D4FE"/>
    '''),

    # 4. Terminal — pure jet-black circle + crisp pure-white >_ (matches tablet Termux icon)
    "terminal": circle_icon("#050608", '''
      <path d="M35 45 L61 64 L35 83" fill="none" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>
      <line x1="65" y1="84" x2="92" y2="84" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round"/>
    '''),

    # 5. Photos — pure crisp white circle + minimal two-tone blue mountain (matches tablet Gallery icon)
    "photos": circle_icon("#FFFFFF", '''
      <rect x="28" y="34" width="72" height="60" rx="12" fill="#DCEBFF"/>
      <circle cx="80" cy="50" r="7" fill="#60A5FA"/>
      <path d="M28 84 L52 56 L69 75 L79 65 L100 88 L100 84 C100 90, 95 94, 88 94 L40 94 C33 94, 28 90, 28 84 Z" fill="#1D74F5"/>
      <path d="M58 94 L79 67 L100 88 C99 92, 94 94, 88 94 Z" fill="#124BA8"/>
    '''),

    # 6. Maps — clean mint-teal circle + crisp white geometric pin (matches tablet Cromite/teal tone)
    "maps": circle_icon("#3CC496", '''
      <path d="M64 28 C48 28, 36 40, 36 55 C36 74, 64 100, 64 100 C64 100, 92 74, 92 55 C92 40, 80 28, 64 28 Z" fill="#FFFFFF"/>
      <circle cx="64" cy="54" r="11" fill="#3CC496"/>
    '''),

    # 7. Media — pure crisp white circle + clean vibrant pink music note (matches tablet Music icon)
    "media": circle_icon("#FFFFFF", '''
      <path d="M52 82 L52 40 L90 33 L90 75" fill="none" stroke="#EC4899" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="43" cy="83" r="12" fill="#EC4899"/>
      <circle cx="81" cy="76" r="12" fill="#EC4899"/>
    '''),

    # 8. Settings — pure crisp white circle + clean Material sky-blue gear (matches tablet Settings icon)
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

    # 9. Updates — clean Material cobalt-blue circle + crisp white download mark
    "updates": circle_icon("#1D6CE0", '''
      <path d="M64 34 L64 76" stroke="#FFFFFF" stroke-width="9.5" stroke-linecap="round"/>
      <path d="M46 60 L64 78 L82 60" fill="none" stroke="#FFFFFF" stroke-width="9.5" stroke-linecap="round" stroke-linejoin="round"/>
      <line x1="42" y1="92" x2="86" y2="92" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round"/>
    '''),

    # 10. Editor — clean crimson-red circle + crisp white code brackets (balances palette like NewPipe)
    "editor": circle_icon("#C82323", '''
      <path d="M49 46 L31 64 L49 82" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
      <path d="M79 46 L97 64 L79 82" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
      <line x1="68" y1="41" x2="60" y2="87" stroke="#FFFFFF" stroke-width="8" stroke-linecap="round"/>
    '''),
}

for name, svg in ICONS.items():
    svg_path = f"{OUT_SVG}/{name}.svg"
    png_path = f"{OUT_PNG}/{name}.png"
    with open(svg_path, "w") as f:
        f.write(svg)
    subprocess.run(
        ["magick", "-background", "none", "-density", "288", svg_path, "-resize", "192x192", png_path],
        check=True
    )

APP_MAP = {
    "omamobile-agent.desktop": ("AI Agent", f"{OUT_PNG}/ai-agent.png"),
    "omacam.desktop": ("Camera", f"{OUT_PNG}/camera.png"),
    "org.gnome.Nautilus.desktop": ("Files", f"{OUT_PNG}/files.png"),
    "foot.desktop": ("Terminal", f"{OUT_PNG}/terminal.png"),
    "org.gnome.Loupe.desktop": ("Gallery", f"{OUT_PNG}/photos.png"),
    "org.gnome.Maps.desktop": ("Maps", f"{OUT_PNG}/maps.png"),
    "mpv.desktop": ("Music", f"{OUT_PNG}/media.png"),
    "org.omamobile.Settings.desktop": ("Settings", f"{OUT_PNG}/settings.png"),
    "omamobile-update.desktop": ("Updates", f"{OUT_PNG}/updates.png"),
    "vim.desktop": ("Editor", f"{OUT_PNG}/editor.png"),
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
    out = []
    in_main = False
    replaced_icon = False
    replaced_name = False
    for line in lines:
        if line.startswith("["):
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
    if not replaced_icon:
        out.append(f"Icon={icon_path}")
    if not replaced_name:
        out.append(f"Name={clean_name}")
    with open(f"{USER_APPS}/{desktop}", "w") as f:
        f.write("\n".join(out) + "\n")

print(f"[icons] Generated {len(ICONS)} pure-circular flat/two-tone Material icons!")
