# Create Path Variables
set wrkDir [pwd]
set srcDir [file dirname [file normalize [ info script ] ] ]

set mode [lindex $argv 0]
set part [lindex $argv 1]
set xsa_name [lindex $argv 2]
set variant [lindex $argv 3]

if {$variant eq ""} {
  set variant basic
}

# VARIANTS
#   basic     The design as shipped. No PL hop logic.
#   dpd       Identical PL to basic. DPD is enabled by the KERNEL and the
#             DEVICE TREE, not by the programmable logic: there is no DPD
#             parameter on axi_adrv9001 and nothing in the PL changes. The
#             variant exists so the build records which kernel and dtb this
#             bitstream must be paired with -- see hdl/VARIANTS.md.
#   dpd-plfh  dpd, plus bytepipe_hop_gen driving the hop pin from the PL.
#             This is the only variant whose bitstream differs.
#
# basic and dpd therefore produce the SAME bitstream, and that is deliberate.
# Naming them separately without saying so would invite someone to flash one
# and pair it with the other's device tree, which the repo already documents
# as a silent-corruption failure.
set valid_variants {basic dpd dpd-plfh}
if {[lsearch -exact $valid_variants $variant] < 0} {
  return -code error [format "ERROR: variant '%s' NOT supported! Select one of: %s" \
                             $variant [join $valid_variants ", "]]
}

# Consumed by system.tcl (the exported PS clock port) and passed to synthesis
# as a Verilog define (the generator and the dgpio mux in system_top.v).
set ::bytepipe_hop_gen [expr {$variant eq "dpd-plfh" ? 1 : 0}]

# The XSA is called system_top.xsa for EVERY variant, deliberately.
# sw/build_zynqmp_boot_bin_external_fsbl.sh takes the XSA as an argument and
# then hard-codes the name anyway (platform create -hw system_top.xsa, and
# .../hw/system_top.bit), and write_hw_platform names the embedded bitstream
# after the XSA -- so an XSA called anything else cannot be turned into a
# BOOT.BIN. Separate variants by BUILD DIRECTORY, not by filename. The variant
# is recorded in VARIANT.txt beside the XSA instead.
if {$xsa_name eq ""} {
  set xsa_name system_top.xsa
}

if {([file tail $xsa_name] ne $xsa_name) || ([file extension $xsa_name] ne ".xsa")} {
  return -code error [format "ERROR: XSA name '%s' must be a filename ending in .xsa, without a directory path." $xsa_name]
}

if {($mode ne "lvds") && ($mode ne "cmos")} {
  return -code error [format "ERROR: mode $mode NOT supported! Select lvds or cmos."]
}

# Set Vivado Project Name
set project_name iio_${part}_${mode}

# Create Project
create_project $project_name $wrkDir/$mode -part $part -force

# Add Source Files
add_files -fileset constrs_1 -norecurse $srcDir/bytepipe_system_constr.xdc
add_files -fileset constrs_1 -norecurse $srcDir/system_constr.xdc
add_files -norecurse $srcDir/system_top.v
# PL hop-edge generator for pin-driven frequency hopping (see the module
# header). Compiled in for the dpd-plfh variant only; basic and dpd carry no
# hop logic at all rather than a disarmed copy of it.
if {$::bytepipe_hop_gen} {
  add_files -norecurse $srcDir/bytepipe_hop_gen.v
}
add_files -norecurse $srcDir/system_wrapper.v
add_files -norecurse $wrkDir/Adi/hdl/library/common/ad_iobuf.v

if {$mode eq "cmos"} {
add_files -fileset constrs_1 -norecurse $srcDir/cmos_constr.xdc
} else {
add_files -fileset constrs_1 -norecurse $srcDir/lvds_constr.xdc
}

if {$::bytepipe_hop_gen} {
  set_property verilog_define {BYTEPIPE_HOP_GEN} [get_filesets sources_1]
}
puts "BUILD VARIANT: $variant   (hop generator: $::bytepipe_hop_gen)   XSA: $xsa_name"

# Generate IP

# Add IP Catalog
set_property ip_repo_paths [list \
  [file normalize [file join $wrkDir/Adi/hdl/library]] \
] [current_project]
update_ip_catalog

# Generate Block Design
source $srcDir/system.tcl

if {$mode eq "cmos"} {
set_property -dict [list CONFIG.CMOS_LVDS_N {1}] [get_bd_cells axi_adrv9001]
} else {
set_property -dict [list CONFIG.CMOS_LVDS_N {0}] [get_bd_cells axi_adrv9001]
}

# Constraints that depend on the TX SSI clock source (CONFIG.USE_RX_CLK_FOR_TX in
# system.tcl): TX on its own DCLK_IN needs its own clock-buffer constraints; LVDS
# with TX clocked from RX needs the RX1 reset false path (lvds_rxclk_constr.tcl).
set use_rx_clk_for_tx [get_property CONFIG.USE_RX_CLK_FOR_TX [get_bd_cells axi_adrv9001]]
if {$use_rx_clk_for_tx == 0} {
add_files -fileset constrs_1 -norecurse $srcDir/${mode}_txclk_constr.xdc
} elseif {$mode eq "lvds"} {
add_files -fileset constrs_1 -norecurse $srcDir/lvds_rxclk_constr.tcl
set_property USED_IN_SYNTHESIS false [get_files $srcDir/lvds_rxclk_constr.tcl]
}
# Refresh and Save Project
update_compile_order -fileset sources_1
regenerate_bd_layout
save_bd_design

