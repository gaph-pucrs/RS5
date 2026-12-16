# RS5 on the Kria KR260

The RS5 boots from BRAM and sends every UART byte to both the J4 micro-USB
console and PMOD1 (J2). Both connections use **115200 baud, 8N1, no flow
control**. Either can send data back to the RS5. Use one transmitter at a time.

## Run the hello example

Use GNU Make, Git, Python 3, unzip, the RS5 RISC-V toolchain and Vivado with
the KR260 SOM board files. The Linux installations of Vivado 2024.2 and
2025.2.1 used here include XSDB, hw_server, Clang and LLD. These tools
build and launch the standalone A53 firmware directly. No BSP or Linux
image is required.

Connect the J4 data cable. In the first terminal, open the UART **before**
programming so the one-shot message is visible. Use the KR carrier's FTDI
interface 01. Check the actual device number with `ls -l /dev/serial/by-id/`.

```bash
cd proto/KRIA
make monitor SERIAL=/dev/ttyUSB1
```

In a second terminal, add the tools to your path and run the application.
Adjust the installation paths for your machine.

```bash
cd proto/KRIA
export PATH="/soft64/xilinx/ferramentas/Vivado/2024.2/bin:/soft64/util/riscv64-elf/16.1.0-gaph/bin:$PATH"
make run-ps APP=newlib/examples/hello
```

**Programming resets the entire MPSoC and stops any running OS.** The JTAG
load is temporary and leaves the contents of the SD card and QSPI unchanged.
`make flash` and `make program` invoke the same sequence as `make run-ps`.

Expect `Hello World!` followed by a newline on both outputs. The bridge
adds no banner. To repeat, run the same command with the same `APP`.
The default application when `APP` is omitted is CoreMark.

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

```bash
make run-ps APP=baremetal/examples/UART_RX
```

Type a character in the USB terminal and look for it on both terminals.
Then try the PMOD terminal. Disable local echo in the terminal. The RS5
reads its one-byte RX register at `0x80005000` on PLIC interrupt 2 and
writes the received byte to `0x80001000` for transmission.

Run `make test-uart` for a board-free XSim test. It runs the same echo
program in the RS5 RTL, supplies a simulated PS clock, reset and EMIO UART,
and checks both serial outputs for bytes sent via each input. The test uses
`build/uart-test/` independently of the bitstream application. It does not
exercise the A53 firmware, the FTDI chip or the wiring.

## How the board starts

1. [create_project.tcl](create_project.tcl) builds the PS block design in
   `build/vivado/RS5.xpr`. The PS supplies a 100 MHz PL clock and an
   active-low reset synchronized by `proc_sys_reset`. The RS5 UART uses
   868 clocks per bit. UART0 connects via EMIO and UART1 uses MIO 36/37.
2. Vivado generates `reports/RS5.bit` and exports `reports/RS5.xsa`.
   Make extracts `build/psu_init.tcl` from this XSA so the initialization
   matches the hardware. The board preset includes DDR initialization.
3. [run_ps.tcl](run_ps.tcl) finds the K26 configuration target (`PS TAP`)
   and keeps all XSDB operations on that JTAG cable. It selects `PSU` to
   boot in JTAG mode, initialize the PS, remove PS/PL isolation and assert
   `pl_resetn0`. It then selects `PS TAP` to load the bitstream and
   Cortex-A53 core 0 to start `build/bridge.elf`.
4. The [bridge](bridge/bridge.c) runs from OCM at `0xFFFC0000`, sets up
   both PS UARTs and releases RS5 through GPIO bank 5 bit 31. XSDB checks
   [DATA_5](https://docs.amd.com/r/en-US/ug1087-zynq-ultrascale-registers/DATA_5-GPIO-Register)
   before disconnecting. The A53 continuously forwards bytes in both directions.

Use the full startup sequence even for PMOD. PMOD data goes directly
through PL, while the PS still supplies the clock and releases reset.

## Build options

- `make bridge` builds just the A53 firmware. For standalone GNU tools use
  `make bridge AARCH64_CC=aarch64-none-elf-gcc AARCH64_LD=aarch64-none-elf-ld`.
- `make xsa bridge APP=newlib/examples/hello` builds everything needed for
  a later download without accessing hardware. `make bit` builds only
  the PL bitstream and its prerequisites.
- `VIVADO=/path/to/Vivado/2024.2/bin/vivado` also locates the companion
  tools. Override `XSDB` or `HW_SERVER_BIN` if they are installed separately.
- When the Vivado version changes, Make recreates the project and the
  `kria_ps` block design before synthesis. This keeps the PS and reset IP
  revisions in sync with the bitstream and XSA. No `make clean` is needed.
- `HW_SERVER` defaults to `localhost:3121`. A single K26 is selected
  automatically even with other FPGA boards connected. With multiple K26
  boards, the script lists their cable serials and stops before reset.
  Add `HW_TARGET=Xilinx/<serial>` or `HW_TARGET=<serial>` to the Make
  command to select one. `SERIAL` selects the UART monitor independently.
- After editing an application, run `make app` with its `APP` setting before
  rebuilding the FPGA. `make clean` removes `build/`, `reports/` and
  temporary Vivado files. The next build recreates the project from Tcl.
