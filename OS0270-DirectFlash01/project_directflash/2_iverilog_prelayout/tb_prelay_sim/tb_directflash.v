`timescale 1ns/1ps
// Behavioural SPI NOR model (W25Q128 subset) - TESTBENCH ONLY.
// Strict on purpose: it counts an error for every illegal use a real chip would punish
// (program/erase without WREN, commands other than RDSR while busy, bad CS# timing, 1->0 violations are physical).
module spi_nor_model #(
    parameter MEM_BITS = 18,                          // 256 KiB of backing store (addresses alias above this)
    parameter [23:0] JEDEC = 24'hEF4018,
    parameter integer T_PP = 150_000,                 // ns busy after page program
    parameter integer T_SE = 1_500_000,               // ns busy after sector erase
    parameter integer T_BE = 4_000_000                // ns busy after 64 KiB erase
) (
    input  wire cs_n,
    input  wire sclk,
    input  wire mosi,
    output reg  miso
);
    localparam MEM_SIZE = 1 << MEM_BITS;
    reg [7:0] mem [0:MEM_SIZE-1];
    reg [7:0] ppbuf [0:255];
    integer i;
    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) mem[i] = 8'hFF;
        miso = 1'b0;
    end

    reg        wel;
    time       busy_until;
    integer    errors;
    integer    n_prog, n_erase;
    initial begin wel = 0; busy_until = 0; errors = 0; n_prog = 0; n_erase = 0; end

    reg [7:0]  shin, cmd, outbyte;
    reg [23:0] addr;
    integer    bitcnt, nbytes, ppn, outbit;

    function is_busy; input dummy; begin is_busy = ($time < busy_until); end endfunction
    function has_addr; input [7:0] c; begin has_addr = (c == 8'h03) || (c == 8'h02) || (c == 8'h20) || (c == 8'hD8); end endfunction

    task load_out;                                    // prepare the next byte to shift out
        begin
            case (cmd)
                8'h9F: outbyte = (nbytes == 1) ? JEDEC[23:16] : (nbytes == 2) ? JEDEC[15:8] : JEDEC[7:0];
                8'h05: outbyte = {6'b0, wel, is_busy(0)};
                8'h03: outbyte = mem[addr[MEM_BITS-1:0]];
                default: outbyte = 8'h00;
            endcase
        end
    endtask

    always @(negedge cs_n) begin
        bitcnt = 0; nbytes = 0; ppn = 0; outbit = 0; cmd = 8'h00; outbyte = 8'h00; addr = 24'd0;
        miso = 1'b0;
    end

    always @(posedge sclk) if (!cs_n) begin
        shin   = {shin[6:0], mosi};
        bitcnt = bitcnt + 1;
        if (bitcnt % 8 == 0) begin
            nbytes = nbytes + 1;
            if (nbytes == 1) begin
                cmd = shin;
                if (is_busy(0) && cmd != 8'h05) begin
                    errors = errors + 1; $display("[NOR] ERROR: command %h while busy @%0t", cmd, $time);
                    cmd = 8'hFF;                              // ignored
                end
                if (cmd == 8'h9F || cmd == 8'h05) load_out;
            end else if (has_addr(cmd) && nbytes <= 4) begin
                addr = {addr[15:0], shin};
                if (nbytes == 4 && cmd == 8'h03) load_out;
            end else begin
                case (cmd)
                    8'h02: begin ppbuf[ppn] = shin; ppn = ppn + 1; end
                    8'h03: begin addr = addr + 1; load_out; end
                    8'h9F: load_out;
                    8'h05: load_out;
                    default: ;
                endcase
            end
        end
    end

    always @(negedge sclk) if (!cs_n) begin
        miso = outbyte[7 - (bitcnt % 8)];
    end

    // command completion on CS# rising edge
    integer k;
    reg [23:0] a;
    always @(posedge cs_n) begin
        if (bitcnt % 8 != 0 && (cmd == 8'h02 || cmd == 8'h20 || cmd == 8'hD8 || cmd == 8'h06)) begin
            errors = errors + 1; $display("[NOR] ERROR: CS# released mid-byte @%0t", $time);
        end else begin
            case (cmd)
                8'h06: wel = 1'b1;
                8'h02: begin
                    if (!wel) begin errors = errors + 1; $display("[NOR] ERROR: page program without WREN @%0t", $time); end
                    else if (nbytes < 5) begin errors = errors + 1; $display("[NOR] ERROR: page program without data @%0t", $time); end
                    else begin
                        for (k = 0; k < ppn; k = k + 1) begin
                            a = {addr[23:8], addr[7:0] + k[7:0]};           // wraps inside the 256-byte page, like the real chip
                            mem[a[MEM_BITS-1:0]] = mem[a[MEM_BITS-1:0]] & ppbuf[k];
                        end
                        n_prog = n_prog + 1; wel = 1'b0; busy_until = $time + T_PP;
                    end
                end
                8'h20: begin
                    if (!wel || nbytes != 4) begin errors = errors + 1; $display("[NOR] ERROR: bad sector erase @%0t", $time); end
                    else begin
                        a = {addr[23:12], 12'd0};
                        for (k = 0; k < 4096; k = k + 1) mem[(a + k) & (MEM_SIZE-1)] = 8'hFF;
                        n_erase = n_erase + 1; wel = 1'b0; busy_until = $time + T_SE;
                    end
                end
                8'hD8: begin
                    if (!wel || nbytes != 4) begin errors = errors + 1; $display("[NOR] ERROR: bad block erase @%0t", $time); end
                    else begin
                        a = {addr[23:16], 16'd0};
                        for (k = 0; k < 65536; k = k + 1) mem[(a + k) & (MEM_SIZE-1)] = 8'hFF;
                        n_erase = n_erase + 1; wel = 1'b0; busy_until = $time + T_BE;
                    end
                end
                default: ;
            endcase
        end
    end
endmodule

`timescale 1ns/1ps
// End-to-end testbench: bit-banged UART host  <->  directflash_top  <->  spi_nor_model.
// Uses the exact hex test vectors from PROTOCOL.md (generated by the Python reference model).
// Simulation clock is slowed to 1.152 MHz so one UART bit = exactly 10 clocks.
// [ASIC-v7] DUT is directflash_core with two wired flash slots (2 spi_nor_model instances), 16-byte buffer, fixed 115200 baud.
// Slots 3 and 4 (selectable, nothing wired) must read as 'flash not connected'.
module tb_directflash;
    parameter CLKHZ = 12_000_000;                        // 12_000_000 = real ASIC configuration
    parameter SPIHZ = 1_000_000;                         // 1_000_000 for the real configuration
    parameter TKB   = 12;
    parameter CWP   = 7;                                // 7 for 12 MHz (104 < 128); 9 for a 50 MHz FPGA build
    parameter TWP   = 14;                               // 16 for a 50 MHz FPGA build                                // 12 for the real configuration
    localparam CLK_HZ = CLKHZ;
    localparam BAUD   = 115200;
    localparam SPI_HZ = SPIHZ;                       // -> SPI half period = 2 clocks
    real CLK_HALF = 1.0e9 / CLK_HZ / 2.0;
    real BIT_NS   = 1.0e9 / BAUD;

    reg  clk = 0;
    reg  rst_n = 0;
    reg  uart_rx_line = 1;                             // host -> DUT
    wire uart_tx_line;                                 // DUT -> host
    wire f1_clk, f1_cs_n, f1_di, f1_do, f2_clk, f2_cs_n, f2_di, f2_do;
    wire led_known, led_busy, led_rx;
    wire [1:0] slot_led;

    always #(CLK_HALF) clk = ~clk;

    directflash_core #(.CLK_HZ(CLK_HZ), .SPI_HZ(SPI_HZ), .MAXP(16), .AW(4), .TICK_BITS(TKB), .CW(CWP), .TW(TWP)) dut (
        .clk(clk), .rst_n(rst_n), .uart_rx(uart_rx_line), .uart_tx(uart_tx_line),
        .f1_clk(f1_clk), .f1_cs_n(f1_cs_n), .f1_di(f1_di), .f1_do(f1_do),
        .f2_clk(f2_clk), .f2_cs_n(f2_cs_n), .f2_di(f2_di), .f2_do(f2_do),
        .led_known(led_known), .led_busy(led_busy), .led_rx(led_rx), .slot_led(slot_led));

    // two independent flash chips, one per wired slot
    spi_nor_model #(.MEM_BITS(18)) nflash  (.cs_n(f1_cs_n), .sclk(f1_clk), .mosi(f1_di), .miso(f1_do));
    spi_nor_model #(.MEM_BITS(18)) nflash2 (.cs_n(f2_cs_n), .sclk(f2_clk), .mosi(f2_di), .miso(f2_do));

    // ------------------------------------------------------------ result bookkeeping
    integer pass_n = 0, fail_n = 0;
    task check;
        input cond;
        input [8*60-1:0] msg;
        begin
            if (cond) begin pass_n = pass_n + 1; $display("  PASS  %0s", msg); end
            else      begin fail_n = fail_n + 1; $display("  FAIL  %0s   (t=%0t)", msg, $time); end
        end
    endtask

    // ------------------------------------------------------------ UART host side
    task uart_send_byte;
        input [7:0] b;
        integer j;
        begin
            uart_rx_line = 1'b0; #(BIT_NS);
            for (j = 0; j < 8; j = j + 1) begin uart_rx_line = b[j]; #(BIT_NS); end
            uart_rx_line = 1'b1; #(BIT_NS);
        end
    endtask

    reg [7:0] rxq [0:8191];
    integer   rxn = 0;
    integer   rxbase = 0;                              // first unread byte
    reg [7:0] rb;
    integer   jj;
    always @(negedge uart_tx_line) begin
        #(BIT_NS * 1.5);
        for (jj = 0; jj < 8; jj = jj + 1) begin rb[jj] = uart_tx_line; #(BIT_NS); end
        if (uart_tx_line !== 1'b1) $display("  [TB] framing error on DUT tx");
        rxq[rxn] = rb; rxn = rxn + 1;
    end

    // wait until `count` unread bytes are available (or time out)
    task wait_bytes;
        input integer count;
        input integer timeout_us;
        integer waited;
        begin
            waited = 0;
            while ((rxn - rxbase) < count && waited < timeout_us) begin #1000; waited = waited + 1; end
        end
    endtask

    // ------------------------------------------------------------ packet building / parsing
    reg [7:0] pk [0:255];
    reg [7:0] pl [0:255];                              // payload staging for WRITE
    integer   pkn;
    reg [15:0] c16;
    task crc_upd; input [7:0] d; integer q; begin
        c16 = c16 ^ {d, 8'h00};
        for (q = 0; q < 8; q = q + 1) c16 = c16[15] ? ((c16 << 1) ^ 16'h1021) : (c16 << 1);
    end endtask

    task build;
        input [7:0]  c;
        input [7:0]  sq;
        input [31:0] a;
        input [15:0] ln;
        input integer pn;                              // payload bytes actually sent
        integer i;
        begin
            pk[0] = 8'hAA; pk[1] = 8'h55; pk[2] = 8'h01; pk[3] = c; pk[4] = sq;
            pk[5] = a[31:24]; pk[6] = a[23:16]; pk[7] = a[15:8]; pk[8] = a[7:0];
            pk[9] = ln[15:8]; pk[10] = ln[7:0];
            for (i = 0; i < pn; i = i + 1) pk[11 + i] = pl[i];
            c16 = 16'hFFFF;
            for (i = 2; i < 11 + pn; i = i + 1) crc_upd(pk[i]);
            pk[11 + pn] = c16[15:8]; pk[12 + pn] = c16[7:0];
            pkn = 13 + pn;
        end
    endtask

    task send_pk; integer i; begin for (i = 0; i < pkn; i = i + 1) uart_send_byte(pk[i]); end endtask

    // parsed response
    reg [7:0] r_cmd, r_seq, r_status;
    reg [15:0] r_len;
    reg [7:0] rpl [0:255];
    integer   r_start, r_total;
    reg       r_ok;                                     // header found, complete, CRC good
    task get_resp;
        integer i;
        begin
            r_ok = 0; r_start = rxbase; r_total = 0;
            wait_bytes(8, 400000);
            if ((rxn - rxbase) >= 8) begin
                r_cmd = rxq[rxbase + 3]; r_seq = rxq[rxbase + 4]; r_status = rxq[rxbase + 5];
                r_len = {rxq[rxbase + 6], rxq[rxbase + 7]};
                r_total = 8 + r_len + 2;
                wait_bytes(r_total, 400000);
                if ((rxn - rxbase) >= r_total) begin
                    c16 = 16'hFFFF;
                    for (i = 2; i < 8 + r_len; i = i + 1) crc_upd(rxq[rxbase + i]);
                    r_ok = (rxq[rxbase] == 8'hAA) && (rxq[rxbase + 1] == 8'h55) &&
                           (c16[15:8] == rxq[rxbase + 8 + r_len]) && (c16[7:0] == rxq[rxbase + 9 + r_len]);
                    for (i = 0; i < r_len; i = i + 1) rpl[i] = rxq[rxbase + 8 + i];
                end
                rxbase = rxbase + r_total;
            end
        end
    endtask

    // compare the last parsed response with an expected byte vector (MSB-first packed constant)
    task check_raw;
        input [8*40-1:0] exp;
        input integer n;
        input [8*60-1:0] msg;
        integer i; reg same;
        begin
            same = (r_total == n);
            for (i = 0; i < n && same; i = i + 1)
                if (rxq[r_start + i] !== exp[8*(n-1-i) +: 8]) same = 0;
            check(same, msg);
        end
    endtask

    task check_text;                                    // exp = text WITHOUT the trailing CR LF (given as n-2 chars)
        input [8*64-1:0] exp;
        input integer n;                                // total length including CR LF
        input [8*60-1:0] msg;
        integer i; reg same;
        begin
            wait_bytes(n, 400000);
            same = ((rxn - rxbase) >= n);
            for (i = 0; i < n - 2 && same; i = i + 1)
                if (rxq[rxbase + i] !== exp[8*(n-3-i) +: 8]) same = 0;
            if (same && !(rxq[rxbase + n - 2] == 8'h0D && rxq[rxbase + n - 1] == 8'h0A)) same = 0;
            if (!same) begin
                $write("    got: ");
                for (i = rxbase; i < rxn; i = i + 1) $write("%c", rxq[i]);
                $write("\n");
            end
            check(same, msg);
            rxbase = rxbase + n;
        end
    endtask

    task silence;
        input integer us;
        integer rxb;
        begin rxb = rxn; #(us * 1000.0); check(rxn == rxb, "no response to dropped/partial packet"); end
    endtask

    // convenience: one command, parsed response
    task xfer;
        input [7:0] c; input [7:0] sq; input [31:0] a; input [15:0] ln; input integer pn;
        begin build(c, sq, a, ln, pn); send_pk; get_resp; end
    endtask

    integer i, t;
    reg ok;
    initial begin
        $display("=== DirectFlash01 testbench ===");
        #(5 * BIT_NS); rst_n = 1;
        #25_000_000;                                    // 25 ms: INIT_DELAY (20 ms) + JEDEC read

        $display("[1] text status on blank flash");
        check(led_known === 1'b1, "flash recognised (led_known)");
        uart_send_byte("?");
        check_text("DF01 OK ID=EF4018 SIZE=16MB UNFORMATTED", 41, "'?' -> UNFORMATTED line");

        $display("[2] exact vectors from PROTOCOL.md");
        build(8'h01, 8'h01, 32'd0, 16'd0, 0);
        check(pkn == 13 && pk[11] == 8'h0C && pk[12] == 8'hE3, "TB CRC matches vector (GET_INFO req = ..0C E3)");
        send_pk; get_resp;
        check(r_ok, "GET_INFO response CRC ok");
        check_raw(192'hAA5501810100000E010010EF40180100000010000100499B, 24, "GET_INFO response (MAXP=16) = expected");
        check(rpl[1] == 8'h00 && rpl[2] == 8'h10, "GET_INFO reports MAXP = 16");

        xfer(8'h10, 8'h02, 32'h0000_1000, 16'd0, 0);
        check_raw(80'hAA55_0190_0200_0000_8052, 10, "ERASE_SECTOR 0x1000 response = vector");
        pl[0] = "A"; pl[1] = "B"; pl[2] = "C"; pl[3] = "D";
        xfer(8'h11, 8'h03, 32'h0000_1000, 16'd4, 4);
        check_raw(80'hAA55_0191_0300_0000_5CB7, 10, "WRITE 'ABCD' @0x1000 response = vector");
        check(nflash.mem[16'h1000] == 8'h41 && nflash.mem[16'h1003] == 8'h44, "flash array holds ABCD");
        xfer(8'h12, 8'h04, 32'h0000_1000, 16'd4, 0);
        check_raw(112'hAA55_0192_0400_0004_4142_4344_1906, 14, "READ 4 bytes response = vector");
        xfer(8'h10, 8'h05, 32'h0000_1001, 16'd0, 0);
        check_raw(80'hAA55_0190_0504_0000_0DBF, 10, "ERASE misaligned -> BAD_ADDRESS = vector");

        $display("[3] other commands");
        xfer(8'h02, 8'h06, 32'd0, 16'd0, 0);
        check(r_ok && r_len == 3 && rpl[0] == 8'hEF && rpl[1] == 8'h40 && rpl[2] == 8'h18, "READ_JEDEC_ID = EF 40 18");
        xfer(8'h03, 8'h07, 32'd0, 16'd0, 0);
        check(r_ok && r_len == 1 && rpl[0] == 8'h00 && r_status == 8'h00, "READ_STATUS = 00 (idle, WEL clear)");
        xfer(8'h7F, 8'h08, 32'd0, 16'd0, 0);
        check(r_ok && r_status == 8'h00 && r_cmd == 8'hFF, "RESET_CONTROLLER acknowledged");
        xfer(8'h55, 8'h09, 32'd0, 16'd0, 0);
        check(r_ok && r_status == 8'h02, "unknown command -> BAD_COMMAND");

        $display("[4] error handling");
        for (i = 0; i < 2; i = i + 1) pl[i] = 8'h58;
        build(8'h11, 8'h0A, 32'h0000_2000, 16'd2, 2);
        pk[pkn - 1] = pk[pkn - 1] ^ 8'h01;              // corrupt CRC
        send_pk; get_resp;
        check(r_ok && r_status == 8'h01 && r_cmd == 8'h91 && r_seq == 8'h0A, "bad CRC -> BAD_CRC, cmd/seq echoed");
        check(nflash.mem[16'h2000] == 8'hFF, "bad-CRC write did NOT touch the flash");
        for (i = 0; i < 16; i = i + 1) pl[i] = 8'h11;
        xfer(8'h11, 8'h0B, 32'h0000_00F8, 16'd16, 16);
        check(r_ok && r_status == 8'h03, "write crossing a page boundary -> BAD_LENGTH");
        xfer(8'h12, 8'h0C, 32'h0000_0000, 16'd17, 0);
        check(r_ok && r_status == 8'h03, "read longer than MAXP -> BAD_LENGTH");
        xfer(8'h12, 8'h0D, 32'h00FF_FFF8, 16'd16, 0);
        check(r_ok && r_status == 8'h04, "read past end of flash -> BAD_ADDRESS");
        xfer(8'h13, 8'h0E, 32'h0001_1000, 16'd0, 0);
        check(r_ok && r_status == 8'h04, "64K erase misaligned -> BAD_ADDRESS");

        $display("[5] full 16-byte (= MAXP) writes and readback");
        xfer(8'h10, 8'h10, 32'h0000_3000, 16'd0, 0);
        check(r_ok && r_status == 8'h00, "erase sector 0x3000");
        for (i = 0; i < 16; i = i + 1) pl[i] = (i * 7 + 3) & 8'hFF;
        xfer(8'h11, 8'h11, 32'h0000_3040, 16'd16, 16);
        check(r_ok && r_status == 8'h00, "write 16 bytes @0x3040");
        xfer(8'h12, 8'h12, 32'h0000_3040, 16'd16, 0);
        ok = r_ok && (r_len == 16);
        for (i = 0; i < 16; i = i + 1) if (rpl[i] != ((i * 7 + 3) & 8'hFF)) ok = 0;
        check(ok, "readback of 16 bytes identical");
        for (i = 0; i < 16; i = i + 1) pl[i] = 8'hF0;                       // program again: bits can only go 1->0
        xfer(8'h11, 8'h13, 32'h0000_3040, 16'd16, 16);
        xfer(8'h12, 8'h14, 32'h0000_3040, 16'd16, 0);
        ok = r_ok;
        for (i = 0; i < 16; i = i + 1) if (rpl[i] != (((i * 7 + 3) & 8'hFF) & 8'hF0)) ok = 0;
        check(ok, "NOR AND behaviour on re-program");

        $display("[6] 64 KiB block erase");
        pl[0] = 8'h00; pl[1] = 8'h00;
        xfer(8'h11, 8'h20, 32'h0001_0010, 16'd2, 2);
        check(nflash.mem[18'h10010] == 8'h00, "programmed inside block 0x10000");
        xfer(8'h13, 8'h21, 32'h0001_0000, 16'd0, 0);
        check(r_ok && r_status == 8'h00 && nflash.mem[18'h10010] == 8'hFF, "ERASE_BLOCK64 erased it");

        $display("[7] directory header -> formatted text status");
        xfer(8'h10, 8'h30, 32'h0000_0000, 16'd0, 0);
        pl[0] = 8'h44; pl[1] = 8'h46; pl[2] = 8'h30; pl[3] = 8'h31;         // "DF01"
        pl[4] = 8'h00; pl[5] = 8'h00; pl[6] = 8'h60; pl[7] = 8'h00;         // used = 0x00006000
        xfer(8'h11, 8'h31, 32'h0000_0000, 16'd8, 8);
        check(r_ok && r_status == 8'h00, "header written at address 0");
        uart_send_byte("?");
        check_text("DF01 OK ID=EF4018 SIZE=16MB USED=00006000 FREE=00FFA000", 57, "'?' -> USED/FREE line");

        $display("[8] framing robustness");
        build(8'h01, 8'h40, 32'd0, 16'd0, 0);
        for (i = 0; i < 5; i = i + 1) uart_send_byte(pk[i]);                // partial packet, then silence
        #(120_000_000.0);                                                   // > 100 ms packet timeout
        send_pk; get_resp;
        check(r_ok && r_cmd == 8'h81 && r_seq == 8'h40, "packet timeout: next packet decoded cleanly");
        build(8'h11, 8'h41, 32'd0, 16'd100, 0);                             // oversize WRITE header
        for (i = 0; i < 11; i = i + 1) uart_send_byte(pk[i]);
        silence(5000);
        xfer(8'h01, 8'h42, 32'd0, 16'd0, 0);
        check(r_ok && r_seq == 8'h42, "oversize header dropped silently, next packet ok");
        build(8'h11, 8'h44, 32'd0, 16'd17, 0);                              // WRITE with len = MAXP+1: also dropped
        for (i = 0; i < 11; i = i + 1) uart_send_byte(pk[i]);
        silence(5000);
        xfer(8'h01, 8'h45, 32'd0, 16'd0, 0);
        check(r_ok && r_seq == 8'h45, "WRITE len 17 (MAXP+1) dropped silently, next packet ok");
        uart_send_byte(8'h00); uart_send_byte(8'h55); uart_send_byte(8'hAA);   // line noise
        xfer(8'h01, 8'h43, 32'd0, 16'd0, 0);
        check(r_ok && r_seq == 8'h43, "line noise before a packet ignored");

        $display("[9] back-to-back requests");
        ok = 1;
        for (t = 0; t < 5; t = t + 1) begin
            xfer(8'h12, 8'h50 + t, 32'h0000_1000, 16'd4, 0);
            if (!(r_ok && r_seq == 8'h50 + t && rpl[0] == 8'h41)) ok = 0;
        end
        check(ok, "5 consecutive READs all correct");

        $display("[11] flash slot select (command 0x14): two wired flashes, slots 3/4 not connected");
        check(slot_led == 2'b01, "slot_led = slot 1 after reset");
        check(f2_cs_n === 1'b1 && f2_clk === 1'b0 && f2_di === 1'b0, "unselected slot 2: CS high, CLK low, DI low");
        xfer(8'h14, 8'h60, 32'd1, 16'd0, 0);
        check(r_ok && r_status == 8'h00 && r_len == 1 && rpl[0] == 8'h01, "SELECT_SLOT index 1 -> reply slot=1");
        check(slot_led == 2'b10, "slot_led = slot 2");
        check(f1_cs_n === 1'b1 && f1_clk === 1'b0 && f1_di === 1'b0, "unselected slot 1: CS high, CLK low, DI low");
        check(led_known === 1'b1, "flash in slot 2 recognised");
        xfer(8'h02, 8'h61, 32'd0, 16'd0, 0);
        check(r_ok && rpl[0] == 8'hEF && rpl[1] == 8'h40 && rpl[2] == 8'h18, "READ_JEDEC_ID on slot 2 = EF 40 18");
        xfer(8'h10, 8'h62, 32'h0000_5000, 16'd0, 0);
        pl[0] = "W"; pl[1] = "X"; pl[2] = "Y"; pl[3] = "Z";
        xfer(8'h11, 8'h63, 32'h0000_5000, 16'd4, 4);
        check(r_ok && r_status == 8'h00, "write to slot 2");
        check(nflash2.mem[16'h5000] == 8'h57 && nflash2.mem[16'h5003] == 8'h5A, "flash 2 holds WXYZ");
        check(nflash.mem[16'h5000] == 8'hFF, "flash 1 untouched");
        xfer(8'h12, 8'h64, 32'h0000_5000, 16'd4, 0);
        check(r_ok && r_len == 4 && rpl[0] == 8'h57 && rpl[3] == 8'h5A, "read back WXYZ from slot 2");
        xfer(8'h14, 8'h65, 32'd4, 16'd0, 0);
        check(r_ok && r_status == 8'h04 && slot_led == 2'b10, "SELECT_SLOT index 4 -> BAD_ADDRESS, slot unchanged");
        xfer(8'h14, 8'h66, 32'd2, 16'd0, 0);                                // slot 3: accepted, but nothing is wired
        check(r_ok && r_status == 8'h00 && rpl[0] == 8'h02 && slot_led == 2'b00, "SELECT_SLOT index 2 accepted, both LEDs off");
        check(f1_cs_n === 1'b1 && f2_cs_n === 1'b1, "no wired flash selected: both CS high");
        xfer(8'h02, 8'h67, 32'd0, 16'd0, 0);
        check(r_ok && rpl[0] == 8'hFF && rpl[1] == 8'hFF && rpl[2] == 8'hFF, "slot 3: JEDEC = FFFFFF (not connected)");
        check(led_known === 1'b0, "slot 3: led_known off");
        xfer(8'h12, 8'h68, 32'h0000_5000, 16'd4, 0);
        check(r_ok && r_status == 8'h05, "slot 3: READ refused with UNKNOWN_FLASH");
        xfer(8'h14, 8'h69, 32'd3, 16'd0, 0);                                // slot 4: same
        xfer(8'h02, 8'h6A, 32'd0, 16'd0, 0);
        check(r_ok && rpl[0] == 8'hFF && slot_led == 2'b00, "slot 4: JEDEC = FFFFFF, LEDs off");
        xfer(8'h14, 8'h6B, 32'd0, 16'd0, 0);
        check(r_ok && slot_led == 2'b01, "back to slot 1");
        check(led_known === 1'b1, "slot 1: led_known on again");
        xfer(8'h12, 8'h6C, 32'h0000_1000, 16'd4, 0);
        check(r_ok && rpl[0] == 8'h41, "slot 1 data (ABCD) still there");

        $display("[10] model strictness");
        check(nflash.errors == 0 && nflash2.errors == 0, "flash models saw no illegal sequences");
        $display("    flash ops: %0d programs, %0d erases", nflash.n_prog, nflash.n_erase);

        $display("=== %0d passed, %0d failed ===", pass_n, fail_n);
        if (fail_n == 0) $display("ALL TESTS PASSED"); else $display("TESTS FAILED");
        $finish;
    end

    initial begin #12_000_000_000; $display("WATCHDOG TIMEOUT"); $finish; end
endmodule
