# Creates the VIO core that shows the execution timer

if {[llength [get_ips -quiet vio_timer]] == 0} {
    create_ip -name vio -vendor xilinx.com -library ip -module_name vio_timer
    set_property -dict [list \
        CONFIG.C_NUM_PROBE_IN    {4} \
        CONFIG.C_NUM_PROBE_OUT   {0} \
        CONFIG.C_PROBE_IN0_WIDTH {32} \
        CONFIG.C_PROBE_IN1_WIDTH {32} \
        CONFIG.C_PROBE_IN2_WIDTH {2} \
        CONFIG.C_PROBE_IN3_WIDTH {32} \
    ] [get_ips vio_timer]
    generate_target all [get_ips vio_timer]
    puts "Created VIO core vio_timer"
}
