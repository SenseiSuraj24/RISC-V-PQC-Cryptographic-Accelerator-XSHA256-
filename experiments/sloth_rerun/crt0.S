    .section .text
    .option norelax
    .globl _start
_start:
    la   gp, __global_pointer$
    la   a0, __bss_start
    la   a1, _end
1:  bgeu a0, a1, 2f
    sw   zero, 0(a0)
    addi a0, a0, 4
    j    1b
2:  li   a0, 0
    li   a1, 0
    call main
    call _exit
