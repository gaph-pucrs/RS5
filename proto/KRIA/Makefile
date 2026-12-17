# KR260 platform configuration
PLATFORM_NAME     := KR260
RTL_FILELIST_NAME := kria.f
PLATFORM_TOP      := RS5_FPGA_Platform_KRIA.sv
EXPECTED_PART     := xck26-sfvc784-2LV-c
EXPECTED_TOP      := RS5_KRIA_TOP

# The KR260 Vivado project is generated from Tcl.
PROJECT_DIR = $(BUILD_DIR)/vivado
XDC_SOURCES = $(PLATFORM_DIR)/constraints/constraint.xdc
FLASH_TARGET := run-ps
ECHO_APP := baremetal/examples/UART_RX
ECHO_BIN := asm.bin
ifeq ($(APP),$(ECHO_APP))
APP_BIN ?= $(ECHO_BIN)
endif

include ../common/common.mk

KRIA_TCL := $(PLATFORM_DIR)/create_project.tcl
XSA      := $(REPORT_DIR)/RS5.xsa
PSU_INIT := $(BUILD_DIR)/psu_init.tcl
BRIDGE   := $(BUILD_DIR)/bridge.elf
TEST_DIR := $(BUILD_DIR)/uart-test

# Find XSDB and the standalone LLVM tools alongside the selected Vivado.
VIVADO_BIN := $(dir $(shell command -v "$(VIVADO)" 2>/dev/null))
LLVM_BIN   := $(dir $(lastword $(wildcard $(VIVADO_BIN)../tps/llvm/*/lnx64/bin/ld.lld)))
XSDB       ?= $(or $(wildcard $(VIVADO_BIN)xsdb),xsdb)
HW_SERVER_BIN ?= $(or $(wildcard $(VIVADO_BIN)hw_server),hw_server)

AARCH64_CC ?= $(or $(wildcard $(LLVM_BIN)clang),clang)
ifneq ($(findstring clang,$(notdir $(AARCH64_CC))),)
AARCH64_FLAGS := --target=aarch64-none-elf
AARCH64_LD ?= $(or $(wildcard $(LLVM_BIN)ld.lld),ld.lld)
else
AARCH64_LD ?= $(patsubst %gcc,%ld,$(AARCH64_CC))
endif

.PHONY: create-project create-project-force xsa bridge run-ps program test-uart kria-help
.DELETE_ON_ERROR:

help: kria-help
kria-help:
	@echo "KR260 commands"
	@echo "  make xsa bridge APP=newlib/examples/hello    Build all JTAG inputs offline"
	@echo "  make run-ps APP=newlib/examples/hello        Reset the board and run over JTAG"
	@echo "  make run-ps APP=$(ECHO_APP)  Run UART echo over J4 and PMOD1"
	@echo "  make test-uart                              Simulate echo without a board"
	@echo "  Open make monitor before programming. Both flash and program call run-ps."
	@echo ""

# Opening an old XPR can update its version while leaving kria_ps.bd locked.
# Regenerate the design before synthesis whenever the Vivado release changes.
VIVADO_VERSION := $(shell "$(VIVADO)" -version 2>/dev/null | awk 'tolower($$1) == "vivado" {print $$2}')
VIVADO_STAMP := $(BUILD_DIR)/.vivado-$(VIVADO_VERSION)

$(VIVADO_STAMP):
	@test -n "$(VIVADO_VERSION)" || { echo "Cannot determine Vivado version. Check VIVADO or PATH." >&2; exit 1; }
	@mkdir -p "$(BUILD_DIR)"
	@rm -f "$(BUILD_DIR)"/.vivado-*
	@touch "$@"

create-project: $(PROJECT_XPR)
$(PROJECT_XPR) create-project-force: $(KRIA_TCL) $(IP_RECIPES) $(VIVADO_STAMP)
	cd "$(BUILD_DIR)" && "$(VIVADO)" -mode batch -source "$(KRIA_TCL)" \
		-tclargs "$(PROJECT_XPR)" "$(EXPECTED_PART)" -force

# prepare_project.tcl and the BRAM recipe read memimage.coe beside the XPR.
prepare: create-project mem
$(MEM_STAMP): $(KRIA_TCL)
$(SYNTH_DCP): $(PROJECT_XPR) $(PLATFORM_DIR)/RS5_FPGA_Platform_KRIA_Core.sv

xsa: $(PSU_INIT)
$(XSA): $(BITSTREAM) $(PLATFORM_DIR)/export_xsa.tcl
	"$(VIVADO)" -mode batch -source "$(PLATFORM_DIR)/export_xsa.tcl" \
		-tclargs "$(PROJECT_XPR)" "$@"

$(PSU_INIT): $(XSA)
	unzip -p "$<" psu_init.tcl > "$@"
	@test -s "$@"

bridge: $(BRIDGE)
$(BRIDGE): bridge/bridge.c bridge/start.S bridge/link.ld
	@mkdir -p "$(BUILD_DIR)"
	"$(AARCH64_CC)" $(AARCH64_FLAGS) -mcpu=cortex-a53 -O2 -ffreestanding \
		-mgeneral-regs-only -mstrict-align -fno-stack-protector -Wall -Wextra \
		-c bridge/bridge.c -o "$(BUILD_DIR)/bridge.o"
	"$(AARCH64_CC)" $(AARCH64_FLAGS) -c bridge/start.S -o "$(BUILD_DIR)/start.o"
	"$(AARCH64_LD)" -T bridge/link.ld -o "$@" "$(BUILD_DIR)/start.o" "$(BUILD_DIR)/bridge.o"

# Use a separate memory image and IP directory so a test never changes APP.
test-uart:
	$(MAKE) -C "$(ROOT_DIR)/app/$(ECHO_APP)"
	$(MAKE) prepare BUILD_DIR="$(TEST_DIR)" APP="$(ECHO_APP)" APP_BIN="$(ECHO_BIN)"
	bash tests/uart.sh "$(VIVADO_BIN)" "$(TEST_DIR)"

# One XSDB session owns PS initialization, PL programming and A53 startup.
program: run-ps
run-ps: $(BRIDGE) $(PSU_INIT)
	"$(XSDB)" "$(PLATFORM_DIR)/run_ps.tcl" "$(BITSTREAM)" "$(PSU_INIT)" \
		"$(BRIDGE)" "$(HW_SERVER)" "$(HW_TARGET)" "$(HW_SERVER_BIN)"

# Vivado can leave these implementation diagnostics in the working directory.
.PHONY: clean-kria
clean: clean-kria
clean-kria:
	rm -rf "$(PLATFORM_DIR)/cong"
	rm -f "$(PLATFORM_DIR)/clockInfo.txt"
