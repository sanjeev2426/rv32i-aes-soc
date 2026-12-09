`timescale 1ns/1ps
// Unit test: aes128_enc against vectors/aes128_vectors.txt
// (FIPS-197 C.1, SP 800-38A F.1.1, and random vectors from scripts/aes_ref.py).
module tb_aes128;
    reg clk = 0, rst_n = 0, start = 0;
    reg  [127:0] key, block, expect_ct;
    wire [127:0] result;
    wire busy, done;
    always #5 clk = ~clk;

    aes128_enc dut (.clk(clk), .rst_n(rst_n), .start(start), .key(key), .block(block),
                    .result(result), .busy(busy), .done(done));

    integer fd, n, pass, fail, cyc, lat;
    initial begin
        fd = $fopen("vectors/aes128_vectors.txt", "r");
        if (fd == 0) begin $display("FAIL cannot open vectors"); $finish; end
        pass = 0; fail = 0; lat = 0;
        repeat (2) @(posedge clk);
        rst_n = 1;
        while ($fscanf(fd, "%h %h %h\n", key, block, expect_ct) == 3) begin
            @(negedge clk) start = 1;
            @(negedge clk) start = 0;
            // start must be ignored while busy
            key = ~key; block = ~block; start = 1;
            cyc = 1;
            while (!done) begin @(negedge clk); cyc = cyc + 1; end
            start = 0; key = ~key; block = ~block;
            lat = cyc;
            if (result === expect_ct) pass = pass + 1;
            else begin
                fail = fail + 1;
                if (fail <= 5) $display("MISMATCH key=%h pt=%h got=%h exp=%h", key, block, result, expect_ct);
            end
            @(negedge clk);
        end
        $fclose(fd);
        $display("AES128: %0d/%0d vectors pass, %0d cycles from start to done", pass, pass + fail, lat);
        if (fail == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
