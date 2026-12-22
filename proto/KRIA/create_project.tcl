proc fail {message} {
    puts stderr "ERROR: $message"
    catch {close_project}
    exit 1
}

lassign $argv project_xpr part clk_mhz force
if {$argc != 3 && ($argc != 4 || $force ne "-force")} {
    fail "Usage: create_project.tcl <project.xpr> <part> <clock MHz> ?-force?"
}
if {![regexp {^[1-9][0-9]*$} $clk_mhz]} {
    fail "CLK_MHZ must be a positive integer"
}

set project_xpr [file normalize $project_xpr]
if {[file exists $project_xpr] && $force eq ""} {
    puts "Project already exists: $project_xpr"
    exit 0
}

create_project RS5 [file dirname $project_xpr] -part $part {*}$force
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]

set board_matches [lsort -dictionary [get_board_parts -quiet *:kr260_som:*]]
if {![llength $board_matches]} {
    fail "Install the KR260 SOM board files before generating the PS initialization."
}
set_property board_part [lindex $board_matches end] [current_project]
puts "Using board part: [get_property board_part [current_project]]"

create_bd_design "kria_ps"

# The PS IP version depends on the Vivado release.
set ps_defs [get_ipdefs -all -quiet xilinx.com:ip:zynq_ultra_ps_e:*]
if {[llength $ps_defs] == 0} {
    fail "The zynq_ultra_ps_e IP is not available in the active Vivado installation."
}
set ps_vlnv [lindex [lsort -dictionary $ps_defs] end]
puts "Using Zynq UltraScale+ MPSoC IP: $ps_vlnv"
set ps [create_bd_cell -type ip -vlnv $ps_vlnv zynq_ultra_ps_e_0]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
    -config {apply_board_preset "1"} $ps

# RS5 uses local BRAM. Both UART controllers are inside the PS.
set_property -dict [list \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100} \
    CONFIG.PSU__USE__FABRIC__RST {1} \
    CONFIG.PSU__USE__M_AXI_GP0 {0} \
    CONFIG.PSU__USE__M_AXI_GP1 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {0} \
    CONFIG.PSU__UART0__PERIPHERAL__ENABLE {1} \
    CONFIG.PSU__UART0__PERIPHERAL__IO {EMIO} \
    CONFIG.PSU__CRL_APB__UART0_REF_CTRL__FREQMHZ {100} \
    CONFIG.PSU__UART1__PERIPHERAL__ENABLE {1} \
    CONFIG.PSU__UART1__PERIPHERAL__IO {MIO 36 .. 37} \
    CONFIG.PSU__CRL_APB__UART1_REF_CTRL__FREQMHZ {100} \
] $ps

# pl_clk0 is already buffered by the PS. Keep both PS UARTs at 100 MHz.
set wiz [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0]
set_property -dict [list \
    CONFIG.PRIM_SOURCE {No_buffer} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $clk_mhz \
    CONFIG.USE_LOCKED {true} \
    CONFIG.USE_RESET {false} \
] $wiz
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $wiz/clk_in1]

# Deassert reset in the RS5 domain only after lock and the A53 release.
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]
set clk_port [create_bd_port -dir O -type clk pl_clk]
connect_bd_net [get_bd_pins $wiz/clk_out1] [get_bd_pins $rst/slowest_sync_clk] $clk_port
connect_bd_net [get_bd_pins $wiz/locked] [get_bd_pins $rst/dcm_locked]
connect_bd_net [get_bd_pins $ps/pl_resetn0] [get_bd_pins $rst/ext_reset_in]

# Export UART0 into the RTL wrapper. UART1 stays on J4 through MIO 36/37.
set uart0 [create_bd_intf_port -mode Master -vlnv xilinx.com:interface:uart_rtl:1.0 uart0]
connect_bd_intf_net [get_bd_intf_pins $ps/UART_0] $uart0

set reset_port [create_bd_port -dir O -type rst pl_resetn]
set_property CONFIG.POLARITY ACTIVE_LOW $reset_port
connect_bd_net [get_bd_pins $rst/peripheral_aresetn] $reset_port

validate_bd_design
set rs5_hz [get_property CONFIG.FREQ_HZ $clk_port]
if {abs($rs5_hz - 1e6 * $clk_mhz) > 0.001 * 1e6 * $clk_mhz} {
    fail "Clock Wizard produced $rs5_hz Hz for CLK_MHZ=$clk_mhz"
}
puts "RS5 clock = $rs5_hz Hz"
set_property generic "CLK_HZ=$rs5_hz" [get_filesets sources_1]
if {[get_property CONFIG.C_EXT_RESET_HIGH $rst]} {
    fail "proc_sys_reset did not inherit the active-low PS reset polarity"
}
foreach clk {PL0 UART0 UART1} {
    set mhz [get_property CONFIG.PSU__CRL_APB__${clk}_REF_CTRL__ACT_FREQMHZ $ps]
    puts "$clk clock = $mhz MHz"
    if {abs($mhz - 100.0) > 0.1} {
        fail "$clk clock incompatible with the 115200 baud divisors"
    }
}
save_bd_design
set bd [get_files kria_ps.bd]
add_files -norecurse [make_wrapper -files $bd -top]
# Synthesis also generates the PS hardware handoff.
generate_target synthesis $bd
update_compile_order -fileset sources_1
close_project

puts "Generated KR260 project: $project_xpr"
exit 0
