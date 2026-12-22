# RS5 FPGA Prototyping

FPGA prototyping is organized per platform. Each supported board has its
own Vivado project, top-level RTL file and Makefile, while sharing the
common FPGA automation scripts.

Use the [automated flow](#automated-flow) for Nexys A7, NetFPGA SUME and
AMD Kria KR260. The [manual Vivado flow](#manual-vivado-flow) covers Nexys
and SUME. The [KR260 guide](KRIA/README.md) explains how to initialize the
processing system (PS) and program the programmable logic (PL) over JTAG.

---

## Directory structure

```text
proto/
├── README.md
│
├── common/                     shared by every platform
│   ├── common.mk               Make flow (included by each platform Makefile)
│   ├── init_mem.py
│   ├── rtl/                    Peripherals, UART, Debouncer, fpga_common.f
│   └── tcl/                    prepare_project, ip_manage, synth, impl, reports, build, program
│
├── Nexys_A7/
│   ├── Makefile                platform settings + include ../common/common.mk
│   ├── RS5.xpr
│   ├── RS5_FPGA_Platform_NEXYS.sv
│   ├── RS5.srcs/               constraints and IP .xci files
│   ├── filelists/              nexys.f, constraints.f, ips.f
│   ├── ips/                    IP recreation scripts
│   ├── build/                  generated: checkpoints and Make stamps
│   └── reports/                generated: RS5.bit and .rpt reports
│
├── NetFPGA_SUME/               same layout as Nexys_A7 (sume.f, RS5_FPGA_Platform_SUME.sv)
└── KRIA/
    ├── Makefile                KR260 build, JTAG and UART test targets
    ├── RS5_FPGA_Platform_KRIA.sv
    ├── RS5_FPGA_Platform_KRIA_Core.sv
    ├── create_project.tcl      Vivado project and PS block design
    ├── export_xsa.tcl          hardware description for PS initialization
    ├── run_ps.tcl              XSDB startup sequence
    ├── bridge/                 standalone Cortex-A53 UART firmware
    ├── constraints/            PMOD1 pin assignments
    ├── filelists/              kria.f, constraints.f, ips.f
    ├── ips/                    IP recreation scripts
    ├── tests/                  XSim UART echo test
    ├── build/                  generated project, checkpoints and firmware
    └── reports/                generated bitstream, XSA and reports
```

Platform-specific files are kept inside their corresponding directories,
while common RTL and automation scripts are shared.

## Requirements

- Xilinx Vivado
- GNU Make
- Python 3
- Git
- RISC-V toolchain
- `tio` for UART monitoring

The KR260 also uses the KR260 SOM board files, `unzip`, an AArch64
compiler and linker, and XSDB for JTAG startup. The tested Vivado
installations include the AArch64 tools and XSDB. See the
[KR260 requirements](KRIA/README.md#requirements) for details.

# Automated flow

The automated flow is controlled by a Makefile inside each platform
directory.

Make determines which stages need rebuilding. Vivado runs the Tcl scripts
for project preparation, synthesis, implementation, reports and bitstream
generation. The [programming step](#fpga-programming) depends on the board.

---

## Selecting a platform

From the repository root, choose a board and run the remaining Make
commands from its directory.

### NetFPGA SUME

```bash
cd proto/NetFPGA_SUME
```

### Nexys A7

```bash
cd proto/Nexys_A7
```

### KR260

```bash
cd proto/KRIA
```

Make generates the project from Tcl. See the [KR260 guide](KRIA/README.md)
for the USB and PMOD1 connections, tool setup and UART echo test.

---

## Building the FPGA

Running `make` is equivalent to `make impl APP=baremetal/benchmarks/coremark`.
It runs through implementation and generates reports. To build a bitstream
for another application, pass its path relative to `app/` as `APP`.

```bash
make bit APP=newlib/examples/hello
```

---

## Build dependency chain

The FPGA build follows the dependency chain:

```text
application binary
       |
       v
  memimage.coe
       |
       v
post_synth.dcp
       |
       v
post_route.dcp
       |
       v
    RS5.bit
```

Each platform stores checkpoints and Make stamps in `build/` and writes
the bitstream and implementation reports to `reports/`.

```text
build/
├── post_synth.dcp
└── post_route.dcp
reports/
├── RS5.bit
└── *.rpt
```

GNU Make uses these files and their dependencies to determine whether a
stage needs to be executed again.

On the KR260, `make xsa` also exports `reports/RS5.xsa` and extracts
`build/psu_init.tcl`. The independent `make bridge` target builds
`build/bridge.elf`. Run `make xsa bridge APP=newlib/examples/hello` to
prepare all JTAG inputs without using XSDB or connecting a board.

Repeating `make bit` with the same application and unchanged build inputs
reuses the existing bitstream.

---

## Application build

To explicitly compile the selected application:

```bash
make app APP=newlib/examples/hello
```

The application is built from:

```text
app/<application-path>/
```

For example:

```text
app/baremetal/benchmarks/coremark/
app/newlib/examples/hello/
```

### Application source changes

The FPGA build compiles the application if the binary is missing. After
editing application sources, explicitly rebuild the binary and use the
same `APP` for the next FPGA target.

```bash
make app APP=newlib/examples/hello
make bit APP=newlib/examples/hello
```

This ensures that the application binary used to generate `memimage.coe`
contains the latest software changes.

---

## BRAM initialization

The script `common/init_mem.py` converts the selected application binary
into `memimage.coe` next to the platform's Vivado project. The KR260 uses
`KRIA/build/vivado/memimage.coe`.

To generate the memory image explicitly:

```bash
make mem APP=baremetal/benchmarks/coremark
```

The automated flow configures the BRAM initialization during synthesis.

---

## Project and IP preparation

On Nexys A7 and SUME, `make prepare` expects an existing `memimage.coe`.
To inspect a project before synthesis, run these commands on any board.

```bash
make mem APP=newlib/examples/hello
make prepare APP=newlib/examples/hello
```

On the KR260, `make prepare` already depends on `make mem` and
`make create-project`. It generates `build/vivado/RS5.xpr` from
[create_project.tcl](KRIA/create_project.tcl). When the Vivado release
changes, Make regenerates the project and the PS block design before
synthesis to avoid locked IPs.

This stage uses:

```text
common/tcl/prepare_project.tcl
common/tcl/ip_manage.tcl
```

The project preparation script handles:

- RTL sources
- include directories
- constraints
- FPGA part validation
- top-module configuration

The IP management script handles the IPs required by the selected platform.

Project preparation is automatically executed when synthesis needs to be
rebuilt, so running `make prepare` manually is normally unnecessary.

---

## Synthesis

To run only the required stages up to synthesis:

```bash
make synth APP=newlib/examples/hello
```

The synthesis stage generates:

```text
build/post_synth.dcp
```

The corresponding shared script is:

```text
common/tcl/synth.tcl
```

---

## Implementation

To run the required stages up to implementation:

```bash
make impl APP=newlib/examples/hello
```

Implementation uses the synthesis checkpoint and generates:

```text
build/post_route.dcp
```

The corresponding shared script is:

```text
common/tcl/impl.tcl
```

This stage performs the main implementation operations, including placement
and routing.

Generated reports are written to the reports directory.

---

## Bitstream generation

To generate the FPGA bitstream:

```bash
make bit APP=newlib/examples/hello
```

The generated bitstream is:

```text
reports/RS5.bit
```

The corresponding shared script is:

```text
common/tcl/build.tcl
```

The default target stops after implementation and reports.

---

## FPGA programming

Open [the UART monitor](#serial-monitoring) in another terminal before
programming to catch the first message. **Programming the KR260 resets
the entire MPSoC and stops any running OS.** The following command builds
the required files and programs the selected board.

```bash
make flash APP=newlib/examples/hello
```

| Platform | Programming script | JTAG selection |
| --- | --- | --- |
| Nexys A7 | [program.tcl](common/tcl/program.tcl) in Vivado | `EXPECTED_DEVICE=xc7a100t` |
| NetFPGA SUME | [program.tcl](common/tcl/program.tcl) in Vivado | `EXPECTED_DEVICE=xc7vx690t` |
| KR260 | [run_ps.tcl](KRIA/run_ps.tcl) in XSDB | K26 `PS TAP`, `PSU` and Cortex-A53 core 0 on the same cable |

On the KR260, `make flash` and `make program` invoke `make run-ps`.
XSDB initializes the PS, loads the bitstream and starts the A53 UART
bridge, then disconnects. Use the same sequence for PMOD1 because the
PS supplies the RS5 clock and the A53 firmware releases reset. The JTAG
load is temporary. No Vitis installation is required.

The KR260 script automatically selects a single K26 even when other
FPGA boards are connected. If it finds multiple K26 boards, it lists
their cables and stops before reset. Use `HW_TARGET` to select a cable
and `SERIAL` to select the UART port independently.

---

## Serial monitoring

Run the monitor in a separate terminal in the same platform directory.
It defaults to `/dev/ttyUSB1` at 115200 baud.

```bash
make monitor
```

To use a different serial device, specify its path.

```bash
make monitor SERIAL=/dev/ttyUSB0
```

Use `ls -l /dev/serial/by-id/` to find a persistent device path. The
KR260 J4 console uses FTDI interface 01. To exit `tio`, press `Ctrl+T`
followed by `q`.

---

## Cleaning generated files

To remove the generated FPGA build products:

```bash
make clean
```

This removes the platform's `build/` and `reports/` directories, `.Xil/`
and Vivado logs and journals. Nexys A7 and SUME keep their versioned
`RS5.xpr` projects. The KR260 project, A53 firmware and UART test files
live under `build/` and are regenerated as needed. Application binaries
under `app/` are left intact.

---

## Available Make targets

Run `make help` in the platform directory to see the available commands.

```text
make            implementation and reports (same as make impl)
make app        compile the selected application
make mem        generate memimage.coe beside the Vivado project
make prepare    prepare the Vivado project and required IPs
make synth      generate build/post_synth.dcp
make impl       generate build/post_route.dcp and reports
make reports    generate timing, utilization and power reports
make bit        generate reports/RS5.bit (same as make all)
make flash      build if necessary and program the FPGA
make monitor    open the UART serial monitor
make clean      remove generated FPGA build products
make help       display the available commands
```

The [KR260 build options](KRIA/README.md#build-options) also cover
`make xsa`, `make bridge` and `make test-uart`.

---

## Platform Makefile variables

Some useful variables can be overridden directly from the command line.

### Application

```bash
make APP=newlib/examples/hello
```

The default is `APP=baremetal/benchmarks/coremark`. The binary defaults
to the last component of `APP` with a `.bin` suffix. Use `APP_BIN` for
another filename. The KR260 Makefile selects `asm.bin` automatically for
`APP=baremetal/examples/UART_RX`.

### Vivado executable

```bash
make VIVADO=vivado
```

### Python executable

```bash
make PYTHON=python3
```

### Serial device

```bash
make monitor SERIAL=/dev/ttyUSB0
```

### Baud rate

```bash
make monitor BAUD=115200
```

### Hardware server

```bash
make flash HW_SERVER=localhost:3121
```

`HW_SERVER` defaults to `localhost:3121`. On the KR260, add
`HW_TARGET=Xilinx/<serial>` or `HW_TARGET=<serial>` to select a specific
JTAG cable. Replace `<serial>` with the serial number shown by the script.

Each platform Makefile defines the Vivado part (`EXPECTED_PART`) and
top-level module (`EXPECTED_TOP`). Nexys A7 and SUME also define the
JTAG device (`EXPECTED_DEVICE`).

---

# Manual Vivado flow

The manual steps below describe Nexys A7 and SUME. For KR260, use
`make prepare` to generate `build/vivado/RS5.xpr` for inspection and
follow the [PS startup sequence](KRIA/README.md#how-the-board-starts)
when programming.

Use Vivado directly to inspect the same sources, IPs, constraints and
reports used by the automated flow.

---

## 1. Build the application

From the RS5 repository root, compile CoreMark.

```bash
make -C app/baremetal/benchmarks/coremark
```

The binary is `app/baremetal/benchmarks/coremark/coremark.bin`. For a
different application, use its directory and binary in both steps.

---

## 2. Generate the BRAM initialization file

Enter the board directory with `cd proto/Nexys_A7` or
`cd proto/NetFPGA_SUME`. Run the remaining commands from that directory.

```bash
python3 ../common/init_mem.py ../../app/baremetal/benchmarks/coremark/coremark.bin memimage.coe
```

This generates `memimage.coe` beside the selected board's `RS5.xpr`.

---

## 3. Open the Vivado project

Open the selected board's `RS5.xpr` in the Vivado GUI.

---

## 4. Verify project sources and constraints

Both boards use the top module `RS5_FPGA_Platform`. Verify that the
project includes `RS5_FPGA_Platform_NEXYS.sv` for Nexys A7 or
`RS5_FPGA_Platform_SUME.sv` for SUME and the constraints listed in
`filelists/constraints.f`.

---

## 5. Update the BRAM initialization

Set the BRAM IP's initialization file to the `memimage.coe` generated
in step 2.

Whenever `memimage.coe` changes, regenerate the BRAM output products before
running synthesis so that the new application is included in the FPGA
image.

In the Vivado GUI this can be done through the BRAM IP options, including
resetting/regenerating output products when required.

---

## 6. Verify the required IPs

Check that every IP listed in the selected board's `filelists/ips.f`
has been generated. The board's `ips/` directory contains the Tcl recipes
for recreating missing IPs.

---

## 7. Run synthesis

Run synthesis from Vivado.

Verify that synthesis completes successfully before proceeding.

The automated equivalent is:

```bash
make synth APP=baremetal/benchmarks/coremark
```

---

## 8. Run implementation

Run implementation through routing.

The automated equivalent is:

```bash
make impl APP=baremetal/benchmarks/coremark
```

Review timing and utilization reports when required.

---

## 9. Generate the bitstream

Generate the FPGA bitstream from Vivado.

The automated equivalent is:

```bash
make bit APP=baremetal/benchmarks/coremark
```

---

## 10. Program the FPGA

For applications that print once at startup, open the
[UART monitor](#11-monitor-uart-output) before programming.

Open the Vivado Hardware Manager.

Connect to the hardware server and open the target board.

Select the correct FPGA in the JTAG chain and program it using the generated
bitstream.

The automated equivalent is:

```bash
make flash APP=baremetal/benchmarks/coremark
```

When using the NetFPGA SUME, ensure that the Virtex-7 FPGA is selected
instead of another programmable device in the JTAG chain.

---

## 11. Monitor UART output

Serial output uses 115200 baud.

For example:

```bash
tio /dev/ttyUSB1 -b 115200 --map ICRNL,INLCRNL
```

The serial device may vary between systems.

Available serial interfaces can be inspected with:

```bash
ls -l /dev/ttyUSB*
```

or:

```bash
ls -l /dev/serial/by-id/
```

The automated equivalent is:

```bash
make monitor
```

---

# Relationship between manual and automated flows

The Makefile automation performs the same main FPGA operations documented in
the manual flow.

```text
Manual operation                 Automated target
-----------------------------------------------------------
Build application               make app
Generate memimage.coe           make mem
Prepare project and IPs         make prepare
Run synthesis                   make synth
Run implementation              make impl
Generate bitstream              make bit
Program FPGA                    make flash
Open serial terminal            make monitor
```

---

# Automation scripts

The platform Makefiles include [common/common.mk](common/common.mk).
The shared Tcl scripts live in [common/tcl/](common/tcl/).

| Script | Responsibility |
| --- | --- |
| [prepare_project.tcl](common/tcl/prepare_project.tcl) | Add sources and constraints, check the part and set the top module |
| [ip_manage.tcl](common/tcl/ip_manage.tcl) | Check the IP manifest and recreate, upgrade and validate IPs as needed |
| [synth.tcl](common/tcl/synth.tcl) | Configure BRAM and write the synthesis checkpoint |
| [impl.tcl](common/tcl/impl.tcl) | Place and route the design and write the routed checkpoint |
| [reports.tcl](common/tcl/reports.tcl) | Generate timing, utilization and power reports |
| [build.tcl](common/tcl/build.tcl) | Write the bitstream from the routed checkpoint |
| [program.tcl](common/tcl/program.tcl) | Program Nexys A7 and SUME through Vivado Hardware Manager |

The KR260 adds [create_project.tcl](KRIA/create_project.tcl),
[export_xsa.tcl](KRIA/export_xsa.tcl) and [run_ps.tcl](KRIA/run_ps.tcl)
for [PS initialization and JTAG startup](KRIA/README.md#how-the-board-starts).

---

# Filelists

Each board has a `filelists/` directory. Its RTL filelist includes
[rtl/rtl.f](../rtl/rtl.f), [common/rtl/fpga_common.f](common/rtl/fpga_common.f)
and the board-specific sources. Paths inside each filelist are relative to
that file.

| Board | RTL | Constraints | IP manifest |
| --- | --- | --- | --- |
| Nexys A7 | [nexys.f](Nexys_A7/filelists/nexys.f) | [constraints.f](Nexys_A7/filelists/constraints.f) | [ips.f](Nexys_A7/filelists/ips.f) |
| NetFPGA SUME | [sume.f](NetFPGA_SUME/filelists/sume.f) | [constraints.f](NetFPGA_SUME/filelists/constraints.f) | [ips.f](NetFPGA_SUME/filelists/ips.f) |
| KR260 | [kria.f](KRIA/filelists/kria.f) | [constraints.f](KRIA/filelists/constraints.f) | [ips.f](KRIA/filelists/ips.f) |

---

# IP maintenance

During `make prepare`, [ip_manage.tcl](common/tcl/ip_manage.tcl) checks
the IPs in the board's `filelists/ips.f`. It reads recreation recipes
from that board's `ips/` directory. It writes `ip_status_before.rpt` and
`ip_status_after.rpt` in the `reports/` directory next to the Vivado
project. On the KR260 these reports are under `build/vivado/reports/`.

The [KR260 recipes](KRIA/ips/) reuse the [Nexys A7 recipes](Nexys_A7/ips/)
for the UART FIFO and both register banks. The script adapts the Vivado
version check in memory. KR260 has its own BRAM recipe. Its PS and reset
IPs belong to the `kria_ps` block design in [create_project.tcl](KRIA/create_project.tcl).

---

# Generated files

Paths are relative to the selected platform directory.

| Output | Location |
| --- | --- |
| BRAM image | `memimage.coe` on Nexys A7 and SUME, `build/vivado/memimage.coe` on KR260 |
| Checkpoints | `build/post_synth.dcp`, `build/post_route.dcp` |
| Timing, utilization and power | `reports/timing_summary.rpt`, `reports/utilization.rpt`, `reports/power.rpt` |
| Bitstream | `reports/RS5.bit` |
| KR260 project and hardware description | `build/vivado/RS5.xpr`, `reports/RS5.xsa` |
| KR260 PS initialization and firmware | `build/psu_init.tcl`, `build/bridge.elf` |
| KR260 UART simulation | `build/uart-test/` |

Git ignores the generated `build/` and `reports/` directories. See
[Cleaning generated files](#cleaning-generated-files) for the scope of
`make clean`.
