# RS5 on the Kria KR260

The RS5 runs at **200 MHz** by default, boots from 64 KiB of BRAM and sends
every UART byte to both the J4 micro-USB console and PMOD1 (J2). Both
connections use **115200 baud, 8N1, no flow control**. Either can send
data back to the RS5. Use one transmitter at a time.

> **Maximum validated frequency.** RS5 reached **230 MHz** on the KR260
> with CoreMark, branch prediction and forwarding enabled. The timing
> margin depends on the application, hardware configuration and Vivado
> version. See [RS5 clock and timing](#rs5-clock-and-timing).

## Requirements

Use GNU Make, Git, Python 3, `unzip`, the RS5 RISC-V toolchain and Vivado
with the KR260 SOM board files. `make monitor` uses `tio`.

**You can build and run RS5 without Vitis, a BSP or a Linux image on the
KR260.** The Vivado 2024.2 and 2025.2.1 Linux installations tested here
include Clang and LLD for building the A53 firmware, plus XSDB and
`hw_server` for JTAG. Make invokes XSDB only when starting the board.
Once XSDB disconnects, the firmware keeps forwarding UART traffic.

## Run RS5 on the KR260

Connect the J4 micro-USB data cable and start two terminals in the RS5
repository root.

### Terminal 1 — UART monitor

Open the UART **before programming**. Make finds J4 by its USB identifier,
so the Linux `ttyUSB` number can change between connections.

```bash
cd proto/KRIA
make monitor
```

Wait for `tio` to connect at 115200 baud and leave it open. If Make cannot
identify a single J4 console, see
[JTAG and serial port selection](#jtag-and-serial-port-selection).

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
make flash
```

The default application is CoreMark (`baremetal/benchmarks/coremark`).
The programming terminal should report `A53 UART bridge ready`. Look for
`Starting CoreMark` and `CoreMark Finished` in the monitor. CoreMark prints
once and halts. If the monitor connected too late, leave it open and run
`make flash` again. `make run-ps` and `make program` use the same startup
sequence.

For a shorter message, keep the monitor open and run the following
command in terminal 2. Expect `Hello World!` on J4 and PMOD1.

```bash
make flash APP=newlib/examples/hello
```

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

## Load the UART_RX example

CoreMark and Hello World only print. The interrupt-driven
[UART_RX example](../../app/baremetal/examples/UART_RX/asm.S) uses
`asm.bin`, which the KR260 Makefile selects automatically.

```bash
make flash APP=baremetal/examples/UART_RX
```

## How the board starts

1. [create_project.tcl](create_project.tcl) builds the processing system
   (PS) block design in `build/vivado/RS5.xpr`. The PS supplies the
   Clocking Wizard in the programmable logic (PL) with a 100 MHz reference.
   The wizard drives RS5 and `proc_sys_reset`. Reset deasserts synchronously
   after the clock locks and the A53 releases `pl_resetn0`. The PS UARTs
   retain their 100 MHz references. UART0 uses EMIO and UART1 uses MIO 36/37.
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
the PL. The PS still supplies the reference clock, and the A53 firmware releases
the RS5 from reset. Loading only `RS5.bit` skips that initialization.

## RS5 clock and timing

`CLK_MHZ` requests the RS5 clock in whole MHz and defaults to **200**.
Use `make flash` for 200 MHz or `make flash CLK_MHZ=230` for 230 MHz.
The PS reference clock and both PS UART clocks remain at 100 MHz.
The Clocking Wizard can round the requested frequency. Project creation
stops if the difference exceeds 0.1%. Vivado passes the generated
frequency in Hz to [RS5_KRIA_TOP](RS5_FPGA_Platform_KRIA.sv),
which rounds the UART divisor to the nearest clock cycle for 115200 baud.
The divisor is 1736 clocks per bit at 200 MHz and 1997 at 230 MHz.

From `proto/KRIA`, use `make impl` to check timing without programming
the board. Keep the same `CLK_MHZ` and `APP` when building the bitstream
or running `make flash`. The shared [report script](../common/tcl/reports.tcl)
writes `timing_summary.rpt`, `utilization.rpt` and `power.rpt` to `reports/`.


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

### Tools and project regeneration

- For standalone GNU tools use
  `make bridge AARCH64_CC=aarch64-none-elf-gcc AARCH64_LD=aarch64-none-elf-ld`.
- `VIVADO=/path/to/Vivado/2024.2/bin/vivado` also locates the companion
  tools. Override `XSDB` or `HW_SERVER_BIN` if they are installed separately.
- When the Vivado version or `CLK_MHZ` changes, Make recreates the project
  and the `kria_ps` block design before synthesis. No `make clean` is needed.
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
- `make monitor` uses the J4 FTDI interface 01 at `BAUD=115200`. It looks for
  `/dev/serial/by-id/usb-Xilinx_KR_Carrier_Card_*-if01-port0` and opens the
  matching path only when there is exactly one. This excludes the other
  interfaces on the carrier and unrelated USB adapters.
- `SERIAL` overrides automatic selection independently of `HW_TARGET`. If
  several boards match, Make lists their paths. Choose the J4 path for
  the board you intend to program. If no path matches, check the cable or
  specify the serial device directly. Offline builds need no serial device.

To preview the selected port without opening it, run `make -n monitor`.
List the available paths with `ls -l /dev/serial/by-id/`. For example,
if the desired interface currently points to `/dev/ttyUSB3`, use
`make monitor SERIAL=/dev/ttyUSB3`. A full path under `/dev/serial/by-id/`
also works and stays valid when the USB device number changes. To close
the monitor, press `Ctrl+T` followed by `q`.
