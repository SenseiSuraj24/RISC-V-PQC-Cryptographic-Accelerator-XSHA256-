#!/usr/bin/env python3
"""Group a PC-sampling profile into the buckets used in the paper's cycle-breakdown figure.
usage: profile_buckets.py <label>=<fw.elf>:<pcprof.txt> [...]      prints one markdown table
Buckets (by function name; first match wins):
  hash   : the SHA-256 compression itself on the CPU (S0/S1 code) or the dispatcher that feeds the accelerator
           (sha2_256_compress, slh_sw_compress256, slh_zk_compress256, xsha_v3_compress)
  engine : S4/S5 hooks (slh_hw_*), including the time the CPU waits for the engine
  copy   : memcpy / memset / memmove
  arith  : compiler-runtime helpers (division, multiplication, 64-bit shifts)
  sha2glue: library SHA-2 wrappers (init/update/padding/F/H/PRF/chain code that is not a hook)
  slhdsa : everything else (WOTS+/XMSS/FORS algorithm code, main)"""
import subprocess, sys, bisect, shutil, collections
nm = shutil.which("llvm-nm") or shutil.which("nm")
def bucket(n):
    if n in ("sha2_256_compress", "slh_sw_compress256", "slh_zk_compress256") or n.startswith("xsha_v3") or n.startswith("sha2_256_compress_inner"): return "hash"
    if n.startswith("slh_hw_"): return "engine"
    if n in ("memcpy", "memset", "memmove"): return "copy"
    if n.startswith("__"): return "arith"
    if n.startswith("sha2_"): return "sha2glue"
    return "slhdsa"
cols = []
for a in sys.argv[1:]:
    label, rest = a.split("=", 1); elf, prof = rest.split(":", 1)
    syms = []
    for l in subprocess.check_output([nm, "-n", "--defined-only", elf], text=True).splitlines():
        p = l.split()
        if len(p) == 3 and p[1] in "tTwW": syms.append((int(p[0], 16), p[2]))
    syms.sort(); addrs = [x for x, _ in syms]
    cnt = collections.Counter(); tot = 0
    for l in open(prof):
        ad, c = l.split(); i = bisect.bisect_right(addrs, int(ad, 16)) - 1
        cnt[bucket(syms[i][1] if i >= 0 else "?")] += int(c); tot += int(c)
    cols.append((label, cnt, tot))
B = ["hash", "engine", "copy", "arith", "sha2glue", "slhdsa"]
print("| bucket | " + " | ".join("%s cycles | %s %%" % (l, l) for l, _, _ in cols) + " |")
print("|---|" + "---|---|" * len(cols))
for b in B:
    print("| %s | " % b + " | ".join("{:,} | {:.1f}".format(c[b], 100.0 * c[b] / t) for _, c, t in cols) + " |")
print("| total | " + " | ".join("{:,} | 100".format(t) for _, _, t in cols) + " |")
