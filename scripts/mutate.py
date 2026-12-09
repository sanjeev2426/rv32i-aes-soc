#!/usr/bin/env python3
"""SoC mutation check: inject one bug at a time and confirm that the AES unit
test or the firmware self-test detects it. Run from the repository root after
`make firmware`."""
import shutil, subprocess, sys, tempfile
from pathlib import Path

MUTANTS = [
    ("aes: MixColumns coefficient",      "rtl/aes/aes128_enc.v", "mixcol = {xt(a0) ^ xt(a1) ^ a1 ^ a2 ^ a3,", "mixcol = {xt(a0) ^ xt(a1) ^ a2 ^ a3,"),
    ("aes: ShiftRows wrong direction",   "rtl/aes/aes128_enc.v", "4*((C + R) % 4) + R", "4*((C + 4 - R) % 4) + R"),
    ("aes: rcon not advanced",           "rtl/aes/aes128_enc.v", "rcon  <= xt(rcon);", "rcon  <= rcon;"),
    ("aes: RotWord missing",             "rtl/aes/aes128_enc.v", "u_ks0 (.a(w3[23:16])", "u_ks0 (.a(w3[31:24])"),
    ("aes: MixColumns in last round",    "rtl/aes/aes128_enc.v", "result <= sr ^ rk_next;", "result <= mc ^ rk_next;"),
    ("aes regs: done not cleared",       "rtl/periph/aes_periph.v", "else if (start && !busy) done_flag <= 1'b0;", ""),
    ("aes regs: KEY1 mapped to KEY2",    "rtl/periph/aes_periph.v", "6'h03: key[95:64]  <= wdata;", "6'h03: key[63:32]  <= wdata;"),
    ("timer: never expires",             "rtl/periph/timer.v", "if (wrap)      expired <= 1'b1;", "if (1'b0)      expired <= 1'b1;"),
    ("timer: clear ignored",             "rtl/periph/timer.v", "else if (clr)  expired <= 1'b0;", ""),
    ("uart: RX bit order reversed",      "rtl/periph/uart.v", "rx_shift <= {rx_s, rx_shift[7:1]};", "rx_shift <= {rx_shift[6:0], rx_s};"),
    ("uart: stop bit sent as 0",         "rtl/periph/uart.v", "tx_shift <= {1'b1, wdata[7:0], 1'b0};", "tx_shift <= {1'b0, wdata[7:0], 1'b0};"),
    ("gpio: IN returns OUT",             "rtl/periph/gpio.v", "6'h02: rdata <= in_sync;", "6'h02: rdata <= gpio_out;"),
    ("bus: timer decoded as GPIO",       "rtl/soc_top.v", "20'h10002: slave = S_TIMER;", "20'h10002: slave = S_GPIO;"),
    ("bus: read data not registered",    "rtl/soc_top.v", "case (rslave)", "case (slave)"),
]

def build(root, files, top_tb, out):
    r = subprocess.run(["iverilog", "-g2012", "-I", f"{root}/rtl/core", "-o", out,
                        *[f"{root}/{f}" for f in files], top_tb], capture_output=True, text=True)
    return r.returncode == 0

def main():
    mk = Path("Makefile").read_text()
    soc = [w for w in "rtl/core/rv32i_alu.v rtl/core/rv32i_decode.v rtl/core/rv32i_core.v rtl/aes/aes_sbox.v rtl/aes/aes128_enc.v rtl/periph/aes_periph.v rtl/periph/gpio.v rtl/periph/timer.v rtl/periph/uart.v rtl/soc_ram.v rtl/soc_top.v".split()]
    aes = ["rtl/aes/aes_sbox.v", "rtl/aes/aes128_enc.v"]
    tmp = Path(tempfile.mkdtemp())
    killed = 0
    print(f"{'mutant':34s} {'aes unit':>10s} {'soc firmware':>14s}  verdict")
    for name, f, old, new in MUTANTS:
        shutil.rmtree(tmp / "rtl", ignore_errors=True)
        shutil.copytree("rtl", tmp / "rtl")
        src = (tmp / f).read_text()
        assert src.count(old) == 1, name
        (tmp / f).write_text(src.replace(old, new))
        unit = "-"
        if f.startswith("rtl/aes/"):
            build(tmp, aes, "tb/tb_aes128.sv", str(tmp / "a.vvp"))
            out = subprocess.run(["vvp", "-n", str(tmp / "a.vvp")], capture_output=True, text=True, errors="replace").stdout
            unit = "pass" if "\nPASS" in out else "FAIL"
        build(tmp, soc, "tb/tb_soc.sv", str(tmp / "s.vvp"))
        out = subprocess.run(["vvp", "-n", str(tmp / "s.vvp"), "+MAXCYC=400000"], capture_output=True, text=True, errors="replace").stdout
        socv = "pass" if "SOC PASS" in out else "FAIL"
        k = unit == "FAIL" or socv == "FAIL"
        killed += k
        print(f"{name:34s} {unit:>10s} {socv:>14s}  {'killed' if k else 'SURVIVED'}")
    print(f"MUTATION: {killed}/{len(MUTANTS)} mutants killed")
    sys.exit(0 if killed == len(MUTANTS) else 1)

if __name__ == "__main__":
    main()
