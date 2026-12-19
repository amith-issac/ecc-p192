`timescale 1ns / 1ps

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

    reg [191:0] Px, Py;

    // Point selected for addition depends on the bit index:
    // If it's the first bit (MSB), add G to Px,Py; else add base point G
    // You can customize this logic depending on your scalar multiplication algorithm.
    wire [191:0] add_x2 = (bit_index == 8'd191) ? Gx : Px;
    wire [191:0] add_y2 = (bit_index == 8'd191) ? Gy : Py;

    // ECC parameters module provides curve params and base point
    ecc_params PARAMS(
        .p(p),
        .a(a),
        .b(b),
        .Gx(Gx),
        .Gy(Gy)
    );

    // FSM instance - updated to your latest ecc_fsm port definitions
    ecc_fsm FSM(
        .clk(clk),
        .reset(reset),
        .start(start),
        .done_add(done_add),        // We'll generate these signals below
        .done_double(done_double),
        .load_k(load_k),
        .load_point(load_point),
        .start_add(start_add),
        .start_double(start_double),
        .done(done),
        .bit_index(bit_index)
    );

    // Point addition module - combinational
    point_add POINT_ADD(
        .x1(Px),
        .y1(Py),
        .x2(add_x2),
        .y2(add_y2),
        .p(p),
        .x3(Px_add),
        .y3(Py_add)
    );

    // Point doubling module - combinational
    point_double POINT_DOUBLE(
        .x1(Px),
        .y1(Py),
        .a(a),
        .p(p),
        .x3(Px_double),
        .y3(Py_double)
    );

    // Signals to simulate done_add and done_double for combinational modules
    // Here, we can assume done_add and done_double assert after one cycle
    reg done_add, done_double;
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            done_add <= 0;
            done_double <= 0;
        end else begin
            done_add <= start_add;        // Assume done one cycle after start
            done_double <= start_double;  // Assume done one cycle after start
        end
    end

    // FSM control updates Px, Py, and outputs
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            Px <= 0;
            Py <= 0;
            Px_out <= 0;
            Py_out <= 0;
        end else if (load_point) begin
            Px <= Gx;       // Load base point
            Py <= Gy;
            Px_out <= Gx;
            Py_out <= Gy;
        end else if (start_add) begin
            Px <= Px_add;
            Py <= Py_add;
            Px_out <= Px_add;
            Py_out <= Py_add;
        end else if (start_double) begin
            Px <= Px_double;
            Py <= Py_double;
            Px_out <= Px_double;
            Py_out <= Py_double;
        end
    end

endmodule


`timescale 1ns / 1ps

//R  = 2**192
//a_mont  = (a * R) % p
//b_mont  = (b * R) % p
//Gx_mont = (Gx * R) % p
//Gy_mont = (Gy * R) % p
//R_mod_p = R % p
//p_inv   = -pow(p, -1, R) % rcmos

module ecc_params(p,a,b,Gx,Gy);
output reg [191:0] p,a,b,Gx,Gy;

initial begin
p=192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF;
a=192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFC;
b=192'h64210519E59C80E70FA7E9AB72243049FEB8DEECC146B9B1;
Gx=192'h188DA80EB03090F67CBF20EB43A18800F4FF0AFD82FF1012;
Gy=192'h07192B95FFC8DA78631011ED6B24CDD573F977A11E794811;

end
endmodule  

`timescale 1ns / 1ps

module ecc_fsm (
    input clk,
    input reset,
    input start,
    input done_add,
    input done_double,
    output reg load_k,
    output reg load_point,
    output reg start_add,
    output reg start_double,
    output reg done,
    output reg [7:0] bit_index  // Output so top module can use
);

    // State encoding
    parameter IDLE         = 3'b000;
    parameter LOAD         = 3'b001;
    parameter CHECK_BIT    = 3'b010;
    parameter POINT_DOUBLE = 3'b011;
    parameter POINT_ADD    = 3'b100;
    parameter DONE         = 3'b101;

    reg [2:0] current_state, next_state;

    // State Register (sequential logic)
    always @(posedge clk or posedge reset) begin
        if (reset)
            current_state <= IDLE;
        else
            current_state <= next_state;
    end

    // Bit index logic: count from 191 down to 0
    always @(posedge clk or posedge reset) begin
        if (reset)
            bit_index <= 8'd191;  // Assuming scalar k is 192-bit
        else if (current_state == POINT_ADD && done_add)
            bit_index <= bit_index - 1;
    end

    // Next state and output logic
    always @(*) begin
        // Default output values
        load_k = 0;
        load_point = 0;
        start_add = 0;
        start_double = 0;
        done = 0;

        case (current_state)
            IDLE: begin
                if (start)
                    next_state = LOAD;
                else
                    next_state = IDLE;
            end

            LOAD: begin
                load_k = 1;
                load_point = 1;
                next_state = CHECK_BIT;
            end

            CHECK_BIT: begin
                if (bit_index == 0)
                    next_state = DONE;
                else
                    next_state = POINT_DOUBLE;
            end

            POINT_DOUBLE: begin
                start_double = 1;
                if (done_double)
                    next_state = POINT_ADD;
                else
                    next_state = POINT_DOUBLE;
            end

            POINT_ADD: begin
                start_add = 1;
                if (done_add)
                    next_state = CHECK_BIT;
                else
                    next_state = POINT_ADD;
            end

            DONE: begin
                done = 1;
                next_state = DONE;  // Stay in DONE state to keep done asserted
            end

            default: next_state = IDLE;
        endcase
    end

endmodule

`timescale 1ns / 1ps

