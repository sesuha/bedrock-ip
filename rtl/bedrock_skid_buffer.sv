// Skid buffer: registers valid, data *and* ready without losing throughput.
//
// Because s_ready is registered, the sender learns about a stall one cycle
// late, and one more item is already on its way. That item lands in the spare
// register. s_ready is low exactly while the spare is occupied.
module bedrock_skid_buffer #(
    parameter int unsigned WIDTH = 8
) (
    input  logic             clk,
    input  logic             rst_n,     // synchronous, active-low

    input  logic             s_valid,
    output logic             s_ready,
    input  logic [WIDTH-1:0] s_data,

    output logic             m_valid,
    input  logic             m_ready,
    output logic [WIDTH-1:0] m_data
`ifdef FORMAL
    , output logic [WIDTH-1:0] f_spare
`endif
);
    logic [WIDTH-1:0] spare;

    // The output register can take an item: it is empty or being emptied.
    wire load = m_ready || !m_valid;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            m_valid <= 1'b0;
            s_ready <= 1'b1;
        end else if (load) begin
            m_valid <= s_valid || !s_ready;
`ifndef BUG_SKID_REPEAT
            s_ready <= 1'b1;
`endif
        end else if (s_valid && s_ready) begin
`ifndef BUG_SKID_DROP
            s_ready <= 1'b0;                          // the late item goes to the spare
`endif
        end
    end

    always_ff @(posedge clk) begin
        if (s_ready) spare  <= s_data;
        if (load)    m_data <= s_ready ? s_data : spare;   // the spare is older
    end

`ifdef FORMAL
    assign f_spare = spare;

    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

    // Number the items going in and out. Four bits is plenty for two items.
    logic [3:0] f_in, f_out;
    always_ff @(posedge clk)
        if (!rst_n) begin
            f_in  <= '0;
            f_out <= '0;
        end else begin
            f_in  <= f_in  + 4'(s_valid && s_ready);
            f_out <= f_out + 4'(m_valid && m_ready);
        end
    wire [3:0] f_held = f_in - f_out;

    // Follow one item, chosen by the solver.
    (* anyconst *) logic [3:0] f_idx;
    logic [WIDTH-1:0] f_data;
    always_ff @(posedge clk) if (s_valid && s_ready && f_in == f_idx) f_data <= s_data;
    wire f_stored = 4'(f_idx - f_out) < f_held;

    always_ff @(posedge clk) if (f_past_valid) begin
        a_count: assert (f_held == 4'(m_valid) + 4'(!s_ready));
        a_spare: assert (s_ready || m_valid);          // the spare only fills behind m_data
        if (f_stored) begin
            if (f_idx == f_out) a_order: assert (m_data == f_data);
            else                a_later: assert (spare  == f_data);
        end
        if ($past(rst_n) && $past(m_valid) && !$past(m_ready)) begin
            a_hold_valid: assert (m_valid);
            a_hold_data:  assert (m_data == $past(m_data));
        end
        // Full throughput: no stall downstream, so none upstream.
        if ($past(rst_n) && $past(m_ready)) begin
            a_rate_ready: assert (s_ready);
            if ($past(s_valid)) a_rate_valid: assert (m_valid);
        end
    end

`ifdef PROVE_SKID_BUFFER
    always_comb if (!f_past_valid) assume (!rst_n);

    always_ff @(posedge clk) if (f_past_valid && $past(rst_n))
        c_recover: cover (m_valid && s_ready && !$past(s_ready) && f_out == 4'd3);
`endif
`endif
endmodule
