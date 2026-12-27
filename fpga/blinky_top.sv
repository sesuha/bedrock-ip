// Six-LED chaser for the Tang Nano 20K. LEDs are active-low.
module blinky_top (
    input  logic       clk,    // 27 MHz
    output logic [5:0] led
);
    /* verilator lint_off PROCASSINIT */        // the FPGA loads this initial value
    logic [3:0] por = '0;                       // power-on reset: 15 clocks
    /* verilator lint_on PROCASSINIT */
    wire        rst_n = &por;
    always_ff @(posedge clk) if (!rst_n) por <= por + 1'b1;

    logic       tick;
    logic [2:0] pos;
    /* verilator lint_off PINCONNECTEMPTY */
    bedrock_counter #(.WIDTH(23), .MAX(6_749_999)) u_div (   // 4 Hz
        .clk, .rst_n, .en(1'b1), .count(), .wrap(tick));
    bedrock_counter #(.WIDTH(3), .MAX(5)) u_pos (
        .clk, .rst_n, .en(tick), .count(pos), .wrap());
    /* verilator lint_on PINCONNECTEMPTY */

    assign led = ~(6'b1 << pos);
endmodule
