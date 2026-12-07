// GENERATED FILE - DO NOT EDIT. Source: rtl/*.v (see docs/TRACKING.md). Regenerate with tools/sync_rtl.sh

// ======== begin df_uart_rx.v (md5 b4b6b293) ========
`timescale 1ns/1ps
// DirectFlash01 - UART receiver, 8-N-1, LSB first.
// valid pulses for one clock when a byte with a good stop bit has been received.
// [ASIC-v1] changed from FPGA-v3: bit timing is a runtime input (bit_m1 = CLKS_PER_BIT-1, half_m1 = CLKS_PER_BIT/2-1)
//           so the baud rate can be chosen by pins; counter width is parameter CW.
module df_uart_rx #(
    parameter CW = 11
) (
    input  wire          clk,
    input  wire          rst,             // synchronous, active high
    input  wire          rx,
    input  wire [CW-1:0] bit_m1,
    input  wire [CW-1:0] half_m1,
    output reg  [7:0] data,
    output reg        valid,
    output reg        ferr                // pulse: stop bit was 0
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;

    reg [1:0]  state;
    reg [CW-1:0] cnt;
    reg [2:0]  bitn;
    reg [7:0]  sh;
    reg        rx1, rx2;                  // 2-FF synchroniser

    always @(posedge clk) begin
        rx1   <= rx;
        rx2   <= rx1;
        valid <= 1'b0;
        ferr  <= 1'b0;
        if (rst) begin
            state <= IDLE; cnt <= {CW{1'b0}}; bitn <= 3'd0; sh <= 8'd0; data <= 8'd0;
            rx1 <= 1'b1; rx2 <= 1'b1;
        end else begin
            case (state)
                IDLE:  if (!rx2) begin cnt <= {CW{1'b0}}; state <= START; end
                START: if (cnt == half_m1) begin                     // middle of start bit
                           cnt <= {CW{1'b0}};
                           if (!rx2) begin bitn <= 3'd0; state <= DATA; end
                           else state <= IDLE;                       // glitch
                       end else cnt <= cnt + 1'b1;
                DATA:  if (cnt == bit_m1) begin                      // middle of each data bit
                           cnt <= {CW{1'b0}};
                           sh  <= {rx2, sh[7:1]};
                           if (bitn == 3'd7) state <= STOP;
                           else bitn <= bitn + 3'd1;
                       end else cnt <= cnt + 1'b1;
                STOP:  if (cnt == bit_m1) begin                      // middle of stop bit
                           cnt   <= {CW{1'b0}};
                           state <= IDLE;
                           if (rx2) begin data <= sh; valid <= 1'b1; end
                           else ferr <= 1'b1;
                       end else cnt <= cnt + 1'b1;
            endcase
        end
    end
endmodule

// ======== end df_uart_rx.v ========

// ======== begin df_uart_tx.v (md5 885a76aa) ========
`timescale 1ns/1ps
// DirectFlash01 - UART transmitter, 8-N-1, LSB first.
// Handshake: when ready=1, pulse valid for one clock with data. ready drops while sending.
// [ASIC-v1] changed from FPGA-v3: bit timing is a runtime input (bit_m1 = CLKS_PER_BIT-1); counter width CW.
module df_uart_tx #(
    parameter CW = 11
) (
    input  wire       clk,
    input  wire       rst,
    input  wire [CW-1:0] bit_m1,
    input  wire [7:0] data,
    input  wire       valid,
    output wire       ready,
    output reg        tx
);
    reg        busy;
    reg [CW-1:0] cnt;
    reg [3:0]  bn;                        // 0 = start bit ... 9 = stop bit
    reg [9:0]  frame;

    assign ready = ~busy;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0; tx <= 1'b1; cnt <= {CW{1'b0}}; bn <= 4'd0; frame <= 10'h3FF;
        end else if (!busy) begin
            tx <= 1'b1;
            if (valid) begin
                frame <= {1'b1, data, 1'b0};
                busy  <= 1'b1;
                cnt   <= {CW{1'b0}};
                bn    <= 4'd0;
                tx    <= 1'b0;            // start bit
            end
        end else begin
            if (cnt == bit_m1) begin
                cnt <= {CW{1'b0}};
                if (bn == 4'd9) begin
                    busy <= 1'b0;
                    tx   <= 1'b1;
                end else begin
                    bn <= bn + 4'd1;
                    tx <= frame[bn + 4'd1];
                end
            end else cnt <= cnt + 1'b1;
        end
    end
endmodule

// ======== end df_uart_tx.v ========

// ======== begin df_spi_master.v (md5 6d5463c4) ========
`timescale 1ns/1ps
// DirectFlash01 - SPI master, mode 0 (CPOL=0, CPHA=0), MSB first, one byte per start pulse.
// SCLK frequency = CLK_HZ / (2*HALF). CS# is handled by the caller.
module df_spi_master #(
    parameter HALF = 25                   // clocks per half SCLK period (>= 1)
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,              // 1-clock pulse, only when idle
    input  wire [7:0] tx,
    output reg  [7:0] rx,
    output reg        done,               // 1-clock pulse, rx is valid
    output reg        sclk,
    output reg        mosi,
    input  wire       miso
);
    reg        busy;
    reg [15:0] cnt;
    reg [2:0]  bitn;
    reg [7:0]  sh;
    reg [7:0]  rsh;

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            busy <= 1'b0; sclk <= 1'b0; mosi <= 1'b0; cnt <= 16'd0; bitn <= 3'd0;
            sh <= 8'd0; rsh <= 8'd0; rx <= 8'd0;
        end else if (!busy) begin
            sclk <= 1'b0;
            if (start) begin
                busy <= 1'b1;
                sh   <= tx;
                mosi <= tx[7];            // first bit is set up one half period before the first rising edge
                cnt  <= 16'd0;
                bitn <= 3'd0;
            end
        end else begin
            if (cnt == HALF - 1) begin
                cnt <= 16'd0;
                if (!sclk) begin          // rising edge: flash samples MOSI, we sample MISO
                    sclk <= 1'b1;
                    rsh  <= {rsh[6:0], miso};
                end else begin            // falling edge: shift next bit out
                    sclk <= 1'b0;
                    if (bitn == 3'd7) begin
                        busy <= 1'b0;
                        rx   <= rsh;
                        done <= 1'b1;
                    end else begin
                        bitn <= bitn + 3'd1;
                        mosi <= sh[6];
                        sh   <= {sh[6:0], 1'b0};
                    end
                end
            end else cnt <= cnt + 16'd1;
        end
    end
endmodule

// ======== end df_spi_master.v ========

// ======== begin df_flash_seq.v (md5 2f320aa8) ========
`timescale 1ns/1ps
// DirectFlash01 - SPI NOR transaction sequencer (W25Q128 command set, 3-byte addressing).   [SLIM-v1]
// One transaction per `go` pulse: CS# low, opcode, [address], [data], CS# high.
// SLIM-v1: op / addr / n are NOT copied: the caller keeps them stable from `go` until `done`.
//   OP_WREN 06 | OP_RDSR 05 (1 byte -> sr) | OP_JEDEC 9F (3 bytes -> jedec)
//   OP_READ 03 (n bytes -> buffer) | OP_PP 02 (n bytes <- buffer) | OP_SE 20 | OP_BE D8
module df_flash_seq #(
    parameter HALF = 25,
    parameter AW   = 6                    // buffer address width (MAXP = 2**AW)
) (
    input  wire          clk,
    input  wire          rst,
    input  wire          go,
    input  wire [2:0]    op,              // stable until done
    input  wire [23:0]   addr,            // stable until done
    input  wire [7:0]    n,               // stable until done; data byte count for OP_READ / OP_PP (1..2**AW)
    output reg           busy,
    output reg           done,            // 1-clock pulse when finished (CS# already high)
    output reg  [23:0]   jedec,
    output reg  [7:0]    sr,
    output wire [AW-1:0] buf_raddr,
    input  wire [7:0]    buf_rdata,
    output reg           buf_we,
    output reg  [AW-1:0] buf_waddr,
    output reg  [7:0]    buf_wdata,
    output reg           flash_cs_n,
    output wire          flash_sclk,
    output wire          flash_mosi,
    input  wire          flash_miso
);
    localparam OP_WREN = 3'd0, OP_RDSR = 3'd1, OP_JEDEC = 3'd2, OP_READ = 3'd3,
               OP_PP   = 3'd4, OP_SE   = 3'd5, OP_BE    = 3'd6;
    localparam Q_IDLE = 3'd0, Q_SETUP = 3'd1, Q_BYTE = 3'd2, Q_WAIT = 3'd3, Q_END = 3'd4, Q_GAP = 3'd5;
    localparam GW = $clog2(2*HALF + 1);

    reg [2:0]    q;
    reg [AW:0]   idx;                                   // 0 .. 4 + MAXP - 1  (needs AW+1 bits when MAXP >= 4)
    reg [GW-1:0] gap;
    reg          spi_start;
    wire [7:0]   spi_tx;
    wire [7:0]   spi_rx;
    wire         spi_done;

    df_spi_master #(.HALF(HALF)) u_spi (
        .clk(clk), .rst(rst), .start(spi_start), .tx(spi_tx), .rx(spi_rx), .done(spi_done),
        .sclk(flash_sclk), .mosi(flash_mosi), .miso(flash_miso));

    wire has_addr = (op == OP_READ) || (op == OP_PP) || (op == OP_SE) || (op == OP_BE);
    wire [AW:0] base = has_addr ? 4 : 1;                // opcode (+3 address bytes)
    reg  [AW:0] ndata;
    always @* begin
        case (op)
            OP_RDSR:          ndata = 1;
            OP_JEDEC:         ndata = 3;
            OP_READ, OP_PP:   ndata = {{AW{1'b0}}, 1'b0} + n[AW:0];   // n <= MAXP = 2**AW
            default:          ndata = 0;
        endcase
    end
    wire [AW:0] total = base + ndata;
    wire [AW:0] didx  = idx - base;                     // data byte index
    assign buf_raddr = didx[AW-1:0];

    reg [7:0] opcode;
    always @* begin
        case (op)
            OP_WREN:  opcode = 8'h06;
            OP_RDSR:  opcode = 8'h05;
            OP_JEDEC: opcode = 8'h9F;
            OP_READ:  opcode = 8'h03;
            OP_PP:    opcode = 8'h02;
            OP_SE:    opcode = 8'h20;
            default:  opcode = 8'hD8;                   // OP_BE
        endcase
    end

    assign spi_tx = (idx == 0)                  ? opcode :
                    (has_addr && idx <= 3)      ? ((idx == 1) ? addr[23:16] : (idx == 2) ? addr[15:8] : addr[7:0]) :
                    (op == OP_PP)               ? buf_rdata : 8'h00;

    always @(posedge clk) begin
        done      <= 1'b0;
        spi_start <= 1'b0;
        buf_we    <= 1'b0;
        if (rst) begin
            q <= Q_IDLE; busy <= 1'b0; flash_cs_n <= 1'b1; idx <= 0; gap <= 0;
            jedec <= 24'd0; sr <= 8'd0;
            buf_waddr <= {AW{1'b0}}; buf_wdata <= 8'd0;
        end else begin
            case (q)
                Q_IDLE: if (go) begin
                    idx <= 0; flash_cs_n <= 1'b0; busy <= 1'b1; q <= Q_SETUP;
                end
                Q_SETUP: q <= Q_BYTE;                   // CS# setup before first SCLK edge
                Q_BYTE: begin
                    spi_start <= 1'b1; q <= Q_WAIT;
                end
                Q_WAIT: if (spi_done) begin
                    if (idx >= base) begin
                        case (op)
                            OP_RDSR:  sr    <= spi_rx;
                            OP_JEDEC: jedec <= {jedec[15:0], spi_rx};
                            OP_READ:  begin buf_we <= 1'b1; buf_waddr <= didx[AW-1:0]; buf_wdata <= spi_rx; end
                            default: ;
                        endcase
                    end
                    if (idx == total - 1'b1) q <= Q_END;
                    else begin idx <= idx + 1'b1; q <= Q_BYTE; end
                end
                Q_END: begin
                    flash_cs_n <= 1'b1;
                    gap <= HALF * 2;                       // CS# high time = one SCLK period
                    q <= Q_GAP;
                end
                Q_GAP: if (gap == 0) begin
                    busy <= 1'b0; done <= 1'b1; q <= Q_IDLE;
                end else gap <= gap - 1'b1;
                default: q <= Q_IDLE;
            endcase
        end
    end
endmodule

// ======== end df_flash_seq.v ========

// ======== begin df_core.v (md5 d5671a68) ========
`timescale 1ns/1ps
// DirectFlash01 - packet decoder / command controller / response encoder / text status.        [MID-v1: 0.8 um shuttle, target < 3,500 cells]
// MID-v1 = SLIM-v2 + 16-byte buffer + full text status line (SIZE / USED / FREE, UNFORMATTED, NOFLASH) built from the buffer, no extra registers.
//   '?' -> JEDEC, then (if flash known) READ 8 bytes at address 0 (directory header), check "DF01", used <= 16 MiB,
//   print "DF01 OK ID=EF4018 SIZE=16MB USED=hhhhhhhh FREE=hhhhhhhh" ; FREE = 0x01000000 - USED is computed byte-serially while printing.
//   A header with wrong magic or USED > 16 MiB is printed as UNFORMATTED.
// Implements PROTOCOL.md v1 (see ../docs/PROTOCOL.md), W25Q128 (16 MiB) only.  No CPU: one FSM + one small buffer.
// SLIM changes against ASIC-v7 (same packets, same status codes, same GET_INFO answer; the PC app only adapts the '?' text parser):
//   1. '?' text line is short: "DF01 OK ID=EF4018" / "DF01 NO ID=FFFFFF".  SIZE/USED/FREE are NOT printed by the chip any more;
//      the PC app gets size from GET_INFO and reads the 8-byte directory header with READ_DATA to compute USED/FREE.
//   2. 24-bit flash address (capacity is fixed 16 MiB): address byte 3 is only checked for "non zero" -> BAD_ADDRESS.
//   3. LEN is checked as 16 bit (hi byte non zero / low byte) but only the low byte is stored.
//   4. One CRC network shared by receive and transmit; CRC high byte is compared on arrival.
//   5. One timer register; one byte counter shared by header / payload / response / text; response length and payload kind are derived from CMD.
//   6. The flash sequencer reads addr / len / op directly from this module (no second copy in df_flash_seq).
//   7. No periodic re-probe of an unrecognised flash: JEDEC is re-read on reset, on '?', on READ_JEDEC_ID, RESET_CONTROLLER and SELECT_SLOT.
module df_core #(
    parameter MAXP        = 16,                    // max payload (power of two, <= 128)
    parameter AW          = 4,                     // log2(MAXP)
    parameter SPI_HALF    = 5,
    parameter [1:0] DEFAULT_SLOT = 2'd0,           // flash slot active after reset (0..3)
    parameter TW          = 14,                    // timer width in bits
    parameter [TW-1:0] INIT_DELAY  = 49,           // ticks to wait after reset before first flash access (~20 ms)
    parameter [TW-1:0] PKT_TIMEOUT = 244,          // ticks of silence that abort a partial packet (~100 ms)
    parameter [TW-1:0] POLL_PAGE   = 25,           // busy-poll limits in ticks (datasheet max x margin)
    parameter [TW-1:0] POLL_SECT   = 1465,
    parameter [TW-1:0] POLL_BLK    = 7325
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       tick,                        // one-clock pulse every 2^TICK_BITS clocks
    input  wire       rx_valid,
    input  wire [7:0] rx_data,
    output reg        tx_valid,
    output reg  [7:0] tx_data,
    input  wire       tx_ready,
    output wire       flash_cs_n,
    output wire       flash_sclk,
    output wire       flash_mosi,
    input  wire       flash_miso,
    output wire       known,                       // supported flash chip detected
    output wire       busy_o,
    output reg  [1:0] slot                         // active flash slot (changed only by CMD_SELSLOT, never while CS is low)
);
    // ---------------------------------------------------------------- constants
    localparam [7:0] CMD_GET_INFO = 8'h01, CMD_JEDEC = 8'h02, CMD_STATUS = 8'h03,
                     CMD_ERASE_SECTOR = 8'h10, CMD_WRITE = 8'h11, CMD_READ = 8'h12,
                     CMD_ERASE_BLOCK = 8'h13, CMD_SELSLOT = 8'h14, CMD_RESET = 8'h7F;
    localparam [3:0] ST_OK = 4'h0, ST_BAD_CRC = 4'h1, ST_BAD_COMMAND = 4'h2, ST_BAD_LENGTH = 4'h3,
                     ST_BAD_ADDRESS = 4'h4, ST_UNKNOWN_FLASH = 4'h5, ST_BUSY_TIMEOUT = 4'h6,
                     ST_WREN_FAILED = 4'h7, ST_BAD_VERSION = 4'hB;
    localparam [2:0] OP_WREN = 3'd0, OP_RDSR = 3'd1, OP_JEDEC = 3'd2, OP_READ = 3'd3,
                     OP_PP = 3'd4, OP_SE = 3'd5, OP_BE = 3'd6;

    localparam [4:0] S_INITW = 5'd0,  S_FWAIT = 5'd1,  S_IDLE = 5'd2,  S_SYNC2 = 5'd3, S_HDR = 5'd4,
                     S_PAY   = 5'd5,  S_CRC1  = 5'd6,  S_CRC2 = 5'd7,  S_DEC   = 5'd8,
                     S_E0    = 5'd9,  S_E1    = 5'd10, S_E2   = 5'd11, S_P0    = 5'd12, S_P1 = 5'd13,
                     S_RESP  = 5'd14, S_OSEND = 5'd15, S_OBUSY = 5'd16, S_ODONE = 5'd17,
                     S_T0    = 5'd18, S_TC = 5'd19;

    // ---------------------------------------------------------------- CRC-16/CCITT-FALSE
    function [15:0] crc_byte;
        input [15:0] c;
        input [7:0]  d;
        reg   [15:0] x;
        integer i;
        begin
            x = c ^ {d, 8'h00};
            for (i = 0; i < 8; i = i + 1)
                x = x[15] ? ((x << 1) ^ 16'h1021) : (x << 1);
            crc_byte = x;
        end
    endfunction

    function [7:0] hexc;
        input [3:0] v;
        begin hexc = (v < 4'd10) ? (8'h30 + {4'd0, v}) : (8'h41 + {4'd0, v} - 8'd10); end
    endfunction

    // ---------------------------------------------------------------- flash sequencer + buffer
    reg         fs_go;
    reg  [2:0]  fs_op;
    wire        fs_busy, fs_done;
    wire [23:0] jedec;
    wire [7:0]  sr;
    wire [AW-1:0] f_raddr;
    wire          f_we;
    wire [AW-1:0] f_waddr;
    wire [7:0]    f_wdata;

    reg [7:0]    pbuf [0:MAXP-1];
    reg          m_we;
    reg [AW-1:0] m_waddr;
    reg [7:0]    m_wdata;
    wire [AW-1:0] m_raddr;
    wire [AW-1:0] raddr = fs_busy ? f_raddr : m_raddr;
    wire [7:0]    rdata = pbuf[raddr];

    always @(posedge clk) begin
        if (m_we)      pbuf[m_waddr] <= m_wdata;
        else if (f_we) pbuf[f_waddr] <= f_wdata;
    end

    // ---------------------------------------------------------------- registers
    reg [4:0]  state, nxt;
    reg        ver_ok;
    reg [7:0]  cmd, seq;
    reg [23:0] addr;
    reg        addr_hi_nz;                             // address byte 3 (bits 31..24) was not zero
    reg [7:0]  len_lo;
    reg        len_hi_nz;                              // LEN high byte was not zero
    reg [7:0]  cnt;                                    // byte counter: header / payload / response / text
    reg [15:0] crc;
    reg        crc_hi_ok;
    reg [3:0]  status;
    reg [1:0]  ph;                                     // response phase: 0 header, 1 payload, 2 CRC high, 3 CRC low
    reg        mode_resp;                              // 1 = binary response, 0 = text line
    reg        polling;
    reg        t_err, t_unf;                           // text status: no flash / unformatted
    reg        zA, zB, zC, f3;                         // used-bytes zero flags (for FREE = 2^24 - USED)
    reg [TW-1:0] tmr;                                  // init delay / packet time-out / busy-poll limit (one at a time)

    df_flash_seq #(.HALF(SPI_HALF), .AW(AW)) u_fs (
        .clk(clk), .rst(rst), .go(fs_go), .op(fs_op), .addr(addr), .n(len_lo),
        .busy(fs_busy), .done(fs_done), .jedec(jedec), .sr(sr),
        .buf_raddr(f_raddr), .buf_rdata(rdata), .buf_we(f_we), .buf_waddr(f_waddr), .buf_wdata(f_wdata),
        .flash_cs_n(flash_cs_n), .flash_sclk(flash_sclk), .flash_mosi(flash_mosi), .flash_miso(flash_miso));

    assign known  = (jedec == 24'hEF4018) || (jedec == 24'hEF7018);
    assign busy_o = (state != S_IDLE);

    // ---------------------------------------------------------------- decode helpers
    wire        rx_st      = (state == S_SYNC2) || (state == S_HDR) || (state == S_PAY) || (state == S_CRC1) || (state == S_CRC2);
    wire        is_write   = (cmd == CMD_WRITE);
    wire        len_zero   = ~len_hi_nz & (len_lo == 8'd0);
    wire        len_big    = len_hi_nz | (len_lo > MAXP);
    wire [8:0]  pg_sum     = {1'b0, addr[7:0]} + {1'b0, len_lo};
    wire        page_cross = (pg_sum > 9'd256);
    wire        range_bad  = addr_hi_nz | ((&addr[23:8]) & page_cross);        // addr + len > 16 MiB (len <= MAXP <= 256)
    wire        sect_bad   = addr_hi_nz | (|addr[11:0]);
    wire        blk_bad    = addr_hi_nz | (|addr[15:0]);
    wire [7:0]  cnt_inc    = cnt + 8'd1;
    wire [7:0]  cur_byte;
    wire [7:0]  crc_din    = (state == S_OSEND) ? cur_byte : rx_data;          // one CRC network for rx and tx
    wire [15:0] crc_nx     = crc_byte(crc, crc_din);

    // payload length of the response, derived from CMD (only non-zero when STATUS = OK)
    reg [7:0] rlen;
    always @* begin
        rlen = 8'd0;
        if (status == ST_OK) begin
            case (cmd)
                CMD_GET_INFO: rlen = 8'd14;
                CMD_JEDEC:    rlen = 8'd3;
                CMD_STATUS:   rlen = 8'd1;
                CMD_SELSLOT:  rlen = 8'd1;
                CMD_READ:     rlen = len_lo;
                default:      rlen = 8'd0;
            endcase
        end
    end

    // ---------------------------------------------------------------- response byte
    reg [7:0] info_b;
    always @* begin
        case (cnt[3:0])
            4'd0:  info_b = 8'h01;
            4'd1:  info_b = MAXP[15:8];
            4'd2:  info_b = MAXP[7:0];
            4'd3:  info_b = jedec[23:16];
            4'd4:  info_b = jedec[15:8];
            4'd5:  info_b = jedec[7:0];
            4'd6:  info_b = known ? 8'h01 : 8'h00;      // capacity 0x01000000 (16 MiB)
            4'd10: info_b = 8'h10;                      // sector size 4096 = 0x1000
            4'd12: info_b = 8'h01;                      // page size 256 = 0x0100
            default: info_b = 8'h00;
        endcase
    end

    wire [5:0] ixu = cnt[5:0] - 6'd33;                 // USED digit 0..7 at text idx 33..40
    wire [5:0] ixf = cnt[5:0] - 6'd47;                 // FREE digit 0..7 at text idx 47..54
    wire       in_used = (cnt >= 8'd33) && (cnt <= 8'd40);
    wire       in_free = (cnt >= 8'd47) && (cnt <= 8'd54);
    reg [AW-1:0] m_raddr_r;
    always @* begin
        if (state == S_TC)    m_raddr_r = {{(AW-3){1'b0}}, cnt[2], cnt[1:0] ^ {2{cnt[2]}}};      // header bytes 0,1,2,3 then 7,6,5,4
        else if (!mode_resp)  m_raddr_r = {{(AW-3){1'b0}}, 1'b1, (in_free ? ixf[2:1] : ixu[2:1])}; // header bytes 4..7 (used, MSB first)
        else                  m_raddr_r = cnt[AW-1:0];
    end
    assign m_raddr = m_raddr_r;
    reg [7:0] r_byte;
    always @* begin
        case (ph)
            2'd0: begin
                case (cnt[2:0])
                    3'd0: r_byte = 8'hAA;
                    3'd1: r_byte = 8'h55;
                    3'd2: r_byte = 8'h01;
                    3'd3: r_byte = cmd | 8'h80;
                    3'd4: r_byte = seq;
                    3'd5: r_byte = {4'd0, status};
                    3'd6: r_byte = 8'd0;
                    default: r_byte = rlen;
                endcase
            end
            2'd1: begin
                case (cmd)
                    CMD_GET_INFO: r_byte = info_b;
                    CMD_JEDEC:    r_byte = (cnt[1:0] == 2'd0) ? jedec[23:16] : (cnt[1:0] == 2'd1) ? jedec[15:8] : jedec[7:0];
                    CMD_STATUS:   r_byte = sr;
                    CMD_READ:     r_byte = rdata;
                    default:      r_byte = {6'd0, slot};          // CMD_SELSLOT
                endcase
            end
            2'd2:    r_byte = crc[15:8];
            default: r_byte = crc[7:0];
        endcase
    end

    // ---------------------------------------------------------------- text status byte
    //   "DF01 OK ID=EF4018 SIZE=16MB USED=00001000 FREE=00FFF000\r\n"  /  "... SIZE=16MB UNFORMATTED\r\n"  /  "DF01 ERR NOFLASH ID=FFFFFF\r\n"
    wire [5:0] ixj = cnt[5:0] - 6'd11;          // JEDEC digit 0..5
    reg [3:0] jnib;
    always @* begin
        case (ixj[2:0])
            3'd0: jnib = jedec[23:20]; 3'd1: jnib = jedec[19:16]; 3'd2: jnib = jedec[15:12];
            3'd3: jnib = jedec[11:8];  3'd4: jnib = jedec[7:4];   default: jnib = jedec[3:0];
        endcase
    end
    // FREE byte i (i=1..3 -> B2,B1,B0 of USED): two's complement of the byte, carry-in = all lower USED bytes are zero; i=0: the single carry bit
    wire       cin_f   = (ixf[2:1] == 2'd1) ? zB : (ixf[2:1] == 2'd2) ? zA : 1'b1;
    wire [7:0] fbyte   = (ixf[2:1] == 2'd0) ? {7'd0, f3} : (~rdata + {7'd0, cin_f});
    wire [3:0] unib    = ixu[0] ? rdata[3:0] : rdata[7:4];
    wire [3:0] fnib    = ixf[0] ? fbyte[3:0] : fbyte[7:4];
    wire [3:0] t_nib   = in_free ? fnib : in_used ? unib : jnib;
    wire [7:0] t_last  = t_err ? 8'd18 : t_unf ? 8'd40 : 8'd56;

    reg [7:0] t_byte;
    always @* begin
        t_byte = 8'h20;
        if (cnt <= 8'd4) begin
            case (cnt[2:0])
                3'd0: t_byte = "D"; 3'd1: t_byte = "F"; 3'd2: t_byte = "0"; 3'd3: t_byte = "1"; default: t_byte = " ";
            endcase
        end else if (t_err && cnt > 8'd16) begin
            t_byte = (cnt == 8'd17) ? 8'h0D : 8'h0A;
        end else begin                                  // "DF01 OK ID=xxxxxx SIZE=16MB ..."
            if (cnt <= 8'd10) begin
                case (cnt[3:0])
                    4'd5: t_byte = t_err ? "N" : "O"; 4'd6: t_byte = t_err ? "O" : "K"; 4'd7: t_byte = " "; 4'd8: t_byte = "I";
                    4'd9: t_byte = "D"; default: t_byte = "=";
                endcase
            end else if (cnt <= 8'd16) t_byte = hexc(t_nib);
            else if (cnt <= 8'd26) begin
                case (cnt[3:0])
                    4'd1: t_byte = " "; 4'd2: t_byte = "S"; 4'd3: t_byte = "I"; 4'd4: t_byte = "Z";
                    4'd5: t_byte = "E"; 4'd6: t_byte = "="; 4'd7: t_byte = "1"; 4'd8: t_byte = "6";
                    4'd9: t_byte = "M"; default: t_byte = "B";
                endcase
            end else if (t_unf) begin                   // " UNFORMATTED\r\n"
                if (cnt <= 8'd38) begin
                    case (cnt[3:0])
                        4'd11: t_byte = " "; 4'd12: t_byte = "U"; 4'd13: t_byte = "N"; 4'd14: t_byte = "F";
                        4'd15: t_byte = "O"; 4'd0: t_byte = "R";  4'd1: t_byte = "M";  4'd2: t_byte = "A";
                        4'd3: t_byte = "T";  4'd4: t_byte = "T";  4'd5: t_byte = "E";  default: t_byte = "D";
                    endcase
                end else if (cnt == 8'd39) t_byte = 8'h0D;
                else                       t_byte = 8'h0A;
            end else begin                              // " USED=xxxxxxxx FREE=xxxxxxxx\r\n"
                if (cnt <= 8'd32) begin
                    case (cnt[2:0])
                        3'd3: t_byte = " "; 3'd4: t_byte = "U"; 3'd5: t_byte = "S"; 3'd6: t_byte = "E";
                        3'd7: t_byte = "D"; default: t_byte = "=";
                    endcase
                end else if (cnt <= 8'd40) t_byte = hexc(t_nib);
                else if (cnt <= 8'd46) begin
                    case (cnt[2:0])
                        3'd1: t_byte = " "; 3'd2: t_byte = "F"; 3'd3: t_byte = "R"; 3'd4: t_byte = "E";
                        3'd5: t_byte = "E"; default: t_byte = "=";
                    endcase
                end else if (cnt <= 8'd54) t_byte = hexc(t_nib);
                else if (cnt == 8'd55)     t_byte = 8'h0D;
                else                       t_byte = 8'h0A;
            end
        end
    end

    assign cur_byte = mode_resp ? r_byte : t_byte;

    // ---------------------------------------------------------------- run a flash transaction (addr / len are read directly from the registers), then continue at `nx`
    task run_fs;
        input [2:0]  o;
        input [4:0]  nx;
        begin
            fs_op <= o; fs_go <= 1'b1; nxt <= nx; state <= S_FWAIT;
        end
    endtask

    function [7:0] magic_byte;                              // directory header "DF01"
        input [1:0] k;
        begin
            case (k) 2'd0: magic_byte = 8'h44; 2'd1: magic_byte = 8'h46; 2'd2: magic_byte = 8'h30; default: magic_byte = 8'h31; endcase
        end
    endfunction

    // operation / poll limit for erase+program, derived from CMD
    wire [2:0]    op_cmd  = (cmd == CMD_ERASE_SECTOR) ? OP_SE : (cmd == CMD_ERASE_BLOCK) ? OP_BE : OP_PP;
    wire [TW-1:0] lim_cmd = (cmd == CMD_ERASE_SECTOR) ? POLL_SECT : (cmd == CMD_ERASE_BLOCK) ? POLL_BLK : POLL_PAGE;

    // ---------------------------------------------------------------- main FSM
    always @(posedge clk) begin
        fs_go    <= 1'b0;
        tx_valid <= 1'b0;
        m_we     <= 1'b0;
        if (rst) begin
            slot <= DEFAULT_SLOT;
            state <= S_INITW; nxt <= S_IDLE; tmr <= INIT_DELAY;
            ver_ok <= 1'b0; cmd <= 8'd0; seq <= 8'd0; addr <= 24'd0; addr_hi_nz <= 1'b0; len_lo <= 8'd0; len_hi_nz <= 1'b0;
            cnt <= 8'd0; crc <= 16'hFFFF; crc_hi_ok <= 1'b0; status <= 4'd0; ph <= 2'd0;
            mode_resp <= 1'b1; polling <= 1'b0; t_err <= 1'b0; t_unf <= 1'b0; zA <= 1'b0; zB <= 1'b0; zC <= 1'b0; f3 <= 1'b0;
            fs_op <= OP_WREN; tx_data <= 8'd0; m_waddr <= {AW{1'b0}}; m_wdata <= 8'd0;
        end else begin
            // one timer: packet time-out while a packet is being received, init delay, or busy-poll limit
            if (rx_st && rx_valid) tmr <= PKT_TIMEOUT;
            else if ((rx_st || state == S_INITW || polling) && tick && tmr != {TW{1'b0}}) tmr <= tmr - 1'b1;

            case (state)
                S_INITW: if (tmr == {TW{1'b0}}) run_fs(OP_JEDEC, S_IDLE);
                S_FWAIT: if (fs_done) state <= nxt;

                // ---------------- idle / packet reception
                S_IDLE: if (rx_valid) begin
                    if (rx_data == 8'hAA) begin state <= S_SYNC2; tmr <= PKT_TIMEOUT; end
                    else if (rx_data == 8'h3F) run_fs(OP_JEDEC, S_T0);      // '?' -> text status
                end
                S_SYNC2: if (rx_valid) begin
                    if (rx_data == 8'h55) begin state <= S_HDR; cnt <= 8'd0; crc <= 16'hFFFF; end
                    else if (rx_data != 8'hAA) state <= S_IDLE;
                end
                S_HDR: if (rx_valid) begin
                    crc <= crc_nx;
                    cnt <= cnt_inc;
                    case (cnt[3:0])
                        4'd0: ver_ok <= (rx_data == 8'h01);
                        4'd1: cmd <= rx_data;
                        4'd2: seq <= rx_data;
                        4'd3: addr_hi_nz <= (rx_data != 8'd0);
                        4'd4: addr[23:16] <= rx_data;
                        4'd5: addr[15:8]  <= rx_data;
                        4'd6: addr[7:0]   <= rx_data;
                        4'd7: len_hi_nz   <= (rx_data != 8'd0);
                        default: begin                                       // 8: LEN low byte
                            len_lo <= rx_data; cnt <= 8'd0;
                            if (is_write && (len_hi_nz || rx_data > MAXP)) state <= S_IDLE;   // oversize: drop silently
                            else state <= (is_write && rx_data != 8'd0) ? S_PAY : S_CRC1;
                        end
                    endcase
                end
                S_PAY: if (rx_valid) begin
                    m_we <= 1'b1; m_waddr <= cnt[AW-1:0]; m_wdata <= rx_data;
                    crc <= crc_nx;
                    cnt <= cnt_inc;
                    if (cnt_inc == len_lo) state <= S_CRC1;
                end
                S_CRC1: if (rx_valid) begin crc_hi_ok <= (rx_data == crc[15:8]); state <= S_CRC2; end
                S_CRC2: if (rx_valid) begin
                    if (crc_hi_ok && rx_data == crc[7:0]) state <= S_DEC;
                    else begin status <= ST_BAD_CRC; state <= S_RESP; end
                end

                // ---------------- decode and checks (order = PROTOCOL.md section 5)
                S_DEC: begin
                    state <= S_RESP; status <= ST_OK;
                    if (!ver_ok) status <= ST_BAD_VERSION;
                    else case (cmd)
                        CMD_GET_INFO: ;
                        CMD_JEDEC:    run_fs(OP_JEDEC, S_RESP);
                        CMD_STATUS:   run_fs(OP_RDSR,  S_RESP);
                        CMD_RESET:    run_fs(OP_JEDEC, S_RESP);
                        CMD_SELSLOT: begin                                   // ADDR = slot 0..3, LEN = 0; reply payload = slot
                            if (!len_zero)                          status <= ST_BAD_LENGTH;
                            else if (addr_hi_nz || (|addr[23:2]))   status <= ST_BAD_ADDRESS;
                            else begin slot <= addr[1:0]; run_fs(OP_JEDEC, S_RESP); end
                        end
                        CMD_ERASE_SECTOR: begin
                            if (!known)               status <= ST_UNKNOWN_FLASH;
                            else if (!len_zero)       status <= ST_BAD_LENGTH;
                            else if (sect_bad)        status <= ST_BAD_ADDRESS;
                            else begin tmr <= lim_cmd; state <= S_E0; end
                        end
                        CMD_ERASE_BLOCK: begin
                            if (!known)               status <= ST_UNKNOWN_FLASH;
                            else if (!len_zero)       status <= ST_BAD_LENGTH;
                            else if (blk_bad)         status <= ST_BAD_ADDRESS;
                            else begin tmr <= lim_cmd; state <= S_E0; end
                        end
                        CMD_WRITE: begin
                            if (!known)                                         status <= ST_UNKNOWN_FLASH;
                            else if (len_zero || len_big || page_cross)         status <= ST_BAD_LENGTH;
                            else if (range_bad)                                 status <= ST_BAD_ADDRESS;
                            else begin tmr <= lim_cmd; state <= S_E0; end
                        end
                        CMD_READ: begin
                            if (!known)                                         status <= ST_UNKNOWN_FLASH;
                            else if (len_zero || len_big)                       status <= ST_BAD_LENGTH;
                            else if (range_bad)                                 status <= ST_BAD_ADDRESS;
                            else run_fs(OP_READ, S_RESP);
                        end
                        default: status <= ST_BAD_COMMAND;
                    endcase
                end

                // ---------------- erase / program: WREN, check WEL, command, poll BUSY
                S_E0: run_fs(OP_WREN, S_E1);
                S_E1: run_fs(OP_RDSR, S_E2);
                S_E2: begin
                    if (!sr[1]) begin status <= ST_WREN_FAILED; state <= S_RESP; end
                    else begin polling <= 1'b1; run_fs(op_cmd, S_P0); end
                end
                S_P0: run_fs(OP_RDSR, S_P1);
                S_P1: begin
                    if (!sr[0])                 begin polling <= 1'b0; status <= ST_OK; state <= S_RESP; end
                    else if (tmr == {TW{1'b0}}) begin polling <= 1'b0; status <= ST_BUSY_TIMEOUT; state <= S_RESP; end
                    else state <= S_P0;
                end

                // ---------------- text status: JEDEC (done) -> read directory header (8 bytes at 0) -> check -> print
                S_T0: begin
                    cnt <= 8'd0; t_unf <= 1'b0;
                    if (!known) begin t_err <= 1'b1; mode_resp <= 1'b0; state <= S_OSEND; end
                    else begin t_err <= 1'b0; addr <= 24'd0; len_lo <= 8'd8; run_fs(OP_READ, S_TC); end
                end
                S_TC: begin                                     // cnt 0..3: magic, cnt 4..7: USED bytes LSB first (buffer 7,6,5,4)
                    cnt <= cnt_inc;
                    if (!cnt[2]) begin
                        if (rdata != magic_byte(cnt[1:0])) t_unf <= 1'b1;
                    end else begin
                        case (cnt[1:0])
                            2'd0: zA <= (rdata == 8'd0);
                            2'd1: zB <= zA & (rdata == 8'd0);
                            2'd2: zC <= zB & (rdata == 8'd0);
                            default: begin                      // byte 31..24 of USED
                                f3 <= zC & (rdata == 8'd0);
                                if ((|rdata[7:1]) | (rdata[0] & ~zC)) t_unf <= 1'b1;     // USED > 16 MiB
                                cnt <= 8'd0; mode_resp <= 1'b0; state <= S_OSEND;
                            end
                        endcase
                    end
                end

                // ---------------- send response / text, one byte at a time
                S_RESP: begin
                    cnt <= 8'd0; ph <= 2'd0; crc <= 16'hFFFF; mode_resp <= 1'b1; state <= S_OSEND;
                end
                S_OSEND: if (tx_ready) begin
                    tx_data  <= cur_byte;
                    tx_valid <= 1'b1;
                    if (mode_resp && ((ph == 2'd0 && cnt[2:1] != 2'd0) || ph == 2'd1)) crc <= crc_nx;   // CRC covers response bytes 2..(end of payload)
                    state <= S_OBUSY;
                end
                S_OBUSY: if (!tx_ready) state <= S_ODONE;
                S_ODONE: if (tx_ready) begin
                    state <= S_OSEND;
                    if (mode_resp) begin
                        case (ph)
                            2'd0: if (cnt[2:0] == 3'd7) begin cnt <= 8'd0; ph <= (rlen != 8'd0) ? 2'd1 : 2'd2; end
                                  else cnt <= cnt_inc;
                            2'd1: if (cnt_inc == rlen) begin cnt <= 8'd0; ph <= 2'd2; end
                                  else cnt <= cnt_inc;
                            2'd2: ph <= 2'd3;
                            default: state <= S_IDLE;
                        endcase
                    end else begin
                        if (cnt == t_last) state <= S_IDLE;
                        else cnt <= cnt_inc;
                    end
                end
                default: state <= S_IDLE;
            endcase

            // abort a stalled partial packet (overrides the state assignment above)
            if (tmr == {TW{1'b0}} && rx_st) state <= S_IDLE;
        end
    end
endmodule

// ======== end df_core.v ========

// ======== begin directflash_core.v (md5 7924d705) ========
`timescale 1ns/1ps
// DirectFlash01 - ASIC core (everything inside the pad ring, no pad cells).      [MID-v1: 2 flash slots, 16-byte buffer, flash info line, 12 MHz, about 3,410 cells]
// UART (CP2102) <-> packet core <-> one of two SPI NOR flashes (W25Q128), one active at a time.
// MID = slim-v2 size reduction (see df_core.v header) + 16-byte buffer + full '?' info line (size / used / free). v7 was a size-reduced v3 (routing congestion): only flash 1 and flash 2 have pins; the protocol is unchanged.
//   Slot commands 2 and 3 are still ACCEPTED (so the PC app needs no change) but nothing is wired there: the flash data
//   input reads as constant 1, so JEDEC reads FFFFFF = "flash not connected" and every flash command is refused cleanly.
// This is the OpenLane top cell (DESIGN_TOP_CELL_NAME = directflash_core). Pad cells are added later in KLayout.
// The same file is used unchanged for the FPGA build (only parameters differ, see fpga/fpga_asic_core_top.v).
//
// PORT CONTRACT (keep pin_order.cfg, docs/PIN_MAP.md, DirectFlash01_PinOut.md and testbenches in sync with this list):
//   in  (5) : clk rst_n uart_rx f1_do f2_do
//   out (12): uart_tx  f1_clk f1_cs_n f1_di  f2_clk f2_cs_n f2_di  led_known led_busy led_rx slot_led[1:0]
//   = 17 signals. Baud rate is fixed at 115200. Slot is selected by protocol command 0x14 (SELECT_SLOT).
module directflash_core #(
    parameter CLK_HZ    = 12_000_000,     // external clock frequency in Hz (MUST match the real clock: 12 MHz crystal oscillator)
    parameter SPI_HZ    = 1_000_000,      // SPI clock; flash allows far more, keep low for bring-up
    parameter MAXP      = 16,              // packet buffer bytes (power of two) - read back by the PC via GET_INFO
    parameter AW        = 4,              // log2(MAXP)
    parameter TICK_BITS = 12,             // slow tick = every 2^TICK_BITS clocks (used by all timeouts)
    parameter CW        = 7,              // UART bit counter width: CLK_HZ/115200 must be < 2^CW (12 MHz: 104 < 128; 50 MHz needs 9)
    parameter TW        = 14,             // timer width: longest timeout in ticks must be < 2^TW
    parameter [1:0] DEFAULT_SLOT = 2'd0   // slot active after reset (0 = flash 1 ... 3 = flash 4)
) (
    input  wire       clk,
    input  wire       rst_n,              // active-low reset (pad with pull-up)
    input  wire       uart_rx,            // from CP2102 TXD
    output wire       uart_tx,            // to   CP2102 RXD
    // flash 1..2: each has its own clock, chip select, data in (MOSI) and data out (MISO)
    output wire       f1_clk,
    output wire       f1_cs_n,
    output wire       f1_di,
    input  wire       f1_do,
    output wire       f2_clk,
    output wire       f2_cs_n,
    output wire       f2_di,
    input  wire       f2_do,
    output wire       led_known,          // supported flash found in the active slot
    output wire       led_busy,           // controller busy
    output wire       led_rx,             // UART byte received (stretched ~26 ms)
    output wire [1:0] slot_led            // which wired flash slot is active (both 0 = slot 3/4 selected, nothing wired)
);
    // ---------------------------------------------------------------- derived constants (elaboration time)
    localparam SPI_HALF = (CLK_HZ / (2 * SPI_HZ)) < 1 ? 1 : (CLK_HZ / (2 * SPI_HZ));
    localparam TK       = (1 << TICK_BITS);                           // clocks per tick
    localparam INIT_T   = (CLK_HZ / 1000 *   20 + TK - 1) / TK;       //   20 ms
    localparam PKT_T    = (CLK_HZ / 1000 *  100 + TK - 1) / TK;       //  100 ms
    localparam PAGE_T   = (CLK_HZ / 1000 *   10 + TK - 1) / TK;       //   10 ms (datasheet max ~3 ms)
    localparam SECT_T   = (CLK_HZ / 1000 *  600 + TK - 1) / TK;       //  0.6 s  (datasheet max ~0.4 s)
    localparam BLK_T    = (CLK_HZ / 1000 * 3000 + TK - 1) / TK;       //    3 s  (datasheet max ~2 s)
    localparam [CW-1:0] CLKS0 = CLK_HZ / 115200;          // clocks per UART bit (fixed baud)
    wire [CW-1:0] bit_m1  = CLKS0 - 1'b1;
    wire [CW-1:0] half_m1 = (CLKS0 >> 1) - 1'b1;

    // ---------------------------------------------------------------- reset synchroniser
    reg r1, r2;
    always @(posedge clk) begin r1 <= rst_n; r2 <= r1; end
    wire rst = ~r2;

    // ---------------------------------------------------------------- slow tick prescaler
    reg [TICK_BITS-1:0] pre;
    always @(posedge clk) if (rst) pre <= {TICK_BITS{1'b0}}; else pre <= pre + 1'b1;
    wire tick = &pre;

    // ---------------------------------------------------------------- UART + core
    wire       cs_n, sclk, mosi, miso;
    wire [1:0] slot;
    wire [7:0] rx_data;
    wire       rx_valid, rx_ferr;
    wire [7:0] tx_data;
    wire       tx_valid, tx_ready;

    df_uart_rx #(.CW(CW)) u_rx (
        .clk(clk), .rst(rst), .rx(uart_rx), .bit_m1(bit_m1), .half_m1(half_m1),
        .data(rx_data), .valid(rx_valid), .ferr(rx_ferr));
    df_uart_tx #(.CW(CW)) u_tx (
        .clk(clk), .rst(rst), .bit_m1(bit_m1),
        .data(tx_data), .valid(tx_valid), .ready(tx_ready), .tx(uart_tx));

    df_core #(
        .MAXP(MAXP), .AW(AW), .SPI_HALF(SPI_HALF), .TW(TW), .DEFAULT_SLOT(DEFAULT_SLOT),
        .INIT_DELAY(INIT_T), .PKT_TIMEOUT(PKT_T),
        .POLL_PAGE(PAGE_T), .POLL_SECT(SECT_T), .POLL_BLK(BLK_T)
    ) u_core (
        .clk(clk), .rst(rst), .tick(tick),
        .rx_valid(rx_valid), .rx_data(rx_data),
        .tx_valid(tx_valid), .tx_data(tx_data), .tx_ready(tx_ready),
        .flash_cs_n(cs_n), .flash_sclk(sclk), .flash_mosi(mosi), .flash_miso(miso),
        .known(led_known), .busy_o(led_busy), .slot(slot));

    // ---------------------------------------------------------------- flash slot mux / demux
    // Only the selected slot sees the SPI signals; the others idle (CS high, CLK low, DI low).
    // `slot` changes only between packets (CS high), so no glitch reaches any flash.
    // Slots 2 and 3 (flash 3 / flash 4) have no pins in v7: they are accepted by the protocol, but miso reads as 1 there.
    wire sel0 = (slot == 2'd0), sel1 = (slot == 2'd1);
    assign f1_cs_n = ~(sel0 & ~cs_n);  assign f1_clk = sel0 & sclk;  assign f1_di = sel0 & mosi;
    assign f2_cs_n = ~(sel1 & ~cs_n);  assign f2_clk = sel1 & sclk;  assign f2_di = sel1 & mosi;
    assign miso    = sel0 ? f1_do : sel1 ? f2_do : 1'b1;
    assign slot_led = {sel1, sel0};

    // ---------------------------------------------------------------- misc pins

    reg [5:0] stch;                                // LED stretch: 63 ticks
    always @(posedge clk) begin
        if (rst)           stch <= 6'd0;
        else if (rx_valid) stch <= 6'd63;
        else if (tick && stch != 6'd0) stch <= stch - 6'd1;
    end
    assign led_rx = (stch != 6'd0);
endmodule

// ======== end directflash_core.v ========
