set OUT_FILES ./results

#genus -f run_logical_synthesis.tcl -execute "set TOP_MODULE vectorUnit" -execute "set VLEN 256" -execute "set LLEN 32" -execute "set BUS_WIDTH 32"
#genus -f run_logical_synthesis.tcl -execute "set PERIOD 1.0" -execute "set PARAMS {{VDivEnable 0} {VSlideEnable 0}}"
# PERIOD is the clock period in ns, PARAMS a list of {parameter value} pairs
# added to the elaboration, VEnable the vector unit of RS5 (top RS5 only) and
# ROOT the repository, where rtl/ and RingBuffer/ are

###############################################################################
# Setup
###############################################################################
if {![info exists TOP_MODULE]} {set TOP_MODULE RS5}

if {![info exists VLEN]} {set VLEN 64}
if {![info exists LLEN]} {set LLEN 32}
if {![info exists BUS_WIDTH]} {set BUS_WIDTH 32}
if {![info exists VEnable]} {set VEnable 1}
if {![info exists PERIOD]} {set PERIOD 2}
if {![info exists PARAMS]} {set PARAMS {}}
if {![info exists ROOT]} {set ROOT ..}

###############################################################################
# Custom FLOW
###############################################################################
set load_pdk                  1
set tool_config               1
set clock_gating              1
set load_hdl                  1
set elaborate                 1
set synthesis                 1
set save_reports              1
set write_netlist             1
set export_innovus            1
set stop                      0


###############################################################################

if { $load_pdk == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Load the pdk using MMMC"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	# Multi-Mode Multi-Corner (MMMC)

	read_mmmc "scripts/mmmc_tsmc_28_bv.tcl"

}



if { $tool_config == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Configuration of the Genus"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	set_multi_cpu_usage -local_cpu 8
	# set_db super_thread_servers "localhost"

	set_db lp_default_probability 0.5
	# set_db lp_default_toggle_rate [expr 0.5 * double(1000) / ${period_clk}] --RETIRAR

	### Tool effort, default is mediun
	set_db syn_global_effort high
	#set_db syn_generic_effort high
	#set_db syn_map_effort high
	#set_db syn_opt_effort high

	### keep hierarchy
	set_db auto_ungroup none

	### Set PLE (Generates a set of load values, which were obtained from the physical layout..
	# estimator (PLE) or wire-load model, for all the nets in the specified design)
	set_db interconnect_mode ple

	### controls the verbosity of the tool
	set_db information_level 9

	### Avoid proceeding with latche inference
	set_db hdl_error_on_latch true
	# foreach latchInst [all des seqs -level_sensitive] { puts "[vname $latchInst]" }

}


if { $clock_gating == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Control Clock Gating "
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	set_db lp_insert_clock_gating true

}


if { $load_hdl == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Load hdl files"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	#read_physical -lefs "${TECH_PATH}/lef/tsmcn28_9lm5X1Y1Z1UUTRDL.tlef \
					 ${TECH_PATH}/lef/tcbn28hpcplusbwp30p140_110a/lef/tcbn28hpcplusbwp30p140.lef \
					/home/williannunes/RS5/synthesis/gen_regblock/ts6n28hpcphvta32x64m2fwbso_200b/LEF/ts6n28hpcphvta32x64m2fwbso_200b.lef"

	read_hdl -define SYNTH -sv "${ROOT}/rtl/RS5_pkg.sv						\
								${ROOT}/rtl/aes/riscv_crypto_sbox_aes_out.sv \
								${ROOT}/rtl/aes/riscv_crypto_sbox_aes_top.sv \
								${ROOT}/rtl/aes/riscv_crypto_sbox_inv_mid.sv \
								${ROOT}/rtl/aes/riscv_crypto_aes_fwd_sbox.sv \
								${ROOT}/rtl/aes_unit.sv 						\
								${ROOT}/RingBuffer/rtl/RingBuffer.sv 		\
								${ROOT}/rtl/amo.sv 							\
								${ROOT}/rtl/CSRBank.sv 						\
								${ROOT}/rtl/decode.sv 						\
								${ROOT}/rtl/vectorDecode.sv					\
								${ROOT}/rtl/decompresser.sv 					\
								${ROOT}/rtl/div.sv 							\
								${ROOT}/rtl/mul.sv 							\
								${ROOT}/rtl/mulNbits.sv						\
								${ROOT}/rtl/vector/vectorRegbank.sv  		\
								${ROOT}/rtl/vector/vectorCSRs.sv				\
								${ROOT}/rtl/vector/vectorLane.sv				\
								${ROOT}/rtl/vector/vectorSlide.sv			\
								${ROOT}/rtl/vector/vectorExtend.sv			\
								${ROOT}/rtl/vector/vectorPermute.sv			\
								${ROOT}/rtl/vector/vectorDiv.sv				\
								${ROOT}/rtl/vector/vectorMask.sv				\
								${ROOT}/rtl/vector/vectorReductionTree.sv 	\
								${ROOT}/rtl/vector/vectorReductions.sv		\
								${ROOT}/rtl/vector/vectorALU.sv				\
								${ROOT}/rtl/vector/vectorLSU.sv				\
								${ROOT}/rtl/vectorUnit.sv					\
								${ROOT}/rtl/execute.sv 						\
								${ROOT}/rtl/fetch.sv 						\
								${ROOT}/rtl/lrsc.sv 							\
								${ROOT}/rtl/mem_access.sv 						\
								${ROOT}/rtl/mmu.sv 							\
								${ROOT}/rtl/regbank.sv 						\
								${ROOT}/rtl/retire.sv 						\
								${ROOT}/rtl/sha2_unit.sv 					\
								${ROOT}/rtl/xkyber.sv 						\
								${ROOT}/rtl/RS5.sv"
}


