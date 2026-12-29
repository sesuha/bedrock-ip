// APB front end for a register core.
//
// Every transfer takes two cycles: setup (psel high, penable low), then access
// (penable high). The answer is registered during setup, so prdata and pslverr
// come straight from flip-flops and there are never wait states.
module bedrock_apb_slave #(
    parameter int unsigned ADDR_W = 5
) (
    input  logic              clk,
    input  logic              rst_n,          // synchronous, active-low

    input  logic              psel,
    input  logic              penable,
    input  logic              pwrite,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [ADDR_W-1:0] paddr,          // the two low bits are ignored
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [31:0]       pwdata,
    input  logic [3:0]        pstrb,
    output logic              pready,
    output logic [31:0]       prdata,
    output logic              pslverr,

    output logic              wr_en,          // register core port
    output logic [ADDR_W-1:2] wr_addr,
    output logic [31:0]       wr_data,
    output logic [3:0]        wr_strb,
    input  logic              wr_err,
    output logic [ADDR_W-1:2] rd_addr,
    input  logic [31:0]       rd_data,
    input  logic              rd_err
);
    wire setup = psel && !penable;

    assign pready  = 1'b1;
    assign wr_addr = paddr[ADDR_W-1:2];
    assign rd_addr = paddr[ADDR_W-1:2];
    assign wr_data = pwdata;
    assign wr_strb = pstrb;
`ifdef BUG_APB_WRITES_TWICE
    assign wr_en   = psel && pwrite;
`else
    assign wr_en   = psel && penable && pwrite;
`endif

    always_ff @(posedge clk) begin
        if (!rst_n)     pslverr <= 1'b0;
        else if (setup) pslverr <= pwrite ? wr_err : rd_err;
        else            pslverr <= 1'b0;
    end
    always_ff @(posedge clk) if (setup) prdata <= rd_data;
endmodule
