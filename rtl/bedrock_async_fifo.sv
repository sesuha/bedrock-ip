// Asynchronous FIFO: a valid/ready stream from one clock domain to another.
//
// Each side sees an *old* value of the other side's pointer. Old information is
// always safe: the writer may think the FIFO is fuller than it is and the reader
// may think it is emptier, but never the dangerous opposite.
//
// The pointers cross in Gray code, so a pointer sampled in the middle of a
// change is either the old value or the new one, never a mixture. In the timing
// tool, also limit the skew between the bits of each crossing pointer.
//
// Reset both sides together. If only one side is reset the pointers disagree
// about what is stored, and the FIFO delivers stale or repeated data.
module bedrock_async_fifo #(
    parameter int unsigned WIDTH = 8,
    parameter int unsigned DEPTH = 16           // a power of two, at least 4
) (
    input  logic                   wclk,
    input  logic                   wrst_n,      // asynchronous assert, synchronous release
    input  logic                   s_valid,
    output logic                   s_ready,
    input  logic [WIDTH-1:0]       s_data,
    output logic [$clog2(DEPTH):0] w_level,     // never less than what is stored

    input  logic                   rclk,
    input  logic                   rrst_n,      // asynchronous assert, synchronous release
    output logic                   m_valid,
    input  logic                   m_ready,
    output logic [WIDTH-1:0]       m_data,
    output logic [$clog2(DEPTH):0] r_level      // never more than what is stored
);
    localparam int unsigned AW = $clog2(DEPTH);

    // Only a power of two wraps with a single-bit change in Gray code.
    if (DEPTH < 4 || (DEPTH & (DEPTH - 1)) != 0) begin : g_bad_depth
        $error("DEPTH must be a power of two, at least 4");
    end

    logic [WIDTH-1:0] mem [0:DEPTH-1];

    // Pointers, one bit wider than the address as in the synchronous FIFO.
    logic [AW:0] wbin, wbin_next, wgray, wgray_next, w_rgray, w_rbin;
    logic [AW:0] rbin, rbin_next, rgray, rgray_next, r_wgray, r_wbin;

    // ---- write side ------------------------------------------------------
    wire push = s_valid && s_ready;
    assign wbin_next = wbin + (AW+1)'(push);
    assign w_level   = wbin - w_rbin;

    // Full: same address, one lap apart. Adding half the range to a Gray
    // counter flips its top two bits and leaves the rest alone.
`ifdef BUG_AFIFO_FULL_ONE_BIT
    assign s_ready = wgray != {~w_rgray[AW], w_rgray[AW-1:0]};
`elsif BUG_AFIFO_BINARY
    assign s_ready = wgray != {~w_rgray[AW], w_rgray[AW-1:0]};
`else
    assign s_ready = wgray != {~w_rgray[AW:AW-1], w_rgray[AW-2:0]};
`endif

    always_ff @(posedge wclk or negedge wrst_n)
        if (!wrst_n) begin
            wbin  <= '0;
            wgray <= '0;
        end else begin
            wbin  <= wbin_next;
            wgray <= wgray_next;
        end
    always_ff @(posedge wclk) if (push) mem[wbin[AW-1:0]] <= s_data;

    // ---- read side -------------------------------------------------------
    wire pop = m_valid && m_ready;
    assign rbin_next = rbin + (AW+1)'(pop);
    assign r_level   = r_wbin - rbin;
    assign m_valid   = rgray != r_wgray;
    assign m_data    = mem[rbin[AW-1:0]];

    always_ff @(posedge rclk or negedge rrst_n)
        if (!rrst_n) begin
            rbin  <= '0;
            rgray <= '0;
        end else begin
            rbin  <= rbin_next;
            rgray <= rgray_next;
        end

    // ---- crossing --------------------------------------------------------
`ifdef BUG_AFIFO_BINARY
    // Plain binary pointers, used consistently on both sides.
    assign wgray_next = wbin_next;
    assign rgray_next = rbin_next;
    assign w_rbin     = w_rgray;
    assign r_wbin     = r_wgray;
`else
    bedrock_bin2gray #(.WIDTH(AW+1)) u_wgray (.bin(wbin_next), .gray(wgray_next));
    bedrock_bin2gray #(.WIDTH(AW+1)) u_rgray (.bin(rbin_next), .gray(rgray_next));
    bedrock_gray2bin #(.WIDTH(AW+1)) u_rbin  (.gray(w_rgray),  .bin(w_rbin));
    bedrock_gray2bin #(.WIDTH(AW+1)) u_wbin  (.gray(r_wgray),  .bin(r_wbin));
