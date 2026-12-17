# GNOME desktop for GitHub Codespaces (Ubuntu 24.04, X11 over TigerVNC).
# Codespaces containers have no systemd, so start-desktop runs GNOME without it.
FROM mcr.microsoft.com/devcontainers/base:noble

ARG FRP_VERSION=0.72.0
ENV DEBIAN_FRONTEND=noninteractive

# Skip docs and man pages: smaller image, faster build.
RUN printf '%s\n' 'path-exclude /usr/share/doc/*' 'path-exclude /usr/share/man/*' \
        'path-exclude /usr/share/info/*' > /etc/dpkg/dpkg.cfg.d/01-nodoc \
 && printf 'Acquire::Retries "5";\nAcquire::http::Timeout "20";\n' > /etc/apt/apt.conf.d/99-retries

RUN apt-get update \
 && apt-get install -y --no-install-recommends software-properties-common gpg-agent \
 && add-apt-repository -y ppa:xtradeb/apps \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      gnome-session gnome-shell ubuntu-session gnome-settings-daemon \
      gnome-control-center gnome-terminal nautilus gnome-text-editor \
      eog file-roller gnome-tweaks gnome-system-monitor \
      gnome-shell-extension-ubuntu-dock gnome-shell-extension-appindicator \
      yaru-theme-gnome-shell yaru-theme-gtk yaru-theme-icon fonts-ubuntu \
      libgl1-mesa-dri xdg-desktop-portal-gnome dconf-cli \
      dbus dbus-x11 at-spi2-core x11-xserver-utils xclip \
      tigervnc-standalone-server tigervnc-tools \
      chromium fonts-noto-color-emoji \
      curl wget unzip htop \
 && apt-get clean && rm -rf /var/lib/apt/lists/*

# frp client: connects out to the Azure relay, same as the Actions workflows.
RUN curl -fsSL -o /tmp/frp.tgz \
      "https://github.com/fatedier/frp/releases/download/v${FRP_VERSION}/frp_${FRP_VERSION}_linux_amd64.tar.gz" \
 && tar -xzf /tmp/frp.tgz -C /tmp \
 && install -m 755 "/tmp/frp_${FRP_VERSION}_linux_amd64/frpc" /usr/local/bin/frpc \
 && rm -rf /tmp/frp*

# GNOME session without the parts that need logind/upower (power, rfkill, etc.).
RUN printf '%s\n' '[GNOME Session]' 'Name=Ubuntu (VNC)' \
      'RequiredComponents=org.gnome.Shell;org.gnome.SettingsDaemon.A11ySettings;org.gnome.SettingsDaemon.Color;org.gnome.SettingsDaemon.Datetime;org.gnome.SettingsDaemon.Housekeeping;org.gnome.SettingsDaemon.Keyboard;org.gnome.SettingsDaemon.MediaKeys;org.gnome.SettingsDaemon.Sound;org.gnome.SettingsDaemon.XSettings;' \
      > /usr/share/gnome-session/sessions/vnc.session

# Defaults: no lock screen, no blanking, dark Yaru theme.
RUN mkdir -p /etc/dconf/profile /etc/dconf/db/local.d \
 && printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user \
 && printf '%s\n' \
      '[org/gnome/desktop/screensaver]' 'lock-enabled=false' 'idle-activation-enabled=false' '' \
      '[org/gnome/desktop/session]' 'idle-delay=uint32 0' '' \
      '[org/gnome/desktop/lockdown]' 'disable-lock-screen=true' 'disable-log-out=true' '' \
      '[org/gnome/desktop/interface]' "color-scheme='prefer-dark'" "gtk-theme='Yaru-dark'" "icon-theme='Yaru'" '' \
      '[org/gnome/shell]' "favorite-apps=['chromium.desktop', 'org.gnome.Nautilus.desktop', 'org.gnome.Terminal.desktop', 'org.gnome.TextEditor.desktop', 'gnome-control-center.desktop']" \
      > /etc/dconf/db/local.d/00-vnc \
 && dconf update

# Chromium in a container: no user-namespace sandbox, no GPU. SwiftShader
# flags let WebGL sites (browser games) render on the CPU.
RUN mkdir -p /etc/chromium.d \
 && echo 'export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --no-sandbox --enable-unsafe-swiftshader --ignore-gpu-blocklist"' \
      > /etc/chromium.d/codespace

COPY start-desktop.sh /usr/local/bin/start-desktop
RUN chmod 755 /usr/local/bin/start-desktop