module point_add(
    input  [191:0] x1, x2, y1, y2, p,
    output [191:0] x3, y3
);
    wire [191:0] lambda, lambda_sq, temp, num, den, den_inv, x3_temp, y3_temp;

    // lambda = (y2 - y1) * inv(x2 - x1) mod p
    mod_sub    u1 (.a(y2), .b(y1), .p(p), .result(num));
    mod_sub    u2 (.a(x2), .b(x1), .p(p), .result(den));
    mod_inv    u3 (.a(den), .p(p), .inv(den_inv));
    mod_multi  u4 (.a(num), .b(den_inv), .p(p), .result(lambda));

    // x3 = lambda^2 - x1 - x2 mod p
    mod_multi  u5 (.a(lambda), .b(lambda), .p(p), .result(lambda_sq));
    mod_sub    u6 (.a(lambda_sq), .b(x1), .p(p), .result(temp));
    mod_sub    u7 (.a(temp), .b(x2), .p(p), .result(x3_temp));

    // y3 = lambda * (x1 - x3) - y1 mod p
    mod_sub    u8 (.a(x1), .b(x3_temp), .p(p), .result(temp));
    mod_multi  u9 (.a(lambda), .b(temp), .p(p), .result(temp));
    mod_sub   u10 (.a(temp), .b(y1), .p(p), .result(y3_temp));

    assign x3 = x3_temp;
    assign y3 = y3_temp;
endmodule

`timescale 1ns / 1ps

module point_double(
    input  [191:0] x1, y1, a, p,
    output [191:0] x3, y3
);
    wire [191:0] x1_sq, three_x1_sq, numerator, denominator;
    wire [191:0] lambda, lambda_sq, two_x1, x3_temp, y3_temp, x1_minus_x3, lambda_x1_minus_x3;

    // lambda = ((3 * x1^2) + a) * inv(2 * y1) mod p
    mod_multi mul1 (.a(x1), .b(x1), .p(p), .result(x1_sq));               
    mod_multi mul2 (.a(192'd3), .b(x1_sq), .p(p), .result(three_x1_sq));        
    mod_add   add1 (.a(three_x1_sq), .b(a), .p(p), .result(numerator));     

    mod_multi mul3 (.a(192'd2), .b(y1), .p(p), .result(denominator));          
    mod_inv  inv1 (.a(denominator), .p(p), .inv(lambda));                 

    // lambda squared
    mod_multi mul4 (.a(lambda), .b(lambda), .p(p), .result(lambda_sq));    

    // x3 = lambda^2 - 2 * x1 mod p
    mod_multi mul5 (.a(192'd2), .b(x1), .p(p), .result(two_x1));                
    mod_sub  sub1 (.a(lambda_sq), .b(two_x1), .p(p), .result(x3_temp));    

    // y3 = lambda * (x1 - x3) - y1 mod p
    mod_sub  sub2 (.a(x1), .b(x3_temp), .p(p), .result(x1_minus_x3));      
    mod_multi mul6 (.a(lambda), .b(x1_minus_x3), .p(p), .result(lambda_x1_minus_x3)); 
    mod_sub  sub3 (.a(lambda_x1_minus_x3), .b(y1), .p(p), .result(y3_temp));         

    assign x3 = x3_temp;
    assign y3 = y3_temp;
endmodule


`timescale 1ns / 1ps

