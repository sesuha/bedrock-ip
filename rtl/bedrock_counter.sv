// Up-counter with enable and wrap at MAX.
module bedrock_counter #(
    parameter int unsigned WIDTH = 4,
    parameter int unsigned MAX   = 9
) (
    input  logic             clk,
    input  logic             rst_n,   // synchronous, active-low
    input  logic             en,
    output logic [WIDTH-1:0] count,
    output logic             wrap     // high in the cycle that count == MAX and en
);
    assign wrap = en && (count == WIDTH'(MAX));

    always_ff @(posedge clk) begin
        if (!rst_n)    count <= '0;
        else if (wrap) count <= '0;
        else if (en)   count <= count + 1'b1;
    end

`ifdef FORMAL
    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;
    always_comb if (!f_past_valid) assume (!rst_n);       // start in reset

    always_ff @(posedge clk) if (f_past_valid) begin
        a_range: assert (count <= WIDTH'(MAX));
        if ($past(rst_n) && !$past(en)) a_hold: assert (count == $past(count));
        c_wrap: cover (wrap);
    end
`endif
endmodule
