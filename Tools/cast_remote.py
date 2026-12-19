"""One paired receiver. Parent and child communicate over private pipes only."""
import os
import queue
import secrets
import sys
import threading
import time
from pathlib import Path
from uuid import UUID

if sys.platform == "win32":
    ROOT = Path(os.environ["LOCALAPPDATA"]) / "Triki Dial" / "Cast"
else:
    ROOT = Path.home() / "Library/Application Support/Triki Dial/Cast"
PAIR = ROOT / "receiver.uuid"
LIVE = {"PLAYING", "PAUSED", "BUFFERING"}
MEDIA = "urn:x-cast:com.google.cast.media"


def setup(name):
    """Explicit opt-in. The desktop client never runs pip."""
    import subprocess
    import venv
    env = ROOT / "cast-env"
    python = env / ("Scripts/python.exe" if os.name == "nt" else "bin/python3")
    if not python.is_file():
        venv.create(env, with_pip=True)
    subprocess.run([python, "-I", "-m", "pip", "install", "PyChromecast==14.1.1"], check=True)
    subprocess.run([python, "-I", __file__, "--pair", name], check=True)


def pair(name):
    import pychromecast
    devices, browser = pychromecast.get_listed_chromecasts(friendly_names=[name], discovery_timeout=8)
    try:
        if len(devices) != 1 or devices[0].cast_type != "cast":
            raise SystemExit("TV not found. Check the name in Chrome's Cast menu.")
        PAIR.write_text(str(devices[0].uuid), encoding="ascii")
        print("Paired. Restart Triki Dial.")
    finally:
        browser.stop_discovery()


def active(cast):
    state = cast.status
    media = cast.media_controller.status
    if (not cast.socket_client.is_connected or not state or not state.session_id
            or MEDIA not in state.namespaces or media.player_state not in LIVE
            or media.media_session_id is None):
        return None
    return state.session_id, media.media_session_id


def apply(cast, op):
    m = cast.media_controller
    if op == "toggle":
        if m.status.player_is_paused:
            m.play(timeout=3)
            return "TV · Play"
        m.pause(timeout=3)
        return "TV · Pause"
    if op in ("next", "previous"):
        if op == "next" and m.status.supports_queue_next:
            m.queue_next(timeout=3)
            return "TV · Next"
        if op == "previous" and m.status.supports_queue_prev:
            m.queue_prev(timeout=3)
            return "TV · Previous"
        return "TV · No " + op + " item"
    if op.isdecimal() and 0 <= int(op) <= 100:
        if cast.status.volume_control_type == "fixed":
            return "TV · Volume is fixed"
        cast.set_volume(int(op) / 100, timeout=3)
        return None
    return "TV · Unsupported action"


class Commands:
    """Coalesce queued turns without dropping a playback button in between."""
    def __init__(self):
        self.items = queue.Queue(maxsize=32)
        self.closed = threading.Event()
        self.pending = None

    def read(self):
        try:
            for raw in sys.stdin:
                parts = raw.split()
                if len(parts) == 2:
                    self.items.put((*parts, time.monotonic()))
        finally:
            self.closed.set()

    def get(self):
        item, self.pending = self.pending, None
        if not item:
            item = self.items.get(timeout=.1)
        while item[1].isdecimal():
            try:
                other = self.items.get_nowait()
            except queue.Empty:
                break
            if other[0] != item[0] or not other[1].isdecimal():
                self.pending = other
                break
            item = other
        return item


class Session:
    def __init__(self):
        self.identity = self.key = None
        self.last = ""
        self.heartbeat = 0

    def report(self, cast):
        identity = active(cast)
        if identity != self.identity:
            self.identity = identity
            self.key = secrets.token_hex(8) if identity else None
        line = "local"
        if identity:
            level = round(cast.status.volume_level * 100)
            line = f"cast {self.key} {level}"
        if self.last != line or time.monotonic() - self.heartbeat > 2:
            print(line, flush=True)
            self.last, self.heartbeat = line, time.monotonic()

    def dispatch(self, cast, item):
        key, op, timestamp = item
        if (time.monotonic() - timestamp > 2 or not self.key or self.key != key
                or self.identity != active(cast)):
            return "TV · Session changed"
        return apply(cast, op)


def serve(cast, commands):
    cast.wait(timeout=6)
    session = Session()
    next_refresh = 0
    while not commands.closed.is_set() and cast.socket_client.is_connected:
        if time.monotonic() >= next_refresh:
            if cast.status and MEDIA in cast.status.namespaces:
                cast.media_controller.update_status()
            next_refresh = time.monotonic() + 6
        session.report(cast)
        try:
            item = commands.get()
        except queue.Empty:
            continue
        try:
            reply = session.dispatch(cast, item)
        except Exception:
            reply = "TV · No response"
        if reply:
            print("notice", reply, flush=True)


def worker():
    import pychromecast
    receiver = UUID(PAIR.read_text(encoding="ascii").strip())
    commands = Commands()
    threading.Thread(target=commands.read, daemon=True).start()
    while not commands.closed.is_set():
        browser, casts = None, []
        try:
            casts, browser = pychromecast.get_listed_chromecasts(
                uuids=[receiver], discovery_timeout=5, tries=1, timeout=4)
            if casts and not commands.closed.is_set():
                serve(casts[0], commands)
        except Exception:
            pass  # A sleeping receiver is normal. Drop the old session before reconnecting.
        finally:
            print("local", flush=True)
            for device in casts:
                device.disconnect(timeout=1)
            if browser:
                browser.stop_discovery()
        commands.closed.wait(4)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--setup":
        setup(sys.argv[2])
    elif len(sys.argv) == 3 and sys.argv[1] == "--pair":
        pair(sys.argv[2])
    elif sys.argv[1:] == ["--worker"]:
        sys.stdout.reconfigure(encoding="utf-8")
        worker()
    else:
        raise SystemExit('Use --setup "TV name"')
