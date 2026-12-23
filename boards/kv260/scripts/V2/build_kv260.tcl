# Buat proyek + block design KV260. Jalankan di Tcl Console Vivado:
#   source C:/path/lenet_rtl/scripts/build_kv260.tcl
# Hanya membuat dan memvalidasi block design. Untuk bitstream: source scripts/build_bitstream.tcl
set root [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $root vivado lenet_kv260]

create_project lenet_kv260 $proj_dir -part xck26-sfvc784-2LV-c
set boards [lsort -dictionary [get_board_parts -quiet *:kv260_som:part0:*]]
if {[llength $boards] == 0} {
    error "Board file KV260 belum terpasang (Tools > Vivado Store > Boards > Kria KV260)"
}
set_property board_part [lindex $boards end] [current_project]

add_files -norecurse [glob -directory [file join $root rtl] *.v]
update_compile_order -fileset sources_1

create_bd_design lenet_bd

# ---- PS ----
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e zynq_ps
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
    -config {apply_board_preset "1"} [get_bd_cells zynq_ps]
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__M_AXI_GP1 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {0} \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100} \
] [get_bd_cells zynq_ps]

# ---- PL ----
create_bd_cell -type module -reference lenet_axi lenet_axi_0
create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect axi_smc
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] [get_bd_cells axi_smc]
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset rst_pl0

# ---- koneksi ----
connect_bd_intf_net [get_bd_intf_pins zynq_ps/M_AXI_HPM0_FPD] [get_bd_intf_pins axi_smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_smc/M00_AXI]        [get_bd_intf_pins lenet_axi_0/s_axi]

connect_bd_net [get_bd_pins zynq_ps/pl_clk0] \
    [get_bd_pins zynq_ps/maxihpm0_fpd_aclk] [get_bd_pins axi_smc/aclk] \
    [get_bd_pins lenet_axi_0/s_axi_aclk]    [get_bd_pins rst_pl0/slowest_sync_clk]
connect_bd_net [get_bd_pins zynq_ps/pl_resetn0] [get_bd_pins rst_pl0/ext_reset_in]
connect_bd_net [get_bd_pins rst_pl0/peripheral_aresetn] \
    [get_bd_pins axi_smc/aresetn] [get_bd_pins lenet_axi_0/s_axi_aresetn]

# ---- alamat: 0xA000_0000, 256 KB ----
assign_bd_address -offset 0xA0000000 -range 256K \
    -target_address_space [get_bd_addr_spaces zynq_ps/Data] \
    [get_bd_addr_segs lenet_axi_0/s_axi/reg0] -force

regenerate_bd_layout
validate_bd_design
save_bd_design

set bd [get_files lenet_bd.bd]
add_files -norecurse [make_wrapper -files $bd -top]
set_property top lenet_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1
puts "Block design selesai. Periksa diagram dan Address Editor."
