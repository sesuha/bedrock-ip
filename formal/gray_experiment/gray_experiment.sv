// Would binary pointers really break an async FIFO?
//
// A model of the pointer logic, not a design. One step of clk is one instant.
// The solver chooses freely when the write and the read clock tick, so every
// ratio and phase is covered, including both ticking at the same instant.
//
// SKEW models a sample taken while the pointer is changing: when both clocks
// tick together, each bit entering the first synchronizer stage independently
// takes its old or its new value.
module gray_experiment #(
    parameter bit          GRAY = 1'b1,
    parameter bit          SKEW = 1'b0,
    parameter int unsigned AW   = 2             // depth 4
) (
    input logic        clk,
    input logic        w_tick, r_tick,          // which clocks tick at this instant
    input logic        want_push, want_pop,
    input logic [AW:0] w_pick, r_pick           // old or new, per bit
);
    typedef logic [AW:0] ptr_t;
    localparam ptr_t DEPTH = ptr_t'(1 << AW);

    ptr_t wbin = '0, wptr = '0, r_w1 = '0, r_w2 = '0;   // r_w*: write pointer, read side
    ptr_t rbin = '0, rptr = '0, w_r1 = '0, w_r2 = '0;   // w_r*: read pointer, write side

    // Adding half the range flips two bits in Gray code, but one in binary.
    localparam ptr_t LAP = GRAY ? ptr_t'(3 << (AW - 1)) : ptr_t'(1 << AW);
    wire full  = wptr == (w_r2 ^ LAP);
    wire empty = rptr == r_w2;

    ptr_t wbin_next, rbin_next, wptr_next, rptr_next;
    assign wbin_next = wbin + ptr_t'(w_tick && want_push && !full);
    assign rbin_next = rbin + ptr_t'(r_tick && want_pop  && !empty);
    assign wptr_next = GRAY ? wbin_next ^ (wbin_next >> 1) : wbin_next;
    assign rptr_next = GRAY ? rbin_next ^ (rbin_next >> 1) : rbin_next;

    always_ff @(posedge clk) begin
        wbin <= wbin_next;
        wptr <= wptr_next;
        rbin <= rbin_next;
        rptr <= rptr_next;
        if (r_tick) begin
            r_w1 <= SKEW ? (wptr & ~r_pick) | (wptr_next & r_pick) : wptr;
            r_w2 <= r_w1;
        end
        if (w_tick) begin
            w_r1 <= SKEW ? (rptr & ~w_pick) | (rptr_next & w_pick) : rptr;
            w_r2 <= w_r1;
        end
    end

    // The fill level each side computes from the pointer it received.
    ptr_t r_wbin, w_rbin;
    always_comb begin
        r_wbin = r_w2;
        w_rbin = w_r2;
        if (GRAY) for (int unsigned i = 1; i <= AW; i++) begin
            r_wbin = r_wbin ^ (r_w2 >> i);
            w_rbin = w_rbin ^ (w_r2 >> i);
        end
    end
    wire ptr_t level   = wbin - rbin;           // the truth
    wire ptr_t r_level = r_wbin - rbin;
    wire ptr_t w_level = wbin - w_rbin;

    ptr_t wptr_last = '0;
    always_ff @(posedge clk) wptr_last <= wptr;
    wire ptr_t change = wptr ^ wptr_last;

    always_ff @(posedge clk) begin
`ifdef CHECK_FLAGS
        // Overflow or underflow would push the true level outside 0..DEPTH.
        a_flags: assert (level <= DEPTH);
`endif
`ifdef CHECK_LEVEL
        a_reader: assert (r_level <= level);
        a_writer: assert (w_level >= level && w_level <= DEPTH);
`endif
`ifdef CHECK_ONE_BIT
        a_one_bit: assert ((change & (change - 1'b1)) == '0);
`endif
    end
endmodule
