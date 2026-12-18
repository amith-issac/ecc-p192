// Checks fp_mul and fp_addsub against vectors from scripts/p192_model.py.
// Run from the tb folder so that the .hex file is found.
`timescale 1ns / 1ps

module tb_fp_mul;
    localparam COUNT = 1000;
    localparam [191:0] P = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF;

    reg clk = 0, rst_n = 0, start = 0, sub = 0;
    reg [191:0] a, b, expected;
    reg [192:0] wide;
    wire done;
    wire [191:0] r, addsub_r;
    reg [575:0] vectors [0:COUNT-1];
    integer i, cycles, errors;

    fp_mul mul_dut (.clk(clk), .rst_n(rst_n), .start(start), .a(a), .b(b), .done(done), .r(r));
    fp_addsub addsub_dut (.sub(sub), .a(a), .b(b), .r(addsub_r));

    always #5 clk = ~clk;

    initial begin
        $readmemh("vectors_mul.hex", vectors);
        errors = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        for (i = 0; i < COUNT; i = i + 1) begin
            @(negedge clk);
            {a, b, expected} = vectors[i];
            start = 1;
            @(negedge clk);
            start = 0;
            cycles = 0;
            while (done !== 1'b1 && cycles < 100) begin
                @(negedge clk);
                cycles = cycles + 1;
            end
            if (done !== 1'b1 || r !== expected) begin
                errors = errors + 1;
                $display("FAIL mul %0d: got %h, expected %h", i, r, expected);
            end

            sub = 0;
            #1 wide = {1'b0, a} + {1'b0, b};
            if (wide >= {1'b0, P}) wide = wide - {1'b0, P};
            if (addsub_r !== wide[191:0]) begin
                errors = errors + 1;
                $display("FAIL add %0d", i);
            end
            sub = 1;
            #1 wide = (a >= b) ? {1'b0, a} - {1'b0, b} : {1'b0, a} + {1'b0, P} - {1'b0, b};
            if (addsub_r !== wide[191:0]) begin
                errors = errors + 1;
                $display("FAIL sub %0d", i);
            end
        end
        if (errors == 0) $display("PASS: %0d field vectors", COUNT);
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
