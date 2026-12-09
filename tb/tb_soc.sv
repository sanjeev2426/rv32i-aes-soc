`timescale 1ns/1ps
// SoC test: runs build/firmware.hex, prints the UART transcript, answers the
// UART receive test, loops GPIO back with the halves swapped, and finishes on
// the status word the firmware writes to GPIO_OUT.
module tb_soc;
    localparam integer DIV = 8;                 // cycles per UART bit (firmware sets the same)
    reg clk = 0, rst_n = 0;
    reg uart_rx = 1'b1;
    wire uart_tx, trap;
    wire [3:0] irq;
    wire [31:0] gpio_out, gpio_oe;
    wire [31:0] gpio_in = {gpio_out[15:0], gpio_out[31:16]};
    always #5 clk = ~clk;

    soc_top #(.MEMFILE("build/firmware.hex"), .UART_DIV(DIV)) dut (
        .clk(clk), .rst_n(rst_n), .gpio_in(gpio_in), .gpio_out(gpio_out), .gpio_oe(gpio_oe),
        .uart_tx(uart_tx), .uart_rx(uart_rx), .trap(trap), .irq(irq)
    );

    // ---------------------------------------------------------- UART monitor
    reg [7:0] ch;
    integer i, newlines = 0, uart_err = 0;
    always begin
        @(negedge uart_tx);
        repeat (DIV + DIV / 2) @(posedge clk);          // middle of bit 0
        for (i = 0; i < 8; i = i + 1) begin
            ch[i] = uart_tx;
            repeat (DIV) @(posedge clk);
        end
        if (uart_tx !== 1'b1) uart_err = uart_err + 1;
        $write("%c", ch);
        if (ch == 8'h0a) newlines = newlines + 1;
    end

    // ------------------------------------- UART stimulus: send 'R' (0x52)
    task automatic send_byte(input [7:0] b);
        integer k;
        begin
            uart_rx = 1'b0; repeat (DIV) @(posedge clk);
            for (k = 0; k < 8; k = k + 1) begin uart_rx = b[k]; repeat (DIV) @(posedge clk); end
            uart_rx = 1'b1; repeat (DIV) @(posedge clk);
        end
    endtask
    initial begin
        wait (newlines == 1);
        send_byte("R");
    end

    // ------------------------------------------------------------ run control
    integer cycles = 0, maxcyc;
    always @(posedge clk) if (rst_n) begin
        cycles <= cycles + 1;
        if (trap) begin $display("\nFAIL trap (illegal instruction) at cycle %0d", cycles); $finish; end
    end

    initial begin
        if (!$value$plusargs("MAXCYC=%d", maxcyc)) maxcyc = 2000000;
        repeat (4) @(posedge clk);
        @(negedge clk) rst_n = 1;
        while (gpio_out[31:16] != 16'h600D && gpio_out[31:16] != 16'hBAD0 && cycles < maxcyc)
            @(posedge clk);
        if (uart_err)
            $display("SOC FAIL: %0d UART frames with a bad stop bit", uart_err);
        else if (gpio_out[31:16] == 16'h600D)
            $display("SOC PASS: %0d firmware tests, %0d cycles", gpio_out[7:0], cycles);
        else if (gpio_out[31:16] == 16'hBAD0)
            $display("SOC FAIL: firmware test %0d", gpio_out[7:0]);
        else
            $display("SOC FAIL: timeout after %0d cycles", cycles);
        $finish;
    end
endmodule
