# Sintesis, implementasi, bitstream, laporan. Jalankan setelah build_kv260.tcl (proyek terbuka).
set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root vivado output]
file mkdir $out

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "Build gagal. Buka log synth_1 / impl_1."
}

open_run impl_1
report_utilization -file [file join $out utilization.rpt]
report_utilization -hierarchical -file [file join $out utilization_hier.rpt]
report_timing_summary -file [file join $out timing.rpt]

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]

file copy -force [file join [get_property DIRECTORY [get_runs impl_1]] lenet_bd_wrapper.bit] \
                 [file join $out lenet.bit]
set pdir [get_property DIRECTORY [current_project]]
file copy -force [file join $pdir lenet_kv260.gen sources_1 bd lenet_bd hw_handoff lenet_bd.hwh] \
                 [file join $out lenet.hwh]

puts "WNS = $wns ns, WHS = $whs ns"
if {$wns < 0 || $whs < 0} { puts "PERINGATAN: timing belum terpenuhi, jangan dipakai di board." }
puts "Keluaran: $out"
