#!/bin/sh
# Install the Focus Class Fetcher (KDE).
# KWin script + D-Bus helper, a 1:1 replacement for the GNOME Focus Class
# Fetcher: it writes the focused window's class to the same pipe file the
# Razer_Mouse_Linux daemon watches, so the daemon needs no changes.
# The fetcher itself installs into the user's home (no sudo). Its system
# dependencies (python-dbus, python-gobject, qdbus6) are installed with the
# distro's package manager when missing; that step needs sudo.
# Supported: Arch, CachyOS, SteamOS (pacman), Fedora (dnf).
#
# Run as your normal user, NOT with sudo: everything goes into $HOME, and
# the helper must run as you so it can reach your session bus and KWin.
set -eu

SCRIPT_ID="focus-class-fetcher-kde"
DBUS_SERVICE="org.razer.FocusClassFetcher"
DBUS_PATH="/org/razer/FocusClassFetcher"
HERE="$(cd "$(dirname "$0")" && pwd)"

die() { printf "\033[0;31m%s\033[0m\n" "$1" >&2; exit 1; }
warn() { printf "\033[0;33m%s\033[0m\n" "$1"; }

# --- distro detection ---
# Sets DISTRO to one of: fedora, steamos, arch, unknown.
# "arch" covers Arch, CachyOS, and other Arch derivatives.
detect_distro() {
    DISTRO="unknown"
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        case "${ID:-}" in
            fedora) DISTRO="fedora" ;;
            steamos) DISTRO="steamos" ;;
            arch|cachyos) DISTRO="arch" ;;
            *)
                case " ${ID_LIKE:-} " in
                    *" arch "*|*" archlinux "*)
                        DISTRO="arch"
                        ;;
                esac
                ;;
        esac
    fi
}

# --- dependencies ---
# Install python-dbus + python-gobject (+ qdbus) when missing.
# Note: the Qt6 D-Bus tool is named qdbus6 on Arch/CachyOS/SteamOS but
# qdbus-qt6 on Fedora. Check for either; the Python modules can already be
# present (Fedora KDE ships them) while the tool is not, so checking only
# the modules would silently skip installing it.
install_deps() {
    local need_install=0
    python3 -c "import dbus, gi" 2>/dev/null || need_install=1
    command -v qdbus6 >/dev/null 2>&1 || command -v qdbus-qt6 >/dev/null 2>&1 || need_install=1
    [ "$need_install" = 0 ] && return 0

    case "$DISTRO" in
        fedora)
            printf "Installing dependencies (sudo dnf)...\n"
            sudo dnf install -y python3-dbus python3-gobject qt6-qttools \
                || die "Could not install dependencies. Try by hand: sudo dnf install python3-dbus python3-gobject qt6-qttools"
            ;;
        steamos)
            warn "SteamOS: making the root filesystem writable so pacman can install."
            warn "Pacman packages do not survive a SteamOS update; the fetcher itself lives in your home and does survive."
            command -v steamos-readonly >/dev/null 2>&1 \
                || die "steamos-readonly not found; are you on SteamOS?"
            sudo steamos-readonly disable \
                || die "Could not disable SteamOS read-only mode."
            # SteamOS ships with no pacman keyring; without this, pacman
            # cannot verify signatures and -S fails. Initialise it once.
            sudo pacman-key --init \
                || die "Could not initialise the pacman keyring."
            sudo pacman-key --populate archlinux holo \
                || die "Could not populate the pacman keyring."
            printf "Installing dependencies (sudo pacman)...\n"
            sudo pacman -S --needed --noconfirm python-dbus python-gobject qt6-tools \
                || die "Could not install dependencies. Try by hand: sudo pacman -S python-dbus python-gobject qt6-tools"
            ;;
        arch)
            printf "Installing dependencies (sudo pacman)...\n"
            sudo pacman -S --needed --noconfirm python-dbus python-gobject qt6-tools \
                || die "Could not install dependencies. Try by hand: sudo pacman -S python-dbus python-gobject qt6-tools"
            ;;
        *)
            die "python-dbus and python-gobject are required, plus qdbus (qdbus6 or qdbus-qt6). Install them with your package manager (python-dbus, python-gobject, and qdbus/qt6-tools)."
            ;;
    esac

    python3 -c "import dbus, gi" 2>/dev/null \
        || die "python-dbus / python-gobject still missing after install."
    command -v qdbus6 >/dev/null 2>&1 || command -v qdbus-qt6 >/dev/null 2>&1 \
        || warn "qdbus (qdbus6 / qdbus-qt6) still missing after install; KWin will not be asked to reload (log out and back in instead)."
}

# Refuse to run as root: $HOME would be /root and the helper would run as
# root, so it could never reach the user's session bus or KWin.
if [ "$(id -u)" = 0 ]; then
    die "Do not run install.sh with sudo or as root. Run it as your normal user: bash install.sh"
fi

command -v python3 >/dev/null 2>&1 || die "python3 is required."
detect_distro
install_deps

