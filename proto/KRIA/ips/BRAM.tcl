# ip_manage.tcl runs this recipe in the open KR260 project.
if {![llength [get_ipdefs -all -quiet xilinx.com:ip:blk_mem_gen:8.4]]} {
  error "Block Memory Generator 8.4 is missing from the IP catalog"
}

set coe_file [file join [get_property DIRECTORY [current_project]] memimage.coe]
if {![file exists $coe_file]} {
  error "Memory initialization file not found: $coe_file"
}

set bram_xci [create_ip -name blk_mem_gen -vendor xilinx.com -library ip \
  -version 8.4 -module_name BRAM]

set_property -dict [list \
  CONFIG.Coe_File $coe_file \
  CONFIG.Enable_32bit_Address {true} \
  CONFIG.Enable_B {Use_ENB_Pin} \
  CONFIG.Fill_Remaining_Memory_Locations {false} \
  CONFIG.Load_Init_File {true} \
  CONFIG.Memory_Type {True_Dual_Port_RAM} \
  CONFIG.Port_B_Clock {100} \
  CONFIG.Port_B_Enable_Rate {100} \
  CONFIG.Port_B_Write_Rate {50} \
  CONFIG.Read_Width_A {32} \
  CONFIG.Read_Width_B {32} \
  CONFIG.Register_PortA_Output_of_Memory_Primitives {false} \
  CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
  CONFIG.Use_RSTA_Pin {false} \
  CONFIG.Use_RSTB_Pin {false} \
  CONFIG.Write_Depth_A {16384} \
  CONFIG.Write_Width_A {32} \
  CONFIG.Write_Width_B {32} \
] [get_ips BRAM]

set_property GENERATE_SYNTH_CHECKPOINT false $bram_xci
