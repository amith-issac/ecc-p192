`timescale 1ns / 1ps

// a^-1 mod p, sequential (binary extended Euclidean algorithm).
//
// FIX: the original computed the inverse in a simulation-only function
// (a while loop with '/' and '*') and returned 0 under `SYNTHESIS`, so
// the synthesized design could never be right. This version does one
// small step per clock using only shifts, adds, subtracts and compares.
//
// It keeps two pairs (u, x1) and (v, x2) with the invariant
//     x1 * a = u (mod p)   and   x2 * a = v (mod p)
// starting from u = a, x1 = 1, v = p, x2 = 0. Each clock it either
// halves an even u or v, or subtracts the smaller of u, v from the
// larger. When u or v reaches 1, the matching x is the inverse.
// (Hankerson, Menezes, Vanstone, "Guide to Elliptic Curve Cryptography",
//  Algorithm 2.22.)  Takes at most about 2*192 steps.
//
// Requires p odd (p is prime) and 0 < a < p. If a = 0 (no inverse) it
// returns 0 straight away instead of looping forever.
//
// Handshake: same as mod_multi (start pulse in, done pulse out).
module mod_inv(
    input clk,
    input reset,
    input start,
    input  [191:0] a, p,
    output reg [191:0] inv,
    output reg done
);
    reg [191:0] u, v, x1, x2;
    reg         busy;

    // Halving mod p: x/2 if x is even, (x + p)/2 if x is odd.
    // (p is odd, so x + p is even when x is odd.)
    wire [192:0] x1_plus_p = x1 + p;
    wire [192:0] x2_plus_p = x2 + p;
    wire [191:0] x1_half = x1[0] ? x1_plus_p[192:1] : (x1 >> 1);
    wire [191:0] x2_half = x2[0] ? x2_plus_p[192:1] : (x2 >> 1);

    wire [191:0] x1_minus_x2, x2_minus_x1;
    mod_sub SUB1 (.a(x1), .b(x2), .p(p), .result(x1_minus_x2));
    mod_sub SUB2 (.a(x2), .b(x1), .p(p), .result(x2_minus_x1));

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            u <= 0; v <= 0; x1 <= 0; x2 <= 0;
            busy <= 0; inv <= 0; done <= 0;
        end else begin
            done <= 0;
            if (start) begin
                if (a == 0) begin
                    inv  <= 0;
                    done <= 1;
                end else begin
                    u <= a;  x1 <= 192'd1;
                    v <= p;  x2 <= 192'd0;
                    busy <= 1;
                end
            end else if (busy) begin
                if (u == 192'd1) begin
                    inv <= x1; done <= 1; busy <= 0;
                end else if (v == 192'd1) begin
                    inv <= x2; done <= 1; busy <= 0;
                end else if (u[0] == 1'b0) begin
                    u  <= u >> 1;
                    x1 <= x1_half;
                end else if (v[0] == 1'b0) begin
                    v  <= v >> 1;
                    x2 <= x2_half;
                end else if (u >= v) begin
                    u  <= u - v;
                    x1 <= x1_minus_x2;
                end else begin
                    v  <= v - u;
                    x2 <= x2_minus_x1;
                end
            end
        end
    end

endmodule
