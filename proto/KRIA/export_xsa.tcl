proc fail {message} {
    puts stderr "ERROR: $message"
    catch {close_project}
    exit 1
}

if {$argc < 2} {
    fail "Usage: export_xsa.tcl <project.xpr> <output.xsa>"
}

set project_xpr [file normalize [lindex $argv 0]]
set output_xsa [file normalize [lindex $argv 1]]

if {![file exists $project_xpr]} {
    fail "Project not found: $project_xpr"
}

open_project $project_xpr
set bd_files [get_files -quiet */kria_ps.bd]
if {[llength $bd_files] == 0} {
    fail "Block design kria_ps.bd was not found"
}

open_bd_design [lindex $bd_files 0]
validate_bd_design
file mkdir [file dirname $output_xsa]
# The repository flow writes reports/RS5.bit from the routed DCP rather than
# from Vivado's impl_1 run. Export the hardware description without embedding
# a run-associated BIT; the standalone bitstream is programmed separately.
write_hw_platform -fixed -force $output_xsa
close_project
puts "Exported hardware platform: $output_xsa"
