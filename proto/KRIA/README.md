# RS5 on the Kria KR260

The RS5 boots from BRAM and sends every UART byte to both the J4 micro-USB
console and PMOD1 (J2). Both connections use **115200 baud, 8N1, no flow
control**. Either can send data back to the RS5. Use one transmitter at a time.

## Requirements

Use GNU Make, Git, Python 3, `unzip`, the RS5 RISC-V toolchain and Vivado
with the KR260 SOM board files. `make monitor` uses `tio`.

**You can build and run RS5 without Vitis, a BSP or a Linux image on the
KR260.** The Vivado 2024.2 and 2025.2.1 Linux installations tested here
include Clang and LLD for building the A53 firmware, plus XSDB and
`hw_server` for JTAG. Make invokes XSDB only when starting the board.
Once XSDB disconnects, the firmware keeps forwarding UART traffic.

## Run the hello example

Start both terminals in the RS5 repository root.

### Terminal 1 — UART monitor

Connect the J4 data cable. In the first terminal, open the UART **before**
programming so the one-shot message is visible. Use the KR carrier's FTDI
interface 01. Check the actual device number with `ls -l /dev/serial/by-id/`.

```bash
cd proto/KRIA
make monitor SERIAL=/dev/ttyUSB1
```

### Terminal 2 — build and run

Put Vivado and `riscv64-elf-gcc` on `PATH`. On the GAPH machines, the
following modules select Vivado 2025.2.1 and the RISC-V toolchain.

```bash
module load vivado/2025.2 riscv64-elf/16.1.0-gaph
```

**Programming resets the entire MPSoC and stops any running OS.** The JTAG
load is temporary and leaves the contents of the SD card and QSPI unchanged.

```bash
cd proto/KRIA
make flash APP=newlib/examples/hello
```

Expect `Hello World!` followed by a newline on both outputs. The bridge
adds no banner. To repeat, run the same command with the same `APP`.
`make flash`, `make run-ps` and `make program` all use the same startup
sequence. Omitting `APP` selects CoreMark (`baremetal/benchmarks/coremark`).

Make builds the RISC-V application if the binary is missing. After editing
the sources, use `make app` to update the binary before programming.

```bash
make app APP=newlib/examples/hello
make flash APP=newlib/examples/hello
```

## Connect PMOD1

Use jumper wires and a **3.3 V TTL UART** adapter. Match the signal names
and connector numbering below, including the shared ground. Leave the
adapter supply disconnected. Avoid 5 V and RS-232 voltage levels.

| KR260 PMOD1 (J2) | FPGA pin | RS5 signal | Adapter |
| --- | --- | --- | --- |
| 1, PMOD1_IO1 | H12 | TX | RX |
| 2, PMOD1_IO5 | B10 | RX | TX |
| 10 | GND | Ground | GND |

