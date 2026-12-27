#!/usr/bin/env python3
"""Capture the Basys 3 UART console, check the result, and record a CSV.

  python scripts/fpga_run.py --port COM5 --mhz 66.7 --tag s3_128s       (Windows)
  python scripts/fpga_run.py --port /dev/ttyUSB1 --mhz 66.7 --tag s3_128s (Linux)
  python scripts/fpga_run.py --replay some.log --mhz 66.7 --tag test      (parse a saved log, no board)

Start this BEFORE pressing btnC (centre button) or right after programming; the firmware restarts on btnC.
Needs `pip install pyserial` (not needed for --replay). Writes experiments/fpga/<tag>.log and <tag>.csv.
For every RESULT line it reports the cycle count measured by the on-chip counter, the wall-clock time
those cycles take at --mhz, and the host-measured arrival interval (independent check of the clock).
"""
import argparse, csv, os, re, sys, time

ap = argparse.ArgumentParser()
ap.add_argument("--port"); ap.add_argument("--baud", type=int, default=115200)
ap.add_argument("--mhz", type=float, required=True, help="core clock the bitstream was built for (BUILD_RESULT.txt)")
ap.add_argument("--tag", required=True); ap.add_argument("--timeout", type=float, default=3600)
ap.add_argument("--replay", help="parse this log file instead of reading the serial port")
ap.add_argument("--outdir", default=os.path.join(os.path.dirname(__file__), "..", "experiments", "fpga"))
a = ap.parse_args()
os.makedirs(a.outdir, exist_ok=True)

lines = []   # (host_time, text)
if a.replay:
    t0 = time.time()
    for l in open(a.replay): lines.append((t0, l.rstrip("\r\n")))
else:
    import serial
    ser = serial.Serial(a.port, a.baud, timeout=0.5)
    ser.reset_input_buffer()
    print("listening on %s at %d baud; press btnC (centre button) to (re)start the firmware ..." % (a.port, a.baud))
    buf = b""; start = time.time()
    while time.time() - start < a.timeout:
        chunk = ser.read(256)
        if not chunk: continue
        buf += chunk
        while b"\n" in buf:
            ln, buf = buf.split(b"\n", 1)
            txt = ln.decode("ascii", "replace").rstrip("\r")
            lines.append((time.time(), txt)); print(txt, flush=True)
            if txt.startswith("FIPS205 STATUS") or txt.startswith("SELFTEST:"):
                start = 0; buf = b""; break
        if start == 0: break
    else:
        print("TIMEOUT: no final STATUS line within %.0f s" % a.timeout)

raw = os.path.join(a.outdir, a.tag + ".log")
with open(raw, "w") as f:
    for _, t in lines: f.write(t + "\n")

rows, prev = [], None
for t, txt in lines:
    m = re.match(r"RESULT,([^,]+),([^,]+),(verify|sign|keygen),(.*)", txt)
    if m:
        kv = dict(x.split("=") for x in m.group(4).split(",") if "=" in x)
        cyc = int(kv["cycles"])
        row = dict(param_set=m.group(1), backend=m.group(2), op=m.group(3), cycles=cyc, instructions=kv.get("insns"),
                   compress_calls=kv.get("compress_calls"), hw_blocks=kv.get("hw_blocks"), replays=kv.get("replays"),
                   fallbacks=kv.get("fallbacks"), valid=kv.get("valid"), core_mhz=a.mhz,
                   seconds_at_clock=round(cyc / (a.mhz * 1e6), 4),
                   seconds_host_interval=round(t - prev, 3) if (prev is not None and not a.replay) else "")
        rows.append(row)
    prev = t
status = [t for _, t in lines if t.startswith(("FIPS205 STATUS", "SELFTEST:"))]
ok = bool(status) and ("PASS" in status[-1]) and all(r["valid"] == "1" and r["fallbacks"] == "0" for r in rows)
if rows:
    with open(os.path.join(a.outdir, a.tag + ".csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys())); w.writeheader(); w.writerows(rows)
print("\n=== %s ===" % a.tag)
for r in rows:
    print("%-20s %-22s %-7s %14d cycles  %9.3f s @%.1f MHz  (host interval %s s)  valid=%s fallbacks=%s" % (
        r["param_set"], r["backend"], r["op"], r["cycles"], r["seconds_at_clock"], a.mhz, r["seconds_host_interval"], r["valid"], r["fallbacks"]))
print("RESULT:", "PASS" if ok else "FAIL (see log: %s)" % raw)
sys.exit(0 if ok else 1)
