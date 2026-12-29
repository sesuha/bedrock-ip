// The demo register map (docs/demo-regs.md) behind an APB front end.
module bedrock_apb_demo (
    input  logic        clk,
    input  logic        rst_n,          // synchronous, active-low

    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [7:0]  paddr,
    input  logic [31:0] pwdata,
    input  logic [3:0]  pstrb,
    output logic        pready,
    output logic [31:0] prdata,
    output logic        pslverr,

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

    bedrock_apb_slave #(.ADDR_W(8)) u_bus (
        .clk, .rst_n, .psel, .penable, .pwrite, .paddr, .pwdata, .pstrb, .pready, .prdata, .pslverr,
        .wr_en, .wr_addr, .wr_data, .wr_strb, .wr_err, .rd_addr, .rd_data, .rd_err
    );

    bedrock_demo_regs u_regs (
        .clk, .rst_n, .wr_en, .wr_addr, .wr_data, .wr_strb, .wr_err, .rd_addr, .rd_data, .rd_err,
        .ctrl_enable, .ctrl_mode, .status_busy, .irq_done_set, .irq_done, .irq_error_set, .irq_error,
        .led_value, .scratch_value
    );
endmodule
