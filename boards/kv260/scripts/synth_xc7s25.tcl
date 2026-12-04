# Cek resource dan timing lenet_core pada XC7S25 (out-of-context, tanpa pin).
# Tutup proyek lain dulu (close_project), lalu: source C:/path/lenet_rtl/scripts/synth_xc7s25.tcl
set part xc7s25csga324-1   ;# sesuaikan paket dan speed grade dengan board ZERO7
set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root vivado output_xc7s25]
file mkdir $out

create_project -in_memory -part $part
read_verilog [glob -directory [file join $root rtl] *.v]
read_xdc -mode out_of_context [file join $root constr lenet_core_ooc.xdc]
synth_design -top lenet_core -part $part -mode out_of_context
opt_design
place_design
route_design
report_utilization    -file [file join $out utilization.rpt]
report_timing_summary -file [file join $out timing.rpt]
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
puts "XC7S25 WNS = $wns ns (periode 10 ns)"
