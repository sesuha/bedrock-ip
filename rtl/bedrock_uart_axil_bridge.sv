// Turns bytes from a UART into AXI4-Lite reads and writes.
//
//   write:  'W' addr d0 d1 d2 d3   ->  status
//   read:   'R' addr               ->  status d0 d1 d2 d3
//
// Data is least significant byte first. status is the AXI response: 0 is OKAY,
// 2 is SLVERR (no such register, or read-only). One command at a time: the host
// waits for the reply, and bytes that arrive before it is sent are dropped.
//
// If the rest of a command doesn't arrive within TIMEOUT_CLKS, or a byte comes
// in damaged, the command is abandoned. Without that, one lost byte would leave
// the two ends out of step forever.
module bedrock_uart_axil_bridge #(
    parameter int unsigned TIMEOUT_CLKS = 2_700_000     // 100 ms at 27 MHz
) (
    input  logic        clk,
    input  logic        rst_n,                          // synchronous, active-low

    input  logic        rx_valid,                       // from bedrock_uart_rx
    input  logic [7:0]  rx_data,
    input  logic        rx_frame_err,
    output logic        tx_valid,                       // to bedrock_uart_tx
    input  logic        tx_ready,
    output logic [7:0]  tx_data,

    output logic        m_axil_awvalid,
    input  logic        m_axil_awready,
    output logic [7:0]  m_axil_awaddr,
    output logic [2:0]  m_axil_awprot,
    output logic        m_axil_wvalid,
    input  logic        m_axil_wready,
    output logic [31:0] m_axil_wdata,
    output logic [3:0]  m_axil_wstrb,
    input  logic        m_axil_bvalid,
    output logic        m_axil_bready,
    input  logic [1:0]  m_axil_bresp,
    output logic        m_axil_arvalid,
    input  logic        m_axil_arready,
    output logic [7:0]  m_axil_araddr,
    output logic [2:0]  m_axil_arprot,
    input  logic        m_axil_rvalid,
    output logic        m_axil_rready,
    input  logic [31:0] m_axil_rdata,
    input  logic [1:0]  m_axil_rresp
);
    localparam logic [7:0] CMD_WRITE = 8'h57, CMD_READ = 8'h52;     // 'W', 'R'
    localparam int unsigned TW = $clog2(TIMEOUT_CLKS + 1);

    typedef enum logic [2:0] {IDLE, ADDR, DATA, BUS, REPLY} state_t;
    state_t        state;
    logic          is_write;
    logic [1:0]    count;                               // data bytes received
    logic [7:0]    addr;
    logic [TW-1:0] waited;                              // since the last byte
    logic [39:0]   reply;
    logic [2:0]    reply_left;

    wire good   = rx_valid && !rx_frame_err;
    wire mid_command = state == ADDR || state == DATA;       // between its first and last byte
