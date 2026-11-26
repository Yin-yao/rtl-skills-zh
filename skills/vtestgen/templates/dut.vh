//==============================================================================
// dut.vh : the reusable bench core for {{MODULE}}
//   - register-map localparams (standard APB3 byte-addressed constants)
//   - declarations for every DUT port
//   - the DUT instantiation
//   - instantiation of every sti_*.sv stimulus driver, wired to the SAME bus
//   - a bus read/ready mux across DUT + stimulus/scoreboard slaves
//   - the cpu_write / cpu_read / cpu_read_check bus-functional tasks
//
// Default control bus: AMBA APB3 (psel/penable/pwrite/paddr/pwdata/prdata/pready).
// If the user selects AXI4-Lite / Wishbone / AHB-Lite in Step A1, replace the
// bus signals, slave hooks, and BFM tasks below with that standard protocol.
//
// A testcase declares the DUT parameters (ID_BIT, DATA_W, ...) before
// `include "dut.vh", then drives EVERYTHING through cpu_write/cpu_read_check.
//==============================================================================

    //=========================================================================
    // register map  (byte-addressed constants, 4-byte aligned)
    //   low space  : DUT registers  (MUST be < STI_BASE -- the mux below
    //                routes everything >= STI_BASE to the sti/sco slaves)
    //   mid space  : stimulus (sti_*) control registers, base STI_BASE
    //   high space : scoreboard (sco_*) status registers, base SCO_BASE
    //   each sti_*/sco_* slave owns a 0x400-byte window (256 x 32-bit words,
    //   base + i*0x400), big enough for any width-dependent payload (NW words).
    //=========================================================================
    localparam STI_BASE         = 20'h8000;   // stimulus base (slave i at +i*'h400)
    localparam SCO_BASE         = 20'hC000;   // scoreboard base (slave i at +i*'h400)
{{REGISTER_MAP}}
    localparam ADDR_NULL        = 20'hFFFFC;

    //=========================================================================
    // standard APB3 control bus  (single control plane for the whole bench)
    //=========================================================================
    reg                         psel;
    reg                         penable;
    reg                         pwrite;
    reg  [19:0]                 paddr;
    reg  [31:0]                 pwdata;
    wire [31:0]                 prdata;         // muxed read data (DUT | sti | sco)
    wire                        pready;

    wire                        psel_dut = psel && (paddr < STI_BASE);
    wire                        psel_sti = psel && (paddr >= STI_BASE) && (paddr < SCO_BASE);
    wire                        psel_sco = psel && (paddr >= SCO_BASE);

    //=========================================================================
    // DUT port signals
    //   inputs driven by the bench are reg, outputs from the DUT are wire.
    //   data-plane inputs are wires driven by the sti_*.sv modules.
    //   tie dut_pready = 1'b1 if the DUT APB interface has no pready port.
    //=========================================================================
{{DUT_SIGNALS}}

    //=========================================================================
    // DUT instantiation
    //=========================================================================
    {{MODULE}} #(
{{DUT_PARAM_MAP}}
    ) u_dut (
{{DUT_PORT_MAP}}
    );

    //=========================================================================
    // stimulus drivers (sti_*.sv) - each is an APB3 slave in STI space.
    //   The test script configures/starts them with cpu_write only.
    //   Each exposes <name>_prdata; OR/mux them into prdata below.
    //=========================================================================
{{STI_INSTANCES}}

    //=========================================================================
    // scoreboards (sco_*.sv) - each is an APB3 slave in SCO space.
    //   Each taps a DUT data-plane output, checks it continuously, and exposes
    //   a mismatch counter + first-mismatch info as APB-readable status regs.
    //   Each exposes <name>_prdata; OR/mux them into prdata below.
    //   Omit this section (and SCO_BASE) for IPs with no checkable stream output.
    //=========================================================================
{{SCO_INSTANCES}}

    // read-data & ready mux: DUT below STI_BASE; sti + sco slaves above (each
    // slave drives 0 unless addressed, so OR-combining their prdata is safe).
    // When a group is empty, substitute 32'h0 for its OR term.
    assign prdata = psel_dut ? dut_prdata : ({{STI_PRDATA_OR}} | {{SCO_PRDATA_OR}});
    assign pready = psel_dut ? dut_pready : 1'b1;

    //=========================================================================
    // APB3 bus-functional tasks  (timed against the {{CPU_CLK}} clock domain)
    //=========================================================================
    task cpu_write;
        input   [19:0]  addr;
        input   [31:0]  data;
    begin
        // Setup phase
        @(posedge {{CPU_CLK}});
        #(0.1);
        paddr   = addr;
        pwdata  = data;
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = 1'b1;
        // Access phase
        @(posedge {{CPU_CLK}});
        #(0.1);
        penable = 1'b1;
        @(posedge {{CPU_CLK}});
        while (!pready) @(posedge {{CPU_CLK}});
        #(0.1);
        psel    = 1'b0;
        penable = 1'b0;
        pwrite  = 1'b0;
        `ifdef LOG_CPU_ACCESS
        $display("[INFO] time= %0t, APB Write 0x%5x = 0x%8x", $time, addr, data);
        `endif
    end
    endtask

    task cpu_read;
        input   [19:0]  addr;
        output  [31:0]  data;
    begin
        // Setup phase
        @(posedge {{CPU_CLK}});
        #(0.1);
        paddr   = addr;
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = 1'b0;
        // Access phase
        @(posedge {{CPU_CLK}});
        #(0.1);
        penable = 1'b1;
        @(posedge {{CPU_CLK}});
        while (!pready) @(posedge {{CPU_CLK}});
        data    = prdata;
        #(0.1);
        psel    = 1'b0;
        penable = 1'b0;
        `ifdef LOG_CPU_ACCESS
        $display("[INFO] time= %0t, APB Read 0x%5x = 0x%8x", $time, addr, data);
        `endif
    end
    endtask

    // read-and-compare: prints [FINISH] FAIL and $finish on mismatch
    task cpu_read_check;
        input   [19:0]  addr;
        input   [31:0]  data;
        reg     [31:0]  rdata;
    begin
        // Setup phase
        @(posedge {{CPU_CLK}});
        #(0.1);
        paddr   = addr;
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = 1'b0;
        // Access phase
        @(posedge {{CPU_CLK}});
        #(0.1);
        penable = 1'b1;
        @(posedge {{CPU_CLK}});
        while (!pready) @(posedge {{CPU_CLK}});
        rdata   = prdata;
        if (rdata !== data) begin
            $display("[ERROR] time= %0t, APB Read 0x%5x = 0x%8x, MISMATCH, expected 0x%8x",
                     $time, addr, rdata, data);
            $display("[FINISH] FAIL");
            $finish;
        end
        `ifdef LOG_CPU_ACCESS
        else
            $display("[INFO] time= %0t, APB ReadChk 0x%5x = 0x%8x OK", $time, addr, rdata);
        `endif
        #(0.1);
        psel    = 1'b0;
        penable = 1'b0;
    end
    endtask

    //=========================================================================
    // reusable sequences  (built on the BFM tasks; shared by every testcase)
    //   Put any multi-step bus sequence more than one testcase repeats here, so
    //   tb_*.sv stays pure intent (cfg_run, sti_load, ...).
    //
    //   Below is the stream arm-and-sync handshake that aligns an sti_* driver
    //   with its mirroring sco_* at run time. UNCOMMENT and keep it if this bench
    //   has a driver+scoreboard pair; drop the sco half (and check_stream) if the
    //   IP has no scoreboard. The byte offsets match sti_template.sv / sco_template.sv.
    //=========================================================================
    // sti_* byte offsets                 // sco_* byte offsets
    // localparam STI_OFF_ENA  = 20'h00;  localparam SCO_OFF_ENA  = 20'h00;
    // localparam STI_OFF_RATE = 20'h04;  localparam SCO_OFF_MODE = 20'h04;
    // localparam STI_OFF_MODE = 20'h08;  localparam SCO_OFF_CLR  = 20'h08;
    // localparam STI_OFF_SEED = 20'h0C;  localparam SCO_OFF_SEED = 20'h0C;
    // localparam STI_OFF_CNT  = 20'h10;  localparam SCO_OFF_ERR  = 20'h10;
    // localparam STI_OFF_CLR  = 20'h14;  localparam SCO_OFF_CHK  = 20'h14;
    //
    // arm_stream: put a driver+scoreboard pair on the same MODE/SEED and start
    // them from the head of the sequence. The sco is enabled BEFORE the driver so
    // it never misses the first output beat; alignment then survives DUT latency
    // and back-pressure as long as the DUT carries the stream 1:1 in order (see
    // the sti_/sco_template headers for the mirror-validity rule).
    // task arm_stream;
    //     input [19:0] sti_base;
    //     input [19:0] sco_base;
    //     input [31:0] mode;
    //     input [31:0] seed;
    //     input [31:0] rate;     // sti throttle: idle cycles between beats (0 = every cycle)
    // begin
    //     cpu_write(sti_base + STI_OFF_ENA,  32'd0);   // stop driver
    //     cpu_write(sco_base + SCO_OFF_ENA,  32'd0);   // stop scoreboard
    //     cpu_write(sti_base + STI_OFF_SEED, seed);    // same seed ...
    //     cpu_write(sco_base + SCO_OFF_SEED, seed);
    //     cpu_write(sti_base + STI_OFF_MODE, mode);    // ... and same mode
    //     cpu_write(sco_base + SCO_OFF_MODE, mode);
    //     cpu_write(sti_base + STI_OFF_CLR,  32'd1);   // arm both from start
    //     cpu_write(sco_base + SCO_OFF_CLR,  32'd1);
    //     cpu_write(sco_base + SCO_OFF_ENA,  32'd1);   // enable sco FIRST
    //     cpu_write(sti_base + STI_OFF_RATE, rate);
    //     cpu_write(sti_base + STI_OFF_ENA,  32'd1);   // then start the driver
    // end
    // endtask
    //
    // check_stream: end-of-run verdict for a deferred (non-self-failing) check.
    // task check_stream;
    //     input [19:0] sco_base;
    // begin
    //     cpu_read_check(sco_base + SCO_OFF_ERR, 32'd0);   // expect 0 mismatches
    // end
    // endtask
