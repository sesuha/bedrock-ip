// AXI4-Lite front end for a register core.
//
// AXI4-Lite is five valid/ready handshakes plus rules about which may wait for
// which. A skid buffer on each input channel registers its ready, so there is
// no combinational path from any AXI input to any AXI output, which AXI
// forbids. It also lets address and data arrive in either order, and moves one
// transfer per cycle.
module bedrock_axil_slave #(
    parameter int unsigned ADDR_W = 5
) (
    input  logic              clk,
    input  logic              rst_n,          // synchronous, active-low

    input  logic              s_axil_awvalid,
    output logic              s_axil_awready,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [ADDR_W-1:0] s_axil_awaddr,  // the two low bits are ignored
    input  logic [2:0]        s_axil_awprot,  // ignored
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic              s_axil_wvalid,
    output logic              s_axil_wready,
    input  logic [31:0]       s_axil_wdata,
    input  logic [3:0]        s_axil_wstrb,
    output logic              s_axil_bvalid,
    input  logic              s_axil_bready,
    output logic [1:0]        s_axil_bresp,

    input  logic              s_axil_arvalid,
    output logic              s_axil_arready,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [ADDR_W-1:0] s_axil_araddr,  // the two low bits are ignored
    input  logic [2:0]        s_axil_arprot,  // ignored
    /* verilator lint_on UNUSEDSIGNAL */
    output logic              s_axil_rvalid,
    input  logic              s_axil_rready,
    output logic [31:0]       s_axil_rdata,
    output logic [1:0]        s_axil_rresp,

    output logic              wr_en,          // register core port
    output logic [ADDR_W-1:2] wr_addr,
    output logic [31:0]       wr_data,
    output logic [3:0]        wr_strb,
    input  logic              wr_err,
    output logic [ADDR_W-1:2] rd_addr,
    input  logic [31:0]       rd_data,
    input  logic              rd_err
);
    localparam logic [1:0] OKAY = 2'b00, SLVERR = 2'b10;

    logic       aw_valid, w_valid, ar_valid;
    logic [3:0] w_strb;

    // ---- write: needs an address, data and room for the response ---------
    wire write = aw_valid && w_valid && (!s_axil_bvalid || s_axil_bready);
    assign wr_en = write;
`ifdef BUG_AXIL_WSTRB_IGNORED
    assign wr_strb = w_strb | 4'hF;
`else
    assign wr_strb = w_strb;
`endif

`ifdef BUG_AXIL_COMB_READY
    // Follows every handshake rule and passes every property, but ready
    // depends on valid through logic alone.
    assign aw_valid = s_axil_awvalid;
    assign wr_addr  = s_axil_awaddr[ADDR_W-1:2];
    assign w_valid  = s_axil_wvalid;
    assign {w_strb, wr_data} = {s_axil_wstrb, s_axil_wdata};
    assign s_axil_awready = write;
    assign s_axil_wready  = write;
`else
    bedrock_skid_buffer #(.WIDTH(ADDR_W-2)) u_aw (
        .clk, .rst_n,
        .s_valid(s_axil_awvalid), .s_ready(s_axil_awready), .s_data(s_axil_awaddr[ADDR_W-1:2]),
        .m_valid(aw_valid), .m_ready(write), .m_data(wr_addr)
`ifdef FORMAL
        , .f_spare(f_aw_spare)
`endif
    );
    bedrock_skid_buffer #(.WIDTH(36)) u_w (
        .clk, .rst_n,
        .s_valid(s_axil_wvalid), .s_ready(s_axil_wready), .s_data({s_axil_wstrb, s_axil_wdata}),
        .m_valid(w_valid), .m_ready(write), .m_data({w_strb, wr_data})
`ifdef FORMAL
        , .f_spare(f_w_spare)
`endif
    );
`endif

    always_ff @(posedge clk) begin
        if (!rst_n)             s_axil_bvalid <= 1'b0;
        else if (write)         s_axil_bvalid <= 1'b1;
`ifdef BUG_AXIL_BVALID_DROPS
        else                    s_axil_bvalid <= 1'b0;
`else
        else if (s_axil_bready) s_axil_bvalid <= 1'b0;
`endif
    end
    always_ff @(posedge clk) if (write) s_axil_bresp <= wr_err ? SLVERR : OKAY;

    // ---- read ------------------------------------------------------------
    wire read = ar_valid && (!s_axil_rvalid || s_axil_rready);

    bedrock_skid_buffer #(.WIDTH(ADDR_W-2)) u_ar (
        .clk, .rst_n,
        .s_valid(s_axil_arvalid), .s_ready(s_axil_arready), .s_data(s_axil_araddr[ADDR_W-1:2]),
        .m_valid(ar_valid), .m_ready(read), .m_data(rd_addr)
`ifdef FORMAL
        , .f_spare(f_ar_spare)
`endif
    );

    always_ff @(posedge clk) begin
        if (!rst_n)             s_axil_rvalid <= 1'b0;
        else if (read)          s_axil_rvalid <= 1'b1;
        else if (s_axil_rready) s_axil_rvalid <= 1'b0;
    end
`ifdef BUG_AXIL_RDATA_MOVES
    always_ff @(posedge clk) if (ar_valid) begin
`else
    always_ff @(posedge clk) if (read) begin
`endif
        s_axil_rdata <= rd_data;
        s_axil_rresp <= rd_err ? SLVERR : OKAY;
    end

