# RV32I + AES-128 SoC — build and verification
# Requirements: iverilog, python3, riscv64-unknown-elf-gcc; optional verilator, yosys.
RVCC      ?= riscv64-unknown-elf-gcc
RVOBJCOPY ?= riscv64-unknown-elf-objcopy
LIBERTY   ?= sky130_fd_sc_hd__tt_025C_1v80.lib

CORE := rtl/core/rv32i_alu.v rtl/core/rv32i_decode.v rtl/core/rv32i_core.v
AES  := rtl/aes/aes_sbox.v rtl/aes/aes128_enc.v
PER  := rtl/periph/aes_periph.v rtl/periph/gpio.v rtl/periph/timer.v rtl/periph/uart.v
SOC  := $(CORE) $(AES) $(PER) rtl/soc_ram.v rtl/soc_top.v
FW   := sw/crt0.S sw/main.c sw/aes_sw.c
CFLAGS := -march=rv32i -mabi=ilp32 -O2 -ffreestanding -fno-builtin -fno-tree-loop-distribute-patterns \
          -nostdlib -nostartfiles -Wall -Wextra -Wl,--no-warn-rwx-segments

.PHONY: all test aes soc firmware lint synth-aes synth-soc clean
all: test
test: aes soc

build:
	@mkdir -p build

# generated sources (checked in; regenerate with `make gen`)
gen:
	python3 scripts/aes_ref.py sbox rtl/aes/aes_sbox.v
	python3 scripts/aes_ref.py csbox sw/aes_sbox.h
	python3 scripts/aes_ref.py vectors vectors/aes128_vectors.txt 1000

aes: | build
	iverilog -g2012 -Wall -o build/tb_aes.vvp $(AES) tb/tb_aes128.sv
	vvp -n build/tb_aes.vvp | grep -E "AES128|PASS|FAIL|MISMATCH"

firmware: build/firmware.hex
build/firmware.hex: $(FW) sw/soc.h sw/aes_sbox.h sw/link.ld | build
	$(RVCC) $(CFLAGS) -Tsw/link.ld $(FW) -lgcc -o build/firmware.elf
	$(RVOBJCOPY) -O binary build/firmware.elf build/firmware.bin
	python3 scripts/bin2hex.py build/firmware.bin $@ 16384
	@riscv64-unknown-elf-size build/firmware.elf | tail -1

soc: build/firmware.hex
	iverilog -g2012 -Wall -I rtl/core -o build/tb_soc.vvp $(SOC) tb/tb_soc.sv
	vvp -n build/tb_soc.vvp

lint:
	verilator --lint-only -Wall -Irtl/core --top-module soc_top $(SOC)

synth-aes: | build
	yosys -q -l build/synth_aes.log -p "read_verilog $(AES); synth -top aes128_enc -flatten; \
	  dfflibmap -liberty $(LIBERTY); abc -liberty $(LIBERTY) -script scripts/abc_timing.script; \
	  opt_clean; tee -o build/synth_aes.txt stat -liberty $(LIBERTY)"
	@grep -E "Chip area|cells$$" build/synth_aes.txt

# SoC logic without the RAM (the RAM maps to an SRAM macro)
synth-soc: | build
	yosys -q -l build/synth_soc.log -p "read_verilog -Irtl/core $(filter-out rtl/soc_ram.v,$(SOC)); \
	  read_verilog -lib rtl/soc_ram.v; synth -top soc_top -flatten; \
	  dfflibmap -liberty $(LIBERTY); abc -liberty $(LIBERTY) -script scripts/abc_timing.script; \
	  opt_clean; tee -o build/synth_soc.txt stat -liberty $(LIBERTY)"
	@grep -E "Chip area|cells$$" build/synth_soc.txt

clean:
	rm -rf build
