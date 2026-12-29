// SPI master, 8 bits per word, most significant bit first, all four modes.
//
// Data changes on one SCK edge and is sampled on the other. cpha picks which
// comes first; cpol only flips the idle level. So there is one shift engine:
// 16 half periods per word, each ending in an SCK edge that either shifts or
// samples.
//
// SCK is a registered output, never a clock inside the design. miso is sampled
// just before the sampling edge leaves, so the slave has half a period, minus
// the round trip through the pins, to answer.
module bedrock_spi_master #(
    parameter int unsigned CLKS_PER_HALF = 4     // clocks per half SCK period
) (
    input  logic       clk,
    input  logic       rst_n,                    // synchronous, active-low
    // Change the mode only while cs_n and s_ready are high and s_valid is low.
    // Changing cpol together with a new word would move SCK as cs_n falls.
    input  logic       cpol,
    input  logic       cpha,

    input  logic       s_valid,
    output logic       s_ready,
    input  logic [7:0] s_data,
    input  logic       s_last,                   // release cs_n after this word

    output logic       rx_valid,                 // high for one cycle per word
    output logic [7:0] rx_data,

    output logic       sck,
    output logic       cs_n,
    output logic       mosi,
    input  logic       miso
);
    localparam int unsigned CW = (CLKS_PER_HALF > 1) ? $clog2(CLKS_PER_HALF) : 1;
    localparam logic [CW-1:0] HALF = CW'(CLKS_PER_HALF - 1);

    // READY:  waiting for a word (cs_n stays low between words of a burst)
    // SHIFT:  16 half periods, each ending in an SCK edge
    // FINISH: half a period of quiet after the last edge
    // GAP:    half a period with cs_n high before the next burst
    typedef enum logic [1:0] {READY, SHIFT, FINISH, GAP} state_t;
    state_t        state;
    logic [CW-1:0] clks_left;
    logic [3:0]    edges;                        // SCK edges done in this word
    logic [7:0]    shift_out;                    // next bit to send on top
    logic          last;

    assign s_ready = state == READY;

    // Even edges lead, odd edges trail. Mode decides which one samples.
    wire tick   = clks_left == '0;
    wire edge_  = state == SHIFT && tick;
`ifdef BUG_SPI_CPHA_IGNORED
    wire sample = edge_ && !edges[0];
`else
    wire sample = edge_ && edges[0] == cpha;
`endif
    wire shift  = edge_ && !sample;

    always_ff @(posedge clk) begin
        rx_valid <= 1'b0;
        if (!rst_n) begin
            state     <= READY;
            clks_left <= '0;
            edges     <= '0;
            last      <= 1'b0;
            sck       <= cpol;
            cs_n      <= 1'b1;
            mosi      <= 1'b0;
            shift_out <= '0;
        end else begin
            clks_left <= tick ? HALF : clks_left - 1'b1;
            case (state)
                READY: begin
                    if (cs_n) sck <= cpol;
                    clks_left <= HALF;
                    if (s_valid) begin
                        state <= SHIFT;
                        edges <= '0;
                        cs_n  <= 1'b0;
                        last  <= s_last;
                        // With cpha = 0 the first edge samples, so the first
                        // bit has to be out before it.
                        if (cpha) shift_out <= s_data;
                        else {mosi, shift_out} <= {s_data, 1'b0};
                    end
                end
                SHIFT: if (tick) begin
                    sck   <= ~sck;
                    edges <= edges + 1'b1;
                    if (shift && !(edges == 4'd15)) {mosi, shift_out} <= {shift_out, 1'b0};
                    if (edges == 4'd15) state <= FINISH;
                end
                FINISH: if (tick) begin
                    rx_valid <= 1'b1;
                    state    <= last ? GAP : READY;
                    cs_n     <= last;
                end
                default: if (tick) state <= READY;           // GAP
            endcase
        end
    end

    always_ff @(posedge clk) if (sample) rx_data <= {rx_data[6:0], miso};

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;

`ifdef PROVE_SPI_MASTER
    always_comb if (!f_past_valid) assume (!rst_n);
    always_ff @(posedge clk)
        if (f_past_valid && !(cs_n && $past(cs_n) && s_ready && !s_valid)) begin
            assume (cpol == $past(cpol));
            assume (cpha == $past(cpha));
        end

    // A slave that sees only the pins: it samples mosi on the edge its mode
    // calls for, and that is compared with the word that was accepted.
    logic       f_sck;
    logic [7:0] f_word, f_slave;
    logic [4:0] f_edges;
    always_ff @(posedge clk) f_sck <= sck;
    wire f_edge   = !cs_n && sck != f_sck;
    wire f_leads  = sck != cpol;
    wire f_sample = f_edge && (f_leads != cpha);
    always_ff @(posedge clk) begin
        if (s_valid && s_ready) begin
            f_word  <= s_data;
            f_edges <= '0;
        end else if (f_edge) f_edges <= f_edges + 1'b1;
        if (f_sample) f_slave <= {f_slave[6:0], mosi};
    end

    always_ff @(posedge clk) if (f_past_valid && $past(rst_n)) begin
        if (cs_n && $past(cs_n) && $past(cpol) == cpol) a_idle: assert (sck == cpol);
        if (rx_valid) begin
            a_sixteen: assert (f_edges == 5'd16);
            a_word:    assert (f_slave == f_word);
        end
        // mosi must not move in the cycle a slave samples it.
        if (f_sample) a_mosi_stable: assert (mosi == $past(mosi));
        c_burst: cover (rx_valid && !cs_n && f_word == 8'hC5);
        c_mode3: cover (rx_valid && cpol && cpha && f_word == 8'h3A);
    end
`endif
`endif
endmodule
