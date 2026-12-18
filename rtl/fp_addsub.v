// Modular addition and subtraction over the P-192 prime. Combinational.
// Inputs must be less than P.
`default_nettype none

module fp_addsub (
    input  wire         sub,    // 0: a + b mod P, 1: a - b mod P
    input  wire [191:0] a,
    input  wire [191:0] b,
    output wire [191:0] r
);
    localparam [191:0] P = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF;

    // One extra bit keeps the carry of an addition or the borrow of a subtraction.
    wire [192:0] raw       = sub ? ({1'b0, a} - {1'b0, b}) : ({1'b0, a} + {1'b0, b});
    wire [192:0] corrected = sub ? (raw + {1'b0, P}) : (raw - {1'b0, P});
    wire         use_raw   = sub ? ~raw[192] : corrected[192];

    assign r = use_raw ? raw[191:0] : corrected[191:0];
endmodule

`default_nettype wire
