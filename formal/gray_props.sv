// The two Gray converters undo each other, and consecutive codes differ in one
// bit, including the wrap from the largest value back to zero.
module gray_props #(
    parameter int unsigned WIDTH = 5
) (
    input logic             clk,
    input logic [WIDTH-1:0] x
);
    logic [WIDTH-1:0] gray, next_gray, back, bin, there;
    wire  [WIDTH-1:0] next_x = x + 1'b1;
    bedrock_bin2gray #(.WIDTH(WIDTH)) u_gray  (.bin(x),      .gray(gray));
    bedrock_bin2gray #(.WIDTH(WIDTH)) u_next  (.bin(next_x), .gray(next_gray));
    bedrock_gray2bin #(.WIDTH(WIDTH)) u_back  (.gray(gray),  .bin(back));
    bedrock_gray2bin #(.WIDTH(WIDTH)) u_bin   (.gray(x),     .bin(bin));
    bedrock_bin2gray #(.WIDTH(WIDTH)) u_there (.bin(bin),    .gray(there));

    wire [WIDTH-1:0] change = gray ^ next_gray;
    always_ff @(posedge clk) begin
        a_inverse:  assert (back == x);
        a_inverse2: assert (there == x);
        a_one_bit:  assert (change != '0 && (change & (change - 1'b1)) == '0);
        c_wrap:     cover (x == '1 && next_gray == '0);
    end
endmodule
