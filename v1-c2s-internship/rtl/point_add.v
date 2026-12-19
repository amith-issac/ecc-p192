`timescale 1ns / 1ps

// Point addition R3 = R1 + R2 on the curve (affine coordinates).
//
//     lambda = (y2 - y1) * inv(x2 - x1)   mod p
//     x3     = lambda^2 - x1 - x2         mod p
//     y3     = lambda * (x1 - x3) - y1    mod p
//
// FIXES compared with the original:
//  - The original reused one wire 'temp' for three different values
//    (lambda^2 - x1, x1 - x3, and lambda*(x1 - x3)). That gave three
//    drivers on one net and a combinational loop, so y3 came out as 'x'.
//    Each value now has its own name.
//  - The module is now sequential (start/done), because mod_inv and
//    mod_multi are sequential. The steps run one after another and share
//    a single multiplier and a single inverter.
//
// Assumes R1 != R2 and R1 != -R2 (x1 != x2). In this design that always
// holds for 1 <= k < n (see README).
module point_add(
    input clk,
    input reset,
    input start,
    input  [191:0] x1, y1, x2, y2, p,
    output reg [191:0] x3, y3,
    output reg done
);
    // State encoding
    parameter S_IDLE   = 3'd0;
    parameter S_INV    = 3'd1;   // waiting for inv(x2 - x1)
    parameter S_LAMBDA = 3'd2;   // waiting for lambda = num * inv
    parameter S_SQUARE = 3'd3;   // waiting for lambda^2
    parameter S_Y      = 3'd4;   // waiting for lambda * (x1 - x3)

    reg [2:0] state;

    // Inputs are copied at start, so the caller may change them afterwards
    reg [191:0] X1, Y1, X2, Y2;
    reg [191:0] lambda, X3;

    // Shared multiplier and inverter
    reg          mul_start, inv_start;
    reg  [191:0] mul_a, mul_b;
    wire [191:0] mul_out, den_inv;
    wire         mul_done, inv_done;

    // Combinational helpers
    wire [191:0] num, den, lsq_minus_x1, x3_temp, x1_minus_x3, y3_temp;

    mod_sub   u1  (.a(Y2), .b(Y1), .p(p), .result(num));            // y2 - y1
    mod_sub   u2  (.a(X2), .b(X1), .p(p), .result(den));            // x2 - x1
    mod_inv   u3  (.clk(clk), .reset(reset), .start(inv_start),
                   .a(den), .p(p), .inv(den_inv), .done(inv_done));
    mod_multi u4  (.clk(clk), .reset(reset), .start(mul_start),
                   .a(mul_a), .b(mul_b), .p(p), .result(mul_out), .done(mul_done));
    mod_sub   u6  (.a(mul_out), .b(X1), .p(p), .result(lsq_minus_x1)); // lambda^2 - x1
    mod_sub   u7  (.a(lsq_minus_x1), .b(X2), .p(p), .result(x3_temp)); // ... - x2
    mod_sub   u8  (.a(X1), .b(x3_temp), .p(p), .result(x1_minus_x3));  // x1 - x3
    mod_sub   u10 (.a(mul_out), .b(Y1), .p(p), .result(y3_temp));      // lambda*(x1-x3) - y1

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            X1 <= 0; Y1 <= 0; X2 <= 0; Y2 <= 0; lambda <= 0; X3 <= 0;
            mul_start <= 0; inv_start <= 0; mul_a <= 0; mul_b <= 0;
            x3 <= 0; y3 <= 0; done <= 0;
        end else begin
            mul_start <= 0;
            inv_start <= 0;
            done      <= 0;
            case (state)
                S_IDLE: if (start) begin
                    X1 <= x1; Y1 <= y1; X2 <= x2; Y2 <= y2;
                    inv_start <= 1;                 // inv(x2 - x1)
                    state <= S_INV;
                end
                S_INV: if (inv_done) begin
                    mul_a <= num; mul_b <= den_inv; // (y2 - y1) * inv(x2 - x1)
                    mul_start <= 1;
                    state <= S_LAMBDA;
                end
                S_LAMBDA: if (mul_done) begin
                    lambda <= mul_out;
                    mul_a <= mul_out; mul_b <= mul_out; // lambda^2
                    mul_start <= 1;
                    state <= S_SQUARE;
                end
                S_SQUARE: if (mul_done) begin
                    X3 <= x3_temp;
                    mul_a <= lambda; mul_b <= x1_minus_x3; // lambda * (x1 - x3)
                    mul_start <= 1;
                    state <= S_Y;
                end
                S_Y: if (mul_done) begin
                    x3 <= X3;
                    y3 <= y3_temp;
                    done <= 1;
                    state <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
