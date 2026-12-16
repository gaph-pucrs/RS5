SHELL := /bin/bash

# Shared FPGA flow; platform-specific values are defined by the including Makefile.
APP       ?= baremetal/benchmarks/coremark
VIVADO    ?= vivado
PYTHON    ?= python3
GIT       ?= git
TIO       ?= tio
HW_SERVER ?= localhost:3121
HW_TARGET ?=
SERIAL    ?= /dev/ttyUSB1
BAUD      ?= 115200

# This file is included by proto/<platform>/Makefile.
PLATFORM_DIR := $(abspath $(dir $(firstword $(MAKEFILE_LIST))))
COMMON_DIR   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
PROTO_DIR    := $(abspath $(COMMON_DIR)/..)
ROOT_DIR     := $(abspath $(PROTO_DIR)/..)

BUILD_DIR           := $(PLATFORM_DIR)/build
PROJECT_DIR         ?= $(PLATFORM_DIR)
PROJECT_XPR         := $(PROJECT_DIR)/RS5.xpr
RTL_FILELIST        := $(PLATFORM_DIR)/filelists/$(RTL_FILELIST_NAME)
CONSTRAINT_FILELIST := $(PLATFORM_DIR)/filelists/constraints.f
IP_MANIFEST         := $(PLATFORM_DIR)/filelists/ips.f
IP_DIR              := $(PLATFORM_DIR)/ips
APP_DIR             := $(ROOT_DIR)/app/$(APP)
APP_BIN             ?= $(notdir $(APP_DIR)).bin
MEM_INPUT           := $(APP_DIR)/$(APP_BIN)
APP_KEY             := $(subst /,_,$(APP))
# The memory image belongs to the selected FPGA platform.  Keeping it next
# to the platform project also matches the BRAM recipe and prepare_project.tcl.
MEM_COE             := $(PROJECT_DIR)/memimage.coe
REPORT_DIR          := $(PLATFORM_DIR)/reports

# ---------------------------------------------------------------------
# Vivado scripts
# ---------------------------------------------------------------------

PREPARE_TCL := $(COMMON_DIR)/tcl/prepare_project.tcl
IP_TCL      := $(COMMON_DIR)/tcl/ip_manage.tcl

SYNTH_TCL   := $(COMMON_DIR)/tcl/synth.tcl
IMPL_TCL    := $(COMMON_DIR)/tcl/impl.tcl
REPORT_TCL	:= $(COMMON_DIR)/tcl/reports.tcl
BUILD_TCL   := $(COMMON_DIR)/tcl/build.tcl

PROGRAM_TCL := $(COMMON_DIR)/tcl/program.tcl


# ---------------------------------------------------------------------
# Generated files
# ---------------------------------------------------------------------

SYNTH_DCP := $(BUILD_DIR)/post_synth.dcp
ROUTE_DCP := $(BUILD_DIR)/post_route.dcp
BITSTREAM := $(REPORT_DIR)/RS5.bit


MEM_STAMP := $(BUILD_DIR)/.mem-$(APP_KEY)

TIMING_RPT := $(REPORT_DIR)/timing_summary.rpt
UTIL_RPT   := $(REPORT_DIR)/utilization.rpt
POWER_RPT  := $(REPORT_DIR)/power.rpt

REPORT_STAMP := $(BUILD_DIR)/.reports

# ---------------------------------------------------------------------
# Sources
# ---------------------------------------------------------------------

RTL_SOURCES := $(shell find "$(ROOT_DIR)/rtl" \
	-type f \( \
	-name '*.sv' -o \
	-name '*.v' -o \
	-name '*.vhd' -o \
	-name '*.vh' -o \
	-name '*.svh' \
	\) 2>/dev/null)


RTL_SOURCES += $(shell find "$(ROOT_DIR)/RingBuffer/rtl" \
	-type f \( \
	-name '*.sv' -o \
	-name '*.v' \
	\) 2>/dev/null)


RTL_SOURCES += \
	$(COMMON_DIR)/rtl/Peripherals.sv \
	$(COMMON_DIR)/rtl/UART_RX_CTRL.sv \
	$(COMMON_DIR)/rtl/UART_TX_CTRL.vhd \
	$(COMMON_DIR)/rtl/Debouncer.vhd \
	$(PLATFORM_DIR)/$(PLATFORM_TOP)


XDC_SOURCES ?= $(shell find "$(PLATFORM_DIR)" \
	-type f -name '*.xdc' 2>/dev/null)


