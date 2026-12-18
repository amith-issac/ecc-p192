// Modular multiplication over the P-192 prime: r = a * b mod P.
//
// Nine 64x64-bit partial products are added column by column, then reduced with
// the NIST fast reduction, which works because 2^192 = 2^64 + 1 (mod P).
// Pulse start for one cycle; done pulses when r is valid. Inputs must be less than P.
`default_nettype none

module fp_mul (
    input  wire         clk,
    input  wire         rst_n,  // synchronous, active low
    input  wire         start,
    input  wire [191:0] a,
    input  wire [191:0] b,
    output reg          done,
    output reg  [191:0] r
);
    localparam [191:0] P = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF;

    reg [191:0] a_reg, b_reg;
    reg         issuing;
    reg [3:0]   step;

    // Limb selection for each partial product, and whether it ends its column.
    reg [1:0] ai, bi;
    reg       column_end;
    always @(*) begin
        case (step)
            4'd0:    begin ai = 2'd0; bi = 2'd0; column_end = 1'b1; end
            4'd1:    begin ai = 2'd0; bi = 2'd1; column_end = 1'b0; end
            4'd2:    begin ai = 2'd1; bi = 2'd0; column_end = 1'b1; end
            4'd3:    begin ai = 2'd0; bi = 2'd2; column_end = 1'b0; end
            4'd4:    begin ai = 2'd1; bi = 2'd1; column_end = 1'b0; end
            4'd5:    begin ai = 2'd2; bi = 2'd0; column_end = 1'b1; end
            4'd6:    begin ai = 2'd1; bi = 2'd2; column_end = 1'b0; end
            4'd7:    begin ai = 2'd2; bi = 2'd1; column_end = 1'b1; end
            default: begin ai = 2'd2; bi = 2'd2; column_end = 1'b1; end
        endcase
    end

    wire [63:0] a_limb = (ai == 2'd0) ? a_reg[63:0] : (ai == 2'd1) ? a_reg[127:64] : a_reg[191:128];
    wire [63:0] b_limb = (bi == 2'd0) ? b_reg[63:0] : (bi == 2'd1) ? b_reg[127:64] : b_reg[191:128];

    // Multiplier pipeline: operands, product, product (extra register for DSP timing).
    reg [63:0]  mul_a, mul_b;
    reg [127:0] product_1, product_2;
    reg [2:0]   valid, ends, last;

    // Column accumulator. Finished 64-bit words shift into the top of "words".
    reg  [131:0] acc;
    reg  [319:0] words;
    wire [131:0] sum = acc + {4'd0, product_2};

    // Fast reduction.
    reg          fold_1, fold_2, fold_3;
    reg  [193:0] folded;
    reg  [192:0] partial;
    wire [63:0]  c3 = words[255:192];
    wire [63:0]  c4 = words[319:256];
    wire [63:0]  c5 = acc[63:0];
    wire [192:0] partial_minus_p = partial - {1'b0, P};

    always @(posedge clk) begin
        if (!rst_n) begin
            issuing <= 1'b0;
            step    <= 4'd0;
            valid   <= 3'd0;
            ends    <= 3'd0;
            last    <= 3'd0;
            fold_1  <= 1'b0;
            fold_2  <= 1'b0;
            fold_3  <= 1'b0;
            done    <= 1'b0;
        end else begin
            if (start) begin
                a_reg   <= a;
                b_reg   <= b;
                issuing <= 1'b1;
                step    <= 4'd0;
                acc     <= 132'd0;
            end else if (issuing) begin
                step <= step + 4'd1;
                if (step == 4'd8)
                    issuing <= 1'b0;
            end

            mul_a     <= a_limb;
            mul_b     <= b_limb;
            product_1 <= mul_a * mul_b;
            product_2 <= product_1;
            valid     <= {valid[1:0], issuing};
            ends      <= {ends[1:0], column_end};
            last      <= {last[1:0], issuing && (step == 4'd8)};

            if (valid[2]) begin
                if (ends[2]) begin
                    words <= {sum[63:0], words[319:64]};
                    acc   <= {64'd0, sum[131:64]};
                end else begin
                    acc <= sum;
                end
            end

            fold_1 <= last[2];
            fold_2 <= fold_1;
            fold_3 <= fold_2;
            done   <= fold_3;

            if (fold_1)
                folded <= {2'd0, words[191:0]}
                        + {2'd0, 64'd0, c3, c3}
                        + {2'd0, c4, c4, 64'd0}
                        + {2'd0, c5, c5, c5};
            if (fold_2)
                partial <= {1'b0, folded[191:0]}
                         + {1'b0, 126'd0, folded[193:192], 62'd0, folded[193:192]};
            if (fold_3)
                r <= partial_minus_p[192] ? partial[191:0] : partial_minus_p[191:0];
        end
    end
endmodule

`default_nettype wire
