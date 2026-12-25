"""A bar that shows a long step is still going on. It moves by what is finished, and in between by how long that usually takes.

    with Bar("Characters", total=30, seconds=20, at_once=4) as bar:
        bar.done("Gator Gus")       one more is finished; this prints it above the bar

In a window it is redrawn twice a second. In a log file there is one line a minute instead.
It also looks at the folder the tools work in, and says so when nothing has changed there for a long time.
"""
import ctypes
import math
import os
import shutil
import sys
import threading
import time

QUIET_AFTER = 600  # seconds without a change in the work folder before the bar says so
SPIN = "|/-\\"


def clock(seconds):
    return f"{int(seconds) // 60}:{int(seconds) % 60:02d}"


def newest(folder):
    """When something in FOLDER changed last."""
    last = 0
    for at, _, files in os.walk(folder):
        for path in (at, *(os.path.join(at, f) for f in files)):
            try:
                last = max(last, os.stat(path).st_mtime)
            except OSError:
                pass  # gone already
    return last


class Bar:
    def __init__(self, what, total=1, seconds=60, at_once=1, work=None):
        self.what, self.total, self.at_once, self.work = what, total, max(1, at_once), work
        self.usual = max(1, seconds * self.at_once)  # one of them, from its start to its end
        self.finished, self.shown, self.width = 0, 0.0, 0
        self.start = self.last = self.changed = time.monotonic()
        self.seen, self.lock, self.stop = 0, threading.Lock(), threading.Event()
        self.window = sys.stdout.isatty()
        self.mode = None

    def __enter__(self):
        self.no_select(True)
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()
        return self

    def __exit__(self, kind, *_):
        self.stop.set()
        self.thread.join()
        self.no_select(False)
        with self.lock:
            self.wipe()
            if kind is None:
                print(f"  {self.what}: took {clock(time.monotonic() - self.start)}", flush=True)

    def done(self, text):
        with self.lock:
            self.finished += 1
            self.last = self.changed = time.monotonic()
            self.wipe()
            print(f"  {self.finished}/{self.total}  {text}", flush=True)
            self.draw(0)

    # ---------- inside ----------

    def part(self):
        """How much is done, from 0 to 1. What is being made counts for up to 95 percent of itself."""
        x = (time.monotonic() - self.last) / self.usual
        going = 0.8 * x if x < 1 else 0.8 + 0.15 * (1 - math.exp(1 - x))
        at_work = min(self.at_once, self.total - self.finished)
        self.shown = max(self.shown, min(1, (self.finished + going * at_work) / max(1, self.total)))
        return self.shown

    def run(self):
        n, spoke = 0, time.monotonic()
        while not self.stop.wait(0.5):
            n += 1
            now = time.monotonic()
            if self.work and n % 20 == 0:
                last = newest(self.work)
                if last != self.seen:
                    self.seen, self.changed = last, now
            with self.lock:
                if self.window:
                    self.draw(n)
                elif now - spoke >= 60:
                    spoke = now
                    print(f"  still working: {self.label()}, {clock(now - self.start)}", flush=True)

    def label(self):
        return f"{self.what} {self.finished} of {self.total}" if self.total > 1 else self.what

    def draw(self, n):
        if not self.window:
            return
        part, now = self.part(), time.monotonic()
        full = int(part * 24)
        text = f"  {SPIN[n % 4]} [{'#' * full}{'.' * (24 - full)}] {int(part * 100):3d}%  {self.label()}  {clock(now - self.start)}"
        if self.work and now - self.changed > QUIET_AFTER:
            text += f"  (nothing new for {int(now - self.changed) // 60} minutes)"
        text = text[:max(20, shutil.get_terminal_size().columns - 1)]
        sys.stdout.write("\r" + text.ljust(self.width))
        sys.stdout.flush()
        self.width = len(text)

    def wipe(self):
        if self.window and self.width:
            sys.stdout.write("\r" + " " * self.width + "\r")
            self.width = 0

    def no_select(self, on):
        """A click in a console window selects text and stops the program until a key is pressed. Not while this is running."""
        if os.name != "nt" or not self.window:
            return
        try:
            kernel = ctypes.WinDLL("kernel32")
            kernel.GetStdHandle.restype = ctypes.c_void_p
            handle, mode = ctypes.c_void_p(kernel.GetStdHandle(-10)), ctypes.c_uint32()
            if on and kernel.GetConsoleMode(handle, ctypes.byref(mode)):
                self.mode = mode.value
                kernel.SetConsoleMode(handle, (self.mode & ~0x40) | 0x80)
            elif not on and self.mode is not None:
                kernel.SetConsoleMode(handle, self.mode | 0x80)
        except (OSError, AttributeError):
            pass  # only a convenience
