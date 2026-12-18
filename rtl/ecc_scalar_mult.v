// P-192 scalar multiplication: (rx, ry) = k * (px, py).
//
// Every key bit runs one doubling and one addition with the same complete
// formula (Renes, Costello and Batina 2015, algorithm 4). That formula has no special
// cases, so k = 0, k >= the group order and the point at infinity all work, and
// the instruction sequence does not depend on k.
//
// Pulse start for one cycle while busy is low. valid pulses when the result is
// ready; the result then holds until the next one. The input point must be on
// the curve with coordinates below P. This is not checked.
`default_nettype none

module ecc_scalar_mult (
    input  wire         clk,
    input  wire         rst_n,      // synchronous, active low
    input  wire         start,
    input  wire [191:0] k,
    input  wire [191:0] px,
    input  wire [191:0] py,
    output wire         busy,
    output reg          valid,
    output reg          infinity,   // result is the point at infinity (rx = ry = 0)
    output reg  [191:0] rx,
    output reg  [191:0] ry
);
    localparam [191:0] CURVE_B = 192'h64210519E59C80E70FA7E9AB72243049FEB8DEECC146B9B1;
    // P - 2: by Fermat's little theorem, z^(P-2) is the inverse of z.
    localparam [191:0] INV_EXP = 192'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFD;

    // Register names used by the microcode. X1..Z1 is the accumulator, X3..Z3 the
    // result, X2..Z2 the second operand. The accumulator and result swap banks.
    localparam [3:0] X1 = 4'd0,  Y1 = 4'd1,  Z1 = 4'd2,  CB = 4'd3;
    localparam [3:0] X3 = 4'd4,  Y3 = 4'd5,  Z3 = 4'd6;
    localparam [3:0] X2 = 4'd8,  Y2 = 4'd9,  Z2 = 4'd10;
    localparam [3:0] T0 = 4'd11, T1 = 4'd12, T2 = 4'd13, T3 = 4'd14, T4 = 4'd15;

    localparam [1:0] ADD = 2'd0, SUB = 2'd1, MUL = 2'd2;

    localparam [2:0] IDLE = 3'd0, LOAD = 3'd1, READ = 3'd2, EXEC = 3'd3, WAIT = 3'd4;
    localparam [1:0] LOOP = 2'd0, SQUARE = 2'd1, TIMES_Z = 2'd2, AFFINE = 2'd3;

    wire [191:0] inv_exp = INV_EXP;

    reg [2:0]   state;
    reg [1:0]   phase;
    reg [5:0]   pc;
    reg [7:0]   index;
    reg         bank;
    reg         doubling;
    reg         first;      // first squaring of the inversion, or first affine product
    reg [191:0] k_reg, px_reg, py_reg;

    // ---- Microcode: complete point addition for a = -3 ----
    reg [13:0] micro;
    always @(*) begin
        case (pc)
            6'd0:    micro = {MUL, T0, X1, X2};
            6'd1:    micro = {MUL, T1, Y1, Y2};
            6'd2:    micro = {MUL, T2, Z1, Z2};
            6'd3:    micro = {ADD, T3, X1, Y1};
            6'd4:    micro = {ADD, T4, X2, Y2};
            6'd5:    micro = {MUL, T3, T3, T4};
            6'd6:    micro = {ADD, T4, T0, T1};
            6'd7:    micro = {SUB, T3, T3, T4};
            6'd8:    micro = {ADD, T4, Y1, Z1};
            6'd9:    micro = {ADD, X3, Y2, Z2};
            6'd10:   micro = {MUL, T4, T4, X3};
            6'd11:   micro = {ADD, X3, T1, T2};
            6'd12:   micro = {SUB, T4, T4, X3};
            6'd13:   micro = {ADD, X3, X1, Z1};
            6'd14:   micro = {ADD, Y3, X2, Z2};
            6'd15:   micro = {MUL, X3, X3, Y3};
            6'd16:   micro = {ADD, Y3, T0, T2};
            6'd17:   micro = {SUB, Y3, X3, Y3};
            6'd18:   micro = {MUL, Z3, CB, T2};
            6'd19:   micro = {SUB, X3, Y3, Z3};
            6'd20:   micro = {ADD, Z3, X3, X3};
            6'd21:   micro = {ADD, X3, X3, Z3};
            6'd22:   micro = {SUB, Z3, T1, X3};
            6'd23:   micro = {ADD, X3, T1, X3};
            6'd24:   micro = {MUL, Y3, CB, Y3};
            6'd25:   micro = {ADD, T1, T2, T2};
            6'd26:   micro = {ADD, T2, T1, T2};
            6'd27:   micro = {SUB, Y3, Y3, T2};
            6'd28:   micro = {SUB, Y3, Y3, T0};
            6'd29:   micro = {ADD, T1, Y3, Y3};
            6'd30:   micro = {ADD, Y3, T1, Y3};
            6'd31:   micro = {ADD, T1, T0, T0};
            6'd32:   micro = {ADD, T0, T1, T0};
            6'd33:   micro = {SUB, T0, T0, T2};
            6'd34:   micro = {MUL, T1, T4, Y3};
            6'd35:   micro = {MUL, T2, T0, Y3};
            6'd36:   micro = {MUL, Y3, X3, Z3};
            6'd37:   micro = {ADD, Y3, Y3, T2};
            6'd38:   micro = {MUL, X3, T3, X3};
            6'd39:   micro = {SUB, X3, X3, T1};
            6'd40:   micro = {MUL, Z3, T4, Z3};
            6'd41:   micro = {MUL, T1, T3, T0};
            default: micro = {ADD, Z3, Z3, T1};
        endcase
    end

    // ---- Current instruction ----
    reg [13:0] instr;
    always @(*) begin
        case (phase)
            LOOP:    instr = micro;
            SQUARE:  instr = first ? {MUL, T1, Z1, Z1} : {MUL, T1, T1, T1};
            TIMES_Z: instr = {MUL, T1, T1, Z1};
            default: instr = first ? {MUL, T0, X1, T1} : {MUL, T2, Y1, T1};
        endcase
    end
    wire [1:0] op  = instr[13:12];
    wire [3:0] dst = instr[11:8];
    wire [3:0] s1  = instr[7:4];
    wire [3:0] s2  = instr[3:0];

    // ---- Name to physical register ----
    // 0-2 and 4-6: the two banks, 8-10: input point, the rest: fixed.
    wire [3:0] dst_addr = (dst[3:2] == 2'd1) ? {1'b0, ~bank, dst[1:0]} : dst;
    wire [3:0] s1_addr  = (s1[1:0] == 2'd3 || s1[3:2] == 2'd3) ? s1 :
                          (s1[3:2] == 2'd0) ? {1'b0, bank, s1[1:0]} :
                          (s1[3:2] == 2'd1) ? {1'b0, ~bank, s1[1:0]} :
                          doubling ? {1'b0, bank, s1[1:0]} : s1;
    wire [3:0] s2_addr  = (s2[1:0] == 2'd3 || s2[3:2] == 2'd3) ? s2 :
                          (s2[3:2] == 2'd0) ? {1'b0, bank, s2[1:0]} :
                          (s2[3:2] == 2'd1) ? {1'b0, ~bank, s2[1:0]} :
                          doubling ? {1'b0, bank, s2[1:0]} : s2;

    // ---- Arithmetic ----
    reg  [191:0] op_a, op_b;
    wire [191:0] addsub_r, mul_r;
    wire         mul_done;
    wire         mul_start = (state == EXEC) && (op == MUL);

    fp_addsub u_addsub (.sub(op == SUB), .a(op_a), .b(op_b), .r(addsub_r));
    fp_mul u_mul (.clk(clk), .rst_n(rst_n), .start(mul_start),
                  .a(op_a), .b(op_b), .done(mul_done), .r(mul_r));

    // ---- Register file ----
    reg [191:0] regs [0:15];
    reg [191:0] load_data;
    reg [3:0]   load_addr;
    always @(*) begin
        case (pc)
            6'd0:    begin load_addr = 4'd0;  load_data = 192'd0;  end  // accumulator = (0 : 1 : 0)
            6'd1:    begin load_addr = 4'd1;  load_data = 192'd1;  end
            6'd2:    begin load_addr = 4'd2;  load_data = 192'd0;  end
            6'd3:    begin load_addr = CB;    load_data = CURVE_B; end
            6'd4:    begin load_addr = X2;    load_data = px_reg;  end
            6'd5:    begin load_addr = Y2;    load_data = py_reg;  end
            default: begin load_addr = Z2;    load_data = 192'd1;  end
        endcase
    end

    wire         finish = (state == EXEC && op != MUL) || (state == WAIT && mul_done);
    wire         write  = (state == LOAD) || finish;
    wire [3:0]   waddr  = (state == LOAD) ? load_addr : dst_addr;
    wire [191:0] wdata  = (state == LOAD) ? load_data : (state == WAIT) ? mul_r : addsub_r;

    always @(posedge clk) begin
        if (write)
            regs[waddr] <= wdata;
    end

    // ---- Control ----
    assign busy = (state != IDLE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state    <= IDLE;
            valid    <= 1'b0;
            infinity <= 1'b0;
            rx       <= 192'd0;
            ry       <= 192'd0;
        end else begin
            valid <= 1'b0;
            case (state)
                IDLE: if (start) begin
                    k_reg    <= k;
                    px_reg   <= px;
                    py_reg   <= py;
                    pc       <= 6'd0;
                    index    <= 8'd191;
                    bank     <= 1'b0;
                    doubling <= 1'b1;
                    first    <= 1'b0;
                    phase    <= LOOP;
                    state    <= LOAD;
                end
                LOAD: begin
                    pc <= pc + 6'd1;
                    if (pc == 6'd6) begin
                        pc    <= 6'd0;
                        state <= READ;
                    end
                end
                READ: begin
                    op_a  <= regs[s1_addr];
                    op_b  <= regs[s2_addr];
                    state <= EXEC;
                end
                EXEC: state <= (op == MUL) ? WAIT : READ;
                WAIT: if (mul_done) state <= READ;
                default: state <= IDLE;
            endcase

            // Choose the next instruction when the current one finishes.
            if (finish) begin
                case (phase)
                    LOOP: begin
                        pc <= pc + 6'd1;
                        if (pc == 6'd42) begin
                            pc       <= 6'd0;
                            doubling <= ~doubling;
                            if (doubling) begin
                                bank <= ~bank;
                            end else begin
                                // Always add; keep the sum only if the key bit is 1.
                                bank  <= bank ^ k_reg[191];
                                k_reg <= {k_reg[190:0], 1'b0};
                                index <= index - 8'd1;
                                if (index == 8'd0) begin
                                    phase <= SQUARE;
                                    first <= 1'b1;
                                    index <= 8'd190;
                                end
                            end
                        end
                    end
                    SQUARE: begin
                        first <= 1'b0;
                        if (inv_exp[index]) begin
                            phase <= TIMES_Z;
                        end else begin
                            index <= index - 8'd1;
                        end
                    end
                    TIMES_Z: begin
                        index <= index - 8'd1;
                        phase <= SQUARE;
                        if (index == 8'd0) begin
                            phase <= AFFINE;
                            first <= 1'b1;
                        end
                    end
                    default: begin
                        first <= 1'b0;
                        if (first) begin
                            rx <= mul_r;
                            // op_b is the inverse of Z, which is 0 only when Z = 0.
                            infinity <= (op_b == 192'd0);
                        end else begin
                            ry    <= mul_r;
                            valid <= 1'b1;
                            state <= IDLE;
                        end
                    end
                endcase
            end
        end
    end
endmodule

`default_nettype wire
