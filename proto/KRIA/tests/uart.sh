#!/usr/bin/env bash
# Run from proto/KRIA with the generated UART_RX IP simulation models.
set -euo pipefail
vivado=$(realpath "$1/..")
test_dir=$2
kria=$PWD
rtl=$(realpath ../../rtl)
common=$(realpath ../common/rtl)
ip="$test_dir/vivado/RS5.gen/sources_1/ip"
export PATH="$vivado/bin:$PATH"

cd "$test_dir"
cp "$ip/BRAM/BRAM.mif" .
fifo_lib=$(grep -m1 -oE 'fifo_generator_v[0-9_]+' "$ip/FIFO_BUFFER_UART/sim/FIFO_BUFFER_UART.v")
sed -e '/^[-#]/d' -e '/^$/d' -e "s|^|$rtl/|" "$rtl/rtl.f" > sources.f

xvhdl "$common"/{UART_TX_CTRL,Debouncer}.vhd
xvlog "$ip"/{BRAM,FIFO_BUFFER_UART,DRAM_RegBank}/simulation/*.v \
    "$ip"/{BRAM,FIFO_BUFFER_UART,DRAM_RegBank,DRAM_Vector_RegBank}/sim/*.v \
    "$vivado/data/verilog/src/glbl.v"
xvlog -sv -i "$rtl" -i "$rtl/vector" -i "$rtl/aes" -i "$kria" \
    -i "$rtl/../RingBuffer/rtl" -f sources.f "$rtl/aes/riscv_crypto_aes_sbox.sv" \
    "$common"/{UART_RX_CTRL,Peripherals}.sv \
    "$kria"/RS5_FPGA_Platform_KRIA{_Core,}.sv "$kria/tests/uart_tb.sv"
xelab --standalone --timescale 1ns/1ps --mt 4 -L "$fifo_lib" \
    -L unisims_ver -L xpm -L unimacro_ver -L secureip \
    work.uart_tb work.glbl -s uart_test
export LD_LIBRARY_PATH="$vivado/lib/lnx64.o:${LD_LIBRARY_PATH:-}"
xsim.dir/uart_test/axsim | tee uart.log
grep -aq '^PASS KR260 UART echo' uart.log
