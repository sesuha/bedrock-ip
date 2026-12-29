// The generated register core, driven by any sequence of reads, writes and
// hardware events. One register of each kind is enough: the generator emits the
// same code for the rest.
module regs_props (
    input logic        clk, rst_n,
    input logic        wr_en,
    input logic [7:2]  wr_addr, rd_addr,
    input logic [31:0] wr_data,
    input logic [3:0]  wr_strb,
    input logic        status_busy, irq_done_set, irq_error_set
);
    localparam logic [5:0] STATUS = 6'd1, IRQ = 6'd2, LED = 6'd3, SCRATCH = 6'd4;

    logic f_past_valid = 1'b0;
    always_ff @(posedge clk) f_past_valid <= 1'b1;
    always_comb if (!f_past_valid) assume (!rst_n);

    logic        wr_err, rd_err, ctrl_enable, irq_done, irq_error;
    logic [1:0]  ctrl_mode;
    logic [5:0]  led_value;
    logic [31:0] rd_data, scratch_value;
    bedrock_demo_regs dut (.*);

    // rw: one byte of SCRATCH, chosen by the solver, follows the last write to it.
    (* anyconst *) logic [1:0] f_lane;
    logic [7:0] f_byte;
    always_ff @(posedge clk)
        if (!rst_n) f_byte <= '0;
        else if (wr_en && wr_addr == SCRATCH && wr_strb[f_lane]) f_byte <= wr_data[8*f_lane +: 8];

    wire f_clear = wr_en && wr_addr == IRQ && wr_strb[0] && wr_data[0];
    always_ff @(posedge clk) if (f_past_valid) begin
        a_scratch: assert (scratch_value[8*f_lane +: 8] == f_byte);
        if (rd_addr == SCRATCH) a_read: assert (rd_data[8*f_lane +: 8] == f_byte);

        // ro: what software reads is what hardware drives now.
        if (rd_addr == STATUS) a_status: assert (rd_data == {31'b0, status_busy});

        // w1c: an event is never lost, a clear works, and nothing else changes it.
        if ($past(rst_n)) a_irq: assert (irq_done == ($past(irq_done_set) || ($past(irq_done) && !$past(f_clear))));

        // A write reaches only the register it names.
        if ($past(rst_n) && !$past(wr_en && wr_addr == LED)) a_led: assert (led_value == $past(led_value));
        if (!$past(rst_n)) a_reset: assert (led_value == 6'h01 && !irq_done && scratch_value == '0);

        a_rd_err: assert (rd_err == (rd_addr > SCRATCH));
        a_wr_err: assert (wr_err == (wr_addr > SCRATCH || wr_addr == STATUS));

        c_race: cover ($past(rst_n && irq_done && f_clear && irq_done_set));
    end
endmodule
