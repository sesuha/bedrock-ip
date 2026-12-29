// The demo register map (docs/demo-regs.md) behind an AXI4-Lite front end.
module bedrock_axil_demo (
    input  logic        clk,
    input  logic        rst_n,          // synchronous, active-low

    input  logic        s_axil_awvalid,
    output logic        s_axil_awready,
    input  logic [7:0]  s_axil_awaddr,
    input  logic [2:0]  s_axil_awprot,
    input  logic        s_axil_wvalid,
    output logic        s_axil_wready,
    input  logic [31:0] s_axil_wdata,
    input  logic [3:0]  s_axil_wstrb,
    output logic        s_axil_bvalid,
    input  logic        s_axil_bready,
    output logic [1:0]  s_axil_bresp,
    input  logic        s_axil_arvalid,
    output logic        s_axil_arready,
    input  logic [7:0]  s_axil_araddr,
    input  logic [2:0]  s_axil_arprot,
    output logic        s_axil_rvalid,
    input  logic        s_axil_rready,
    output logic [31:0] s_axil_rdata,
    output logic [1:0]  s_axil_rresp,

    output logic        ctrl_enable,
    output logic [1:0]  ctrl_mode,
    input  logic        status_busy,
    input  logic        irq_done_set,
    output logic        irq_done,
    input  logic        irq_error_set,
    output logic        irq_error,
    output logic [5:0]  led_value,
    output logic [31:0] scratch_value
);
    logic        wr_en, wr_err, rd_err;
    logic [7:2]  wr_addr, rd_addr;
    logic [31:0] wr_data, rd_data;
    logic [3:0]  wr_strb;

    bedrock_axil_slave #(.ADDR_W(8)) u_bus (
        .clk, .rst_n, .s_axil_awvalid, .s_axil_awready, .s_axil_awaddr, .s_axil_awprot,
        .s_axil_wvalid, .s_axil_wready, .s_axil_wdata, .s_axil_wstrb, .s_axil_bvalid, .s_axil_bready,
        .s_axil_bresp, .s_axil_arvalid, .s_axil_arready, .s_axil_araddr, .s_axil_arprot,
        .s_axil_rvalid, .s_axil_rready, .s_axil_rdata, .s_axil_rresp, .wr_en, .wr_addr, .wr_data,
        .wr_strb, .wr_err, .rd_addr, .rd_data, .rd_err
    );

    bedrock_demo_regs u_regs (
        .clk, .rst_n, .wr_en, .wr_addr, .wr_data, .wr_strb, .wr_err, .rd_addr, .rd_data, .rd_err,
        .ctrl_enable, .ctrl_mode, .status_busy, .irq_done_set, .irq_done, .irq_error_set, .irq_error,
        .led_value, .scratch_value
    );
endmodule
