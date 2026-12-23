"""Release gate: does the app's memory stay flat on a phone?

    py scripts/phone_soak.py [--minutes 5] [--package uz.avtosmart.avtodrom]

Open the app on a phone joined by USB (USB debugging on), start a drive at
Medium or High quality and leave it driving (a demonstration will do); this
reads the process's real memory every 10 s and fails when it keeps growing.

Godot's own counters (--perf, PERF_MEM) are NOT enough: 1.0.12-1.0.16 lost
5-25 MB a second inside the GPU driver while those stayed flat, and only
Android's OpenGL path leaked - no desktop or browser run could show it.
Nothing is installed or changed on the phone.
"""
import argparse
import re
import subprocess
import sys
import time

ADB = "C:/android_sdk/platform-tools/adb.exe" if sys.platform == "win32" else "adb"
SETTLE_S = 40  # loading and the first caches
LIMIT_MB = 60  # allowed growth after that


def adb(*args):
    return subprocess.run([ADB, "shell", *args], capture_output=True, text=True, errors="replace", timeout=60).stdout


def memory_mb(package):
    out = adb("dumpsys", "meminfo", package)
    native = re.search(r"Native Heap\s+(\d+)", out)
    total = re.search(r"TOTAL PSS:\s+(\d+)", out)
    return (int(native.group(1)) / 1024, int(total.group(1)) / 1024) if native and total else None


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--minutes", type=float, default=5)
    p.add_argument("--package", default="uz.avtosmart.avtodrom")
    a = p.parse_args()
    pid = adb("pidof", a.package).strip()
    if not pid:
        sys.exit("the app is not running on the phone: open it and start a drive")
    t0, base, last = time.time(), None, None
    while time.time() - t0 < SETTLE_S + a.minutes * 60:
        if adb("pidof", a.package).strip() != pid:
            sys.exit("FAIL: the app stopped (crash? adb logcat -b crash -d)")
        m = memory_mb(a.package)
        t = time.time() - t0
        if m:
            print("%4d s  native %5.0f MB  total %5.0f MB" % (t, *m), flush=True)
            last = m[1]
            if base is None and t >= SETTLE_S:
                base = m[1]
        time.sleep(10)
    if base is None or last is None:
        sys.exit("FAIL: no memory numbers")
    print("growth after %d s: %+.0f MB" % (SETTLE_S, last - base))
    sys.exit("FAIL: memory keeps growing" if last - base > LIMIT_MB else 0)


if __name__ == "__main__":
    main()