# Make Top Module Wrapper
update_compile_order -fileset sources_1
set_property top system_top [current_fileset]
update_compile_order -fileset sources_1

# Generate Targets
generate_target all [get_files  $wrkDir/$mode/$project_name.srcs/sources_1/bd/system/system.bd]
export_ip_user_files -of_objects [get_files $wrkDir/$mode/$project_name.srcs/sources_1/bd/system/system.bd] -no_script -sync -force -quiet
create_ip_run [get_files -of_objects [get_fileset sources_1] $wrkDir/$mode/$project_name.srcs/sources_1/bd/system/system.bd]
launch_runs -jobs 6 {system_axi_hp1_interconnect_0_synth_1 system_util_adc_2_pack_0_synth_1}

# Launch Runs
launch_runs impl_1 -to_step write_bitstream -jobs 6
wait_on_run -quiet impl_1

# Timing gate. Without this the flow writes an XSA whatever the result, and a
# bitstream that missed timing by 10 ps looks exactly like one that did not --
# that happened on the first dpd-plfh build here. The numbers come from the run
# object, so this cannot be fooled by grepping the wrong log: the TIMING-17
# critical warnings live in system_top_methodology_drc_routed.rpt and are not
# echoed into impl_1/runme.log at all.
set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
set timing_ok [expr {$wns >= 0 && $whs >= 0}]
puts [format "TIMING: WNS %.3f ns  WHS %.3f ns  -> %s" $wns $whs \
             [expr {$timing_ok ? "MET" : "NOT MET"}]]

# Export Hardware Defintion Files
update_compile_order -fileset sources_1
write_hw_platform -fixed -force -include_bit -file [file join $wrkDir $xsa_name]

# Record what this XSA is and what it must be paired with. A bitstream whose
# pairing is unknown is the problem this repo keeps hitting: mixing a BOOT.BIN
# with the other variant's device tree corrupts captures silently, and the
# running board's own bitstream has no XSA on record at all.
set mf [open [file join $wrkDir VARIANT.txt] w]
puts $mf "variant:   $variant"
puts $mf "mode:      $mode"
puts $mf "part:      $part"
puts $mf "xsa:       $xsa_name"
puts $mf "hop_gen:   $::bytepipe_hop_gen"
puts $mf "built:     [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
puts $mf [format "timing:    WNS %.3f ns  WHS %.3f ns  -> %s" $wns $whs \
                 [expr {$timing_ok ? "MET" : "NOT MET -- DO NOT FLASH"}]]
puts $mf ""
switch -- $variant {
  basic {
    puts $mf "Pair with: the stock kernel and the stock device tree."
    puts $mf "No DPD debugfs handlers, no DAC full-scale boost, no PL hop logic."
  }
  dpd {
    puts $mf "Pair with: Image_dpd (patch 0010 + the three debugfs write"
    puts $mf "handlers) and a device tree carrying adi,dac-full-scale-boost."
    puts $mf "The PL is IDENTICAL to the basic variant -- DPD is enabled by the"
    puts $mf "kernel and the device tree, not by the programmable logic."
  }
  dpd-plfh {
    puts $mf "Pair with: Image_dpd and a boost device tree, as for the dpd"
    puts $mf "variant. Adds bytepipe_hop_gen on the hop pin, controlled by"
    puts $mf "gpio_o\[52\] (select), gpio_o\[53\] (arm) and gpio_o\[87:64\]"
    puts $mf "(half-period in 100 MHz clocks). Inert until armed. Needs no"
    puts $mf "device-tree change: the generator adds no AXI peripheral."
  }
}
close $mf
puts "Wrote [file join $wrkDir VARIANT.txt]"

if {!$timing_ok} {
  puts "*******************************************************************"
  puts "TIMING NOT MET. The XSA was written so the reports can be read, but"
  puts "it must not be flashed. This design closes by tens of picoseconds and"
  puts "the failure is usually placement variance on a marginal path inside"
  puts "axi_adrv9001, not your logic -- check which clock domain failed before"
  puts "changing anything. Re-run implementation alone (synthesis is reused):"
  puts "  reset_run impl_1"
  puts "  set_property strategy Performance_ExtraTimingOpt \[get_runs impl_1\]"
  puts "  launch_runs impl_1 -to_step write_bitstream -jobs 6"
  puts "  wait_on_run -quiet impl_1"
  puts "  open_run impl_1 ; write_hw_platform -fixed -force -include_bit \\"
  puts "    -file [file join $wrkDir $xsa_name]"
  puts "See hdl/VARIANTS.md, 'This design closes timing by a hair'."
  puts "*******************************************************************"
  exit 1
}

exit
