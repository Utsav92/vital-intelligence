#!/usr/bin/env python3
"""Trims each take to its TOUR BEGIN/END marks, adds captions and a side label, and joins them.
Each device section is limited to LIMIT seconds: idle pauses are cut, then footage is sped up to fit."""
import os, re, subprocess, sys

work, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
LIMIT = 120
OPEN, CLOSE = 1.5, 2.0   # seconds the first and last frame of a section are held
FONT = "/System/Library/Fonts/Helvetica.ttc"
ENC = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-pix_fmt", "yuv420p", "-r", "30"]

def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", *args], check=True)

def text(value, name, size, y, extra="", x="(w-tw)/2"):
    path = os.path.join(work, name + ".txt")
    with open(path, "w") as f:
        f.write(value)
    return f"drawtext=fontfile={FONT}:textfile={path}:expansion=none:fontcolor=white:fontsize={size}:x={x}:y={y}{extra}"

def clip(name):
    with open(os.path.join(work, name + ".start")) as f:
        start = float(f.read())
    marks = []
    with open(os.path.join(work, name + ".log"), errors="replace") as f:
        for line in f:
            m = re.match(r"TOUR (BEGIN|END|CAP\|(.*)\|) ([\d.]+)", line)
            if m:
                marks.append((m.group(1).split("|")[0], m.group(2), float(m.group(3)) - start))
    begin = next(t for k, _, t in marks if k == "BEGIN")
    end = next(t for k, _, t in marks if k == "END")
    caps = [(c, t - begin) for k, c, t in marks if k == "CAP"]
    filters = ["tpad=stop_mode=clone:stop_duration=30", f"trim=start={begin}:end={end}", "setpts=PTS-STARTPTS",
               "scale=-2:960", "pad=1920:1080:(ow-iw)/2:20:color=0x0b1220"]
    for i, (c, t) in enumerate(caps):
        until = caps[i + 1][1] if i + 1 < len(caps) else end - begin
        filters.append(text(c, f"{name}-{i}", 38, 1012, f":enable='between(t,{t:.2f},{until:.2f})'"))
    path = os.path.join(work, name + "-final.mp4")
    ffmpeg("-i", os.path.join(work, name + ".mp4"), "-vf", ",".join(filters), "-an", *ENC, path)
    return path

def duration(path):
    info = subprocess.run(["ffmpeg", "-nostdin", "-i", path], capture_output=True, text=True).stderr
    h, m, sec = re.search(r"Duration: (\d+):(\d+):([\d.]+)", info).groups()
    return int(h) * 3600 + int(m) * 60 + float(sec)

def trim_stills(path, name, hold=1.0):
    """Shortens every still stretch to `hold` seconds, so screens stay readable without long waits."""
    info = subprocess.run(["ffmpeg", "-nostdin", "-i", path, "-vf", f"freezedetect=n=-60dB:d={hold}", "-f", "null", "-"],
                          capture_output=True, text=True).stderr
    starts = [float(v) for v in re.findall(r"freeze_start: ([\d.]+)", info)]
    ends = [float(v) for v in re.findall(r"freeze_end: ([\d.]+)", info)]
    ends += [duration(path)] * (len(starts) - len(ends))
    cuts = [f"between(t,{a + hold:.3f},{b:.3f})" for a, b in zip(starts, ends) if b - a > hold]
    out = os.path.join(work, name + "-tight.mp4")
    # ffmpeg cannot parse one very long expression, so the cuts are chained in groups.
    keep = "".join(f"select='not({'+'.join(cuts[i:i + 50])})'," for i in range(0, len(cuts), 50))
    ffmpeg("-i", path, "-vf", keep + "setpts=N/30/TB", *ENC, out)
    return out

def section(name, title, takes):
    """One device: its takes with a side label, no longer than LIMIT seconds in total."""
    tight = [trim_stills(clip(take), take) for take in takes]
    room = LIMIT - OPEN - CLOSE - 0.5
    speed = max(1.0, sum(map(duration, tight)) / room)
    lines = [title, "Simulator", "Synthetic demo data", "Not a medical device"]
    if speed > 1.05:
        lines.append(f"Played at {speed:.1f}x")
    side = ",".join(text(v, f"{name}-side{i}", 40 if i == 0 else 28, 400 + i * 60 + (20 if i else 0), x="60")
                    for i, v in enumerate(lines))
    footage = os.path.join(work, name + "-section.mp4")
    inputs = [arg for path in tight for arg in ("-i", path)]
    joined = "".join(f"[{i}:v]" for i in range(len(tight)))
    ffmpeg(*inputs, "-filter_complex", f"{joined}concat=n={len(tight)}:v=1,setpts=PTS/{speed:.4f},fps=30,"
           f"tpad=start_mode=clone:start_duration={OPEN}:stop_mode=clone:stop_duration={CLOSE},{side}[v]",
           "-map", "[v]", *ENC, footage)
    print(f"{title}: {duration(footage):.0f} s at {speed:.2f}x")
    return footage

parts = [section("phone", "Vital on iPhone", [f"iphone{n}" for n in range(1, 5)])]
parts.append(section("watch", "Vital on Apple Watch", ["watchintro", "watch"]))
# Re-encoded as one stream: stitching with "-c copy" left parts with differing headers.
ffmpeg(*[arg for p in parts for arg in ("-i", p)], "-filter_complex", "[0:v][1:v]concat=n=2:v=1[v]",
       "-map", "[v]", *ENC, "-movflags", "+faststart", out)
print(f"Wrote {out}: {duration(out):.0f} s, {os.path.getsize(out) / 1e6:.0f} MB")
