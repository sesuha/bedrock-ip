// Transmitter wired to receiver: whatever goes in must come out, including
// back-to-back bytes. If both sides had the same wrong idea of the bit order
// this would still pass, so the cocotb tests also check each side against an
// independent model.
module uart_loop #(
    parameter int unsigned CLKS_PER_BIT = 4
) (
    input logic       clk,
    input logic       rst_n,
    input logic       s_valid,
    input logic [7:0] s_data
);
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;
    always_comb if (!f_past_valid) assume (!rst_n);
    always_ff @(posedge clk) if (f_past_valid) assume (rst_n);

    logic s_ready, line, rx_valid, rx_frame_err;
    logic [7:0] rx_data;
    bedrock_uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (.clk, .rst_n, .s_valid, .s_ready, .s_data, .tx(line));
    bedrock_uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (.clk, .rst_n, .rx(line), .rx_valid, .rx_data, .rx_frame_err);

    // At 4 clocks per bit the receiver's fixed delay is almost a whole bit, so
    // the next byte may start before this one is reported: remember two.
    logic [7:0] sent [0:1];
    logic [1:0] in_count = '0, out_count = '0;
    wire  [1:0] in_flight = in_count - out_count;
    always_ff @(posedge clk) if (f_past_valid) begin
        if (s_valid && s_ready) begin
            sent[in_count[0]] <= s_data;
            in_count          <= in_count + 1'b1;
        end
        if (rx_valid) begin
            out_count <= out_count + 1'b1;
            a_expected: assert (in_flight != '0);
            a_data:     assert (rx_data == sent[out_count[0]]);
            a_no_err:   assert (!rx_frame_err);
        end
        a_keeps_up: assert (in_flight <= 2'd2);
        c_two: cover (out_count == 2'd2);
    end
endmodule