IP_RECIPES := $(wildcard $(IP_DIR)/*.tcl)


SOURCES := \
	$(RTL_SOURCES) \
	$(XDC_SOURCES) \
	$(IP_RECIPES) \
	$(RTL_FILELIST) \
	$(IP_MANIFEST) \
	$(CONSTRAINT_FILELIST)



# ---------------------------------------------------------------------
# Targets
# ---------------------------------------------------------------------

.DEFAULT_GOAL := impl


.PHONY: all help app mem prepare synth impl reports bit flash monitor clean


all: bit



help:
	@echo "RS5 $(PLATFORM_NAME) FPGA Automation"
	@echo ""
	@echo "Usage:"
	@echo "  make [target] APP=<application>"
	@echo ""
	@echo "Targets:"
	@echo "  all       Build bitstream"
	@echo "  app       Compile application"
	@echo "  mem       Generate memimage.coe"
	@echo "  prepare   Prepare Vivado project/IPs"
	@echo "  synth     Run synthesis"
	@echo "  impl      Run implementation and reports"
	@echo "  reports   Generate timing, utilization and power reports"
	@echo "  bit       Generate bitstream"
	@echo "  flash     Program FPGA"
	@echo "  monitor   Open UART monitor"
	@echo "  clean     Remove generated files"
	@echo ""
	@echo "Examples:"
	@echo "  make"
	@echo "  make bit APP=newlib/examples/hello"
	@echo "  make bit APP=baremetal/tests/riscv-tests APP_BIN=test.bin"
	@echo "  make reports APP=baremetal/benchmarks/coremark"
	@echo "  make flash APP=baremetal/benchmarks/coremark"



# ---------------------------------------------------------------------
# Application
# ---------------------------------------------------------------------

app:
	$(MAKE) -C "$(APP_DIR)"



# ---------------------------------------------------------------------
# Memory image
# ---------------------------------------------------------------------



$(MEM_INPUT):
	$(MAKE) -C "$(APP_DIR)"


$(MEM_STAMP): $(MEM_INPUT) $(COMMON_DIR)/init_mem.py
	@mkdir -p "$(BUILD_DIR)" "$(PROJECT_DIR)"
	@rm -f "$(BUILD_DIR)"/.mem-*
	@"$(PYTHON)" "$(COMMON_DIR)/init_mem.py" "$(MEM_INPUT)" "$(MEM_COE)"
	@touch "$@"


mem: $(MEM_STAMP)



# ---------------------------------------------------------------------
# Vivado preparation
# ---------------------------------------------------------------------

prepare:

	"$(GIT)" -C "$(ROOT_DIR)" submodule update --init --recursive

	"$(VIVADO)" \
	-mode batch \
	-source "$(PREPARE_TCL)" \
	-tclargs \
	"$(PROJECT_XPR)" \
	"$(RTL_FILELIST)" \
	"$(CONSTRAINT_FILELIST)" \
	"$(EXPECTED_PART)" \
	"$(EXPECTED_TOP)"


	"$(VIVADO)" \
	-mode batch \
	-source "$(IP_TCL)" \
	-tclargs \
	"$(PROJECT_XPR)" \
	check \
	"$(IP_MANIFEST)" \
	"$(IP_DIR)"



# ---------------------------------------------------------------------
# FPGA flow
# ---------------------------------------------------------------------

$(SYNTH_DCP): $(MEM_STAMP) $(SOURCES) $(SYNTH_TCL)

	@mkdir -p "$(BUILD_DIR)"

	$(MAKE) prepare

	"$(VIVADO)" \
	-mode batch \
	-source "$(SYNTH_TCL)" \
	-tclargs \
	"$(PROJECT_XPR)" \
	"$(MEM_COE)" \
	"$(SYNTH_DCP)"


synth: $(SYNTH_DCP)



$(ROUTE_DCP): $(SYNTH_DCP) $(IMPL_TCL)

	"$(VIVADO)" \
	-mode batch \
	-source "$(IMPL_TCL)" \
	-tclargs \
	"$(SYNTH_DCP)" \
	"$(ROUTE_DCP)"

$(REPORT_STAMP): $(ROUTE_DCP) $(REPORT_TCL)

	"$(VIVADO)" \
	-mode batch \
	-source "$(REPORT_TCL)" \
	-tclargs \
	"$(ROUTE_DCP)" \
	"$(REPORT_DIR)"

	@touch "$@"


reports: $(REPORT_STAMP)

impl: $(REPORT_STAMP)

$(BITSTREAM): $(ROUTE_DCP) $(REPORT_STAMP) $(BUILD_TCL)

	"$(VIVADO)" \
	-mode batch \
	-source "$(BUILD_TCL)" \
	-tclargs \
	"$(ROUTE_DCP)" \
	"$(BITSTREAM)"


bit: $(BITSTREAM)



# ---------------------------------------------------------------------
# Programming
# ---------------------------------------------------------------------

ifdef FLASH_TARGET
flash: $(FLASH_TARGET)
else
flash: $(BITSTREAM)

	"$(VIVADO)" \
	-mode batch \
	-source "$(PROGRAM_TCL)" \
	-tclargs \
	"$(BITSTREAM)" \
	"$(HW_SERVER)" \
	"$(EXPECTED_DEVICE)"
endif



# ---------------------------------------------------------------------
# UART
# ---------------------------------------------------------------------

monitor:

	"$(TIO)" "$(SERIAL)" \
	-b "$(BAUD)" \
	--map ICRNL,INLCRNL



# ---------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------

clean:

	rm -rf "$(BUILD_DIR)" "$(REPORT_DIR)"

	rm -rf "$(PLATFORM_DIR)/.Xil"

	rm -f "$(PLATFORM_DIR)"/*.jou
	rm -f "$(PLATFORM_DIR)"/*.log
