# Adds the PYNQ-Z1 wrapper, constraints and VIO core to the open project
# Usage: source <path>/fpga/Benchmarking/add_to_project.tcl, then use_program <name>

set pynq_fpga_dir [file normalize [file dirname [info script]]]
set pynq_rtl_dir  [file normalize [file join $pynq_fpga_dir .. .. rtl]]

# CPU sources
foreach f [glob [file join $pynq_rtl_dir *.sv]] {
    if {[llength [get_files -quiet $f]] == 0} { add_files -norecurse $f }
}

# Board wrapper
set wrapper [file join $pynq_fpga_dir pynq_top.sv]
if {[llength [get_files -quiet $wrapper]] == 0} { add_files -norecurse $wrapper }
set_property file_type SystemVerilog [get_files *.sv]

# Constraints
set xdc [file join $pynq_fpga_dir pynq_z1.xdc]
if {[llength [get_files -quiet -of_objects [get_filesets constrs_1] $xdc]] == 0} {
    add_files -fileset constrs_1 -norecurse $xdc
}

set_property top pynq_top [current_fileset]

# VIO timer core
source [file join $pynq_fpga_dir vio_timer.tcl]

source [file join $pynq_fpga_dir split_data.tcl]

# Pick the program (and data) loaded into the CPU memories
proc use_program {name} {
    global pynq_fpga_dir
    set prog [file join $pynq_fpga_dir programs $name.hex]
    set data [file join $pynq_fpga_dir programs ${name}_data.hex]
    if {![file exists $prog]} {
        puts "ERROR: $prog not found"
        return
    }
    set generics "INSTR_INIT_FILE=\"$prog\""
    if {[file exists $data]} {
        split_data $data
        append generics " DATA_INIT_FILE=\"$data\""
    }
    set_property generic $generics [current_fileset]
    puts "Program: $prog"
    if {[file exists $data]} { puts "Data:    $data" }
    puts "Now run synthesis (or reset and rerun it if it already ran)."
}

use_program f1
update_compile_order -fileset sources_1
puts "Top module: [get_property top [current_fileset]]"
