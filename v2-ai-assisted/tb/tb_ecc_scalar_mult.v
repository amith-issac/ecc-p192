// Checks ecc_scalar_mult against vectors from scripts/p192_model.py.
// Run from the tb folder so that the .hex file is found.
`timescale 1ns / 1ps

module tb_ecc_scalar_mult;
    localparam COUNT = 20;

    reg clk = 0, rst_n = 0, start = 0;
    reg [191:0] k, px, py, ex, ey;
    reg [3:0] flag;
    wire busy, valid, infinity;
    wire [191:0] rx, ry;
    reg [963:0] vectors [0:COUNT-1];
    integer i, cycles, errors;

    ecc_scalar_mult dut (
        .clk(clk), .rst_n(rst_n), .start(start), .k(k), .px(px), .py(py),
        .busy(busy), .valid(valid), .infinity(infinity), .rx(rx), .ry(ry)
    );

    always #5 clk = ~clk;

    initial begin
        $readmemh("vectors_point.hex", vectors);
        errors = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        for (i = 0; i < COUNT; i = i + 1) begin
            @(negedge clk);
            {flag, k, px, py, ex, ey} = vectors[i];
            start = 1;
            @(negedge clk);
            start = 0;
            cycles = 0;
            while (valid !== 1'b1 && cycles < 500000) begin
                @(negedge clk);
                cycles = cycles + 1;
            end
            if (valid !== 1'b1 || infinity !== flag[0] || rx !== ex || ry !== ey) begin
                errors = errors + 1;
                $display("FAIL %0d: k=%h\n  got      %h %h inf=%b\n  expected %h %h inf=%b",
                         i, k, rx, ry, infinity, ex, ey, flag[0]);
            end else begin
                $display("ok   %0d: k=%h (%0d cycles)", i, k, cycles);
            end
        end
        if (errors == 0) $display("PASS: %0d scalar multiplications", COUNT);
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
