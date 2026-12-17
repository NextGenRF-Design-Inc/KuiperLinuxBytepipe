// ***************************************************************************
// ***************************************************************************
// Copyright 2014 - 2017 (c) Analog Devices, Inc. All rights reserved.
//
// In this HDL repository, there are many different and unique modules, consisting
// of various HDL (Verilog or VHDL) components. The individual modules are
// developed independently, and may be accompanied by separate and unique license
// terms.
//
// The user should read each of these license terms, and understand the
// freedoms and responsibilities that he or she has by using this source/core.
//
// This core is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE.
//
// Redistribution and use of source or resulting binaries, with or without modification
// of this file, are permitted under one of the following two license terms:
//
//   1. The GNU General Public License version 2 as published by the
//      Free Software Foundation, which can be found in the top level directory
//      of this repository (LICENSE_GPL2), and also online at:
//      <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>
//
// OR
//
//   2. An ADI specific BSD license, which can be found in the top level directory
//      of this repository (LICENSE_ADIBSD), and also on-line at:
//      https://github.com/analogdevicesinc/hdl/blob/master/LICENSE_ADIBSD
//      This will allow to generate bit files and not release the source code,
//      as long as it attaches to an ADI device.
//
// ***************************************************************************
// ***************************************************************************

`timescale 1ns/100ps

module system_top (
  output                  spi_clk,
  output                  spi_dio,
  input                   spi_do,
  output                  spi_en,


  // Device clock passed through 9001
  input                   dev_clk_in,

  inout                   dgpio_0,
  inout                   dgpio_1,
  inout                   dgpio_2,
  inout                   dgpio_3,
  inout                   dgpio_4,
  inout                   dgpio_5,
  inout                   dgpio_6,
  inout                   dgpio_7,
  inout                   dgpio_8,
  inout                   dgpio_9,
  inout                   dgpio_10,
  inout                   dgpio_11,

  inout                   gp_int,
  inout                   reset_trx,

  input                   rx1_dclk_in_n,
  input                   rx1_dclk_in_p,
  output                  rx1_enable,
  input                   rx1_idata_in_n,
  input                   rx1_idata_in_p,
  input                   rx1_qdata_in_n,
  input                   rx1_qdata_in_p,
  input                   rx1_strobe_in_n,
  input                   rx1_strobe_in_p,

  input                   rx2_dclk_in_n,
  input                   rx2_dclk_in_p,
  output                  rx2_enable,
  input                   rx2_idata_in_n,
  input                   rx2_idata_in_p,
  input                   rx2_qdata_in_n,
  input                   rx2_qdata_in_p,
  input                   rx2_strobe_in_n,
  input                   rx2_strobe_in_p,

  output                  tx1_dclk_out_n,
  output                  tx1_dclk_out_p,
  input                   tx1_dclk_in_n,
  input                   tx1_dclk_in_p,
  output                  tx1_enable,
  output                  tx1_idata_out_n,
  output                  tx1_idata_out_p,
  output                  tx1_qdata_out_n,
  output                  tx1_qdata_out_p,
  output                  tx1_strobe_out_n,
  output                  tx1_strobe_out_p,

  output                  tx2_dclk_out_n,
  output                  tx2_dclk_out_p,
  input                   tx2_dclk_in_n,
  input                   tx2_dclk_in_p,
  output                  tx2_enable,
  output                  tx2_idata_out_n,
  output                  tx2_idata_out_p,
  output                  tx2_qdata_out_n,
  output                  tx2_qdata_out_p,
  output                  tx2_strobe_out_n,
  output                  tx2_strobe_out_p
);

  // internal signals
  wire        [94:0]      gpio_i;
  wire        [94:0]      gpio_o;
  wire        [94:0]      gpio_t;
  wire                    gpio_rx1_enable_in;
  wire                    gpio_rx2_enable_in;
  wire                    gpio_tx1_enable_in;
  wire                    gpio_tx2_enable_in;
  wire        [ 2:0]      spi_csn;



  // instantiations

  // ---------------------------------------------------------------------
  // PL hop-edge generator for pin-driven frequency hopping.
  //
  // The channel enables already have a TDD path inside axi_adrv9001
  // (rx1_enable = tdd_if1_mode ? tdd_rx1_rf_en : gpio_rx1_enable_in), so the
  // only signal the PS cannot place accurately in time is the hop line itself.
  // dgpio_2 is therefore muxed here between the EMIO path (default, and
  // bit-identical to the design without this block) and the PL generator.
  //
  // Control comes from PS GPIO bits that the shipped design only loops back,
  // so nothing that previously worked is displaced:
  //   gpio_o[52]      hop_sel  0 = EMIO drives dgpio_2 (default), 1 = PL
  //   gpio_o[53]      hop_arm  starts the generator
  //   gpio_o[87:64]   half_period, in sys_cpu_clk cycles between hop edges
  //
  // CLOCK CHOICE, and one that was wrong first time round.
  // The generator runs on sys_cpu_clk -- the PS PL clock pl_clk0, 100 MHz,
  // exported from the block design for this purpose. It runs from boot,
  // independently of whether the radio link is up, and the tool constrains it,
  // so the counter is timed.
  //
  // The obvious-looking choice, dev_clk_in, is wrong. It is declared at the
  // top level and pin-assigned (FMC_HPC0_CLK0_M2C_P) but used NOWHERE in the
  // shipped design -- the same is true of ADI's own zcu102 and a10soc adrv9001
  // designs -- so it carries no create_clock and may not be driven at all. A
  // build that clocked this module from it placed and routed cleanly and met
  // timing, because Vivado timed nothing: every flop here came back as
  // "clock pin ... is not reached by a timing clock" (TIMING-17) with slack
  // "inf" and path group "(none)". A clean timing report is not evidence that
  // a clock exists.
  //
  // The period is a cycle count, not a time, so nothing here hard-codes a
  // frequency; the host computes cycles = microseconds * 100.
  // ---------------------------------------------------------------------
  // Compiled in only for the dpd-plfh variant (make VARIANT=dpd-plfh, which
  // defines BYTEPIPE_HOP_GEN). With it undefined the `else` branch below is a
  // plain wire alias of the stock gpio slices, so basic and dpd builds carry
  // no hop logic at all -- not merely a disarmed copy of it.
`ifdef BYTEPIPE_HOP_GEN
  wire          sys_cpu_clk;
  wire          hop_sel  = gpio_o[52];
  wire          hop_arm  = gpio_o[53];
  wire [23:0]   hop_half = gpio_o[87:64];
  wire          hop_pl;

  bytepipe_hop_gen #(.CNT_W(24)) i_hop_gen (
    .clk         (sys_cpu_clk),
    .arm         (hop_arm),
    .half_period (hop_half),
    .hop         (hop_pl));

  // dgpio_2 is EMIO line 34, i.e. bit 34 of the [44:32] slice below.
  wire [44:32]  dgpio_dio_i = {gpio_o[44:35], (hop_sel ? hop_pl : gpio_o[34]),
                               gpio_o[33:32]};
  wire [44:32]  dgpio_dio_t = {gpio_t[44:35], (hop_sel ? 1'b0   : gpio_t[34]),
                               gpio_t[33:32]};
`else
  wire [44:32]  dgpio_dio_i = gpio_o[44:32];
  wire [44:32]  dgpio_dio_t = gpio_t[44:32];
`endif

  ad_iobuf #(.DATA_WIDTH(14)) i_iobuf (
    .dio_t ({gpio_t[46:46],dgpio_dio_t}),
    .dio_i ({gpio_o[46:46],dgpio_dio_i}),
    .dio_o ({gpio_i[46:46],gpio_i[44:32]}),
    .dio_p ({reset_trx,    // 46
             gp_int,       // 44
             dgpio_11,     // 43
             dgpio_10,     // 42
             dgpio_9,      // 41
             dgpio_8,      // 40
             dgpio_7,      // 39
             dgpio_6,      // 38
             dgpio_5,      // 37
             dgpio_4,      // 36
             dgpio_3,      // 35
             dgpio_2,      // 34
             dgpio_1,      // 33
             dgpio_0 }));  // 32

  assign gpio_rx1_enable_in = gpio_o[48];
  assign gpio_rx2_enable_in = gpio_o[49];
  assign gpio_tx1_enable_in = gpio_o[50];
  assign gpio_tx2_enable_in = gpio_o[51];

  assign gpio_i[31: 0] = gpio_o[31:0];
  assign gpio_i[45] = gpio_o[45];
  assign gpio_i[54:47] = gpio_o[54:47];
  assign gpio_i[55] = 0;
  assign gpio_i[94:56] = gpio_o[94:56];


  assign spi_en = spi_csn[0];

  system_wrapper i_system_wrapper (
    .mssi_sync (1'b0),

    .tx_output_enable (1'b1),

    .rx1_dclk_in_n (rx1_dclk_in_n),
    .rx1_dclk_in_p (rx1_dclk_in_p),
    .rx1_idata_in_n (rx1_idata_in_n),
    .rx1_idata_in_p (rx1_idata_in_p),
    .rx1_qdata_in_n (rx1_qdata_in_n),
    .rx1_qdata_in_p (rx1_qdata_in_p),
    .rx1_strobe_in_n (rx1_strobe_in_n),
    .rx1_strobe_in_p (rx1_strobe_in_p),

    .rx2_dclk_in_n (rx2_dclk_in_n),
    .rx2_dclk_in_p (rx2_dclk_in_p),
    .rx2_idata_in_n (rx2_idata_in_n),
    .rx2_idata_in_p (rx2_idata_in_p),
    .rx2_qdata_in_n (rx2_qdata_in_n),
    .rx2_qdata_in_p (rx2_qdata_in_p),
    .rx2_strobe_in_n (rx2_strobe_in_n),
    .rx2_strobe_in_p (rx2_strobe_in_p),

    .tx1_dclk_out_n (tx1_dclk_out_n),
    .tx1_dclk_out_p (tx1_dclk_out_p),
    .tx1_dclk_in_n (tx1_dclk_in_n),
    .tx1_dclk_in_p (tx1_dclk_in_p),
    .tx1_idata_out_n (tx1_idata_out_n),
    .tx1_idata_out_p (tx1_idata_out_p),
    .tx1_qdata_out_n (tx1_qdata_out_n),
    .tx1_qdata_out_p (tx1_qdata_out_p),
    .tx1_strobe_out_n (tx1_strobe_out_n),
    .tx1_strobe_out_p (tx1_strobe_out_p),

    .tx2_dclk_out_n (tx2_dclk_out_n),
    .tx2_dclk_out_p (tx2_dclk_out_p),
    .tx2_dclk_in_n (tx2_dclk_in_n),
    .tx2_dclk_in_p (tx2_dclk_in_p),
    .tx2_idata_out_n (tx2_idata_out_n),
    .tx2_idata_out_p (tx2_idata_out_p),
    .tx2_qdata_out_n (tx2_qdata_out_n),
    .tx2_qdata_out_p (tx2_qdata_out_p),
    .tx2_strobe_out_n (tx2_strobe_out_n),
    .tx2_strobe_out_p (tx2_strobe_out_p),

    .rx1_enable (rx1_enable),
    .rx2_enable (rx2_enable),
    .tx1_enable (tx1_enable),
    .tx2_enable (tx2_enable),

    .gpio_rx1_enable_in (gpio_rx1_enable_in),
    .gpio_rx2_enable_in (gpio_rx2_enable_in),
    .gpio_tx1_enable_in (gpio_tx1_enable_in),
    .gpio_tx2_enable_in (gpio_tx2_enable_in),

    .tdd_sync (1'b0),
    .tdd_sync_cntr (),

    .gpio_i (gpio_i),
    .gpio_o (gpio_o),
    .gpio_t (gpio_t),
    .spi0_sclk (spi_clk),
    .spi0_csn (spi_csn),
    .spi0_miso (spi_do),
    .spi0_mosi (spi_dio),
    .spi1_sclk (),
    .spi1_csn (),
    .spi1_miso (1'b0),
    .spi1_mosi ()
`ifdef BYTEPIPE_HOP_GEN
    , .sys_cpu_clk_out (sys_cpu_clk)
`endif
  );
endmodule

// ***************************************************************************
// ***************************************************************************
