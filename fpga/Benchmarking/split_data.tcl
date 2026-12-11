# Splits a data memory hex file into the four byte-lane files that data_mem.sv
# loads in synthesis: <file>.lane0 to <file>.lane3 (byte address A is in lane A%4).
# Vivado cannot split the 128 KiB file itself: it runs out of memory.
# Rerun this (build.tcl and use_program do) whenever the data file changes.
proc split_data {file {bytes 131072}} {
    set in [open $file r]
    set text [read $in]
    close $in
    regsub -all {//[^\n]*} $text {} text

    set rows [expr {$bytes / 4}]
    for {set l 0} {$l < 4} {incr l} { set lane($l) [lrepeat $rows 00] }
    set addr 0
    foreach word [regexp -all -inline {\S+} $text] {
        if {[string index $word 0] eq "@"} {
            scan [string range $word 1 end] %x addr
        } else {
            if {$addr >= $bytes} { error "$file does not fit in $bytes bytes" }
            lset lane([expr {$addr % 4}]) [expr {$addr / 4}] $word
            incr addr
        }
    }
    for {set l 0} {$l < 4} {incr l} {
        set out [open $file.lane$l w]
        puts $out [join $lane($l) "\n"]
        close $out
    }
}
