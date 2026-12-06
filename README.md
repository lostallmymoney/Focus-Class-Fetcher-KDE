# Focus Class Fetcher (KDE)

A 1:1 replacement for the GNOME [Focus Class Fetcher](https://github.com/lostallmymoney/focus-class-fetcher), for KDE Plasma (Wayland).

It writes the focused window's class to the same pipe file the Razer_Mouse_Linux daemon watches, so the daemon needs no changes. Auto profiles (`configWindow=` / `configWindowExpr=`) work on KDE exactly like on GNOME.

## How it works

A KWin script listens for focus changes and sends the active window's class to a small Python helper over D-Bus. The helper writes it to:

```
$XDG_RUNTIME_DIR/focusClassFetcher/focusClassFetcher-pipe
```

as a plain string with no trailing newline, only when it changes, via temp-file + atomic rename. Empty when no window is focused. The daemon watches that file with inotify and switches profiles from its contents.

A KWin script cannot write a file, spawn a process, or open a socket, so the helper is mandatory. The script only calls D-Bus; the helper does the writing.

## Requirements

- KDE Plasma 6 (Wayland)
- `python-dbus` and `python-gobject`
- `qt6-tools` / `qt6-qttools` (for `kwriteconfig6` and `qdbus6` / `qdbus-qt6`)

`install.sh` installs the missing dependencies for you with the distro's
package manager (sudo). Supported distros:

| Distro | Package manager | Packages |
|---|---|---|
| Arch, CachyOS | pacman | `python-dbus python-gobject qt6-tools` |
| Fedora | dnf | `python3-dbus python3-gobject qt6-qttools` |
| SteamOS | pacman | `python-dbus python-gobject qt6-tools` |

Note: the Qt6 D-Bus tool is `qdbus6` on Arch/CachyOS/SteamOS but
`qdbus-qt6` on Fedora. The installer accepts either.

On SteamOS (3.7.8 or newer, which ships Plasma 6; older versions are not
supported), `install.sh` first runs `steamos-readonly disable` so pacman can
write, then initialises the pacman keyring (`pacman-key --init` and
`--populate`), since SteamOS ships with none. You need a sudo password set
first (`passwd`) if you do not have one yet. Note that pacman packages do
**not** survive a SteamOS update; the fetcher itself lives in your home and
does survive, so after an update just re-run `install.sh` to restore the
dependencies.

## Install

```sh
sh install.sh
```

The fetcher itself goes into your home (no sudo). If the Python dependencies
are missing, the installer asks sudo to install them for your distro (see
above). Log out and back in if KWin does not pick up the script yet.

## Verify

```sh
systemctl --user status focus-class-fetcher-kde.service
cat "$XDG_RUNTIME_DIR/focusClassFetcher/focusClassFetcher-pipe"
```

Focus a window and the pipe should hold its class, e.g. `firefox`.

## Uninstall

```sh
sh uninstall.sh
```

## Notes

- The class comes from KWin's `resourceClass`. Casing is app-dependent: VS Code reports `Code`, Firefox reports `firefox`, Konsole reports `org.kde.konsole`. Since `configWindow=` is exact and case-sensitive, a profile written for GNOME may need its class name updated for KDE.
- The pipe is a regular file, not a FIFO. Do not delete it by hand; the helper rewrites it on every focus change.
