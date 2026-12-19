`timescale 1ns / 1ps

// Unit test for mod_multi and mod_inv against Python-computed values.
module tb_mod_ops;
    parameter N = 50;
    localparam [191:0] P = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF;

    reg clk = 0, reset = 1;
    reg mul_start = 0, inv_start = 0;
    reg  [191:0] a, b;
    wire [191:0] prod, inv;
    wire mul_done, inv_done;

    reg [191:0] vec [0:4*N-1];
    integer i, errors, cycles, max_inv_cycles;

    mod_multi MUL (.clk(clk), .reset(reset), .start(mul_start), .a(a), .b(b), .p(P),
                   .result(prod), .done(mul_done));
    mod_inv   INV (.clk(clk), .reset(reset), .start(inv_start), .a(a), .p(P),
                   .inv(inv), .done(inv_done));

    always #5 clk = ~clk;

    initial begin
        $readmemh("mod_vectors.hex", vec);
        errors = 0; max_inv_cycles = 0;
        #22 reset = 0;
        for (i = 0; i < N; i = i + 1) begin
            a = vec[4*i]; b = vec[4*i+1];
            // multiplier
            @(negedge clk) mul_start = 1;
            @(negedge clk) mul_start = 0;
            while (!mul_done) @(negedge clk);   // done is high for one full clock
            if (prod !== vec[4*i+2]) begin
                errors = errors + 1;
                $display("MUL FAIL %0d: a=%h b=%h got %h want %h", i, a, b, prod, vec[4*i+2]);
            end
            // inverter
            @(negedge clk) inv_start = 1;
            @(negedge clk) inv_start = 0;
            cycles = 1;
            while (!inv_done) begin @(negedge clk); cycles = cycles + 1; end
            if (cycles > max_inv_cycles) max_inv_cycles = cycles;
            if (inv !== vec[4*i+3]) begin
                errors = errors + 1;
                $display("INV FAIL %0d: a=%h got %h want %h", i, a, inv, vec[4*i+3]);
            end
        end
        $display("mod_multi / mod_inv: %0d vectors, %0d errors, longest inverse %0d clocks",
                 N, errors, max_inv_cycles);
        if (errors == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
