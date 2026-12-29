// Two-flip-flop synchronizer.
//
// A flip-flop that samples a changing signal can hover between 0 and 1. The
// first stage may do that; it then has a whole clock period to settle before
// the second stage looks. Rules for using it:
//   - d must come straight from a flip-flop in its own domain, never from logic.
//   - WIDTH > 1 is only safe if at most one bit changes at a time (Gray code),
//     because each bit may arrive in a different cycle.
//   - Nothing but the second stage may use the first stage's output.
module bedrock_sync_2ff #(
    parameter int unsigned      WIDTH       = 1,
    parameter logic [WIDTH-1:0] RESET_VALUE = '0
) (
    input  logic             clk,       // destination clock
    input  logic             rst_n,     // asynchronous assert, synchronous release
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
`ifdef FORMAL
    , output logic [WIDTH-1:0] f_stage1
`endif
);
    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] stage1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stage1 <= RESET_VALUE;
            q      <= RESET_VALUE;
        end else begin
            stage1 <= d;
            q      <= stage1;
        end
    end

`ifdef FORMAL
    assign f_stage1 = stage1;
`ifdef PROVE_SYNC_2FF
    logic f_past_valid = 1'b0, f_past2_valid = 1'b0;
    always_ff @(posedge clk) begin
        f_past_valid  <= 1'b1;
        f_past2_valid <= f_past_valid;
    end
    always_comb if (!f_past_valid) assume (!rst_n);
    always_ff @(posedge clk) begin
        if (!rst_n) a_reset: assert (q == RESET_VALUE);
        if (f_past2_valid && rst_n && $past(rst_n) && $past(rst_n, 2)) a_delay: assert (q == $past(d, 2));
        c_pass: cover (rst_n && q != RESET_VALUE);
    end
`endif
`endif
endmodule
