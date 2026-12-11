# Batch build for the PYNQ-Z1
# Usage: vivado -mode batch -source build.tcl -tclargs <program.hex> [<data.hex>]

if {[llength $argv] < 1} {
    puts "Usage: vivado -mode batch -source build.tcl -tclargs <program.hex> \[<data.hex>\]"
    exit 1
}

set script_dir [file normalize [file dirname [info script]]]
set rtl_dir    [file normalize [file join $script_dir .. .. rtl]]
set build_dir  [file join $script_dir build]
set prog       [file normalize [lindex $argv 0]]
set data       ""
if {[llength $argv] > 1} { set data [file normalize [lindex $argv 1]] }

foreach f [concat [list $prog] [expr {$data eq "" ? {} : [list $data]}]] {
    if {![file exists $f]} { puts "ERROR: $f not found"; exit 1 }
}

create_project -force rv32i_pynq $build_dir -part xc7z020clg400-1

add_files [glob [file join $rtl_dir *.sv]]
add_files [file join $script_dir pynq_top.sv]
set_property file_type SystemVerilog [get_files *.sv]
add_files [file join $rtl_dir issue_types.svh]
set_property file_type {Verilog Header} [get_files issue_types.svh]
set_property include_dirs [list $rtl_dir] [current_fileset]
add_files -fileset constrs_1 [file join $script_dir pynq_z1.xdc]
set_property top pynq_top [current_fileset]
source [file join $script_dir vio_timer.tcl]

# Program files
set generics "INSTR_INIT_FILE=\"$prog\""
if {$data ne ""} { append generics " DATA_INIT_FILE=\"$data\"" }
set_property generic $generics [current_fileset]

launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { puts "ERROR: synthesis failed"; exit 1 }

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { puts "ERROR: implementation failed"; exit 1 }

open_run impl_1
report_utilization    -file [file join $build_dir utilization.rpt]
report_timing_summary -file [file join $build_dir timing.rpt]

write_debug_probes -force [file join $build_dir timer.ltx]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
puts "Worst setup slack: $wns ns (must be >= 0)"
puts "Bitstream: [glob [file join $build_dir rv32i_pynq.runs impl_1 *.bit]]"
