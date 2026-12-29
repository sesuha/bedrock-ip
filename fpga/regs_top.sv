// Registers over USB for the Tang Nano 20K:
//   Python -> UART -> bridge -> AXI4-Lite -> registers -> LEDs
// Drive it with fpga/host/regs_demo.py.
module regs_top #(
    parameter int unsigned CLKS_PER_BIT = 234,           // 27 MHz / 115,200
    parameter int unsigned TIMEOUT_CLKS = 2_700_000      // 100 ms
) (
    input  logic       clk,                              // 27 MHz
    input  logic       button,                           // STATUS.busy; press sets IRQ.done
    input  logic       uart_rx,
    output logic       uart_tx,
    output logic [5:0] led                               // active-low
);
    /* verilator lint_off PROCASSINIT */                 // the FPGA loads this initial value
    /* verilator lint_off SYNCASYNCNET */                // released in step with clk
    logic [3:0] por = '0;                                // power-on reset: 15 clocks
    wire        rst_n = &por;
    /* verilator lint_on SYNCASYNCNET */
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge clk) if (!rst_n) por <= por + 1'b1;

    logic pressed, pressed_last;
    bedrock_sync_2ff u_button (.clk, .rst_n, .d(button), .q(pressed));
    always_ff @(posedge clk) pressed_last <= rst_n && pressed;

    logic       rx_valid, rx_frame_err, tx_valid, tx_ready;
    logic [7:0] rx_data, tx_data;
    bedrock_uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk, .rst_n, .rx(uart_rx), .rx_valid, .rx_data, .rx_frame_err);
    bedrock_uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk, .rst_n, .s_valid(tx_valid), .s_ready(tx_ready), .s_data(tx_data), .tx(uart_tx));

    logic        awvalid, awready, wvalid, wready, bvalid, bready, arvalid, arready, rvalid, rready;
    logic [7:0]  awaddr, araddr;
    logic [2:0]  awprot, arprot;
    logic [31:0] wdata, rdata;
    logic [3:0]  wstrb;
    logic [1:0]  bresp, rresp;
    bedrock_uart_axil_bridge #(.TIMEOUT_CLKS(TIMEOUT_CLKS)) u_bridge (
        .clk, .rst_n, .rx_valid, .rx_data, .rx_frame_err, .tx_valid, .tx_ready, .tx_data,
        .m_axil_awvalid(awvalid), .m_axil_awready(awready), .m_axil_awaddr(awaddr), .m_axil_awprot(awprot),
        .m_axil_wvalid(wvalid), .m_axil_wready(wready), .m_axil_wdata(wdata), .m_axil_wstrb(wstrb),
        .m_axil_bvalid(bvalid), .m_axil_bready(bready), .m_axil_bresp(bresp),
        .m_axil_arvalid(arvalid), .m_axil_arready(arready), .m_axil_araddr(araddr), .m_axil_arprot(arprot),
        .m_axil_rvalid(rvalid), .m_axil_rready(rready), .m_axil_rdata(rdata), .m_axil_rresp(rresp));

    logic       ctrl_enable;
    logic [1:0] ctrl_mode;
    logic [5:0] led_value;
    /* verilator lint_off PINCONNECTEMPTY */
    bedrock_axil_demo u_regs (
        .clk, .rst_n,
        .s_axil_awvalid(awvalid), .s_axil_awready(awready), .s_axil_awaddr(awaddr), .s_axil_awprot(awprot),
        .s_axil_wvalid(wvalid), .s_axil_wready(wready), .s_axil_wdata(wdata), .s_axil_wstrb(wstrb),
        .s_axil_bvalid(bvalid), .s_axil_bready(bready), .s_axil_bresp(bresp),
        .s_axil_arvalid(arvalid), .s_axil_arready(arready), .s_axil_araddr(araddr), .s_axil_arprot(arprot),
        .s_axil_rvalid(rvalid), .s_axil_rready(rready), .s_axil_rdata(rdata), .s_axil_rresp(rresp),
        .ctrl_enable, .ctrl_mode, .status_busy(pressed),
        .irq_done_set(pressed && !pressed_last), .irq_done(),
        .irq_error_set(rx_valid && rx_frame_err), .irq_error(),
        .led_value, .scratch_value());
    /* verilator lint_on PINCONNECTEMPTY */

    // CTRL.enable replaces LED.value with a running counter; CTRL.mode picks
    // how fast, in steps of four.
    logic [27:0] count;
    always_ff @(posedge clk) count <= rst_n ? count + 1'b1 : '0;
    logic [5:0] running;
    always_comb case (ctrl_mode)
        2'd0:    running = count[27:22];
        2'd1:    running = count[25:20];
        2'd2:    running = count[23:18];
        default: running = count[21:16];
    endcase
    always_ff @(posedge clk) led <= ~(ctrl_enable ? running : led_value);
endmodule
