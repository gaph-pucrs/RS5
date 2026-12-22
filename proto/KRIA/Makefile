# KR260 platform configuration
PLATFORM_NAME     := KR260
RTL_FILELIST_NAME := kria.f
PLATFORM_TOP      := RS5_FPGA_Platform_KRIA.sv
EXPECTED_PART     := xck26-sfvc784-2LV-c
EXPECTED_TOP      := RS5_KRIA_TOP
PROJECT_DIR       = $(BUILD_DIR)/vivado
XDC_SOURCES       = $(PLATFORM_DIR)/constraints/constraint.xdc
FLASH_TARGET      := run-ps
CLK_MHZ           ?= 200

ECHO_APP := baremetal/examples/UART_RX
ifeq ($(APP),$(ECHO_APP))
APP_BIN ?= asm.bin
endif

# J4 is FTDI interface 01. Leave SERIAL recursive so only the shared
# monitor recipe needs a connected board, and an explicit SERIAL wins.
KRIA_UARTS := $(wildcard /dev/serial/by-id/usb-Xilinx_KR_Carrier_Card_*-if01-port0)
ifeq ($(words $(KRIA_UARTS)),1)
SERIAL ?= $(KRIA_UARTS)
else ifeq ($(KRIA_UARTS),)
SERIAL ?= $(error No KR260 J4 UART found. Check the USB cable or run make monitor SERIAL=/dev/ttyUSBn)
else
SERIAL ?= $(error Multiple KR260 J4 UARTs found. Set SERIAL to one of $(KRIA_UARTS))
endif

include $(dir $(lastword $(MAKEFILE_LIST)))../common/common.mk

.PHONY: create-project create-project-force xsa bridge run-ps program kria-help clean-kria
.DELETE_ON_ERROR:

help: kria-help
kria-help:
	@echo "KR260 uses CLK_MHZ=$(CLK_MHZ) for RS5 and 100 MHz for the PS UARTs."
	@echo "  The highest validated RS5 clock with CoreMark was 230 MHz."
	@echo "  make monitor      Open J4 automatically before flash. Use SERIAL=<path> to select a port."
	@echo "  make xsa bridge   Build the bitstream, PS initialization and A53 firmware offline"
	@echo "  make flash        Reset and run over JTAG (aliases: run-ps, program)"
	@echo "  make flash APP=$(ECHO_APP)  Load the UART_RX example"

# The serial monitor can start without invoking Vivado.
ifneq ($(MAKECMDGOALS),monitor)
VIVADO_BIN := $(dir $(shell command -v "$(VIVADO)" 2>/dev/null))
VIVADO_VERSION := $(shell "$(VIVADO)" -version 2>/dev/null | awk 'tolower($$1) == "vivado" {print $$2}')
endif
CONFIG_STAMP := $(BUILD_DIR)/.vivado-$(VIVADO_VERSION)-$(CLK_MHZ)MHz-defaults

$(CONFIG_STAMP):
	@test -n "$(VIVADO_VERSION)" || { echo "Check VIVADO or PATH." >&2; exit 1; }
	@mkdir -p "$(BUILD_DIR)"
	@rm -f "$(BUILD_DIR)"/.vivado-*
	@touch "$@"

create-project: $(PROJECT_XPR)
$(PROJECT_XPR) create-project-force: $(PLATFORM_DIR)/create_project.tcl $(IP_RECIPES) $(CONFIG_STAMP)
	cd "$(BUILD_DIR)" && "$(VIVADO)" -mode batch -source "$<" \
		-tclargs "$(PROJECT_XPR)" "$(EXPECTED_PART)" "$(CLK_MHZ)" -force

prepare: create-project mem
$(SYNTH_DCP): $(PROJECT_XPR) $(PLATFORM_DIR)/RS5_FPGA_Platform_KRIA_Core.sv

XSA := $(REPORT_DIR)/RS5.xsa
PSU_INIT := $(BUILD_DIR)/psu_init.tcl
xsa: $(PSU_INIT)
$(XSA): $(PLATFORM_DIR)/export_xsa.tcl $(BITSTREAM)
	"$(VIVADO)" -mode batch -source "$<" -tclargs "$(PROJECT_XPR)" "$@"

$(PSU_INIT): $(XSA)
	unzip -p "$<" psu_init.tcl > "$@"
	@test -s "$@"

# Use Vivado's standalone LLVM tools or an external AArch64 cross compiler.
LLVM_BIN := $(dir $(lastword $(wildcard $(VIVADO_BIN)../tps/llvm/*/lnx64/bin/ld.lld)))
AARCH64_CC ?= $(LLVM_BIN)clang
ifneq ($(findstring clang,$(notdir $(AARCH64_CC))),)
AARCH64_FLAGS := --target=aarch64-none-elf
AARCH64_LD ?= $(LLVM_BIN)ld.lld
else
AARCH64_LD ?= $(patsubst %gcc,%ld,$(AARCH64_CC))
endif

BRIDGE := $(BUILD_DIR)/bridge.elf
bridge: $(BRIDGE)
$(BRIDGE): bridge/link.ld bridge/start.S bridge/bridge.c
	@mkdir -p "$(BUILD_DIR)"
	cd "$(BUILD_DIR)" && "$(AARCH64_CC)" $(AARCH64_FLAGS) -mcpu=cortex-a53 -O2 \
		-ffreestanding -mgeneral-regs-only -mstrict-align -fno-stack-protector -Wall -Wextra \
		-c "$(PLATFORM_DIR)/bridge/start.S" "$(PLATFORM_DIR)/bridge/bridge.c"
	"$(AARCH64_LD)" -T "$<" -o "$@" "$(BUILD_DIR)/start.o" "$(BUILD_DIR)/bridge.o"

XSDB ?= $(or $(wildcard $(VIVADO_BIN)xsdb),xsdb)
HW_SERVER_BIN ?= $(or $(wildcard $(VIVADO_BIN)hw_server),hw_server)
program: run-ps
run-ps: $(BRIDGE) $(PSU_INIT)
	"$(XSDB)" "$(PLATFORM_DIR)/run_ps.tcl" "$(BITSTREAM)" "$(PSU_INIT)" \
		"$(BRIDGE)" "$(HW_SERVER)" "$(HW_TARGET)" "$(HW_SERVER_BIN)"

clean: clean-kria
clean-kria:
	rm -rf "$(PLATFORM_DIR)/cong"
	rm -f "$(PLATFORM_DIR)/clockInfo.txt"
