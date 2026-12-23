"""Runs GPU work in a child process that cannot take the desktop down with it.

On an integrated GPU the compositor draws from the same memory as our job. When the job takes the
last of it, the screen goes with it. So: ask for room before starting, watch the memory of the
child every few milliseconds, and kill it the moment it leaves its budget or the machine runs low.
The caller falls back to the CPU whenever this returns something other than "ok".
"""

import glob
import os
import signal
import subprocess
import time

MB = 1 << 20
RESERVE = 2048 * MB  # GPU memory that always stays free for the desktop
RAM_RESERVE = 2048 * MB  # integrated GPUs take theirs from system memory
POLL = 0.01


def _read_int(path):
    try:
        with open(path) as f:
            return int(f.read())
    except (OSError, ValueError):
        return None


def gpu_free():
    """Free bytes on the roomiest GPU (VRAM plus what it may borrow), None when unknown."""
    best = None
    for d in glob.glob("/sys/class/drm/card*/device"):
        v = [_read_int("%s/mem_info_%s" % (d, k)) for k in ("vram_total", "vram_used", "gtt_total", "gtt_used")]
        if None not in v:
            free = v[0] - v[1] + v[2] - v[3]
            best = free if best is None else max(best, free)
    return best


def ram_free():
    try:
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("MemAvailable:"):
                    return int(line.split()[1]) * 1024
    except OSError:
        pass
    return None


def gpu_used_by(pid):
    """GPU memory of one process, from the kernel's per-client counters."""
    seen = {}
    for path in glob.glob("/proc/%d/fdinfo/*" % pid):
        try:
            with open(path) as f:
                text = f.read()
        except OSError:
            continue
        if "drm-client-id" not in text:
            continue
        client, total = None, 0
        for line in text.splitlines():
            key, _, value = line.partition(":")
            if key == "drm-client-id":
                client = value.strip()
            elif key in ("drm-total-vram", "drm-total-gtt"):
                n = value.split()
                total += int(n[0]) * {"KiB": 1024, "MiB": MB, "GiB": 1024 * MB}.get(n[1] if len(n) > 1 else "", 1)
        seen[client] = max(seen.get(client, 0), total)
    return sum(seen.values())


def _die_with_parent():
    """In the child: the kernel kills us when the guard dies, however it dies."""
    try:
        import ctypes

        ctypes.CDLL(None).prctl(1, signal.SIGKILL)  # PR_SET_PDEATHSIG
    except (OSError, AttributeError):
        os._exit(4)  # nobody would be watching
    if os.getppid() == 1:
        os._exit(4)


def run(cmd, budget, timeout, stdout=None, used=gpu_used_by, free=gpu_free, ram=ram_free):
    """Returns (verdict, peak bytes). Verdict: ok, no-room, over-budget, low-memory, timeout, failed."""
    room, mem = free(), ram()
    if room is None or mem is None:
        return "no-room", 0  # cannot be watched, so it does not run
    if room < budget + RESERVE or mem < budget + RAM_RESERVE:
        return "no-room", 0
    p = subprocess.Popen(cmd, stdout=stdout, start_new_session=True, preexec_fn=_die_with_parent)
    end, peak, verdict = time.monotonic() + timeout, 0, None
    try:
        while p.poll() is None:
            now = used(p.pid)
            peak = max(peak, now)
            if now > budget:
                verdict = "over-budget"
            elif (free() or 0) < RESERVE or (ram() or 0) < RAM_RESERVE:
                verdict = "low-memory"
            elif time.monotonic() > end:
                verdict = "timeout"
            if verdict:
                break
            time.sleep(POLL)
    finally:
        if p.poll() is None:  # also when we are the ones being stopped
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        p.wait()
    return verdict or ("ok" if p.returncode == 0 else "failed"), peak
