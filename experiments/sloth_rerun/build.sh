#!/bin/bash
# Builds SLotH for the re-run (Ubuntu 24.04). Usage: build.sh <new work dir>
# apt: verilator g++ make git gcc-riscv64-unknown-elf picolibc-riscv64-unknown-elf
set -e
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; cd "$1"
git clone -q https://github.com/slh-dsa/sloth base; git -C base checkout -q c41de2ae113cd90790b0004c58f813c898b62f7a
cd base; find . -path ./.git -prune -o -type f \( -name '*.[chSv]' -o -name '*.vh' -o -name '*.cpp' -o -name Makefile -o -name '*.ld' \) -exec sed -i 's/\r$//' {} +
python3 - <<'P'
import re
# counter instead of the PC log (simulation only, no design logic)
p="rtl/pug_rv32.v"; s=open(p).read()
a=s.index("`ifdef CORE_PC_LOG\n    integer logf"); b=s.index("`endif",a)+7
s=s[:a]+"    reg [63:0] n_ins = 0; reg [63:0] n_cyc = 0; reg [63:0] n_poll = 0;\n"+s[b:]
s=s.replace("`ifdef CORE_PC_LOG\n        log_clk     <=  log_clk + 1;\n`endif","        n_cyc <= n_cyc + 1;")
s=s.replace('`ifdef CORE_PC_LOG\n    $fdisplay(logf, "%h %d", pc, log_clk);\n`endif',
"""            n_ins <= n_ins + 1;
            if (dc_op[6:2] == 5'b00000 && ladr_w == 32'h1600_01E0) n_poll <= n_poll + 1;
            if (dc_op[6:2] == 5'b00000 && ladr_w == 32'h1000_0010)
                $display("[TICK] %0d %0d %0d", n_cyc, n_ins, n_poll);""")
assert s.count("n_ins")==4 and "logf" not in s
open(p,"w").write(s)
p="drv/test_bench.c"; s=open(p).read()
a=s.index("#if 1\n    //  SLH-DSA-SHAKE-128f for a quick"); b=s.index("#endif",a)+6
s=s[:a]+"#ifdef KAT1\n    return chk_test(test_iut[IUT], kat_sksm_cksum[IUT], RUNS);\n#else\n    return clk_test(test_iut[IUT], RUNS);\n#endif"+s[b:]
open(p,"w").write(s)
P
mkdir start; cp "$H/crt0.S" start/crt0.S; P=/usr/lib/picolibc/riscv64-unknown-elf; riscv64-unknown-elf-gcc -mabi=ilp32 -march=rv32imc -c start/crt0.S -o start/crt0.o
sed -i 's/-march=rv32imc/-march=rv32imc -isystem \/usr\/lib\/picolibc\/riscv64-unknown-elf\/include/; s/--no-relax/--no-relax -nostdlib start\/crt0.o/' Makefile
M=$(riscv64-unknown-elf-gcc -mabi=ilp32 -march=rv32imc -print-multi-directory); echo multilib $M; ls $P/lib/$M/libc.a
sed -i "s#^LDFLAGS\t=.*#&\nLIBS = -L$P/lib/$M -lc -lgcc#" Makefile
make _build/Vsim_tb.mk > v.log 2>&1 || { tail -20 v.log; exit 1; }
make -C _build -f Vsim_tb.mk CC=gcc OPT_FAST=-O3 OPT_SLOW=-O1 -j8 > m.log 2>&1 || { tail -20 m.log; exit 1; }
cd ..
for v in "128s 6 kat 1" "128f 7 kat 10" "128s 6 clk 10" "128f 7 clk 100"; do set -- $v; d=$1_$3; cp -r base $d; (cd $d; k=""; [ $3 = kat ] && k=-DKAT1
 sed -i "s/^CFLAGS	+=	-Idrv -Islh/& -DIUT=$2 -DRUNS=$4 $k/" Makefile; make firmware.hex KATNUM=10 > fw.log 2>&1 || { grep -iE "error|undefined" fw.log | head; exit 1; }; tail -3 fw.log; ls -l firmware.bin _build/Vsim_tb | awk '{print $5,$9}'); done
# then, in each directory: ./_build/Vsim_tb > run.log   (128s_clk takes about 35 minutes)
