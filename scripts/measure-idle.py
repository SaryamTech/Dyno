#!/usr/bin/env python3
"""Measure what a running app costs while nobody uses it.

Usage: measure-idle.py <pid> [seconds]

Counts the processor time of the process, of helpers that are running and of helpers that have
already ended, from the kernel's own counters. Reading them changes nothing.
"""
import ctypes
import subprocess
import sys
import time

FIELDS = [
    "user", "system", "idle_wakeups", "interrupt_wakeups", "pageins", "wired", "resident", "footprint",
    "started", "exited", "child_user", "child_system", "child_idle_wakeups", "child_interrupt_wakeups",
    "child_pageins", "child_elapsed", "disk_read", "disk_written",
]


class Usage(ctypes.Structure):
    _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [(name, ctypes.c_uint64) for name in FIELDS]


class Timebase(ctypes.Structure):
    _fields_ = [("numerator", ctypes.c_uint32), ("denominator", ctypes.c_uint32)]


libc = ctypes.CDLL(None)
timebase = Timebase()
libc.mach_timebase_info(ctypes.byref(timebase))
TICKS_TO_SECONDS = timebase.numerator / timebase.denominator / 1e9


def usage(pid):
    value = Usage()
    if libc.proc_pid_rusage(pid, 2, ctypes.byref(value)) != 0:
        return None
    return value


def descendants(pid):
    """Helpers, their helpers and so on: a small program that starts another one counts with it."""
    output = subprocess.run(["ps", "-Ao", "pid=,ppid="], capture_output=True, text=True).stdout
    children = {}
    for line in output.splitlines():
        child, parent = map(int, line.split())
        children.setdefault(parent, []).append(child)
    found, waiting = [], [pid]
    while waiting:
        below = children.get(waiting.pop(), [])
        found += below
        waiting += below
    return found


def sample(pid):
    own = usage(pid)
    if own is None:
        sys.exit(f"Process {pid} cannot be read.")
    helpers = [value for value in map(usage, descendants(pid)) if value]
    return {
        "app": (own.user + own.system) * TICKS_TO_SECONDS,
        "helpers": (sum(h.user + h.system for h in helpers) + sum(p.child_user + p.child_system for p in [own, *helpers])) * TICKS_TO_SECONDS,
        "wakeups": own.idle_wakeups + own.interrupt_wakeups,
        "footprint": own.footprint / 1_048_576,
        "running_helpers": len(helpers),
    }


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    pid = int(sys.argv[1])
    seconds = float(sys.argv[2]) if len(sys.argv) > 2 else 60
    before, start = sample(pid), time.monotonic()
    time.sleep(seconds)
    after, elapsed = sample(pid), time.monotonic() - start
    app = (after["app"] - before["app"]) / elapsed * 100
    helpers = (after["helpers"] - before["helpers"]) / elapsed * 100
    print(f"{elapsed:.0f} s: app {app:.2f}% + helpers {helpers:.2f}% = {app + helpers:.2f}% of one core, "
          f"{(after['wakeups'] - before['wakeups']) / elapsed:.1f} wakeups/s, "
          f"{after['footprint']:.0f} MB, {after['running_helpers']} helper(s) running")


if __name__ == "__main__":
    main()
