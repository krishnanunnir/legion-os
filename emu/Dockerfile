FROM omamobile-alarm-base:latest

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
RUN pacman -Rdd --noconfirm linux-aarch64 linux-aarch64-headers linux-firmware linux-firmware-whence \
      $(pacman -Qq | grep '^linux-firmware' || true) 2>/dev/null || true && \
    userdel -r alarm 2>/dev/null || true && \
    pacman -Syu --noconfirm

# Install Omamobile + Omarchy + Hyprland + WayVNC stack
RUN pacman -S --noconfirm --needed \
      sudo dbus polkit \
      extra/mesa extra/vulkan-swrast \
      extra/hyprland omarchy omarchy-settings \
      omamobile-omarchy omamobile-shell omamobile-apps omamobile-mirror \
      wayvnc grim slurp foot squeekboard wtype jq python \
      ttf-jetbrains-mono-nerd noto-fonts noto-fonts-emoji \
      xdg-utils which procps-ng

RUN useradd -m -G wheel,video,input,audio -s /bin/bash oma && \
    echo 'oma:oma' | chpasswd && \
    echo 'oma ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/oma && \
    chmod 440 /etc/sudoers.d/oma && \
    mkdir -p /run/user/1000 && chown oma:oma /run/user/1000 && chmod 700 /run/user/1000

# Headless virtual display + Wayland compositor (Niri on Xvfb) + VNC + ImageMagick + Qt WebP support
RUN pacman -S --noconfirm --needed niri xorg-server-xvfb x11vnc imagemagick qt6-imageformats xdotool && \
    dbus-uuidgen >/etc/machine-id && \
    mkdir -p /var/lib/dbus && ln -sf /etc/machine-id /var/lib/dbus/machine-id

COPY start-session.sh /usr/local/bin/start-session.sh
RUN chmod +x /usr/local/bin/start-session.sh

USER oma
WORKDIR /home/oma
EXPOSE 5900
CMD ["/usr/local/bin/start-session.sh"]
