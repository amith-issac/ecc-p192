`timescale 1ns / 1ps

// Testbench for top_module: runs every vector in vectors.hex
// (k, expected Qx, expected Qy, made by scripts/gen_vectors.py),
// then checks k = 0. No forcing of internal signals.
module top_module_tb;
    parameter N = 20;

    // Inputs
    reg clk;
    reg reset;
    reg start;
    reg [191:0] k;

    // Outputs
    wire done;
    wire [191:0] Px_out, Py_out;

    reg [191:0] vec [0:3*N-1];
    integer i, errors, cycles, timeout;

    // Instantiate the top module
    top_module uut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .k(k),
        .done(done),
        .Px_out(Px_out),
        .Py_out(Py_out)
    );

    // Clock generation: 10ns period
    always #5 clk = ~clk;

    task run_k;
        input [191:0] kin;
        begin
            k = kin;
            @(negedge clk) start = 1;      // one-clock start pulse
            @(negedge clk) start = 0;
            cycles = 1;
            timeout = 0;
            while (!done && timeout < 2000000) begin
                @(negedge clk);
                cycles = cycles + 1;
                timeout = timeout + 1;
            end
        end
    endtask

    initial begin
        $display("Starting Top Module Simulation");
        $readmemh("vectors.hex", vec);
        clk = 0; reset = 1; start = 0; k = 0; errors = 0;
        #20 reset = 0;

        for (i = 0; i < N; i = i + 1) begin
            run_k(vec[3*i]);
            if (!done) begin
                errors = errors + 1;
                $display("TIMEOUT  k=%h", vec[3*i]);
            end else if (Px_out !== vec[3*i+1] || Py_out !== vec[3*i+2]) begin
                errors = errors + 1;
                $display("FAIL     k=%h\n         got  (%h, %h)\n         want (%h, %h)",
                         vec[3*i], Px_out, Py_out, vec[3*i+1], vec[3*i+2]);
            end else
                $display("PASS     k=%h  (%0d clocks)", vec[3*i], cycles);
        end

        // k = 0 should finish at once with (0, 0) = point at infinity
        run_k(192'd0);
        if (done && Px_out == 0 && Py_out == 0)
            $display("PASS     k=0 gives (0,0) (%0d clocks)", cycles);
        else begin
            errors = errors + 1;
            $display("FAIL     k=0");
        end

        $display("Top Module Simulation Completed: %0d vectors, %0d errors", N + 1, errors);
        if (errors == 0) $display("ALL TESTS PASSED"); else $display("SOME TESTS FAILED");
        $finish;
    end

endmodule