`ifdef BUG_BRIDGE_NO_TIMEOUT
    wire abandon = rx_valid && rx_frame_err;
`else
    wire abandon = (rx_valid && rx_frame_err) || (!rx_valid && waited == TW'(TIMEOUT_CLKS));
`endif

    assign m_axil_awaddr = addr;
    assign m_axil_araddr = addr;
    assign m_axil_awprot = 3'b000;
    assign m_axil_arprot = 3'b000;
    assign m_axil_wstrb  = 4'hF;
    assign m_axil_bready = state == BUS && is_write;
    assign m_axil_rready = state == BUS && !is_write;
    assign tx_valid      = state == REPLY;
    assign tx_data       = reply[7:0];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state          <= IDLE;
            is_write       <= 1'b0;
            count          <= '0;
            waited         <= '0;
            reply_left     <= '0;
            m_axil_awvalid <= 1'b0;
            m_axil_wvalid  <= 1'b0;
            m_axil_arvalid <= 1'b0;
        end else begin
            waited <= (mid_command && !rx_valid) ? waited + 1'b1 : '0;
            // Each channel finishes on its own; the slave may take W before AW.
            if (m_axil_awready) m_axil_awvalid <= 1'b0;
            if (m_axil_wready)  m_axil_wvalid  <= 1'b0;
            if (m_axil_arready) m_axil_arvalid <= 1'b0;

            case (state)
                IDLE: if (good && (rx_data == CMD_WRITE || rx_data == CMD_READ)) begin
                    is_write <= rx_data == CMD_WRITE;
                    state    <= ADDR;
                end
                ADDR: if (good) begin
                    count <= '0;
                    if (is_write) state <= DATA;
                    else begin
                        m_axil_arvalid <= 1'b1;
                        state          <= BUS;
                    end
                end
                DATA: if (good) begin
                    count <= count + 1'b1;
                    if (count == 2'd3) begin
                        m_axil_awvalid <= 1'b1;
                        m_axil_wvalid  <= 1'b1;
                        state          <= BUS;
                    end
                end
                BUS: if (m_axil_bvalid && m_axil_bready) begin
                    reply_left <= 3'd1;
                    state      <= REPLY;
                end else if (m_axil_rvalid && m_axil_rready) begin
                    reply_left <= 3'd5;
                    state      <= REPLY;
                end
                default: if (tx_ready) begin            // REPLY
                    reply_left <= reply_left - 1'b1;
                    if (reply_left == 3'd1) state <= IDLE;
                end
            endcase
            if (mid_command && abandon) state <= IDLE;
        end
    end

    always_ff @(posedge clk) begin
        if (state == ADDR && good) addr <= rx_data;
        if (state == DATA && good) m_axil_wdata <= {rx_data, m_axil_wdata[31:8]};
        if (state == BUS)
            reply <= is_write ? {32'b0, 6'b0, m_axil_bresp} : {m_axil_rdata, 6'b0, m_axil_rresp};
        else if (tx_valid && tx_ready) reply <= reply >> 8;
    end

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

`ifdef PROVE_UART_AXIL_BRIDGE
    always_comb if (!f_past_valid) assume (!rst_n);
    // A legal slave answers only what it has accepted.
    always_comb begin
        if (m_axil_awvalid || m_axil_wvalid) assume (!m_axil_bvalid);
        if (m_axil_arvalid)                  assume (!m_axil_rvalid);
    end

    // Keep the bytes of the current command independently.
    logic [47:0] f_bytes;
    logic [2:0]  f_count;
    wire f_listening = state == IDLE || mid_command;
    always_ff @(posedge clk)
        if (!rst_n) f_count <= '0;
        else if (good && f_listening) begin
            f_bytes <= {f_bytes[39:0], rx_data};
            f_count <= (state == IDLE) ? 3'd1 : f_count + 1'b1;
        end

    always_ff @(posedge clk) if (f_past_valid && $past(rst_n)) begin
        // What goes on the bus is what the host sent.
        if (state == ADDR) a_cmd: assert (f_count == 3'd1 && f_bytes[7:0] == (is_write ? CMD_WRITE : CMD_READ));
        if (state == DATA) begin
            a_data_count: assert (is_write && f_count == 3'd2 + 3'(count));
            a_data_addr:  assert (addr == f_bytes[8*count +: 8]);
            if (count >= 2'd1) a_d1: assert (m_axil_wdata[31:24] == f_bytes[7:0]);
            if (count >= 2'd2) a_d2: assert (m_axil_wdata[23:16] == f_bytes[15:8]);
            if (count == 2'd3) a_d3: assert (m_axil_wdata[15:8]  == f_bytes[23:16]);
        end
        if (state == BUS && is_write) a_write:
            assert ({addr, m_axil_wdata[7:0], m_axil_wdata[15:8], m_axil_wdata[23:16], m_axil_wdata[31:24]} == f_bytes[39:0]);
        if (state == BUS && !is_write) a_read: assert (addr == f_bytes[7:0]);

        // Requests only while on the bus, of the right kind, and held until taken.
        if (m_axil_awvalid || m_axil_wvalid) a_aw_state: assert (state == BUS && is_write);
        if (m_axil_arvalid)                  a_ar_state: assert (state == BUS && !is_write);
        if ($past(m_axil_awvalid && !m_axil_awready)) a_aw_hold: assert (m_axil_awvalid && $stable(m_axil_awaddr));
        if ($past(m_axil_wvalid  && !m_axil_wready))  a_w_hold:  assert (m_axil_wvalid  && $stable(m_axil_wdata));
        if ($past(m_axil_arvalid && !m_axil_arready)) a_ar_hold: assert (m_axil_arvalid && $stable(m_axil_araddr));
        if ($past(tx_valid && !tx_ready))             a_tx_hold: assert (tx_valid && $stable(tx_data));

        // Never stuck in the middle of a command.
        a_timeout:    assert (32'(f_quiet) <= TIMEOUT_CLKS + 1);
        a_waited:     assert (!mid_command || f_quiet == {1'b0, waited});
        if (state == REPLY) a_reply_left: assert (reply_left >= 3'd1 && reply_left <= 3'd5);

        c_write: cover (tx_valid && is_write && m_axil_wdata == 32'h1234_5678);
        c_read:  cover (tx_valid && !is_write && reply_left == 3'd1);
    end
    // Clocks spent mid_command a command without hearing a byte.
    logic [TW:0] f_quiet;
    always_ff @(posedge clk) f_quiet <= (rst_n && mid_command && !rx_valid) ? f_quiet + 1'b1 : '0;
`endif
`endif
endmodule