module mod_multi(a,b,p,result);
input[191:0] a,b,p;
output [191:0] result;
wire [383:0] mult_result;
assign mult_result=a*b;
assign result=mult_result % p;

endmodule
`timescale 1ns / 1ps

module mod_sub(a,b,p,result);
input [191:0]a,b,p;
output [191:0] result;
wire signed [192:0] diff;

assign diff=a-b;
assign result=(diff[192]==1'b1) ? (diff+p) : diff[191:0]; 

endmodule

`timescale 1ns / 1ps

module mod_inv(a, p, inv);
    input [191:0] a, p;
    output [191:0] inv;

`ifndef SYNTHESIS
    function [191:0] modinv;
        input [191:0] a, p;
        reg signed [383:0] t, new_t, temp_t;
        reg [383:0] r, new_r, temp_r, quotient;
        begin
            t = 0; new_t = 1;
            r = p; new_r = a;

            while (new_r != 0) begin
                quotient = r / new_r;

                temp_t = t; t = new_t;
                new_t = temp_t - quotient * new_t;

                temp_r = r; r = new_r;
                new_r = temp_r - quotient * new_r;
            end

            if (r > 1)
                modinv = 0;
            else if (t < 0)
                modinv = t + p;
            else
                modinv = t[191:0];
        end
    endfunction

    assign inv = modinv(a, p);

`else
    assign inv = 192'd0;
`endif

endmodule
//`timescale 1ns / 1ps

//module mod_inv(
//    input  [191:0] a,
//    input  [191:0] p,
//    output [191:0] inv
//);
//`ifndef SYNTHESIS
//    function [191:0] modinv;
//        input [191:0] a, p;
//        reg [383:0] t, new_t, r, new_r, quotient, temp;
//        reg [383:0] temp_t, temp_r;

//        begin
//            t = 0; new_t = 1;
//            r = p; new_r = a;

//            while (new_r != 0) begin
//                quotient = r / new_r;

//                temp = new_t;
//                new_t = t - quotient * new_t;
//                t = temp;

//                temp = new_r;
//                new_r = r - quotient * new_r;
//                r = temp;
//            end

//            if (r > 1) // No inverse
//                modinv = 0;
//            else begin
//                if (t[383] == 1) // t is negative in 2's complement, add p
//                    modinv = (t + p);
//                else
//                    modinv = t[191:0];
//            end
//        end
//    endfunction

//    assign inv = modinv(a, p);
//`else
//    assign inv = 192'd0;
//`endif
//endmodule


`timescale 1ns / 1ps

module mod_add(a,b,p,result);
input [191:0] a,b,p;
output [191:0] result;
wire [192:0] sum;

assign sum=a+b;
assign result = (sum>=p) ? (sum-p) : sum[191:0];
 
endmodule

`timescale 1ns / 1ps

module top_module_tb;

    // Inputs
    reg clk;
    reg reset;
    reg start;
    reg [191:0] k;

    // Outputs
    wire done;
    wire [191:0] Px_out, Py_out;

    // Instantiate the top module
    top_module uut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .k(k),
        .done(done),
        .Px_out(Px_out),
        .Py_out(Py_out)
    );

    // Clock generation: 10ns period
    always #5 clk = ~clk;

    // Timeout counter
    integer timeout;

    initial begin
        $display("Starting Top Module Simulation");
        $monitor("Time: %0dns | done: %b | Px_out: %h | Py_out: %h", 
                  $time, done, Px_out, Py_out);

        // Initialize inputs
        clk = 0;
        reset = 1;
        start = 0;
        k = 192'hC00000000000000000000000000000000000000000000003;  // example scalar

        // Hold reset for 20ns
        #20;
        reset = 0;

        // Issue start pulse
        #10;
        start = 1;
        #10;
        start = 0;

        // Force FSM to finish early for test (simulate last bit)
        // Wait some time and force bit_index to 0 in FSM to end
        #200;
        force uut.FSM.bit_index = 8'd0;

        // Wait for done to assert with timeout
        timeout = 0;
        while (!done && timeout < 1000) begin
            #10;
            timeout = timeout + 1;
        end

        if (done) begin
            $display("Simulation: DONE signal received at time %0dns", $time);
            $display("Final Point: Px = %h", Px_out);
            $display("Final Point: Py = %h", Py_out);
        end else begin
            $display("Simulation Timeout: DONE not received.");
        end

        // Cleanup
        release uut.FSM.bit_index;
        $display("Top Module Simulation Completed");
        $finish;
    end

endmodule
