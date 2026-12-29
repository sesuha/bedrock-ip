// Synchronous FIFO with a valid/ready stream on each side.
//
// The pointers are one bit wider than the address. That bit records which lap
// each pointer is on, so "empty" (pointers equal) and "full" (one lap apart)
// look different even though both address the same entry.
module bedrock_sync_fifo #(
    parameter int unsigned WIDTH = 8,
    parameter int unsigned DEPTH = 16         // a power of two, at least 2
) (
    input  logic                   clk,
    input  logic                   rst_n,     // synchronous, active-low

    input  logic                   s_valid,
    output logic                   s_ready,
    input  logic [WIDTH-1:0]       s_data,

    output logic                   m_valid,
    input  logic                   m_ready,
    output logic [WIDTH-1:0]       m_data,

    output logic [$clog2(DEPTH):0] level      // entries held, 0 to DEPTH
);
    localparam int unsigned AW = $clog2(DEPTH);

    if (DEPTH < 2 || (DEPTH & (DEPTH - 1)) != 0) begin : g_bad_depth
        $error("DEPTH must be a power of two, at least 2");
    end

    logic [AW:0]      wptr, rptr;
    logic [WIDTH-1:0] mem [0:DEPTH-1];

    wire push = s_valid && s_ready;
    wire pop  = m_valid && m_ready;

    assign level  = wptr - rptr;
    assign m_data = mem[rptr[AW-1:0]];

`ifdef BUG_FIFO_FULL_LATE
    assign s_ready = level != (AW+1)'(DEPTH + 1);
`else
    assign s_ready = level != (AW+1)'(DEPTH);
`endif
`ifdef BUG_FIFO_VALID_STUCK
    assign m_valid = 1'b1;
`else
    assign m_valid = level != '0;
`endif

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            wptr <= '0;
            rptr <= '0;
        end else begin
`ifdef BUG_FIFO_LOST_POP
            if (push)     wptr <= wptr + 1'b1;
            else if (pop) rptr <= rptr + 1'b1;
`else
            if (push) wptr <= wptr + 1'b1;
            if (pop)  rptr <= rptr + 1'b1;
`endif
        end
    end

    // The memory isn't reset: an entry is only read after it has been written.
    always_ff @(posedge clk) if (push) mem[wptr[AW-1:0]] <= s_data;

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

    // An independent count of what should be inside.
    logic [AW:0] f_count;
    always_ff @(posedge clk)
        if (!rst_n) f_count <= '0;
        else        f_count <= f_count + (AW+1)'(push) - (AW+1)'(pop);

    // Follow one write, chosen by the solver, from input to output. Because
    // f_idx can be any value, proving it for one proves it for all.
    (* anyconst *) logic [AW:0] f_idx;
    logic [WIDTH-1:0] f_data;
    always_ff @(posedge clk) if (push && wptr == f_idx) f_data <= s_data;
    wire [AW:0] f_ahead  = f_idx - rptr;      // entries to pop before f_idx
    wire        f_stored = f_ahead < level;

    always_ff @(posedge clk) if (f_past_valid) begin
        a_level_max: assert (level <= (AW+1)'(DEPTH));
        a_level:     assert (level == f_count);
        a_ready:     assert (s_ready == (f_count < (AW+1)'(DEPTH)));
        a_valid:     assert (m_valid == (f_count != '0));
        if (!$past(rst_n)) a_reset: assert (level == '0);

        // Order and content. a_stored is what lets induction close: without
        // it the solver may start from a memory that never matched f_data.
        if (f_stored) a_stored: assert (mem[f_idx[AW-1:0]] == f_data);
        if (m_valid && rptr == f_idx) a_order: assert (m_data == f_data);
    end

`ifdef PROVE_SYNC_FIFO
    always_comb if (!f_past_valid) assume (!rst_n);

    logic f_was_full = 1'b0;
    always_ff @(posedge clk)
        if (!rst_n)        f_was_full <= 1'b0;
        else if (!s_ready) f_was_full <= 1'b1;
    always_ff @(posedge clk) c_full_then_empty: cover (f_was_full && !m_valid);
`endif
`endif
endmodule