The two signal pins occupy the first column of the two rows of J2. The
[AMD connector example](https://xilinx.github.io/kria-apps-docs/kr260/build/html/docs/gps_1588_ptp/src/app_deployment.html#gps-module-connection)
shows the even-numbered row. The signal assignments are in
[constraint.xdc](constraints/constraint.xdc). RX has a pull-up so USB
works with no adapter connected. To view the copy on PMOD, start a second
monitor with `SERIAL` set to the external adapter.

Both receive lines idle high. Their logical AND allows either source to
drive the single RS5 receiver. Concurrent input corrupts the data. There is
no arbitration or hardware flow control.

## Check reception and echo

The hello application only prints. Use the interrupt-driven
[UART_RX example](../../app/baremetal/examples/UART_RX/asm.S) to check input.
The KR260 Makefile selects `asm.bin` automatically for this example.

```bash
make flash APP=baremetal/examples/UART_RX
```

Type a character in the USB terminal and look for it on both terminals.
Then try the PMOD terminal. Disable local echo in the terminal. The RS5
reads its one-byte RX register at `0x80005000` on PLIC interrupt 2 and
writes the received byte to `0x80001000` for transmission.

Run `make test-uart` for a board-free XSim test. It runs the same echo
program in the RS5 RTL, supplies a simulated PS clock, reset and EMIO UART,
and checks both serial outputs for bytes sent via each input. A successful
run prints `PASS KR260 UART echo over PMOD and EMIO`. The test uses
`build/uart-test/` independently of the bitstream application. It leaves
the A53 firmware, the FTDI chip and the wiring untested.

## How the board starts

1. [create_project.tcl](create_project.tcl) builds the processing system
   (PS) block design in `build/vivado/RS5.xpr`. The PS supplies the
   programmable logic (PL) with a 100 MHz clock and an active-low reset
   synchronized by `proc_sys_reset`. The RS5 UART uses 868 clocks per bit.
   UART0 connects via EMIO and UART1 uses MIO 36/37.
2. Vivado generates `reports/RS5.bit`. [export_xsa.tcl](export_xsa.tcl)
   exports the hardware description separately as `reports/RS5.xsa`.
   Make extracts `build/psu_init.tcl` from this XSA so the initialization
   matches the hardware. The board preset includes DDR initialization.
3. XSDB runs [run_ps.tcl](run_ps.tcl) to find the K26 configuration target
   (`PS TAP`) and keep all operations on that JTAG cable. It selects `PSU` to
   boot in JTAG mode, initialize the PS, remove PS/PL isolation and assert
   `pl_resetn0`. It then selects `PS TAP` to load the bitstream and
   Cortex-A53 core 0 to start `build/bridge.elf`.
4. The [bridge](bridge/bridge.c) runs from OCM at `0xFFFC0000`, sets up
   both PS UARTs and releases RS5 through GPIO bank 5 bit 31. XSDB checks
   [DATA_5](https://docs.amd.com/r/en-US/ug1087-zynq-ultrascale-registers/DATA_5-GPIO-Register)
   before disconnecting. The A53 continuously forwards bytes in both directions.

Use `make flash` even for PMOD alone. PMOD data goes directly through
the PL. The PS still supplies the clock, and the A53 firmware releases
the RS5 from reset. Loading only `RS5.bit` skips that initialization.

## Build options

The following commands run without a board or XSDB. Run them from
`proto/KRIA` and keep the same `APP` when switching between stages.

| Command | Result |
| --- | --- |
| `make create-project` | Generate `build/vivado/RS5.xpr` and the PS block design |
| `make prepare` | Create the project as needed, generate `memimage.coe` and prepare sources and IPs |
| `make` or `make impl` | Run implementation and write reports |
| `make bit` or `make all` | Generate `reports/RS5.bit` |
| `make xsa` | Build the bitstream, export `reports/RS5.xsa` and extract `build/psu_init.tcl` |
| `make bridge` | Build the standalone A53 firmware in `build/bridge.elf` |
| `make xsa bridge APP=newlib/examples/hello` | Prepare all files for a later `make flash APP=newlib/examples/hello` |
| `make test-uart` | Run the UART echo simulation in XSim |

### Tools and project regeneration

- For standalone GNU tools use
  `make bridge AARCH64_CC=aarch64-none-elf-gcc AARCH64_LD=aarch64-none-elf-ld`.
- `VIVADO=/path/to/Vivado/2024.2/bin/vivado` also locates the companion
  tools. Override `XSDB` or `HW_SERVER_BIN` if they are installed separately.
- When the Vivado version changes, Make recreates the project and the
  `kria_ps` block design before synthesis. This keeps the PS and reset IP
  revisions in sync with the bitstream and XSA. No `make clean` is needed.
- `make create-project-force` replaces the generated Vivado project.
  Keep permanent changes in the Tcl scripts and source files.
- `make clean` removes `build/`, `reports/` and temporary Vivado files.
  The next build recreates the project from Tcl.

### JTAG and serial port selection

- `HW_SERVER` defaults to `localhost:3121`. A single K26 is selected
  automatically even with other FPGA boards connected. With multiple K26
  boards, the script lists their cable serials and stops before reset.
  Add `HW_TARGET=Xilinx/<serial>` or `HW_TARGET=<serial>` to the Make
  command to select one.
- `SERIAL` selects the UART monitor independently. The defaults are
  `SERIAL=/dev/ttyUSB1` and `BAUD=115200`.
