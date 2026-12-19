`timescale 1ns / 1ps

// Scalar multiplication Q = k * G on NIST P-192.
// Pulse start for one clock with k valid; done goes high when
// (Px_out, Py_out) = k*G and stays high until the next start.
// k must be in 1 .. n-1 (n = order of G). k = 0 gives (0, 0), which
// stands for the point at infinity (it is not a point on the curve).
module top_module(
    input clk,
    input reset,
    input start,
    input [191:0] k,          // Scalar multiplier input
    output done,
    output reg [191:0] Px_out,
    output reg [191:0] Py_out
);

    // Internal wires
    wire [7:0] bit_index;
    wire [191:0] p, a, b, Gx, Gy;
    wire start_add, start_double, load_k, load_point;
    wire [191:0] Px_add, Py_add, Px_double, Py_double;
    wire done_add, done_double;   // FIX: declared before use (were used before declaration)

    reg [191:0] Px, Py;           // running point Q
    reg [191:0] k_reg;            // FIX: k is now stored and used

    wire k_bit  = k_reg[bit_index];
    wire k_zero = (k_reg == 192'd0);

    // ECC parameters module provides curve params and base point
    ecc_params PARAMS(
        .p(p),
        .a(a),
        .b(b),
        .Gx(Gx),
        .Gy(Gy)
    );

    ecc_fsm FSM(
        .clk(clk),
        .reset(reset),
        .start(start),
        .k_bit(k_bit),
        .k_zero(k_zero),
        .done_add(done_add),
        .done_double(done_double),
        .load_k(load_k),
        .load_point(load_point),
        .start_add(start_add),
        .start_double(start_double),
        .done(done),
        .bit_index(bit_index)
    );

    // Point addition: Q + G.
    // FIX: the original added G to G on the first bit and Q to Q on all
    // other bits (adding a point to itself is a doubling, and the
    // addition formula divides by zero there). Double-and-add always
    // adds the base point G.
    point_add POINT_ADD(
        .clk(clk),
        .reset(reset),
        .start(start_add),
        .x1(Px),
        .y1(Py),
        .x2(Gx),
        .y2(Gy),
        .p(p),
        .x3(Px_add),
        .y3(Py_add),
        .done(done_add)
    );

    // Point doubling: 2Q
    point_double POINT_DOUBLE(
        .clk(clk),
        .reset(reset),
        .start(start_double),
        .x1(Px),
        .y1(Py),
        .a(a),
        .p(p),
        .x3(Px_double),
        .y3(Py_double),
        .done(done_double)
    );

    // FIX: the original faked done_add/done_double one clock after start
    // and copied the result on every clock that start_add/start_double was
    // high. Q is now updated once, on the done pulse of each unit.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            k_reg <= 0;
            Px <= 0;
            Py <= 0;
            Px_out <= 0;
            Py_out <= 0;
        end else begin
            if (load_k)
                k_reg <= k;

            if (load_point) begin
                if (k == 192'd0) begin      // 0*G = point at infinity, shown as (0,0)
                    Px <= 0;     Py <= 0;
                    Px_out <= 0; Py_out <= 0;
                end else begin
                    Px <= Gx;    Py <= Gy;  // Load base point
                    Px_out <= Gx; Py_out <= Gy;
                end
            end else if (done_double) begin
                Px <= Px_double;
                Py <= Py_double;
                Px_out <= Px_double;
                Py_out <= Py_double;
            end else if (done_add) begin
                Px <= Px_add;
                Py <= Py_add;
                Px_out <= Px_add;
                Py_out <= Py_add;
            end
        end
    end

endmodule
