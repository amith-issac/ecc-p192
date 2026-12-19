`timescale 1ns / 1ps

// Point doubling R3 = 2 * R1 on the curve (affine coordinates).
//
//     lambda = (3*x1^2 + a) * inv(2*y1)   mod p
//     x3     = lambda^2 - 2*x1            mod p
//     y3     = lambda * (x1 - x3) - y1    mod p
//
// FIXES compared with the original:
//  - The original computed inv(2*y1) and called it lambda; the numerator
//    (3*x1^2 + a) was computed but never used. lambda is now
//    numerator * inv(2*y1), as in the formula.
//  - 3*x1^2, 2*y1 and 2*x1 are now made with mod_add (x+x, x+x+x)
//    instead of full multipliers by the constants 2 and 3.
//  - Sequential (start/done) with one shared multiplier and one inverter,
//    like point_add.
//
// Assumes y1 != 0 (true for every point on P-192, whose order is prime).
module point_double(
    input clk,
    input reset,
    input start,
    input  [191:0] x1, y1, a, p,
    output reg [191:0] x3, y3,
    output reg done
);
    // State encoding
    parameter S_IDLE   = 3'd0;
    parameter S_X_SQ   = 3'd1;   // waiting for x1^2
    parameter S_INV    = 3'd2;   // waiting for inv(2*y1)
    parameter S_LAMBDA = 3'd3;   // waiting for lambda = numerator * inv
    parameter S_SQUARE = 3'd4;   // waiting for lambda^2
    parameter S_Y      = 3'd5;   // waiting for lambda * (x1 - x3)

    reg [2:0] state;

    reg [191:0] X1, Y1;
    reg [191:0] numerator_reg, lambda, X3;

    // Shared multiplier and inverter
    reg          mul_start, inv_start;
    reg  [191:0] mul_a, mul_b;
    wire [191:0] mul_out, den_inv;
    wire         mul_done, inv_done;

    // Combinational helpers
    wire [191:0] two_x1_sq, three_x1_sq, numerator, denominator, two_x1;
    wire [191:0] x3_temp, x1_minus_x3, y3_temp;

    mod_add   add1 (.a(mul_out), .b(mul_out), .p(p), .result(two_x1_sq));      // 2*x1^2
    mod_add   add2 (.a(two_x1_sq), .b(mul_out), .p(p), .result(three_x1_sq));  // 3*x1^2
    mod_add   add3 (.a(three_x1_sq), .b(a), .p(p), .result(numerator));        // 3*x1^2 + a
    mod_add   add4 (.a(Y1), .b(Y1), .p(p), .result(denominator));              // 2*y1
    mod_add   add5 (.a(X1), .b(X1), .p(p), .result(two_x1));                   // 2*x1

    mod_inv   inv1 (.clk(clk), .reset(reset), .start(inv_start),
                    .a(denominator), .p(p), .inv(den_inv), .done(inv_done));
    mod_multi mul1 (.clk(clk), .reset(reset), .start(mul_start),
                    .a(mul_a), .b(mul_b), .p(p), .result(mul_out), .done(mul_done));

    mod_sub   sub1 (.a(mul_out), .b(two_x1), .p(p), .result(x3_temp));         // lambda^2 - 2*x1
    mod_sub   sub2 (.a(X1), .b(x3_temp), .p(p), .result(x1_minus_x3));         // x1 - x3
    mod_sub   sub3 (.a(mul_out), .b(Y1), .p(p), .result(y3_temp));             // lambda*(x1-x3) - y1

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            X1 <= 0; Y1 <= 0; numerator_reg <= 0; lambda <= 0; X3 <= 0;
            mul_start <= 0; inv_start <= 0; mul_a <= 0; mul_b <= 0;
            x3 <= 0; y3 <= 0; done <= 0;
        end else begin
            mul_start <= 0;
            inv_start <= 0;
            done      <= 0;
            case (state)
                S_IDLE: if (start) begin
                    X1 <= x1; Y1 <= y1;
                    mul_a <= x1; mul_b <= x1;       // x1^2
                    mul_start <= 1;
                    state <= S_X_SQ;
                end
                S_X_SQ: if (mul_done) begin
                    numerator_reg <= numerator;     // 3*x1^2 + a
                    inv_start <= 1;                 // inv(2*y1)
                    state <= S_INV;
                end
                S_INV: if (inv_done) begin
                    mul_a <= numerator_reg; mul_b <= den_inv;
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
