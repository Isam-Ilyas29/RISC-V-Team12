## Pin constraints for slam_top (LiDAR / SLAM extension) on the PYNQ-Z1

set_property -dict { PACKAGE_PIN H16  IOSTANDARD LVCMOS33 } [get_ports CLK125MHZ]
create_clock -add -name sys_clk -period 8.000 -waveform {0 4} [get_ports CLK125MHZ]
set_property -dict { PACKAGE_PIN R14  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN P14  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN N16  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN M14  IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_property -dict { PACKAGE_PIN N15  IOSTANDARD LVCMOS33 } [get_ports led4_r]
set_property -dict { PACKAGE_PIN G17  IOSTANDARD LVCMOS33 } [get_ports led4_g]
set_property -dict { PACKAGE_PIN L15  IOSTANDARD LVCMOS33 } [get_ports led4_b]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS33 } [get_ports led5_r]
set_property -dict { PACKAGE_PIN L14  IOSTANDARD LVCMOS33 } [get_ports led5_g]
set_property -dict { PACKAGE_PIN G14  IOSTANDARD LVCMOS33 } [get_ports led5_b]
set_property -dict { PACKAGE_PIN D19  IOSTANDARD LVCMOS33 } [get_ports {btn[0]}]
set_property -dict { PACKAGE_PIN D20  IOSTANDARD LVCMOS33 } [get_ports {btn[1]}]
set_property -dict { PACKAGE_PIN L20  IOSTANDARD LVCMOS33 } [get_ports {btn[2]}]
set_property -dict { PACKAGE_PIN L19  IOSTANDARD LVCMOS33 } [get_ports {btn[3]}]
set_property -dict { PACKAGE_PIN Y18  IOSTANDARD LVCMOS33 } [get_ports lcd_rs];    # JA pin 1
set_property -dict { PACKAGE_PIN Y19  IOSTANDARD LVCMOS33 } [get_ports lcd_e];     # JA pin 2
set_property -dict { PACKAGE_PIN Y16  IOSTANDARD LVCMOS33 } [get_ports {lcd_d[0]}]; # JA pin 3 -> D4
set_property -dict { PACKAGE_PIN Y17  IOSTANDARD LVCMOS33 } [get_ports {lcd_d[1]}]; # JA pin 4 -> D5
set_property -dict { PACKAGE_PIN U18  IOSTANDARD LVCMOS33 } [get_ports {lcd_d[2]}]; # JA pin 7 -> D6
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports {lcd_d[3]}]; # JA pin 8 -> D7

## LD19 LiDAR on Pmod JB (check pin 1 on the board's silkscreen)
## LD19 TX (3.3 V logic) -> JB pin 1. Pull-up keeps the line idle if the sensor is unplugged.
set_property -dict { PACKAGE_PIN W14  IOSTANDARD LVCMOS33  PULLUP true } [get_ports lidar_rx]; # JB pin 1

## I2C IMU on Pmod JB pins 3 and 4 (3.3 V). Most IMU boards have their own
## pull-ups; the internal ones here are weak and only a fallback.
set_property -dict { PACKAGE_PIN T11  IOSTANDARD LVCMOS33  PULLUP true } [get_ports imu_scl]; # JB pin 3
set_property -dict { PACKAGE_PIN T10  IOSTANDARD LVCMOS33  PULLUP true } [get_ports imu_sda]; # JB pin 4

## HDMI OUT (the connector marked HDMI OUT, not HDMI IN). TMDS, driven by the
## OSERDESE2 serialisers in hdmi_serdes.sv.
set_property -dict { PACKAGE_PIN L16  IOSTANDARD TMDS_33 } [get_ports hdmi_tx_clk_p]
set_property -dict { PACKAGE_PIN L17  IOSTANDARD TMDS_33 } [get_ports hdmi_tx_clk_n]
set_property -dict { PACKAGE_PIN K17  IOSTANDARD TMDS_33 } [get_ports {hdmi_tx_d_p[0]}]
set_property -dict { PACKAGE_PIN K18  IOSTANDARD TMDS_33 } [get_ports {hdmi_tx_d_n[0]}]
set_property -dict { PACKAGE_PIN K19  IOSTANDARD TMDS_33 } [get_ports {hdmi_tx_d_p[1]}]
set_property -dict { PACKAGE_PIN J19  IOSTANDARD TMDS_33 } [get_ports {hdmi_tx_d_n[1]}]
set_property -dict { PACKAGE_PIN J18  IOSTANDARD TMDS_33 } [get_ports {hdmi_tx_d_p[2]}]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD TMDS_33 } [get_ports {hdmi_tx_d_n[2]}]
