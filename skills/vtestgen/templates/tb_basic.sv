//==============================================================================
// tb_{{MODULE}}_basic.sv : starter self-checking testcase for {{MODULE}}
//   The bench is driven ENTIRELY through the cpu bus (cpu_write/cpu_read_check).
//   Pass/fail contract: print "[FINISH] PASS" (or FAIL) then $finish.
//==============================================================================
`timescale 1ns/1ps

module tb_{{MODULE}}_basic;

    //----- clock periods (consumed by clock.vh) ------------------------------
{{CLK_PARAMS}}

    //----- clock/reset regs ---------------------------------------------------
{{CLK_REGS}}

    `include "clock.vh"

    //----- DUT parameters -----------------------------------------------------
{{DUT_PARAMS}}

    `include "dut.vh"

    //----- watchdog -----------------------------------------------------------
    parameter T_TIMEOUT = 200000 * T_{{SYS_CLK_UPPER}};
    initial begin
        #(T_TIMEOUT);
        $display("[ERROR] time= %0t, WATCHDOG TIMEOUT", $time);
        $display("[FINISH] FAIL");
        $finish;
    end

    //=========================================================================
    // test script  (standard bus read/write ONLY)
    //=========================================================================
    initial begin
        psel = 0; penable = 0; pwrite = 0; paddr = 0; pwdata = 0;

        // wait async-assert / sync-deassert active-low reset release
        wait (rst_n_{{SYS_CLK}} === 1'b1);
        #(100*T_{{CPU_CLK_UPPER}});

        // --- example: configure the DUT via its register map ----------------
        // cpu_write(REG_MODE, 32'h0000_0001);
        // cpu_read_check(REG_MODE, 32'h0000_0001);

        // --- example: configure + start stimulus through the control bus ----
        // cpu_write(STI_BASE + 20'h04, 32'd2);   // rate
        // cpu_write(STI_BASE + 20'h00, 32'd1);   // enable

        // --- let traffic run, then check DUT status -------------------------
        #(10000*T_{{SYS_CLK_UPPER}});
        // cpu_read_check(REG_STATUS, 32'h0000_0000);

        $display("[INFO] time= %0t, TEST PASS!!!", $time);
        $display("[FINISH] PASS");
        $finish;
    end

endmodule
