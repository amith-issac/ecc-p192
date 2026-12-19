`timescale 1ns / 1ps

// (a * b) mod p, sequential.
//
// FIX: the original was  result = (a*b) % p  in one combinational step.
// A 192x192 multiplier followed by a 384-bit '%' (division) is far too
// big and slow to synthesize. This version uses interleaved
// shift-and-add multiplication, one bit of b per clock, MSB first:
//
//     r = 0
//     for i = 191 downto 0:
//         r = 2*r mod p
//         if b[i] == 1:  r = r + a mod p
//
// r always stays below p, so each "mod p" is at most one subtraction.
// Cost: 192 clocks per multiply, but only adders and comparators.
// Requires a < p (true everywhere in this design).
//
// Handshake: pulse start for one clock with a and b valid; done pulses
// for one clock when result is ready. result holds until the next start.
module mod_multi(
    input clk,
    input reset,
    input start,
    input  [191:0] a, b, p,
    output reg [191:0] result,
    output reg done
);
    reg [191:0] r;        // running result
    reg [191:0] a_reg;    // copy of a
    reg [191:0] b_reg;    // copy of b, shifted left so b_reg[191] is the current bit
    reg [7:0]   count;    // which bit we are on (191 down to 0)
    reg         busy;

    // 2r mod p
    wire [192:0] r2_full = {r, 1'b0};
    wire [191:0] r2 = (r2_full >= {1'b0, p}) ? (r2_full - {1'b0, p}) : r2_full[191:0];

    // 2r + a mod p
    wire [191:0] r2_plus_a;
    mod_add ADD (.a(r2), .b(a_reg), .p(p), .result(r2_plus_a));

    wire [191:0] r_next = b_reg[191] ? r2_plus_a : r2;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            r <= 0; a_reg <= 0; b_reg <= 0; count <= 0;
            busy <= 0; result <= 0; done <= 0;
        end else begin
            done <= 0;
            if (start) begin
                r     <= 0;
                a_reg <= a;
                b_reg <= b;
                count <= 8'd191;
                busy  <= 1;
            end else if (busy) begin
                r     <= r_next;
                b_reg <= b_reg << 1;
                if (count == 0) begin
                    busy   <= 0;
                    result <= r_next;
                    done   <= 1;
                end else begin
                    count <= count - 1;
                end
            end
        end
    end

endmodule
