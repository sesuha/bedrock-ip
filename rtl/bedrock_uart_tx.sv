// UART transmitter: 8 data bits, no parity, 1 stop bit, least significant
// bit first.
//
// At 27 MHz, 115,200 baud is 234.375 clocks per bit. Using 234 makes the
// transmitter 0.16% fast, which any receiver tolerates.
module bedrock_uart_tx #(
    parameter int unsigned CLKS_PER_BIT = 234    // at least 4
) (
    input  logic       clk,
    input  logic       rst_n,                    // synchronous, active-low
    input  logic       s_valid,
    output logic       s_ready,                  // high while idle
    input  logic [7:0] s_data,
    output logic       tx                        // registered; idles high
);
    localparam int unsigned CW = $clog2(CLKS_PER_BIT);

    // The whole frame sits in one shift register. Ones shift in behind it, so
    // the line returns to idle by itself.
    logic [9:0]    shift;
    logic [3:0]    bits_left;                    // 0 when idle
    logic [CW-1:0] clks_left;                    // in the current bit, minus one

    assign tx      = shift[0];
    assign s_ready = bits_left == '0;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            shift     <= '1;
            bits_left <= '0;
            clks_left <= '0;
        end else if (s_ready) begin
            if (s_valid) begin
`ifdef BUG_UART_TX_MSB_FIRST
                shift     <= {1'b1, s_data[0], s_data[1], s_data[2], s_data[3],
                              s_data[4], s_data[5], s_data[6], s_data[7], 1'b0};
`else
                shift     <= {1'b1, s_data, 1'b0};   // stop, data, start
`endif
                bits_left <= 4'd10;
                clks_left <= CW'(CLKS_PER_BIT - 1);
            end
        end else if (clks_left != '0) begin
            clks_left <= clks_left - 1'b1;
        end else begin
            shift     <= {1'b1, shift[9:1]};
            bits_left <= bits_left - 1'b1;
            clks_left <= CW'(CLKS_PER_BIT - 1);
        end
    end

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

    // The frame that should be on the line, and how long it has been there.
    logic [9:0] f_frame;
    logic [3:0] f_bit;
    logic [7:0] f_clk;
    always_ff @(posedge clk)
        if (!rst_n || (s_valid && s_ready)) begin
            f_frame <= {1'b1, s_data, 1'b0};
            f_bit   <= '0;
            f_clk   <= '0;
        end else if (!s_ready) begin
            if (32'(f_clk) == CLKS_PER_BIT - 1) begin
                f_clk <= '0;
                f_bit <= f_bit + 1'b1;
            end else f_clk <= f_clk + 1'b1;
        end

    always_ff @(posedge clk) if (f_past_valid) begin
        if (s_ready) a_idle_high: assert (tx);
        else begin
            a_line:   assert (tx == f_frame[f_bit]);
            a_bits:   assert (f_bit + bits_left == 4'd10);
            a_clks:   assert (32'(f_clk) + 32'(clks_left) == CLKS_PER_BIT - 1);
        end
        // What has yet to be sent, with ones behind it.
        a_shift: assert (shift == ((s_ready ? 10'h3FF : (f_frame >> f_bit)) | ~(10'h3FF >> (s_ready ? 4'd10 : f_bit))));
    end

`ifdef PROVE_UART_TX
    always_comb if (!f_past_valid) assume (!rst_n);
    always_ff @(posedge clk) if (f_past_valid)
        c_byte: cover (f_bit == 4'd10 && f_frame == 10'b1_1010_0101_0);
`endif
`endif
endmodule
