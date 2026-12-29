// APB front end with a small memory as its register core, driven by any legal
// APB master: a read returns the last value written, for every address and
// every combination of byte strobes.
module apb_props (
    input logic        clk,
    input logic        rst_n,
    input logic        psel, penable, pwrite,
    input logic [3:0]  paddr,
    input logic [31:0] pwdata,
    input logic [3:0]  pstrb
);
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;
    always_comb if (!f_past_valid) assume (!rst_n);

    // The master's side of the protocol: setup, then access with nothing changed.
    always_ff @(posedge clk) begin
        if (!f_past_valid || !$past(rst_n)) assume (!psel && !penable);
        else begin
            assume (penable == ($past(psel) && !$past(penable)));
            if (penable) assume (psel && $stable({pwrite, paddr, pwdata, pstrb}));
        end
    end

    logic        pready, pslverr, wr_en;
    logic [31:0] prdata, wr_data;
    logic [3:2]  wr_addr, rd_addr;
    logic [3:0]  wr_strb;
    logic [31:0] mem [0:3];
    wire         wr_err = wr_addr == 2'd3;          // word 3 doesn't exist
    wire         rd_err = rd_addr == 2'd3;
    bedrock_apb_slave #(.ADDR_W(4)) dut (
        .clk, .rst_n, .psel, .penable, .pwrite, .paddr, .pwdata, .pstrb, .pready, .prdata, .pslverr,
        .wr_en, .wr_addr, .wr_data, .wr_strb, .wr_err, .rd_addr, .rd_data(mem[rd_addr]), .rd_err);
    always_ff @(posedge clk)
        for (int i = 0; i < 4; i++)
            if (rst_n && wr_en && wr_strb[i]) mem[wr_addr][8*i +: 8] <= wr_data[8*i +: 8];

    // Watch one byte, chosen by the solver, from the bus side only.
    (* anyconst *) logic [3:0] f_addr;
    logic [7:0] f_byte;
    logic       f_known = 1'b0;
    wire        f_hit = psel && penable && pready && paddr[3:2] == f_addr[3:2];
    always_ff @(posedge clk) if (f_past_valid && rst_n && f_hit && pwrite && pstrb[f_addr[1:0]]) begin
        f_byte  <= pwdata[8*f_addr[1:0] +: 8];
        f_known <= 1'b1;
    end

    logic [3:0] f_transfers = '0, f_writes = '0;
    always_ff @(posedge clk) begin
        if (rst_n && psel && penable && pready && pwrite) f_transfers <= f_transfers + 1'b1;
        if (rst_n && wr_en)                               f_writes    <= f_writes + 1'b1;
    end

    always_ff @(posedge clk) a_write_once: assert (f_transfers == f_writes);
    always_ff @(posedge clk) if (f_known) a_mem: assert (mem[f_addr[3:2]][8*f_addr[1:0] +: 8] == f_byte);
    always_ff @(posedge clk) if (f_past_valid && $past(rst_n)) begin
        if (psel && penable) begin
            a_error: assert (pslverr == (paddr[3:2] == 2'd3));
            if (!pwrite) a_held: assert (prdata == mem[paddr[3:2]]);
        end
        if (f_hit && !pwrite && f_known) a_read: assert (prdata[8*f_addr[1:0] +: 8] == f_byte);
        c_read_back: cover (f_hit && !pwrite && f_known && f_byte == 8'hA5);
    end
endmodule