`endif

`ifdef BUG_AFIFO_GRAY_UNREGISTERED
    // Same value in every simulated cycle, but it comes out of XOR gates that
    // can glitch while they settle.
    wire [AW:0] wcross = wbin ^ (wbin >> 1);
`else
    wire [AW:0] wcross = wgray;
`endif

    bedrock_sync_2ff #(.WIDTH(AW+1)) u_w2r (
        .clk(rclk), .rst_n(rrst_n), .d(wcross), .q(r_wgray)
`ifdef FORMAL
        , .f_stage1(f_r_wgray1)
`endif
    );
    bedrock_sync_2ff #(.WIDTH(AW+1)) u_r2w (
        .clk(wclk), .rst_n(wrst_n), .d(rgray), .q(w_rgray)
`ifdef FORMAL
        , .f_stage1(f_w_rgray1)
`endif
    );

`ifdef FORMAL
    logic [AW:0] f_r_wgray1, f_w_rgray1, f_r_wbin1, f_w_rbin1;
`ifdef PROVE_ASYNC_FIFO
    // Both clocks are free inputs, so the solver tries every ratio and phase.
    (* gclk *) logic gclk;
    logic f_past_valid = 1'b0;
    always_ff @(posedge gclk) f_past_valid <= 1'b1;

    // Both sides start in reset and leave it once, at independent times.
    always_ff @(posedge gclk)
        if (!f_past_valid) assume (!wrst_n && !rrst_n);
        else begin
            if ($past(wrst_n)) assume (wrst_n);
            if ($past(rrst_n)) assume (rrst_n);
        end

    // The fill level as each side sees it through each synchronizer stage.
    bedrock_gray2bin #(.WIDTH(AW+1)) f_u_r1 (.gray(f_r_wgray1), .bin(f_r_wbin1));
    bedrock_gray2bin #(.WIDTH(AW+1)) f_u_w1 (.gray(f_w_rgray1), .bin(f_w_rbin1));
    wire [AW:0] f_true   = wbin - rbin;
    wire [AW:0] f_write1 = wbin - f_w_rbin1;
    wire [AW:0] f_read1  = f_r_wbin1 - rbin;

    // Follow one write, chosen by the solver, as in the synchronous FIFO.
    (* anyconst *) logic [AW:0] f_idx;
    logic [WIDTH-1:0] f_data;
    always_ff @(posedge wclk) if (push && wbin == f_idx) f_data <= s_data;
    wire f_stored = (AW+1)'(f_idx - rbin) < f_true;

    logic [AW:0] f_wgray_last, f_rgray_last;
    always_ff @(posedge gclk) begin
        f_wgray_last <= wgray;
        f_rgray_last <= rgray;
    end
    wire [AW:0] f_wchange = wgray ^ f_wgray_last;
    wire [AW:0] f_rchange = rgray ^ f_rgray_last;

    always_ff @(posedge gclk) if (f_past_valid) begin
        a_wgray: assert (wgray == (wbin ^ (wbin >> 1)));
        a_rgray: assert (rgray == (rbin ^ (rbin >> 1)));

        // "Old information is safe", as a chain. The writer never sees less
        // than the truth, the reader never more, and each stage is staler.
        a_writer1: assert (f_true   <= f_write1);
        a_writer2: assert (f_write1 <= w_level);
        a_no_over: assert (w_level  <= (AW+1)'(DEPTH));
        a_reader2: assert (r_level  <= f_read1);
        a_reader1: assert (f_read1  <= f_true);
        if (m_valid) a_not_empty: assert (f_true != '0);

        // Order and content.
        if (f_stored) a_stored: assert (mem[f_idx[AW-1:0]] == f_data);
        if (m_valid && rbin == f_idx) a_order: assert (m_data == f_data);

        // What makes the crossing safe: one bit at a time.
        a_wgray_step: assert ((f_wchange & (f_wchange - 1'b1)) == '0);
        a_rgray_step: assert ((f_rchange & (f_rchange - 1'b1)) == '0);
    end

    logic f_was_full = 1'b0;
    always_ff @(posedge gclk) begin
        if (wrst_n && !s_ready) f_was_full <= 1'b1;
        // rbin has moved on, so this is "all read", not "not noticed yet".
        c_full_then_empty: cover (f_was_full && rbin == (AW+1)'(DEPTH) && !m_valid);
    end
`endif
`endif
endmodule
