#!/usr/bin/env python3
"""Focus Class Fetcher (KDE) helper.

Owns org.razer.FocusClassFetcher on the session bus. The KWin script
calls UpdateFocusClass(class) on every focus change. The helper writes
the class to $XDG_RUNTIME_DIR/focusClassFetcher/focusClassFetcher-pipe
as a plain string with no trailing newline, only when it changes, via
temp-file + atomic rename. This is the same pipe the GNOME Focus Class
Fetcher writes, so the Razer_Mouse_Linux daemon needs no changes.

The pipe is a regular file, not a FIFO. The daemon watches the
directory with inotify for IN_CLOSE_WRITE and IN_MOVED_TO, so the
atomic rename is what wakes it up.
"""

import os
import sys

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

SERVICE = "org.razer.FocusClassFetcher"
PATH = "/org/razer/FocusClassFetcher"
INTERFACE = "org.razer.FocusClassFetcher"


def signal_dir():
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if runtime:
        return os.path.join(runtime, "focusClassFetcher")
    return os.path.join("/run/user", str(os.getuid()), "focusClassFetcher")


def signal_path():
    return os.path.join(signal_dir(), "focusClassFetcher-pipe")


def write_pipe(cls):
    """Write cls to the pipe file, no trailing newline, via temp-file +
    atomic rename (the daemon watches for IN_MOVED_TO). Only call when
    the class actually changed. No fsync: the pipe lives on tmpfs
    ($XDG_RUNTIME_DIR), where fsync is a no-op, and the original
    GLib.file_set_contents does not fsync either."""
    path = signal_path()
    tmp_path = path + ".tmp"
    try:
        with open(tmp_path, "w", encoding="utf-8") as f:
            f.write(cls)
    except FileNotFoundError:
        # Runtime dir was removed while running; recreate and retry once.
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(tmp_path, "w", encoding="utf-8") as f:
            f.write(cls)
    os.replace(tmp_path, path)


class FocusClassFetcher(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, PATH)
        # Start as '' (like the original): an initial empty class is
        # not a change, so no pipe write happens until a real class
        # appears.
        self._last_class = ""
        os.makedirs(signal_dir(), exist_ok=True)

    @dbus.service.method(INTERFACE, in_signature="s", out_signature="")
    def UpdateFocusClass(self, window_class):
        cls = window_class if window_class is not None else ""
        if cls == self._last_class:
            return
        self._last_class = cls
        write_pipe(cls)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    try:
        bus = dbus.SessionBus()
    except dbus.DBusException as e:
        print("FocusClassFetcher: no session bus: %s" % e, file=sys.stderr)
        return 1
    try:
        # KEEP the BusName object alive: if it is garbage-collected,
        # the name is released and the service vanishes from the bus
        # even though the process is still running.
        bus_name = dbus.service.BusName(SERVICE, bus)
    except dbus.DBusException as e:
        print("FocusClassFetcher: cannot own %s: %s" % (SERVICE, e),
              file=sys.stderr)
        return 1
    # KEEP the object alive too, so the method stays exported.
    fetcher = FocusClassFetcher(bus)
    print("FocusClassFetcher: owning %s, writing to %s" %
          (SERVICE, signal_path()), file=sys.stderr, flush=True)
    loop = GLib.MainLoop()
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    # Keep references alive until the loop exits.
    _keep = (bus_name, fetcher)
    return 0


if __name__ == "__main__":
    sys.exit(main())