# --- D-Bus helper + user service ---
# Installed and started FIRST, before KWin is asked to reload. The KWin
# script sends the focused class once as soon as it loads; if the helper
# is not running yet, that first send goes nowhere and the pipe stays
# empty until the next focus change.
printf "Installing D-Bus helper...\n"
mkdir -p "$HOME/.local/bin"
cp "$HERE/focus-class-fetcher-kde.py" "$HOME/.local/bin/focus-class-fetcher-kde"
chmod 755 "$HOME/.local/bin/focus-class-fetcher-kde"

printf "Installing user service...\n"
mkdir -p "$HOME/.config/systemd/user"
cp "$HERE/focus-class-fetcher-kde.service" "$HOME/.config/systemd/user/focus-class-fetcher-kde.service"
systemctl --user daemon-reload
systemctl --user enable --now focus-class-fetcher-kde.service
# enable --now does not restart an already-running service, so a reinstall
# could leave the old helper running. Restart to always run the new code.
systemctl --user restart focus-class-fetcher-kde.service

# --- KWin script ---
printf "Installing KWin script...\n"
SCRIPT_DIR="$HOME/.local/share/kwin/scripts/$SCRIPT_ID"
mkdir -p "$SCRIPT_DIR/contents/code"
cp "$HERE/kwin-script/metadata.json" "$SCRIPT_DIR/metadata.json"
cp "$HERE/kwin-script/contents/code/main.js" "$SCRIPT_DIR/contents/code/main.js"
printf "KWin script installed to %s\n" "$SCRIPT_DIR"

if command -v kwriteconfig6 >/dev/null 2>&1; then
    kwriteconfig6 --file kwinrc --group Plugins --key "${SCRIPT_ID}Enabled" true
    printf "KWin script enabled in kwinrc.\n"
else
    warn "kwriteconfig6 not found. Enable the script by hand in System Settings > Window Management > KWin Scripts."
fi

if command -v qdbus6 >/dev/null 2>&1; then
    qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || warn "Could not ask KWin to reconfigure (is Plasma running?). Log out and back in."
elif command -v qdbus-qt6 >/dev/null 2>&1; then
    qdbus-qt6 org.kde.KWin /KWin reconfigure 2>/dev/null || warn "Could not ask KWin to reconfigure (is Plasma running?). Log out and back in."
else
    warn "qdbus (qdbus6 / qdbus-qt6) not found. Log out and back in so KWin loads the script."
fi

# --- self-test ---
# Give the helper a moment to start, then prove the whole chain works:
# service running -> D-Bus method reachable -> pipe written. If any link
# fails, say so plainly instead of printing "installed" and leaving the
# user to discover an empty pipe.
printf "\nSelf-test...\n"
sleep 2
if systemctl --user is-active --quiet focus-class-fetcher-kde.service; then
    printf "  service: running\n"
else
    printf "  service: NOT running\n"
    warn "The helper service is not running. Check: systemctl --user status focus-class-fetcher-kde.service"
fi
QDBUS=""
if command -v qdbus6 >/dev/null 2>&1; then
    QDBUS="qdbus6"
elif command -v qdbus-qt6 >/dev/null 2>&1; then
    QDBUS="qdbus-qt6"
fi
DBUS_OK=0
if [ -n "$QDBUS" ]; then
    # The installer may run in a terminal (e.g. SSH) whose session bus is
    # not the user's systemd bus, where the helper lives. Force qdbus onto
    # the systemd user bus so it can see the helper.
    export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
    printf "  methods on %s:\n" "$DBUS_SERVICE"
    METHODS="$("$QDBUS" "$DBUS_SERVICE" "$DBUS_PATH" 2>&1)"
    printf "%s\n" "$METHODS" | sed 's/^/    /' | head -20
    # Introspection alone proves the helper is reachable; no need to
    # call UpdateFocusClass with a fake class (that would leave a bogus
    # "__selftest__" value in the pipe for the daemon to read).
    if printf "%s\n" "$METHODS" | grep -q "UpdateFocusClass"; then
        printf "  D-Bus: UpdateFocusClass reachable\n"
        DBUS_OK=1
    else
        printf "  D-Bus: UpdateFocusClass NOT reachable\n"
    fi
else
    warn "No qdbus tool, skipping D-Bus self-test."
fi
PIPE="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/focusClassFetcher/focusClassFetcher-pipe"
if [ -f "$PIPE" ]; then
    printf "  pipe: %s (contents: %s)\n" "$PIPE" "$(cat "$PIPE")"
else
    printf "  pipe: missing (focus a window; the KWin script sends on every focus change)\n"
fi
if [ "$DBUS_OK" = 0 ]; then
    printf "  helper log (last 15 lines):\n"
    journalctl --user -u focus-class-fetcher-kde.service --no-pager -n 15 2>&1 | sed 's/^/    /'
    warn "The helper did not answer the D-Bus call. The log above should say why."
fi

printf "\n\033[0;32mFocus Class Fetcher (KDE) installed.\033[0m\n"
printf "Verify it:\n"
printf "  systemctl --user status focus-class-fetcher-kde.service\n"
printf "  cat \"\$XDG_RUNTIME_DIR/focusClassFetcher/focusClassFetcher-pipe\"\n"
printf "Focus a window and the pipe should hold its class (e.g. firefox).\n"
printf "Log out and back in if the KWin script does not pick up yet.\n"