`ifdef FORMAL
    logic [ADDR_W-3:0] f_aw_spare, f_ar_spare;
    logic [35:0]       f_w_spare;
`ifdef PROVE_AXIL_SLAVE
    // Nothing is assumed about the master beyond starting in reset, and the
    // register core is replaced by free inputs, so this holds for any core.
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;
    always_comb if (!f_past_valid) assume (!rst_n);

    // Number the transactions on each channel.
    logic [3:0] f_aw, f_w, f_wr, f_b, f_ar, f_rd, f_r;
    always_ff @(posedge clk)
        if (!rst_n) {f_aw, f_w, f_wr, f_b, f_ar, f_rd, f_r} <= '0;
        else begin
            f_aw <= f_aw + 4'(s_axil_awvalid && s_axil_awready);
            f_w  <= f_w  + 4'(s_axil_wvalid  && s_axil_wready);
            f_wr <= f_wr + 4'(write);
            f_b  <= f_b  + 4'(s_axil_bvalid  && s_axil_bready);
            f_ar <= f_ar + 4'(s_axil_arvalid && s_axil_arready);
            f_rd <= f_rd + 4'(read);
            f_r  <= f_r  + 4'(s_axil_rvalid  && s_axil_rready);
        end

    // Follow the n-th write and the n-th read, chosen by the solver.
    (* anyconst *) logic [3:0] f_n;
    logic [ADDR_W-3:0] f_awaddr, f_araddr;
    logic [35:0]       f_wbeat;
    logic [31:0]       f_rdata;
    logic              f_werr, f_rerr;
    always_ff @(posedge clk) begin
        if (s_axil_awvalid && s_axil_awready && f_aw == f_n) f_awaddr <= s_axil_awaddr[ADDR_W-1:2];
        if (s_axil_wvalid  && s_axil_wready  && f_w  == f_n) f_wbeat  <= {s_axil_wstrb, s_axil_wdata};
        if (s_axil_arvalid && s_axil_arready && f_ar == f_n) f_araddr <= s_axil_araddr[ADDR_W-1:2];
        if (write && f_wr == f_n) f_werr <= wr_err;
        if (read  && f_rd == f_n) {f_rerr, f_rdata} <= {rd_err, rd_data};
    end
    wire [3:0] f_wpos = f_n - f_wr;     // writes to go before the n-th
    wire [3:0] f_rpos = f_n - f_rd;

    always_ff @(posedge clk) if (f_past_valid) begin
        // Every response has a cause: nothing is answered before both the
        // address and the data have been accepted.
        a_aw_count: assert (4'(f_aw - f_wr) == 4'(aw_valid) + 4'(!s_axil_awready));
        a_w_count:  assert (4'(f_w  - f_wr) == 4'(w_valid)  + 4'(!s_axil_wready));
        a_b_count:  assert (4'(f_wr - f_b)  == 4'(s_axil_bvalid));
        a_ar_count: assert (4'(f_ar - f_rd) == 4'(ar_valid) + 4'(!s_axil_arready));
        a_r_count:  assert (4'(f_rd - f_r)  == 4'(s_axil_rvalid));

        // The n-th address and data are waiting in the skid buffers...
        if (f_wpos < 4'(f_aw - f_wr)) a_aw_held: assert ((f_wpos == '0 ? wr_addr : f_aw_spare) == f_awaddr);
        if (f_wpos < 4'(f_w  - f_wr)) a_w_held:  assert ((f_wpos == '0 ? {w_strb, wr_data} : f_w_spare) == f_wbeat);
        if (f_rpos < 4'(f_ar - f_rd)) a_ar_held: assert ((f_rpos == '0 ? rd_addr : f_ar_spare) == f_araddr);
        // ...so the n-th write to the core is the n-th address with the n-th
        // data, and each response carries what the core said about it.
        if (write && f_wr == f_n) a_write: assert ({wr_addr, wr_strb, wr_data} == {f_awaddr, f_wbeat});
        if (read  && f_rd == f_n) a_read:  assert (rd_addr == f_araddr);
        if (s_axil_bvalid && f_b == f_n) a_bresp: assert (s_axil_bresp == (f_werr ? SLVERR : OKAY));
        if (s_axil_rvalid && f_r == f_n)
            a_rdata: assert ({s_axil_rresp, s_axil_rdata} == {f_rerr ? SLVERR : OKAY, f_rdata});

        // A stalled response stays put.
        if ($past(rst_n) && $past(s_axil_bvalid) && !$past(s_axil_bready))
            a_b_stable: assert (s_axil_bvalid && s_axil_bresp == $past(s_axil_bresp));
        if ($past(rst_n) && $past(s_axil_rvalid) && !$past(s_axil_rready))
            a_r_stable: assert (s_axil_rvalid && {s_axil_rresp, s_axil_rdata} == $past({s_axil_rresp, s_axil_rdata}));
        if (!$past(rst_n)) a_reset: assert (!s_axil_bvalid && !s_axil_rvalid);

        c_data_first:  cover (f_w == 4'd2 && f_aw == 4'd0);
        c_four_writes: cover (f_b == 4'd4);
        c_read_stall:  cover (f_r == 4'd2 && f_b == 4'd2 && $past(s_axil_rvalid && !s_axil_rready, 2));
    end
`endif
`endif
endmodule
