set input [open program.hex r]
set bytes [regexp -all -inline {[^[:space:]]+} [read $input]]
close $input
if {[llength $bytes] == 0 || [llength $bytes] > 512 || [llength $bytes] % 4 != 0} {
    error "Gesture firmware must contain whole instructions and fit in 512 bytes"
}
foreach byte $bytes {
    if {![regexp {^[[:xdigit:]]{2}$} $byte]} {error "Invalid firmware byte: $byte"}
}
file mkdir output_files
set output [open output_files/gesture_words.svh w]
set address 0
foreach {b0 b1 b2 b3} $bytes {
    # little-endian byte order
    puts $output "7'd$address: instruction = 32'h$b3$b2$b1$b0;"
    incr address
}
close $output
