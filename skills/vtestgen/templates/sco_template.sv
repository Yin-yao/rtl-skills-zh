//==============================================================================
// sco_{{IFACE}}.sv : APB3-controllable scoreboard for the {{IFACE}} data-plane output
//
// Architecture contract (every sco_*.sv must follow this):
//   * It is an AMBA APB3 SLAVE. It self-decodes its own address slice in SCO space
//     (base passed via parameter SCO_ADDR; each slave owns a 0x400-byte window,
//     so keep all byte offsets below 'h400 -- the FM capture at +'h20 spans NW*4
//     bytes). The test script controls it with cpu_write only and reads results
//     with cpu_read/cpu_read_check.
//   * It TAPS a DUT data-plane output (it never drives the DUT) and checks each
//     accepted beat continuously against an expected value.
//   * Config registers (write):  ENA (start/stop checking), MODE (expected-source
//     select), SEED (LFSR seed), CLR (clear counters + reseed the generator).
//   * Status registers (read) :  ERRCNT (mismatches), CHKCNT (beats checked),
//     and the word-aligned first-mismatch capture FM, via <name>_prdata.
//   * On a mismatch it prints "[ERROR] ..." then "[FINISH] FAIL" and $finish
//     (self-fail, like cpu_read_check). ERRCNT is still exposed so a testcase
//     can instead defer the verdict with cpu_read_check(SCO_ERRCNT, 0).
//
// Expected-value source (default): the scoreboard REGENERATES the expected stream
// itself, mirroring the matching sti_* driver -- no per-word expected payload is
// pushed over the bus. Select the source with REG_MODE (and REG_SEED for
// LFSR) so they match the driver:
//   MODE_LFSR  (0) : pseudo-random LFSR, replicated to DATA_W
//   MODE_COUNT (1) : byte-stream counter-up
//   MODE_FILE  (2) : replay DATA_W-wide words from PATTERN_FILE ($readmemh)
//
// MIRROR VALIDITY: this works only when the DUT carries the stream 1:1 and in
// order (FIFO/CDC/width-matched passthrough). Runtime sync: set the SAME
// MODE/SEED on this sco and the driver, pulse CLR on BOTH to arm from the start
// of the sequence, then enable this sco before the driver. The expected counter
// advances per accepted beat, so DUT latency/back-pressure do not desync it. If
// the DUT drops/reorders/transforms beats, use the reference-model alternative.
// Alternatives for the COMPARE BODY:
//   - reference model: recompute expected from observed DUT inputs (use only when
//     the transform is non-trivial);
//   - bus-supplied payload: add a word-aligned EXP register written by the
//     testcase when the expected data is not a regular sequence.
// Only the COMPARE BODY changes between projects; the APB3-slave wrapper stays.
//==============================================================================
`timescale 1ns/1ps

module sco_{{IFACE}} #(
    parameter SCO_ADDR      = 20'hC000,   // this scoreboard's config/status base (0x400-byte window)
    parameter DATA_W        = {{DATA_W}},
    parameter PATTERN_FILE  = "",         // hex file for MODE_FILE replay ($readmemh)
    parameter PATTERN_DEPTH = 256         // entries in the replay memory
) (
    input  wire                 clk,
    input  wire                 rst_n,

    // standard AMBA APB3 slave (shared bus, broadcast from the bench)
    input  wire                 psel,
    input  wire                 penable,
    input  wire                 pwrite,
    input  wire [19:0]          paddr,
    input  wire [31:0]          pwdata,
    output reg  [31:0]          prdata,
    output wire                 pready,

    // data-plane output tap from the DUT (observe only - never driven here)
    input  wire                 in_valid,
    input  wire                 in_ready,        // tie to 1'b1 if the iface has no ready
    input  wire [DATA_W-1:0]    in_data
);

    assign pready = 1'b1;

    // payload is mapped as 4-byte aligned 32-bit words (matches the APB data width)
    localparam NW = (DATA_W + 31) / 32;          // 32-bit words per beat
    localparam NB = (DATA_W + 7)  / 8;           // bytes per beat

    // ----- config / status register addresses (4-byte aligned offsets from SCO_ADDR)
    localparam REG_ENA    = SCO_ADDR + 20'h00;   // [0] enable checking
    localparam REG_MODE   = SCO_ADDR + 20'h04;   // expected-source select (MODE_*)
    localparam REG_CLR    = SCO_ADDR + 20'h08;   // write 1 -> clear counters + reseed
    localparam REG_SEED   = SCO_ADDR + 20'h0C;   // LFSR seed (match the sti_* driver)
    localparam REG_ERRCNT = SCO_ADDR + 20'h10;   // (ro) mismatch count
    localparam REG_CHKCNT = SCO_ADDR + 20'h14;   // (ro) beats checked
    localparam SCO_FM     = SCO_ADDR + 20'h20;   // (ro) first-mismatch capture, word i at +'h20+i*4

    reg                  ena;
    reg [31:0]           mode;
    reg [31:0]           seed;
    reg [31:0]           errcnt;
    reg [31:0]           chkcnt;
    reg [DATA_W-1:0]     fm_data;                // first mismatched beat captured

    // ----- APB3-slave write decode -------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ena <= 1'b0; mode <= 32'd0; seed <= 32'd1;
        end else if (psel && penable && pwrite) begin
            if (paddr == REG_ENA)  ena  <= pwdata[0];
            if (paddr == REG_MODE) mode <= pwdata;
            if (paddr == REG_SEED) seed <= pwdata;
        end
    end

    // ----- APB3-slave read decode --------------------------------------------
    always @(*) begin
        prdata = 32'h0000_0000;
        if (psel && !pwrite) begin
            if (paddr == REG_ENA)         prdata = {31'd0, ena};
            else if (paddr == REG_MODE)   prdata = mode;
            else if (paddr == REG_SEED)   prdata = seed;
            else if (paddr == REG_ERRCNT) prdata = errcnt;
            else if (paddr == REG_CHKCNT) prdata = chkcnt;
            else if (paddr >= SCO_FM && paddr < SCO_FM + NW * 4)
                prdata = fm_data[((paddr - SCO_FM) >> 2) * 32 +: 32];
        end
    end

    // ----- counter clear (separate so it does not race the compare path) -----
    wire clr = psel && penable && pwrite && (paddr == REG_CLR) && pwdata[0];

    // ===== EXPECTED-SEQUENCE GENERATOR + COMPARE BODY ========================
    // The scoreboard regenerates the expected stream itself (no expected payload
    // over the bus), mirroring the matching sti_* driver. One expected value is
    // consumed per accepted beat (in_valid && in_ready). Set REG_MODE/REG_SEED to
    // match the driver; SEED takes effect at reset and on CLR (like the driver's
    // reset-seeding). Everything is sized off DATA_W -- no hardcoded width.
    localparam MODE_COUNT = 32'd1;        // mode 0 (default) = LFSR
    localparam MODE_FILE  = 32'd2;

    // file-replay memory: one DATA_W-wide hex entry per line of PATTERN_FILE
    reg [DATA_W-1:0] pat_mem [0:PATTERN_DEPTH-1];
    integer          pat_init;
    initial begin
        for (pat_init = 0; pat_init < PATTERN_DEPTH; pat_init = pat_init + 1)
            pat_mem[pat_init] = {DATA_W{1'b0}};
        if (PATTERN_FILE != "") $readmemh(PATTERN_FILE, pat_mem);
    end

    reg [31:0]       elfsr;    // expected LFSR state
    reg [31:0]       ecnt;     // expected byte counter-up base
    reg [31:0]       pidx;     // expected file-replay index
    integer          b;

    // combinational expected value for the current beat (mirrors sti_* exactly)
    reg [DATA_W-1:0] exp;
    always @(*) begin
        case (mode)
            MODE_COUNT: begin
                exp = {DATA_W{1'b0}};
                for (b = 0; b < NB; b = b + 1) exp[b*8 +: 8] = 8'(ecnt + b);
            end
            MODE_FILE: exp = pat_mem[pidx];
            default:   exp = {NW{elfsr}};   // LFSR replicated, truncated to DATA_W
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            errcnt <= 32'd0; chkcnt <= 32'd0; fm_data <= {DATA_W{1'b0}};
            elfsr  <= 32'd1; ecnt   <= 32'd0; pidx    <= 32'd0;
        end else if (clr) begin
            errcnt <= 32'd0; chkcnt <= 32'd0; fm_data <= {DATA_W{1'b0}};
            // seed 0 would lock the LFSR at all-zeros; coerce to 1 (identical to
            // the sti_* driver's coercion, so expected and driven streams match).
            elfsr  <= (seed == 32'd0) ? 32'd1 : seed;  ecnt <= 32'd0;  pidx <= 32'd0;
        end else if (ena && in_valid && in_ready) begin
            chkcnt <= chkcnt + 32'd1;
            if (in_data !== exp) begin
                if (errcnt == 32'd0) fm_data <= in_data;   // capture first mismatch
                errcnt <= errcnt + 32'd1;
                $display("[ERROR] time= %0t, sco_{{IFACE}} beat %0d MISMATCH: expected 0x%0h got 0x%0h",
                         $time, chkcnt, exp, in_data);
                $display("[FINISH] FAIL");
                $finish;
            end
            // advance the expected generator for the next accepted beat
            elfsr <= {elfsr[30:0], elfsr[31]^elfsr[21]^elfsr[1]^elfsr[0]};
            ecnt  <= ecnt + NB;
            pidx  <= (pidx == PATTERN_DEPTH-1) ? 32'd0 : pidx + 32'd1;
        end
    end
    // ========================================================================

endmodule
