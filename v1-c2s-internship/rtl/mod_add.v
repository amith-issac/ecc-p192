`timescale 1ns / 1ps

// (a + b) mod p, combinational. Inputs must already be < p.
// Unchanged from the original.
module mod_add(a,b,p,result);
input [191:0] a,b,p;
output [191:0] result;
wire [192:0] sum;

assign sum=a+b;
assign result = (sum>=p) ? (sum-p) : sum[191:0];
 
endmodule
