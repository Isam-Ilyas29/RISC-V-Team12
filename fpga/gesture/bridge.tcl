package require ::quartus::insystem_source_probe
set link [socket 127.0.0.1 [lindex $argv 0]]
fconfigure $link -buffering line -translation lf
set found {}
foreach cable [get_hardware_names] {
    foreach device [get_device_names -hardware_name $cable] {
        foreach item [get_insystem_source_probe_instance_info -hardware_name $cable -device_name $device] {
            if {[lindex $item 3] eq "GEST"} {lappend found [list $cable $device [lindex $item 0]]}
        }
    }
}
if {[llength $found] != 1} {error "Connect one programmed gesture board"}
lassign [lindex $found 0] cable device index
start_insystem_source_probe -hardware_name $cable -device_name $device
write_source_data -instance_index $index -value 0
after 50
set seq 0
puts $link READY
while {[gets $link word] >= 0} {
    if {![regexp {^[01]{32}$} $word]} {error "Expected 32 bits"}
    # toggle seq bit per transfer so identical words still trigger
    set seq [expr {!$seq}]
    write_source_data -instance_index $index -value "1${seq}${word}"
    set deadline [expr {[clock milliseconds] + 3000}]
    while {1} {
        set reply [read_probe_data -instance_index $index]
        if {[string index $reply 0] eq $seq} {break}
        if {[clock milliseconds] >= $deadline} {error "CPU mailbox timed out"}
    }
    puts $link "RESULT [string range $reply 1 end]"
}
end_insystem_source_probe
close $link
