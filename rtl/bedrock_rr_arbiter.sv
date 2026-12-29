// Round-robin arbiter.
//
// mask marks the requesters that haven't had their turn this round. The lowest
// requester inside the mask wins; if there is none, a new round starts and the
// lowest requester overall wins. Priority moves only when ack is high.
module bedrock_rr_arbiter #(
    parameter int unsigned N = 4
) (
    input  logic         clk,
    input  logic         rst_n,     // synchronous, active-low
    input  logic [N-1:0] req,       // hold each request until it is granted
    input  logic         ack,       // the granted requester was served this cycle
    output logic [N-1:0] gnt        // one-hot, or zero if nobody asks
);
    logic [N-1:0] mask;

    wire [N-1:0] in_round = req & mask;
    wire [N-1:0] pick     = (in_round != '0) ? in_round : req;

    // x & -x keeps only the lowest set bit of x.
    assign gnt = pick & (~pick + 1'b1);

    always_ff @(posedge clk) begin
        if (!rst_n) mask <= '1;
`ifndef BUG_ARB_FIXED_PRIORITY
`ifdef BUG_ARB_IGNORES_ACK
        else if (gnt != '0) mask <= ~(gnt | (gnt - 1'b1));
`else
        else if (ack && gnt != '0) mask <= ~(gnt | (gnt - 1'b1));   // everyone above gnt
`endif
`endif
    end

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

    always_ff @(posedge clk) if (f_past_valid) begin
        a_onehot:  assert ((gnt & (gnt - 1'b1)) == '0);
        a_asked:   assert ((gnt & ~req) == '0);
        a_someone: assert ((req == '0) || (gnt != '0));
        if ($past(rst_n) && !$past(ack)) a_hold: assert (mask == $past(mask));
    end

`ifdef PROVE_RR_ARBITER
    always_comb if (!f_past_valid) assume (!rst_n);

    // Watch one requester, chosen by the solver, and count the grants that go
    // to others while it waits.
    localparam int unsigned IW = $clog2(N);
    (* anyconst *) logic [IW-1:0] f_who;
    always_comb assume (32'(f_who) < N);

    // Without this, "you are served within N-1 grants" promises nothing: a
    // requester could give up and come back.
    always_ff @(posedge clk)
        if (f_past_valid && $past(rst_n) && $past(req[f_who]) && !($past(gnt[f_who]) && $past(ack)))
            assume (req[f_who]);

    logic [IW:0] f_waited;
    always_ff @(posedge clk)
        if (!rst_n || !req[f_who] || (gnt[f_who] && ack)) f_waited <= '0;
        else if (ack)                                     f_waited <= f_waited + 1'b1;

    // How many others could still be served first.
    logic [IW:0] f_ahead;
    always_comb begin
        f_ahead = '0;
        for (int unsigned i = 0; i < N; i++)
            if (mask[f_who] ? (mask[i] && i < 32'(f_who)) : (mask[i] || i < 32'(f_who)))
                f_ahead = f_ahead + 1'b1;
    end

    // The mask is always 1111, 1110, 1100, ... and never 1010. ~mask goes in
    // its own wire so the addition stays N bits wide.
    wire [N-1:0] f_served = ~mask;
    always_ff @(posedge clk) if (f_past_valid) begin
        a_mask_shape: assert ((f_served & (f_served + 1'b1)) == '0);
        a_progress:   assert (32'(f_waited) + 32'(f_ahead) <= N - 1);
        a_fair:       assert (32'(f_waited) <= N - 1);
    end
    always_ff @(posedge clk) c_longest_wait: cover (gnt[f_who] && 32'(f_waited) == N - 1);
`endif
`endif
endmodule
