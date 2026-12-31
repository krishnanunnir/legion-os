FROM omamobile-alarm-base:latest

# SANDBOX-ONLY DOCKER IMAGE FOR LOCAL MAC DEV LOOP (NOT FOR REAL TABLET FLASHING).
# Real TB320FC tablets use signed pacman repos, user-chosen PIN/password, and device/asphalt/install-system.sh.
RUN cat >/etc/pacman.conf <<'EOF'
[options]
HoldPkg = pacman glibc
Architecture = aarch64
ParallelDownloads = 5
DisableSandbox
SigLevel = Never

[omamobile]
Server = https://pkgs.omamobile.org/stable/$arch

[omarchy]
Server = https://pkgs.omarchy.org/stable/$arch

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[alarm]
Include = /etc/pacman.d/mirrorlist

[aur]
Include = /etc/pacman.d/mirrorlist
EOF

# Strip unused kernel & hardware firmware before upgrading so base layer stays fast and cached
RUN REMOVE_PKGS=$(pacman -Qq | grep -E '^(linux-aarch64(-headers)?|linux-firmware.*)$' || true) && \
    if [ -n "$REMOVE_PKGS" ]; then pacman -Rdd --noconfirm $REMOVE_PKGS; fi && \
    userdel -r alarm 2>/dev/null || true && \
    pacman -Syu --noconfirm

# Generate en_US.UTF-8 locale to eliminate Qt/Python/GTK C-locale warnings
RUN sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen && \
    locale-gen && \
    echo 'LANG=en_US.UTF-8' >/etc/locale.conf
ENV LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

# Install Omamobile + Omarchy + Hyprland + WayVNC + core daily tablet apps & fonts
RUN pacman -S --noconfirm --needed \
      sudo dbus polkit \
      extra/mesa extra/vulkan-swrast \
      extra/hyprland hyprsunset omarchy omarchy-settings \
      omamobile-omarchy omamobile-shell omamobile-apps omamobile-mirror \
      wayvnc grim slurp foot squeekboard wtype wl-clipboard libnotify socat playerctl jq python rsync \
      chromium mpv mpv-mpris evince gnome-text-editor gnome-calculator gnome-clocks \
      adwaita-fonts ttf-jetbrains-mono-nerd-basic ttf-liberation noto-fonts noto-fonts-emoji noto-fonts-cjk \
      bluez-utils xdg-utils which procps-ng

# Sandbox-only local dev user (never deploy oma:oma or NOPASSWD to real hardware!)
RUN useradd -u 1000 -m -G wheel,video,input,audio -s /bin/bash oma && \
    echo 'oma:oma' | chpasswd && \
    echo 'oma ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/oma && \
    chmod 440 /etc/sudoers.d/oma && \
    mkdir -p /run/user/1000 && chown oma:oma /run/user/1000 && chmod 700 /run/user/1000

# Headless virtual display + Wayland compositor (Niri on Xvfb) + VNC + ImageMagick + Qt WebP support
RUN pacman -S --noconfirm --needed niri xorg-server-xvfb x11vnc imagemagick qt6-imageformats xdotool && \
    rm -f /etc/machine-id /var/lib/dbus/machine-id && \
    mkdir -p /var/lib/dbus && \
    pacman -Scc --noconfirm

COPY start-session.sh /usr/local/bin/start-session.sh
RUN chmod +x /usr/local/bin/start-session.sh

USER oma
WORKDIR /home/oma
EXPOSE 5900
CMD ["/usr/local/bin/start-session.sh"]
