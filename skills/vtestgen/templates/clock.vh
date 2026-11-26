//==============================================================================
// clock.vh : parameterized clock + async-assert / sync-deassert reset generators
// Included by every tb_*.sv. The parent testcase declares the clk/rst regs and
// the period parameters (T_<NAME>) before `include.
//==============================================================================

    // ----- clocks ------------------------------------------------------------
    // For each clock {{CLK}} with period parameter T_{{CLK_UPPER}}:
    initial {{CLK}} = 0;
    always
        #(T_{{CLK_UPPER}}/2) {{CLK}} = ~{{CLK}};

    // ----- async-assert / sync-deassert active-low resets --------------------
    // One reset per clock domain, named rst_n_<clk>. Asserts asynchronously to
    // 1'b0 at time 0 and de-asserts synchronously on posedge {{CLK}} after 10
    // clock periods.
    initial begin
        {{RST}} = 1'b0;
        repeat (10) @(posedge {{CLK}});
        #(0.1);
        {{RST}} = 1'b1;
    end
