// bedrock_axil_slave checked against properties written by someone else:
// faxil_slave.v by Dan Gisselquist (ZipCPU), from
// https://github.com/ZipCPU/wb2axip, Apache-2.0. The Makefile fetches it from a
// pinned commit. The register core is replaced by free inputs.
module axil_faxil (
    input logic        clk, rst_n,
    input logic        awvalid, wvalid, bready, arvalid, rready,
    input logic [3:0]  awaddr, araddr, wstrb,
    input logic [2:0]  awprot, arprot,
    input logic [31:0] wdata, rd_data,
    input logic        wr_err, rd_err
);
    logic        awready, wready, bvalid, arready, rvalid;
    logic [1:0]  bresp, rresp;
    logic [31:0] rdata;
    bedrock_axil_slave #(.ADDR_W(4)) dut (
        .clk, .rst_n,
        .s_axil_awvalid(awvalid), .s_axil_awready(awready), .s_axil_awaddr(awaddr), .s_axil_awprot(awprot),
        .s_axil_wvalid(wvalid), .s_axil_wready(wready), .s_axil_wdata(wdata), .s_axil_wstrb(wstrb),
        .s_axil_bvalid(bvalid), .s_axil_bready(bready), .s_axil_bresp(bresp),
        .s_axil_arvalid(arvalid), .s_axil_arready(arready), .s_axil_araddr(araddr), .s_axil_arprot(arprot),
        .s_axil_rvalid(rvalid), .s_axil_rready(rready), .s_axil_rdata(rdata), .s_axil_rresp(rresp),
        .wr_en(), .wr_addr(), .wr_data(), .wr_strb(), .wr_err, .rd_addr(), .rd_data, .rd_err);

    // Our registers have no initial value: they rely on reset.
    faxil_slave #(.C_AXI_DATA_WIDTH(32), .C_AXI_ADDR_WIDTH(4), .F_LGDEPTH(4), .F_OPT_INITIAL(1'b0),
                  .F_AXI_MAXWAIT(4), .F_AXI_MAXRSTALL(4), .F_AXI_MAXDELAY(8)) props (
        .i_clk(clk), .i_axi_reset_n(rst_n),
        .i_axi_awvalid(awvalid), .i_axi_awready(awready), .i_axi_awaddr(awaddr), .i_axi_awprot(awprot),
        .i_axi_wvalid(wvalid), .i_axi_wready(wready), .i_axi_wdata(wdata), .i_axi_wstrb(wstrb),
        .i_axi_bvalid(bvalid), .i_axi_bready(bready), .i_axi_bresp(bresp),
        .i_axi_arvalid(arvalid), .i_axi_arready(arready), .i_axi_araddr(araddr), .i_axi_arprot(arprot),
        .i_axi_rvalid(rvalid), .i_axi_rready(rready), .i_axi_rdata(rdata), .i_axi_rresp(rresp),
        .f_axi_rd_outstanding(), .f_axi_wr_outstanding(), .f_axi_awr_outstanding());

    logic [2:0] writes = '0;
    always_ff @(posedge clk) if (rst_n && bvalid && bready) writes <= writes + 1'b1;
    always_ff @(posedge clk) c_writes: cover (rst_n && writes == 3'd3);
endmodule
