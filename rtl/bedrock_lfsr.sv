// Linear-feedback shift register (Fibonacci form).
//
// TAPS has bit n-1 set for each tap n in the usual tables, so taps 8,6,5,4 are
// 8'b1011_1000. With a maximal-length set the sequence repeats after
// 2^WIDTH - 1 steps and visits every value except zero.
module bedrock_lfsr #(
    parameter int unsigned      WIDTH = 8,
    parameter logic [WIDTH-1:0] TAPS  = 8'hB8,
    parameter logic [WIDTH-1:0] SEED  = 1        // must not be zero
) (
    input  logic             clk,
    input  logic             rst_n,              // synchronous, active-low
    input  logic             en,
    output logic [WIDTH-1:0] state
);
    // Zero is a dead end: XOR of zeros is zero, so it would never leave.
    if (SEED == '0) begin : g_bad_seed
        $error("SEED must not be zero");
    end
    // Without the top tap, 100..0 would shift out and leave zero.
    if (!TAPS[WIDTH-1]) begin : g_bad_taps
        $error("TAPS must include the top bit");
    end

`ifdef BUG_LFSR_WRONG_TAP
    wire feedback = ^(state & (TAPS ^ WIDTH'(1)));
`else
    wire feedback = ^(state & TAPS);
`endif

    always_ff @(posedge clk) begin
        if (!rst_n)  state <= SEED;
        else if (en) state <= {state[WIDTH-2:0], feedback};
    end

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

    always_ff @(posedge clk) if (f_past_valid) begin
        a_nonzero: assert (state != '0);
        if (!$past(rst_n))     a_reset: assert (state == SEED);
        else if (!$past(en))   a_hold:  assert (state == $past(state));
    end

`ifdef PROVE_LFSR
    always_comb if (!f_past_valid) assume (!rst_n);
    always_ff @(posedge clk) if (f_past_valid) c_moves: cover (state == 8'hB8);
`endif
`endif
endmodule
