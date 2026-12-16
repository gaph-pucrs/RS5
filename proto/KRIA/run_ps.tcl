# Run with the XSDB shipped with Vivado. Programming resets the whole MPSoC.
if {$argc != 6} {
    puts stderr "Usage: run_ps.tcl <bit> <psu_init.tcl> <bridge.elf> <host:port> <hw_target> <hw_server_bin>"
    exit 1
}
lassign $argv bit psu_init_file bridge hw_server hw_target server_bin

# The K26 configuration TAP and its ARM DAP are separate JTAG devices.
# Resolve the cable before resetting anything, even when HW_TARGET is empty.
proc kria_cable {hw_target} {
    set filter {name =~ "PS TAP" && jtag_device_name =~ "xck26*"}
    if {$hw_target ne ""} {
        set serial [file tail $hw_target]
        if {![regexp {^[[:alnum:]_.-]+$} $serial]} {
            error "Expected a cable serial number or vendor/serial for HW_TARGET"
        }
        append filter { && jtag_cable_serial =~ $serial}
    }
    set taps [targets -target-properties -nocase -timeout 8 -filter $filter]
    if {[llength $taps] == 0} {
        error "No K26 PS TAP found for HW_TARGET='$hw_target'. Available targets:\n[targets]"
    }
    if {[llength $taps] > 1} {
        set cables [lmap tap $taps {dict get $tap jtag_cable_serial}]
        error "Multiple K26 boards found. Set HW_TARGET to one of [join $cables {, }]"
    }
    set cable [dict get [lindex $taps 0] jtag_cable_serial]
    if {$cable eq ""} {error "The K26 JTAG cable has no serial number"}
    return $cable
}

proc select_target {cable name} {
    targets -set -nocase -timeout 8 -filter {jtag_cable_serial == $cable && name =~ $name}
}

# The KR260 design exposes a single PS reset, pl_resetn0 (GPIO bank 5, bit 31).
proc rs5_released {} {
    set data [lindex [mrd -force -value 0xFF0A0054] 0]
    return [expr {($data & 0x80000000) != 0}]
}

if {[catch {
    foreach path [list $bit $psu_init_file $bridge] {
        if {![file isfile $path] || [file size $path] == 0} {
            error "Missing or empty file $path"
        }
    }
    source $psu_init_file
    foreach init {psu_init psu_ps_pl_isolation_removal psu_ps_pl_reset_config} {
        if {![llength [info procs $init]]} {
            error "Missing $init in $psu_init_file"
        }
    }

    if {![string match "tcp:*" $hw_server]} {
        set hw_server "tcp:$hw_server"
    }
    # XSDB can start a local hw_server automatically with the loopback URL.
    regsub {^tcp:localhost:} $hw_server {tcp:127.0.0.1:} hw_server
    connect -url $hw_server -server $server_bin
    set cable [kria_cable $hw_target]
    select_target $cable PSU
    puts "Resetting the KR260 on cable $cable in JTAG boot mode..."
    mwr 0xFFCA0010 0
    mwr 0xFF5E0200 0x0100
    rst -system
    after 2000

    select_target $cable PSU
    psu_init
    after 1000
    psu_ps_pl_isolation_removal
    after 1000
    psu_ps_pl_reset_config

    # Hold RS5 in reset while the bitstream and the A53 firmware are loaded.
    # The masked write preserves every other GPIO in bank 5.
    mwr -force 0xFF0A002C 0x7FFF0000
    if {[rs5_released]} {
        error "Failed to assert pl_resetn0"
    }
    # With the ARM DAP selected, XSDB searches every cable for an FPGA.
    select_target $cable "PS TAP"
    puts "Programming the K26 PS TAP on cable $cable..."
    fpga -file $bit
    select_target $cable "*A53*#0"
    rst -processor -clear-registers
    dow $bridge
    con

    # bridge_main releases the reset once both UARTs are ready.
    select_target $cable PSU
    for {set attempt 0} {$attempt < 100} {incr attempt} {
        if {[rs5_released]} { break }
        after 20
    }
    if {$attempt == 100} {
        error "The A53 bridge did not release pl_resetn0. Check the PS clocks and UARTs."
    }
    puts "A53 UART bridge ready. RS5 started on J4 and PMOD1 at 115200 8N1."
    disconnect
} message]} {
    puts stderr "KR260 startup failed: $message"
    catch {disconnect}
    exit 1
}
