# Switches the open Vivado project to the LiDAR / SLAM design (slam_top).
# Usage (Tcl Console): source <path>/fpga/use_slam.tcl
# To go back to the CPU benchmark design: source <path>/fpga/Benchmarking/add_to_project.tcl,
# then enable pynq_z1.xdc and disable slam_top.xdc.

set slam_fpga_dir [file normalize [file dirname [info script]]]
set slam_rtl_dir  [file normalize [file join $slam_fpga_dir .. rtl]]

# Sources (the testbenches in rtl/ are left out)
foreach f [glob [file join $slam_rtl_dir *.sv]] {
    if {[string match tb_* [file tail $f]]} { continue }
    if {[llength [get_files -quiet $f]] == 0} { add_files -norecurse $f }
    set_property file_type SystemVerilog [get_files $f]
}

# Sine table, the CPU's SLAM program and the HDMI font
foreach name {sincos_q14.hex slam_cpu.hex font8x16.hex} {
    set f [file join $slam_rtl_dir $name]
    if {[llength [get_files -quiet $f]] == 0} { add_files -norecurse $f }
    set_property file_type {Memory Initialization Files} [get_files $f]
}

# Constraints: only slam_top.xdc may be active
set slam_xdc [file join $slam_fpga_dir slam_top.xdc]
if {[llength [get_files -quiet $slam_xdc]] == 0} { add_files -fileset constrs_1 -norecurse $slam_xdc }
set_property is_enabled true [get_files $slam_xdc]
set other_xdc [get_files -quiet *pynq_z1.xdc]
if {[llength $other_xdc] > 0} { set_property is_enabled false $other_xdc }

# slam_top's own defaults name the program, so clear the benchmark's settings
set_property generic {} [current_fileset]
set_property top slam_top [current_fileset]
update_compile_order -fileset sources_1
puts "Top module: [get_property top [current_fileset]]. Now reset and rerun synthesis."
