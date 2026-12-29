// Feeds the same bytes to the serial and the byte-wide CRC and proves that
// they agree at every byte boundary.
module crc_equiv #(
    parameter int unsigned      WIDTH   = 32,
    parameter logic [WIDTH-1:0] POLY    = 32'h04C1_1DB7,
    parameter logic [WIDTH-1:0] INIT    = 32'hFFFF_FFFF,
    parameter bit               REFLECT = 1'b1,
    parameter logic [WIDTH-1:0] XOR_OUT = 32'hFFFF_FFFF
) (
    input logic       clk,
    input logic       rst_n,
    input logic [7:0] next_byte
);
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;
    always_comb if (!f_past_valid) assume (!rst_n);

    // Hold each byte for eight cycles; the byte-wide block takes it in the last.
    logic [2:0] count;
    logic [7:0] data;
    always_ff @(posedge clk)
        if (!rst_n) begin
            count <= '0;
            data  <= next_byte;
        end else begin
            count <= count + 1'b1;
            if (count == 3'd7) data <= next_byte;
        end

    logic [WIDTH-1:0] serial, parallel;
    bedrock_crc_serial #(.WIDTH(WIDTH), .POLY(POLY), .INIT(INIT), .REFLECT(REFLECT), .XOR_OUT(XOR_OUT))
        u_serial (.clk, .rst_n, .clear(1'b0), .en(1'b1),
                  .data(data[REFLECT ? count : 3'd7 - count]), .crc(serial));
    bedrock_crc #(.WIDTH(WIDTH), .POLY(POLY), .INIT(INIT), .REFLECT(REFLECT), .XOR_OUT(XOR_OUT))
        u_parallel (.clk, .rst_n, .clear(1'b0), .en(count == 3'd7), .data, .crc(parallel));

    always_ff @(posedge clk) if (f_past_valid && count == '0) begin
        a_agree: assert (serial == parallel);
    end
    logic [1:0] bytes = '0;
    always_ff @(posedge clk) if (count == 3'd7) bytes <= bytes + 1'b1;
    always_ff @(posedge clk) c_two_bytes: cover (bytes == 2'd2 && serial == parallel);
endmodule
