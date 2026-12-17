// Hop-edge generator for pin-driven ADRV9002 frequency hopping.
//
// WHY THIS EXISTS
// The shipped design already supports pin-driven hopping for the *channel
// enables*: axi_adrv9001 muxes them internally,
//   assign rx1_enable = tdd_if1_mode ? tdd_rx1_rf_en : gpio_rx1_enable_in;
// so the TDD cores can drive them with no HDL change. The *hop line* has no
// such path -- dgpio_2 is wired straight to EMIO, so only the PS can toggle it,
// and the PS cannot place edges at microsecond accuracy. That is the one gap
// this module fills.
//
// WHAT IT DOES
// Toggles `hop` every `half_period` clocks while `arm` is high. Every
// transition of the hop line -- rising AND falling -- is a hop edge to the
// ADRV9002 and advances the hop-table index by one, so a symmetric square wave
// gives evenly spaced hops and one table entry is consumed per half period.
//
// The period arrives as a clock count rather than a time, deliberately: the
// host computes cycles = microseconds * f(clk), so nothing here depends on an
// assumed clock frequency.
//
// CONTROL, and why `arm` is synchronised
// `arm` and `half_period` cross from the PS GPIO domain. `half_period` is
// written once before arming and held, so it is treated as quasi-static and
// only sampled while the counter reloads. `arm` is a genuine asynchronous
// control and is passed through a two-flop synchroniser before use.
//
// SAFETY PROPERTY
// With `arm` low the output holds 0 and the counter is held in reset, so a
// design carrying this module behaves exactly as one without it until the host
// deliberately arms it. The mux in system_top.v defaults to the EMIO path for
// the same reason.

`timescale 1ns/100ps

module bytepipe_hop_gen #(
  parameter CNT_W = 24
) (
  input                    clk,
  input                    arm,
  input      [CNT_W-1:0]   half_period,   // clocks between hop edges
  output reg               hop
);

  reg [1:0]        arm_sync = 2'b00;
  reg [CNT_W-1:0]  cnt      = {CNT_W{1'b0}};

  // Two-flop synchroniser on the asynchronous arm control.
  always @(posedge clk) begin
    arm_sync <= {arm_sync[0], arm};
  end

  wire armed = arm_sync[1];

  // A half_period of 0 would toggle every clock, which is never what anyone
  // means and would put a clock-rate square wave on an FMC pin. Treat it as
  // "not configured" and hold still.
  wire runnable = armed && (half_period != {CNT_W{1'b0}});

  always @(posedge clk) begin
    if (!runnable) begin
      cnt <= {CNT_W{1'b0}};
      hop <= 1'b0;
    end else if (cnt >= half_period) begin
      cnt <= {CNT_W{1'b0}};
      hop <= ~hop;
    end else begin
      cnt <= cnt + 1'b1;
    end
  end

endmodule
