`timescale 1ns / 1ps

// (a - b) mod p, combinational. Inputs must already be < p.
// The subtraction is done 193 bits wide, so diff[192] is the borrow:
// if a < b the raw difference is negative and we add p back.
// Logic unchanged from the original (only comments added).
module mod_sub(a,b,p,result);
input [191:0]a,b,p;
output [191:0] result;
wire signed [192:0] diff;

assign diff=a-b;
assign result=(diff[192]==1'b1) ? (diff+p) : diff[191:0]; 

endmodule
