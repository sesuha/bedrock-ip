// CRC, one byte per cycle.
//
// The same long division as bedrock_crc_serial with eight steps unrolled into
// combinational logic. formal/crc_equiv.sv proves that the two agree.
//
// The defaults are CRC-32 (Ethernet, zip).
module bedrock_crc #(
    parameter int unsigned      WIDTH   = 32,
    parameter logic [WIDTH-1:0] POLY    = 32'h04C1_1DB7,
    parameter logic [WIDTH-1:0] INIT    = 32'hFFFF_FFFF,
    parameter bit               REFLECT = 1'b1,
    parameter logic [WIDTH-1:0] XOR_OUT = 32'hFFFF_FFFF
) (
    input  logic             clk,
    input  logic             rst_n,     // synchronous, active-low
    input  logic             clear,     // start a new message; wins over en
    input  logic             en,
    input  logic [7:0]       data,
    output logic [WIDTH-1:0] crc        // CRC of every byte since clear
);
    function automatic logic [WIDTH-1:0] reverse(input logic [WIDTH-1:0] x);
        for (int unsigned i = 0; i < WIDTH; i++) reverse[i] = x[WIDTH-1-i];
    endfunction

    localparam logic [WIDTH-1:0] STEP  = REFLECT ? reverse(POLY) : POLY;
    localparam logic [WIDTH-1:0] START = REFLECT ? reverse(INIT) : INIT;

    logic [WIDTH-1:0] state, next;

    always_comb begin
        next = state;
        for (int unsigned i = 0; i < 8; i++) begin
`ifdef BUG_CRC_BIT_ORDER
            if (REFLECT) next = (next >> 1) ^ ((next[0]       ^ data[3'(7 - i)]) ? STEP : '0);
            else         next = (next << 1) ^ ((next[WIDTH-1] ^ data[3'(i)])     ? STEP : '0);
`else
            if (REFLECT) next = (next >> 1) ^ ((next[0]       ^ data[3'(i)])     ? STEP : '0);
            else         next = (next << 1) ^ ((next[WIDTH-1] ^ data[3'(7 - i)]) ? STEP : '0);
`endif
        end
    end

    assign crc = state ^ XOR_OUT;

    always_ff @(posedge clk) begin
        if (!rst_n || clear) state <= START;
        else if (en)         state <= next;
    end
endmodule
