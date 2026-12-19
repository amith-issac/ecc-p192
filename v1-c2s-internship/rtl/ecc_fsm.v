`timescale 1ns / 1ps

// Control FSM for Q = k * G, left-to-right (MSB first) double-and-add:
//
//     find the highest 1 bit of k; Q = G
//     for each lower bit i (down to and including bit 0):
//         Q = 2Q
//         if k[i] == 1:  Q = Q + G
//
// FIXES compared with the original:
//  - The original never looked at k: it doubled and added on every bit.
//    The FSM now gets the current bit (k_bit) and only adds on 1 bits.
//  - It now skips leading zero bits of k first (FIND_MSB), so it works
//    for any k, not only k with bit 191 set.
//  - The original stopped when bit_index reached 0 without processing
//    bit 0. Bit 0 is now processed (NEXT_BIT checks for 0 after the step).
//  - start_add / start_double are now one-clock pulses, and the FSM waits
//    in WAIT_ADD / WAIT_DOUBLE for the done pulse of the (now sequential)
//    point units.
//  - k = 0 is detected (k_zero) and finishes straight away.
//  - DONE goes back to LOAD on a new start, so several k values can be
//    run without a reset.
module ecc_fsm (
    input clk,
    input reset,
    input start,
    input k_bit,                // k[bit_index], from top_module
    input k_zero,               // k == 0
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
    parameter IDLE         = 4'd0;
    parameter LOAD         = 4'd1;
    parameter FIND_MSB     = 4'd2;
    parameter POINT_DOUBLE = 4'd3;
    parameter WAIT_DOUBLE  = 4'd4;
    parameter POINT_ADD    = 4'd5;
    parameter WAIT_ADD     = 4'd6;
    parameter NEXT_BIT     = 4'd7;
    parameter DONE         = 4'd8;

    reg [3:0] current_state, next_state;
    reg       dec_index;    // move bit_index down by one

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
            bit_index <= 8'd191;  // scalar k is 192-bit
        else if (current_state == LOAD)
            bit_index <= 8'd191;
        else if (dec_index)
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
        dec_index = 0;
        next_state = current_state;

        case (current_state)
            IDLE: begin
                if (start)
                    next_state = LOAD;
            end

            LOAD: begin
                load_k = 1;         // top_module copies k
                load_point = 1;     // Q = G
                next_state = FIND_MSB;
            end

            // Skip leading zeros. The first 1 bit is covered by Q = G.
            FIND_MSB: begin
                if (k_zero)
                    next_state = DONE;          // 0*G: point at infinity
                else if (k_bit) begin
                    if (bit_index == 0)
                        next_state = DONE;      // k = 1
                    else begin
                        dec_index = 1;
                        next_state = POINT_DOUBLE;
                    end
                end else
                    dec_index = 1;              // stay, look at next bit
            end

            POINT_DOUBLE: begin
                start_double = 1;               // one-clock pulse
                next_state = WAIT_DOUBLE;
            end

            WAIT_DOUBLE: begin
                if (done_double) begin
                    if (k_bit)
                        next_state = POINT_ADD; // bit is 1: also add G
                    else
                        next_state = NEXT_BIT;
                end
            end

            POINT_ADD: begin
                start_add = 1;                  // one-clock pulse
                next_state = WAIT_ADD;
            end

            WAIT_ADD: begin
                if (done_add)
                    next_state = NEXT_BIT;
            end

            NEXT_BIT: begin
                if (bit_index == 0)
                    next_state = DONE;          // bit 0 was just processed
                else begin
                    dec_index = 1;
                    next_state = POINT_DOUBLE;
                end
            end

            DONE: begin
                done = 1;                       // stays high until a new start
                if (start)
                    next_state = LOAD;
            end

            default: next_state = IDLE;
        endcase
    end

endmodule
