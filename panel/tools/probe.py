#!/usr/bin/env python3
"""Drives nimbus-panel the way the apps do and measures it: time to `ready`, memory and CPU at rest
hidden, while shown, and hidden again. Optionally takes a screenshot of the open panel.

    python3 tools/probe.py target/release/nimbus-panel [--shot panel.png] [--align bottom]
"""
import argparse, json, os, platform, subprocess, sys, threading, time

import psutil

ap = argparse.ArgumentParser()
ap.add_argument("exe")
ap.add_argument("--shot")
ap.add_argument("--align", default="top")
ap.add_argument("--fixture", default=os.path.join(os.path.dirname(__file__), "..", "tests", "fixtures", "state-mac-on.json"))
ap.add_argument("--out", default="probe.json")
args = ap.parse_args()

events = []
ready = threading.Event()

t0 = time.perf_counter()
p = subprocess.Popen([args.exe], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8", bufsize=1)
proc = psutil.Process(p.pid)

def reader():
    for line in p.stdout:
        e = json.loads(line)
        e["t"] = time.perf_counter() - t0
        events.append(e)
        if e["type"] == "ready":
            ready.set()

threading.Thread(target=reader, daemon=True).start()

def send(obj):
    p.stdin.write(json.dumps(obj, ensure_ascii=False) + "\n")
    p.stdin.flush()

def sample(label, seconds):
    c0 = proc.cpu_times()
    time.sleep(seconds)
    c1 = proc.cpu_times()
    cpu = (c1.user - c0.user) + (c1.system - c0.system)
    rss = proc.memory_info().rss
    return {"phase": label, "seconds": seconds, "cpu_seconds": round(cpu, 4), "cpu_percent": round(100 * cpu / seconds, 2), "rss_mb": round(rss / 1048576, 1)}

ready.wait(30)
result = {"os": platform.platform(), "ready_ms": round(next(e["t"] for e in events if e["type"] == "ready") * 1000, 1)}
state = json.load(open(args.fixture, encoding="utf-8"))
send(state)
samples = [sample("hidden, after start", 3)]
x, y = (600, 40) if args.align == "top" else (600, 200)
ts = time.perf_counter()
send({"type": "show", "x": x, "y": y, "width": 336, "height": 556, "align": args.align})
samples.append(sample("first 1 s after show (sweep plays)", 1))
def shot(suffix=""):
    if not args.shot:
        return
    path = args.shot.replace(".png", f"{suffix}.png")
    if sys.platform == "darwin":
        subprocess.run(["screencapture", "-x", path])
    else:
        from PIL import ImageGrab
        ImageGrab.grab(all_screens=True).save(path)
shot()
samples.append(sample("shown, at rest", 5))
shot("-6s")
checking = dict(state, phase="checking")
checking["services"] = [dict(s, shape="checking", value="проверка") for s in state["services"]]
send(checking)
samples.append(sample("shown, two spinners turning", 5))
send({"type": "hide"})
# second by second, to tell a burst after the close from something that keeps running
samples += [sample(f"hidden again, s{i + 1}", 1) for i in range(6)]
send(state)
send({"type": "show", "x": x, "y": y, "width": 336, "height": 556, "align": args.align})
samples.append(sample("second open, first 1 s", 1))
samples.append(sample("second open, at rest", 3))
shot("-reopen")
send({"type": "hide"})
samples += [sample(f"hidden after second close, s{i + 1}", 1) for i in range(4)]
send({"type": "quit"})
p.wait(10)
result["samples"] = samples
result["events"] = events
result["exit"] = p.returncode
print(json.dumps(result, ensure_ascii=False, indent=2))
json.dump(result, open(args.out, "w"), ensure_ascii=False, indent=2)
