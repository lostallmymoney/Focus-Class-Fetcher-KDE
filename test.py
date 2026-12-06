#!/usr/bin/env python3
"""Print the focused window class the instant it changes.

Event-driven via inotify (no polling, no extra dependencies: python3 talks to
the inotify syscalls directly through ctypes).
"""
import ctypes
import os
import struct
import sys

SIGNAL_FILE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid()),
    "focusClassFetcher", "focusClassFetcher-pipe")

libc = ctypes.CDLL("libc.so.6", use_errno=True)
IN_CLOSE_WRITE = 0x8
IN_MOVED_TO = 0x80

libc.inotify_init1.argtypes = [ctypes.c_int]
libc.inotify_init1.restype = ctypes.c_int
libc.inotify_add_watch.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32]
libc.inotify_add_watch.restype = ctypes.c_int


def read_class():
    try:
        with open(SIGNAL_FILE, "r") as handle:
            return handle.read()
    except OSError:
        return None


def main():
    base = os.path.basename(SIGNAL_FILE)
    watch_dir = os.path.dirname(SIGNAL_FILE) or "."

    fd = libc.inotify_init1(0)
    if fd < 0:
        raise OSError(ctypes.get_errno(), "inotify_init1 failed")
    if libc.inotify_add_watch(fd, watch_dir.encode(), IN_CLOSE_WRITE | IN_MOVED_TO) < 0:
        raise OSError(ctypes.get_errno(), "inotify_add_watch failed")

    if not os.path.exists(SIGNAL_FILE):
        print(f"waiting for {SIGNAL_FILE} ...")
        print("(install with ./install.sh, log out/in, then focus a window)")
    else:
        print(f"watching {SIGNAL_FILE} - focus windows to see updates; Ctrl-C to stop")

    # Watch the directory, not the file: the extension writes via temp-file + rename, so
    # the file's inode changes on every update and a direct watch would go stale.
    header = struct.Struct("=iIII")  # wd, mask, cookie, name length
    while True:
        data = os.read(fd, 4096)
        offset = 0
        while offset + header.size <= len(data):
            _, mask, _, name_len = header.unpack_from(data, offset)
            name = data[offset + header.size:offset + header.size + name_len]
            name = name.split(b"\0")[0].decode()
            offset += header.size + name_len
            if name == base and mask & (IN_CLOSE_WRITE | IN_MOVED_TO):
                value = read_class()
                if value is not None:
                    print(value, flush=True)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
