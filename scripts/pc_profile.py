#!/usr/bin/env python3
"""Map a PC histogram (testbench +pcprof=FILE) onto ELF symbols.
usage: pc_profile.py <fw.elf> <pcprof.txt> [nm-tool]   (default nm: llvm-nm, falls back to nm)
Prints cycles per function, sorted, with percentages; groups by library file via --group."""
import subprocess, sys, bisect, shutil, collections
elf, prof = sys.argv[1], sys.argv[2]
nm = sys.argv[3] if len(sys.argv) > 3 else (shutil.which("llvm-nm") or shutil.which("riscv64-linux-gnu-nm") or "nm")
syms = []
for l in subprocess.check_output([nm, "-n", "--defined-only", elf], text=True).splitlines():
    p = l.split()
    if len(p) == 3 and p[1] in "tTwW":
        syms.append((int(p[0], 16), p[2]))
syms.sort()
addrs = [a for a, _ in syms]
cnt = collections.Counter(); total = 0
for l in open(prof):
    a, c = l.split(); a = int(a, 16); c = int(c)
    i = bisect.bisect_right(addrs, a) - 1
    cnt[syms[i][1] if i >= 0 else "?"] += c; total += c
print("total sampled cycles: %d" % total)
for n, c in cnt.most_common(25):
    print("%12d  %5.1f%%  %s" % (c, 100.0 * c / total, n))