if { $elaborate == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Elaboration"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	set params [list [list VLEN $VLEN] [list LLEN $LLEN] [list BUS_WIDTH $BUS_WIDTH]]
	if {$TOP_MODULE == "RS5"} {lappend params [list VEnable $VEnable]}
	foreach param $PARAMS {lappend params $param}
	elaborate ${TOP_MODULE} -parameters $params

	# Applying the constraints
	init_design

	### The following example shows how to set max_fanout attribute for all input ports
	# this has already been defined in the constraints file
	# set_db [get_ports -filter direction==in] .max_fanout 1

}



if { $synthesis == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Synthesis - mapping and optimization"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	# init_design
	#syn_generic

	#syn_map

	#syn_opt

	syn_generic -create_floorplan -physical
	syn_map -physical
	syn_opt

}



if { $save_reports == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Write Reports"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	# Reports clock-gating information for the design
	report_clock_gating > ${OUT_FILES}/reports/${TOP_MODULE}_clock_gating.rpt

	# Returns the physical layout estimation (ple) information for the specified design
	report_ple > ${OUT_FILES}/reports/${TOP_MODULE}_ple.rpt
	report_qor > ${OUT_FILES}/reports/${TOP_MODULE}_qor.rpt

	# Report area
	report_gates > ${OUT_FILES}/reports/${TOP_MODULE}_gates.rpt
	report_area >  ${OUT_FILES}/reports/${TOP_MODULE}_area.rpt

	### report timing and power
	###################################
	set CURRENT_VIEW analysis_view_0p81v_125c_capwst_slowest
	set_analysis_view -setup ${CURRENT_VIEW}  -hold ${CURRENT_VIEW}
	report_timing > ${OUT_FILES}/reports/${TOP_MODULE}_timing_setup_${CURRENT_VIEW}.rpt
	#---
	report_power -unit mW > ${OUT_FILES}/reports/${TOP_MODULE}_power_${CURRENT_VIEW}.rpt

	##################################
	set CURRENT_VIEW analysis_view_0p90v_25c_captyp_nominal
	set_analysis_view -setup ${CURRENT_VIEW}  -hold ${CURRENT_VIEW}
	report_timing > ${OUT_FILES}/reports/${TOP_MODULE}_timing_setup_${CURRENT_VIEW}.rpt
	#---
	report_power -unit mW > ${OUT_FILES}/reports/${TOP_MODULE}_power_${CURRENT_VIEW}.rpt

	# ###################################
	set CURRENT_VIEW analysis_view_0p99v_m40c_capbst_fastest
	set_analysis_view -setup ${CURRENT_VIEW}  -hold ${CURRENT_VIEW}
	report_timing > ${OUT_FILES}/reports/${TOP_MODULE}_timing_setup_${CURRENT_VIEW}.rpt
	#---
	report_power -unit mW > ${OUT_FILES}/reports/${TOP_MODULE}_power_${CURRENT_VIEW}.rpt


	### Report timming -unconstrained amd -verbose
	report timing -lint -verbose > ${OUT_FILES}/reports/${TOP_MODULE}_timing_setup_${CURRENT_VIEW}_verbose.rpt
	report_timing -unconstrained > ${OUT_FILES}/reports/${TOP_MODULE}_timing_setup_${CURRENT_VIEW}_verbose_unconstrained.rpt

}


if { $write_netlist == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Write netlist"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	write_hdl > ${OUT_FILES}/gate_level/${TOP_MODULE}_logic_mapped.v

	## nominal
	set CURRENT_VIEW analysis_view_0p81v_125c_capwst_slowest
	set_analysis_view -setup ${CURRENT_VIEW} -hold ${CURRENT_VIEW}
	write_sdf > ${OUT_FILES}/gate_level/${TOP_MODULE}_${CURRENT_VIEW}.sdf

	## worst setup
	set CURRENT_VIEW analysis_view_0p90v_25c_captyp_nominal
	set_analysis_view -setup ${CURRENT_VIEW} -hold ${CURRENT_VIEW}
	write_sdf > ${OUT_FILES}/gate_level/${TOP_MODULE}_${CURRENT_VIEW}.sdf

	## worst hold
	set CURRENT_VIEW analysis_view_0p99v_m40c_capbst_fastest
	set_analysis_view -setup ${CURRENT_VIEW} -hold ${CURRENT_VIEW}
	write_sdf > ${OUT_FILES}/gate_level/${TOP_MODULE}_${CURRENT_VIEW}.sdf

}


if { $export_innovus == 1 } {
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
puts "Export design to Innovus"
puts "++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"

	### default view
	set_analysis_view -setup analysis_view_0p81v_125c_capwst_slowest  \
    	              -hold  analysis_view_0p99v_m40c_capbst_fastest

	### To generate all files needed to be loaded in an Innovus session, use the following command:

	write_design -base_name ${OUT_FILES}/physical_synthesis/work/data
	write_db -common ${OUT_FILES}/physical_synthesis/work/db

	set CURRENT_VIEW analysis_view_0p90v_25c_captyp_nominal
	write_db ${OUT_FILES}/gate_level/${TOP_MODULE}_logic_mapped.db
}


if { $stop == 0 } {

  exit

}
