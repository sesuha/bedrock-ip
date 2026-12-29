// UART receiver: 8 data bits, no parity, 1 stop bit, least significant first.
//
// There is no shared clock. The falling edge of the start bit is the only
// timing reference: wait half a bit, check the line is still low, then sample
// every full bit from there. Each sample lands mid-bit, and clock mismatch has
// only ten bits to build up before the next start bit resets it.
//
// The output is a strobe, not a valid/ready stream, because a serial line
// can't be stalled. Put a FIFO behind it if the consumer may be busy.
module bedrock_uart_rx #(
    parameter int unsigned CLKS_PER_BIT = 234    // at least 4
) (
    input  logic       clk,
    // The synchronizer clears asynchronously and everything else synchronously,
    // which is fine because rst_n is released in step with clk.
    /* verilator lint_off SYNCASYNCNET */
    input  logic       rst_n,                    // synchronous, active-low
    /* verilator lint_on SYNCASYNCNET */
    input  logic       rx,                       // asynchronous; idles high
    output logic       rx_valid,                 // high for one cycle per frame
    output logic [7:0] rx_data,
    output logic       rx_frame_err              // with rx_valid: stop bit was low
);
    localparam int unsigned CW = $clog2(CLKS_PER_BIT);

    // The line resets to high, so leaving reset doesn't look like an edge.
    logic line, line_last;
`ifdef BUG_UART_RX_NO_SYNC
    assign line = rx;
`else
    bedrock_sync_2ff #(.RESET_VALUE(1'b1)) u_sync (
        .clk, .rst_n, .d(rx), .q(line)
`ifdef FORMAL
        , .f_stage1()
`endif
    );
`endif

    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t        state;
    logic [CW-1:0] clks_left;                    // until the next sample
    logic [2:0]    bits_left;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state        <= IDLE;
            line_last    <= 1'b1;
            clks_left    <= '0;
            bits_left    <= '0;
            rx_valid     <= 1'b0;
            rx_frame_err <= 1'b0;
        end else begin
            line_last    <= line;
            rx_valid     <= 1'b0;
            rx_frame_err <= 1'b0;
            if (state == IDLE) begin
                // An edge, not a level: a line held low is one bad frame, not many.
                if (line_last && !line) begin
                    state     <= START;
`ifdef BUG_UART_RX_EDGE_SAMPLE
                    clks_left <= '0;
`else
                    clks_left <= CW'(CLKS_PER_BIT / 2 - 1);
`endif
                end
            end else if (clks_left != '0) begin
                clks_left <= clks_left - 1'b1;
            end else begin
                clks_left <= CW'(CLKS_PER_BIT - 1);
                case (state)
                    START: begin
                        state     <= line ? IDLE : DATA;     // high again: a glitch
                        bits_left <= 3'd7;
                    end
                    DATA: begin
                        bits_left <= bits_left - 1'b1;
                        if (bits_left == '0) state <= STOP;
                    end
                    default: begin                           // STOP
                        // Leave mid-bit, ready for a start bit that comes early.
                        state        <= IDLE;
                        rx_valid     <= 1'b1;
                        rx_frame_err <= !line;
                    end
                endcase
            end
        end
    end

    // Least significant bit first, so each new bit enters at the top.
    always_ff @(posedge clk)
        if (state == DATA && clks_left == '0) rx_data <= {line, rx_data[7:1]};

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

    logic [15:0] f_since;                        // clocks since the start edge
    always_ff @(posedge clk) f_since <= (state == IDLE) ? '0 : f_since + 1'b1;

    always_ff @(posedge clk) if (f_past_valid) begin
        a_clks: assert (32'(clks_left) < CLKS_PER_BIT);
        // Every sample is taken when clks_left is 0, so these pin each one to
        // the middle of its bit, counted from the falling edge.
        if (state == START) a_mid_start: assert (32'(f_since) + 32'(clks_left) == CLKS_PER_BIT / 2 - 1);
        if (state == DATA)  a_mid_data:
            assert (32'(f_since) + 32'(clks_left) == CLKS_PER_BIT / 2 - 1 + CLKS_PER_BIT * (8 - 32'(bits_left)));
        if (state == STOP)  a_mid_stop:
            assert (32'(f_since) + 32'(clks_left) == CLKS_PER_BIT / 2 - 1 + CLKS_PER_BIT * 9);
        if (rx_valid) a_strobe: assert (!$past(rx_valid) && state == IDLE);
        if (rx_frame_err) a_err: assert (rx_valid);
    end

`ifdef PROVE_UART_RX
    always_comb if (!f_past_valid) assume (!rst_n);
    always_ff @(posedge clk) if (f_past_valid) begin
        c_good: cover (rx_valid && !rx_frame_err && rx_data == 8'hA5);
        c_bad:  cover (rx_valid && rx_frame_err);
    end
`endif
`endif
endmodule
