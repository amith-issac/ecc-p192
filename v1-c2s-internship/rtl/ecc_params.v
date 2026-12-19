`timescale 1ns / 1ps

//R  = 2**192
//a_mont  = (a * R) % p
//b_mont  = (b * R) % p
//Gx_mont = (Gx * R) % p
//Gy_mont = (Gy * R) % p
//R_mod_p = R % p
//p_inv   = -pow(p, -1, R) % rcmos

// NIST P-192 curve: y^2 = x^3 + a*x + b (mod p), base point G = (Gx, Gy).
// FIX: the constants used to be set in an `initial` block on output regs.
// An initial block is ignored or treated loosely by synthesis tools, so
// they are now plain constant assigns, which every tool treats the same.
module ecc_params(p,a,b,Gx,Gy);
output [191:0] p,a,b,Gx,Gy;

assign p  = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF;
assign a  = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFC;
assign b  = 192'h64210519E59C80E70FA7E9AB72243049FEB8DEECC146B9B1;
assign Gx = 192'h188DA80EB03090F67CBF20EB43A18800F4FF0AFD82FF1012;
assign Gy = 192'h07192B95FFC8DA78631011ED6B24CDD573F977A11E794811;

endmodule
