// Carries one-cycle pulses into another clock domain.
//
// Each pulse flips a toggle. A level is safe to synchronize, and an edge
// detector on the far side turns every flip back into a pulse.
//
// Pulses must be further apart than one dst_clk period, or the toggle can flip
// twice between two samples and both pulses vanish. Allow two periods in a
// real design. There is no feedback, so the sender can't tell.
module bedrock_pulse_sync (
    input  logic src_clk,
    input  logic src_rst_n,     // asynchronous assert, synchronous release
    input  logic src_pulse,

    input  logic dst_clk,
    input  logic dst_rst_n,     // asynchronous assert, synchronous release
    output logic dst_pulse      // each high cycle is one event
);
    logic toggle, synced, last;

    always_ff @(posedge src_clk or negedge src_rst_n)
        if (!src_rst_n)     toggle <= 1'b0;
        else if (src_pulse) toggle <= ~toggle;

    bedrock_sync_2ff u_sync (
        .clk(dst_clk), .rst_n(dst_rst_n), .d(toggle), .q(synced)
`ifdef FORMAL
        , .f_stage1(f_stage1)
`endif
    );

    always_ff @(posedge dst_clk or negedge dst_rst_n)
        if (!dst_rst_n) last <= 1'b0;
        else            last <= synced;

`ifdef BUG_PULSE_ONE_EDGE
    assign dst_pulse = synced && !last;
`else
    assign dst_pulse = synced != last;
`endif

`ifdef FORMAL
    logic f_stage1;
    (* gclk *) logic gclk;
    logic f_past_valid = 1'b0;
    always_ff @(posedge gclk) f_past_valid <= 1'b1;

`ifdef PROVE_PULSE_SYNC
    // Both sides start in reset and leave it once, at independent times.
    always_ff @(posedge gclk) begin
        if (!f_past_valid) assume (!src_rst_n && !dst_rst_n);
        else begin
            if ($past(src_rst_n)) assume (src_rst_n);
            if ($past(dst_rst_n)) assume (dst_rst_n);
        end
        // The spacing rule: the last flip has been sampled before the next one.
        if (src_pulse) assume (toggle == f_stage1);
    end

    logic [3:0] f_in, f_out;
    always_ff @(posedge src_clk or negedge src_rst_n)
        if (!src_rst_n)     f_in <= '0;
        else if (src_pulse) f_in <= f_in + 1'b1;
    always_ff @(posedge dst_clk or negedge dst_rst_n)
        if (!dst_rst_n)     f_out <= '0;
        else if (dst_pulse) f_out <= f_out + 1'b1;

    // Every pulse that went in has come out or is a flip still on its way.
    always_ff @(posedge gclk) if (f_past_valid) begin
        a_none_lost: assert (f_in == f_out + 4'(toggle ^ f_stage1) + 4'(f_stage1 ^ synced) + 4'(synced ^ last));
        c_three:     cover (f_out == 4'd3);
    end
`endif
`endif
endmodule
