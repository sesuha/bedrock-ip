// CRC, one bit per cycle.
//
// A CRC is the remainder of a long division in which subtraction is XOR. Each
// step shifts the remainder by one bit and subtracts the polynomial if the bit
// that fell out was 1. Feed bits in transmission order: least significant bit
// of each byte first if REFLECT is set, most significant first otherwise.
//
// The defaults are CRC-32 (Ethernet, zip).
module bedrock_crc_serial #(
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
    input  logic             data,
    output logic [WIDTH-1:0] crc        // CRC of everything since clear
);
    function automatic logic [WIDTH-1:0] reverse(input logic [WIDTH-1:0] x);
        for (int unsigned i = 0; i < WIDTH; i++) reverse[i] = x[WIDTH-1-i];
    endfunction

    // A reflected CRC runs the register backwards, so the polynomial is
    // mirrored instead of every input byte and the result.
    localparam logic [WIDTH-1:0] STEP  = REFLECT ? reverse(POLY) : POLY;
    localparam logic [WIDTH-1:0] START = REFLECT ? reverse(INIT) : INIT;

    logic [WIDTH-1:0] state;
    wire              out     = REFLECT ? state[0] : state[WIDTH-1];
    wire [WIDTH-1:0]  shifted = REFLECT ? state >> 1 : state << 1;

    assign crc = state ^ XOR_OUT;

    always_ff @(posedge clk) begin
        if (!rst_n || clear) state <= START;
        else if (en)         state <= shifted ^ ((out ^ data) ? STEP : '0);
    end
endmodule
