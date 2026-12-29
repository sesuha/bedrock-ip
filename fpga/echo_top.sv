// UART echo for the Tang Nano 20K: every byte received is sent back.
module echo_top #(
    parameter int unsigned CLKS_PER_BIT = 234    // 27 MHz / 115,200
) (
    input  logic       clk,                      // 27 MHz
    input  logic       uart_rx,
    output logic       uart_tx,
    output logic [5:0] led                       // active-low: bytes waiting
);
    /* verilator lint_off PROCASSINIT */         // the FPGA loads this initial value
    /* verilator lint_off SYNCASYNCNET */        // released in step with clk
    logic [3:0] por = '0;                        // power-on reset: 15 clocks
    wire        rst_n = &por;
    /* verilator lint_on SYNCASYNCNET */
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge clk) if (!rst_n) por <= por + 1'b1;

    logic       rx_valid, rx_frame_err, tx_valid, tx_ready;
    logic [7:0] rx_data, tx_data;
    logic [4:0] level;

    bedrock_uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk, .rst_n, .rx(uart_rx), .rx_valid, .rx_data, .rx_frame_err);

    // Damaged bytes are dropped. The FIFO can't overflow in normal use, because
    // bytes leave at the rate they arrive.
    /* verilator lint_off PINCONNECTEMPTY */
    bedrock_sync_fifo #(.WIDTH(8), .DEPTH(16)) u_fifo (
        .clk, .rst_n, .s_valid(rx_valid && !rx_frame_err), .s_ready(), .s_data(rx_data),
        .m_valid(tx_valid), .m_ready(tx_ready), .m_data(tx_data), .level);
    /* verilator lint_on PINCONNECTEMPTY */

    bedrock_uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk, .rst_n, .s_valid(tx_valid), .s_ready(tx_ready), .s_data(tx_data), .tx(uart_tx));

    assign led = ~{1'b0, level};
endmodule
