# Cek resource dan timing lenet_core pada XC7S25 (out-of-context, tanpa pin).
# Pakai (periode dan lanes opsional, default 10.0 ns dan 30):
#   set period 10.0
#   set lanes 30
#   source C:/path/lenet_rtl/scripts/synth_xc7s25.tcl
# Keluaran di vivado/output_xc7s25_<lanes>lane_<periode>ns/ : utilization*.rpt, timing.rpt, paths.rpt
catch {close_project}
if {![info exists period]} { set period 10.0 }
if {![info exists lanes]} { set lanes 30 }
set part xc7s25csga324-1   ;# sesuaikan paket dan speed grade dengan board ZERO7
set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root vivado output_xc7s25_${lanes}lane_${period}ns]
file mkdir $out

set xdc [file join $out ooc.xdc]
set fh [open $xdc w]
puts $fh "create_clock -period $period -name clk \[get_ports clk\]"
close $fh

create_project -in_memory -part $part
read_verilog [glob -directory [file join $root rtl] *.v]
read_xdc -mode out_of_context $xdc
synth_design -top lenet_core -part $part -mode out_of_context -generic LANES=$lanes
opt_design
place_design
route_design
report_utilization                    -file [file join $out utilization.rpt]
report_utilization -hierarchical      -file [file join $out utilization_hier.rpt]
report_timing_summary                 -file [file join $out timing.rpt]
report_timing -max_paths 30 -unique_endpoints -nworst 1 -file [file join $out paths.rpt]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set tmin [expr {$period - $wns}]
puts [format "XC7S25 periode %.2f ns: WNS = %.3f ns -> periode minimum sekitar %.2f ns (Fmax sekitar %.0f MHz)" \
      $period $wns $tmin [expr {1000.0 / $tmin}]]
