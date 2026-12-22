#!/usr/bin/env python3
"""Check the finished film instead of trusting that it rendered.

    tools/verify.py [out/the_last_signal.mp4]

Looks at every decoded frame: stream properties, decode errors, black and frozen
stretches, sudden jumps that are not edits, and audio loudness.
Exit status is non-zero if a check fails.
"""
import json
import re
import subprocess
import sys

import numpy as np

path = sys.argv[1] if len(sys.argv) > 1 else "out/the_last_signal.mp4"
failures = []


def check(ok, label, detail=""):
    print(f"[{'ok' if ok else 'FAIL'}] {label}" + (f": {detail}" if detail else ""))
    if not ok:
        failures.append(label)


# ---- container and streams
probe = json.loads(subprocess.check_output(
    ["ffprobe", "-v", "error", "-count_frames", "-show_streams", "-show_format", "-of", "json", path]))
v = next(s for s in probe["streams"] if s["codec_type"] == "video")
a = next((s for s in probe["streams"] if s["codec_type"] == "audio"), None)
dur = float(probe["format"]["duration"])
frames = int(v["nb_read_frames"])
check(v["width"] == 1920 and v["height"] == 1080, "resolution", f'{v["width"]}x{v["height"]}')
check(v["r_frame_rate"] == "24/1", "frame rate", v["r_frame_rate"])
check(frames == 1440, "frame count", str(frames))
check(abs(dur - 60.0) < 0.1, "duration", f"{dur:.3f} s")
check(a is not None, "audio stream", f'{a["codec_name"]} {a["sample_rate"]} Hz {a["channels"]} ch' if a else "missing")
print(f'     video {v["codec_name"]} {v["pix_fmt"]}, file {int(probe["format"]["size"]) / 1e6:.1f} MB')

# ---- full decode
dec = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "null", "-"], capture_output=True, text=True)
check(dec.returncode == 0 and not dec.stderr.strip(), "decodes without errors", dec.stderr.strip()[:200])

# ---- picture: every frame, small and grey, active area only
W, H = 240, 100
raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-vf", f"crop=1920:800:0:140,scale={W}:{H}:flags=area",
                               "-pix_fmt", "gray", "-f", "rawvideo", "-"])
g = np.frombuffer(raw, np.uint8).reshape(-1, H, W).astype(np.float32)
mean = g.mean(axis=(1, 2))
diff = np.abs(np.diff(g, axis=0)).mean(axis=(1, 2))

cuts = []
for line in open("build/events.txt"):
    k, *rest = line.split()
    if k == "cut":
        cuts.append(round(float(rest[0]) * 24))

black = [i for i in range(len(g)) if mean[i] < 3.0]
unexpected = [i for i in black if not (i < 36 or i > 1420 or any(abs(i - c) <= 14 for c in cuts))]
check(not unexpected, "no unintended black frames", f"{len(black)} dark frames at fades; unexpected: {unexpected[:10]}")

frozen, run = [], 0
for i, d in enumerate(diff):
    run = run + 1 if d < 0.02 else 0
    if run == 24 and not (i < 48 or i > 1416):
        frozen.append(i)
check(not frozen, "no frozen stretches over 1 s", str(frozen[:10]))

# a pop is a jump far above its neighbourhood that is not an edit
pops = []
for i in range(3, len(diff) - 3):
    around = np.median(np.r_[diff[max(0, i - 8):i - 1], diff[i + 2:i + 9]])
    if diff[i] > 9.0 and diff[i] > 3.5 * around + 3.0 and not any(abs(i + 1 - c) <= 1 for c in cuts):
        pops.append((i + 1, round(float(diff[i]), 1), round(float(around), 1)))
print(f"     frame-to-frame change: median {np.median(diff):.2f}, 99th percentile {np.percentile(diff, 99):.2f} (0-255)")
if pops:
    print("     sudden changes away from cuts (frame, change, neighbourhood):",
          [(f, c, n, f"{f / 24:.2f}s") for f, c, n in pops])

# ---- sound
ebu = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=peak=true", "-f", "null", "-"],
                     capture_output=True, text=True).stderr
summary = ebu[ebu.rfind("Summary:"):]
lufs = float(re.search(r"I:\s+(-?[\d.]+) LUFS", summary).group(1))
peak = float(re.search(r"Peak:\s+(-?[\d.]+) dBFS", summary).group(1))
check(-17 < lufs < -11, "integrated loudness", f"{lufs} LUFS")
check(peak <= 0.0, "true peak", f"{peak} dBFS")

print("\nFAILED: " + ", ".join(failures) if failures else "\nall checks passed")
sys.exit(1 if failures else 0)
