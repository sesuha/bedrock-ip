// Carries an occasional multi-bit value into another clock domain.
//
// The value itself is never synchronized. The source holds it still and flips
// req; by the time req has crossed, the value has been stable for at least one
// destination cycle. ack comes back the same way and allows the next one. A
// transfer takes about two cycles of each clock, so use an async FIFO for a
// stream.
//
// m_data comes straight from source-domain registers. In the timing tool,
// limit its delay to one dst_clk period.
module bedrock_handshake_sync #(
    parameter int unsigned WIDTH = 8
) (
    input  logic             src_clk,
    input  logic             src_rst_n,     // asynchronous assert, synchronous release
    input  logic             s_valid,
    output logic             s_ready,
    input  logic [WIDTH-1:0] s_data,

    input  logic             dst_clk,
    input  logic             dst_rst_n,     // asynchronous assert, synchronous release
    output logic             m_valid,
    input  logic             m_ready,
    output logic [WIDTH-1:0] m_data
);
    logic req, ack;                 // toggles: different means "in progress"
    logic req_synced, ack_synced;

`ifdef BUG_HANDSHAKE_NO_WAIT
    assign s_ready = 1'b1;
`else
    assign s_ready = req == ack_synced;
`endif
    assign m_valid = req_synced != ack;

    always_ff @(posedge src_clk or negedge src_rst_n)
        if (!src_rst_n)              req <= 1'b0;
        else if (s_valid && s_ready) req <= ~req;

    always_ff @(posedge src_clk) if (s_valid && s_ready) m_data <= s_data;

    always_ff @(posedge dst_clk or negedge dst_rst_n)
        if (!dst_rst_n)              ack <= 1'b0;
        else if (m_valid && m_ready) ack <= ~ack;

    bedrock_sync_2ff u_req (
        .clk(dst_clk), .rst_n(dst_rst_n), .d(req), .q(req_synced)
`ifdef FORMAL
        , .f_stage1(f_req1)
`endif
    );
    bedrock_sync_2ff u_ack (
        .clk(src_clk), .rst_n(src_rst_n), .d(ack), .q(ack_synced)
`ifdef FORMAL
        , .f_stage1(f_ack1)
`endif
    );

`ifdef FORMAL
    logic f_req1, f_ack1;
    (* gclk *) logic gclk;
    logic f_past_valid = 1'b0;
    always_ff @(posedge gclk) f_past_valid <= 1'b1;

`ifdef PROVE_HANDSHAKE_SYNC
    always_ff @(posedge gclk)
        if (!f_past_valid) assume (!src_rst_n && !dst_rst_n);
        else begin
            if ($past(src_rst_n)) assume (src_rst_n);
            if ($past(dst_rst_n)) assume (dst_rst_n);
        end

    logic [3:0] f_in, f_out;
    logic [WIDTH-1:0] f_sent;
    always_ff @(posedge src_clk or negedge src_rst_n)
        if (!src_rst_n) f_in <= '0;
        else if (s_valid && s_ready) begin
            f_in   <= f_in + 1'b1;
            f_sent <= s_data;
        end
    always_ff @(posedge dst_clk or negedge dst_rst_n)
        if (!dst_rst_n)              f_out <= '0;
        else if (m_valid && m_ready) f_out <= f_out + 1'b1;

    // Walking round the loop req -> ack -> req, at most one step has a flip
    // that the next hasn't seen yet. That is the whole protocol.
    wire [2:0] f_flips = 3'(req ^ f_req1) + 3'(f_req1 ^ req_synced) + 3'(req_synced ^ ack)
                       + 3'(ack ^ f_ack1) + 3'(f_ack1 ^ ack_synced);
    always_ff @(posedge gclk) if (f_past_valid) begin
        a_one_flip: assert (f_flips <= 3'd1);
        a_count:    assert (f_in == f_out + 4'(req ^ ack));
        // Held from the moment req flips, well before m_valid shows it.
        if (req != ack) a_held: assert (m_data == f_sent);
        if (m_valid)    a_data: assert (m_data == f_sent);
        if (m_valid && $past(m_valid) && $past(dst_rst_n)) a_stable: assert (m_data == $past(m_data));
        c_two: cover (f_out == 4'd2 && s_ready);
    end
`endif
`endif
endmodule
