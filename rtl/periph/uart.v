`timescale 1ns/1ps
// UART, 8 data bits, no parity, 1 stop bit (32-bit accesses).
//   0x00 TXDATA  W   bits[7:0] start a transmission (ignored unless tx_ready)
//   0x04 RXDATA  R   bits[7:0] last received byte; reading clears rx_valid
//   0x08 STATUS  R   bit0 tx_ready, bit1 rx_valid, bit2 rx_overrun, bit3 frame_error
//                    (bits 2-3 are sticky and cleared by reading RXDATA)
//   0x0C DIV     RW  clock cycles per bit (minimum 4)
module uart #(
    parameter [15:0] DEFAULT_DIV = 16'd434     // 50 MHz / 115200
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        sel,
    input  wire        we,
    input  wire [5:0]  addr,         // word index (byte address bits 7:2)
    /* verilator lint_off UNUSEDSIGNAL */   // registers use at most 16 bits
    input  wire [31:0] wdata,
    /* verilator lint_on UNUSEDSIGNAL */
    output reg  [31:0] rdata,
    output reg         tx,
    input  wire        rx,
    output wire        irq          // level: rx_valid
);
    reg [15:0] div;

    // ------------------------------------------------------------- transmitter
    reg [9:0]  tx_shift;            // {stop, data[7:0], start}
    reg [3:0]  tx_bits;             // bits left to send
    reg [15:0] tx_cnt;
    wire       tx_ready = (tx_bits == 4'd0);

    // ---------------------------------------------------------------- receiver
    reg        rx_meta, rx_s;
    reg [1:0]  rx_state;            // 0 idle, 1 start, 2 data, 3 stop
    reg [15:0] rx_cnt;
    reg [2:0]  rx_bit;
    reg [7:0]  rx_shift, rx_data;
    reg        rx_valid, rx_overrun, frame_err;
    wire       rd_rx = sel && !we && (addr == 6'h01);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div <= DEFAULT_DIV;
            tx <= 1'b1; tx_shift <= 10'h3FF; tx_bits <= 4'd0; tx_cnt <= 16'd0;
            rx_meta <= 1'b1; rx_s <= 1'b1; rx_state <= 2'd0; rx_cnt <= 16'd0; rx_bit <= 3'd0;
            rx_shift <= 8'd0; rx_data <= 8'd0; rx_valid <= 1'b0; rx_overrun <= 1'b0; frame_err <= 1'b0;
        end else begin
            if (sel && we && addr == 6'h03) div <= (wdata[15:0] < 16'd4) ? 16'd4 : wdata[15:0];

            // transmit: one bit every div cycles, LSB first
            if (sel && we && addr == 6'h00 && tx_ready) begin
                tx_shift <= {1'b1, wdata[7:0], 1'b0};
                tx_bits  <= 4'd10;
                tx_cnt   <= 16'd0;
            end else if (!tx_ready) begin
                if (tx_cnt == 16'd0) begin
                    tx       <= tx_shift[0];
                    tx_shift <= {1'b1, tx_shift[9:1]};
                end
                if (tx_cnt == div - 16'd1) begin
                    tx_cnt  <= 16'd0;
                    tx_bits <= tx_bits - 4'd1;
                end else tx_cnt <= tx_cnt + 16'd1;
            end

            // receive: sample each bit in its middle
            rx_meta <= rx;
            rx_s    <= rx_meta;
            if (rd_rx) begin
                rx_valid <= 1'b0; rx_overrun <= 1'b0; frame_err <= 1'b0;
            end
            case (rx_state)
                2'd0: if (!rx_s) begin rx_state <= 2'd1; rx_cnt <= 16'd0; end
                2'd1: if (rx_cnt == (div >> 1)) begin
                          // false start if the line went back high
                          rx_state <= rx_s ? 2'd0 : 2'd2; rx_cnt <= 16'd0; rx_bit <= 3'd0;
                      end else rx_cnt <= rx_cnt + 16'd1;
                2'd2: if (rx_cnt == div - 16'd1) begin
                          rx_cnt   <= 16'd0;
                          rx_shift <= {rx_s, rx_shift[7:1]};
                          if (rx_bit == 3'd7) rx_state <= 2'd3;
                          rx_bit   <= rx_bit + 3'd1;
                      end else rx_cnt <= rx_cnt + 16'd1;
                2'd3: if (rx_cnt == div - 16'd1) begin
                          rx_state <= 2'd0;
                          rx_data  <= rx_shift;
                          if (!rx_s) frame_err <= 1'b1;
                          if (rx_valid && !rd_rx) rx_overrun <= 1'b1;
                          rx_valid <= 1'b1;
                      end else rx_cnt <= rx_cnt + 16'd1;
            endcase
        end
    end

    always @(posedge clk) if (sel && !we) begin
        case (addr)
            6'h01: rdata <= {24'd0, rx_data};
            6'h02: rdata <= {28'd0, frame_err, rx_overrun, rx_valid, tx_ready};
            6'h03: rdata <= {16'd0, div};
            default: rdata <= 32'd0;
        endcase
    end

    assign irq = rx_valid;
endmodule
