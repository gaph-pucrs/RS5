/*!\file vectorDiv.sv
 *
 * Willian Nunes    <willian.nunes@edu.pucrs.br>
 * Angelo Dal Zotto <angelo.dalzotto@edu.pucrs.br>
 * Marcos Sartori   <marcos.sartori@acad.pucrs.br>
 * Ney Calazans     <ney.calazans@ufsc.br>
 * Fernando Moraes  <fernando.moraes@pucrs.br>
 * GAPH - Hardware Design Support Group
 * PUCRS - Pontifical Catholic University of Rio Grande do Sul <https://pucrs.br/>
 *
 * \brief
 * Partitioned divider of the 32 bit slices of one or two lanes.
 *
 * \detailed
 * Divides the four bytes, the two halfwords or the word of a slice at
 * once, as SEW selects, with the radix 2 restoring algorithm of div.sv:
 * SEW iterations, SEW + 3 cycles per slice. With two lanes it divides the
 * slice of each lane in turn and keeps the result of the first one. Adders and negators are shared by
 * all widths: each one is a single carry chain with a separator bit between
 * bytes, which either stops the carry at an element boundary (and injects
 * the carry-in of the next element) or lets it through inside an element.
 * Division by zero, by one and the signed overflow are resolved per
 * element at the output, as in div.sv, but the latency stays the same for
 * them. The handshake is the one of div.sv: hold_o is high from the cycle
 * enable_i rises until the cycle the results of all lanes are ready.
 */

`include "../RS5_pkg.sv"

module vectorDiv
    import RS5_pkg::*;
#(
    /* Lanes served, 1 or 2: one pass per lane */
    parameter int LANES = 2
) (
    input  logic                clk,
    input  logic                reset_n,

    /* The 32 bit slice of each lane */
    input  logic [32*LANES-1:0] first_operand_i,
    input  logic [32*LANES-1:0] second_operand_i,
    input  vew_e                vsew_i,

    input  logic                enable_i,
    input  logic                signed_i,
    /* The remainder instead of the quotient */
    input  logic                remainder_i,

    output logic                hold_o,

    output logic [32*LANES-1:0] result_o
);

//////////////////////////////////////////////////////////////////////////////
// Lane of the pass
//////////////////////////////////////////////////////////////////////////////

    localparam int LANE_BITS = (LANES > 1) ? $clog2(LANES) : 1;

    logic [LANE_BITS-1:0] lane;
    logic                 last_lane;
    logic [31:0]          first_operand;
    logic [31:0]          second_operand;

    assign last_lane      = (32'(lane) == LANES-1);
    assign first_operand  = first_operand_i [(32*lane)+:32];
    assign second_operand = second_operand_i[(32*lane)+:32];

//////////////////////////////////////////////////////////////////////////////
// Element layout
//////////////////////////////////////////////////////////////////////////////

    /* boundary[k]: bytes k and k+1 belong to different elements */
    logic [2:0] boundary;

    /* Each bit of a byte flag replicated to the bytes of its element, by AND of the bytes (element_all) or by
     * the flag of its top byte (element_top) */
    function automatic logic [3:0] element_all(input logic [3:0] byte_flags, input vew_e sew);
        logic [3:0] element_flags;
        unique case (sew)
            EW8:     element_flags = byte_flags;
            EW16:    element_flags = {{2{byte_flags[3] & byte_flags[2]}}, {2{byte_flags[1] & byte_flags[0]}}};
            default: element_flags = {4{&byte_flags}};
        endcase
        return element_flags;
    endfunction

    function automatic logic [3:0] element_top(input logic [3:0] byte_flags, input vew_e sew);
        logic [3:0] element_flags;
        unique case (sew)
            EW8:     element_flags = byte_flags;
            EW16:    element_flags = {{2{byte_flags[3]}}, {2{byte_flags[1]}}};
            default: element_flags = {4{byte_flags[3]}};
        endcase
        return element_flags;
    endfunction

    /* Conditional negation of each element: value ^ negative + negative, with negative per byte. A separator
     * with sep_a = sep_b = negative stops the carry and adds the carry-in of the next element; sep_a = 1,
     * sep_b = 0 propagates it */
    function automatic logic [31:0] negate(input logic [31:0] value, input logic [3:0] negative,
                                           input logic [2:0] boundaries);
        logic [31:0] inverted;
        logic [2:0]  sep_a, sep_b;
        /* verilator lint_off UNUSEDSIGNAL */
        logic [34:0] sum;   /* the separator bits are dropped */
        /* verilator lint_on UNUSEDSIGNAL */
        for (int k = 0; k < 4; k++)
            inverted[(8*k)+:8] = value[(8*k)+:8] ^ {8{negative[k]}};
        for (int k = 0; k < 3; k++) begin
            sep_a[k] = boundaries[k] ? negative[k+1] : 1'b1;
            sep_b[k] = boundaries[k] ? negative[k+1] : 1'b0;
        end
        sum = {inverted[31:24], sep_a[2], inverted[23:16], sep_a[1], inverted[15:8], sep_a[0], inverted[7:0]}
            + {8'b0,            sep_b[2], 8'b0,            sep_b[1], 8'b0,           sep_b[0], 8'b0}
            + 35'(negative[0]);
        return {sum[34:27], sum[25:18], sum[16:9], sum[7:0]};
    endfunction

    always_comb begin
        unique case (vsew_i)
            EW8:     boundary = 3'b111;
            EW16:    boundary = 3'b010;
            default: boundary = 3'b000;
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
// Special cases
//////////////////////////////////////////////////////////////////////////////

    /* From the inputs, as in div.sv */

    logic [2:0] a_zero_byte;   /* only below the top byte of an element */
    logic [3:0] b_zero_byte, b_one_byte, b_ones_byte, a_min_byte;
    logic [3:0] sign_a, sign_b;
    logic [3:0] divide_by_zero, divide_by_one, overflow;

    /* Per byte, for the element the byte belongs to */
    logic [3:0] a_min;

    always_comb begin
        for (int k = 0; k < 3; k++)
            a_zero_byte[k] = (first_operand [(8*k)+:8] == 8'h00);
        for (int k = 0; k < 4; k++) begin
            b_zero_byte[k] = (second_operand[(8*k)+:8] == 8'h00);
            b_one_byte [k] = (second_operand[(8*k)+:8] == 8'h01);
            b_ones_byte[k] = (second_operand[(8*k)+:8] == 8'hFF);
            a_min_byte [k] = (first_operand [(8*k)+:8] == 8'h80);
        end
    end

    always_comb begin
        unique case (vsew_i)
            EW8: begin
                divide_by_one = b_one_byte;
                a_min         = a_min_byte;
            end
            EW16: begin
                divide_by_one = {{2{b_zero_byte[3] & b_one_byte[2]}}, {2{b_zero_byte[1] & b_one_byte[0]}}};
                a_min         = {{2{a_min_byte[3] & a_zero_byte[2]}}, {2{a_min_byte[1] & a_zero_byte[0]}}};
            end
            default: begin
                divide_by_one = {4{&b_zero_byte[3:1] & b_one_byte[0]}};
                a_min         = {4{a_min_byte[3] & (&a_zero_byte[2:0])}};
            end
        endcase
    end

    assign sign_a         = element_top({first_operand [31], first_operand [23],
                                         first_operand [15], first_operand [7]}, vsew_i)
                          & {4{signed_i}};

    assign sign_b         = element_top({second_operand[31], second_operand[23],
                                         second_operand[15], second_operand[7]}, vsew_i)
                          & {4{signed_i}};

    assign divide_by_zero = element_all(b_zero_byte, vsew_i);
    assign overflow       = element_all(b_ones_byte, vsew_i) & a_min & {4{signed_i}};

//////////////////////////////////////////////////////////////////////////////
// Datapath
//////////////////////////////////////////////////////////////////////////////

    /* The accumulator has SEW+1 bits per element, kept in a field of 10 bits per byte of the element (bits
     * above SEW+1 stay zero); the top bit of the field is the sign of the difference */
    logic [39:0] acc, next_acc;
    logic [31:0] quo, next_quo;
    logic [31:0] b_unsig;

    logic [39:0] b_field;
    logic [39:0] diff;
    logic [3:0]  fits;      /* per byte: acc >= b in its element */

    /* acc - b per element: acc + ~b + 1, one carry chain with separators */
    /* verilator lint_off UNUSEDSIGNAL */
    logic [42:0] diff_sum;   /* the separator bits are dropped */
    /* verilator lint_on UNUSEDSIGNAL */
    logic [39:0] b_inv;

    /* First shift: the top bit of each element of |a| enters the accumulator */
    logic [39:0] init_acc;
    logic [31:0] init_quo;

    always_comb begin
        b_field = '0;
        unique case (vsew_i)
            EW8:     for (int e = 0; e < 4; e++) b_field[(10*e)+:8]  = b_unsig[(8*e)+:8];
            EW16:    for (int e = 0; e < 2; e++) b_field[(20*e)+:16] = b_unsig[(16*e)+:16];
            default:                             b_field[31:0]       = b_unsig;
        endcase
    end

    assign b_inv = ~b_field;

    assign diff_sum = {acc[39:30],   1'b1,        acc[29:20],   1'b1,        acc[19:10],   1'b1,        acc[9:0]}
                    + {b_inv[39:30], boundary[2], b_inv[29:20], boundary[1], b_inv[19:10], boundary[0], b_inv[9:0]}
                    + 43'd1;

    assign diff     = {diff_sum[42:33], diff_sum[31:22], diff_sum[20:11], diff_sum[9:0]};

    assign fits = ~element_top({diff[39], diff[29], diff[19], diff[9]}, vsew_i);

    /* Shift of {acc, quo} with the new quotient bit, per element */
    always_comb begin
        next_acc = '0;
        next_quo = '0;
        unique case (vsew_i)
            EW8: begin
                for (int e = 0; e < 4; e++) begin
                    next_acc[(10*e)+:9] = {(fits[e] ? diff[(10*e)+:8] : acc[(10*e)+:8]), quo[(8*e)+7]};
                    next_quo[(8*e)+:8]  = {quo[(8*e)+:7], fits[e]};
                end
            end
            EW16: begin
                for (int e = 0; e < 2; e++) begin
                    next_acc[(20*e)+:17] = {(fits[2*e] ? diff[(20*e)+:16] : acc[(20*e)+:16]), quo[(16*e)+15]};
                    next_quo[(16*e)+:16] = {quo[(16*e)+:15], fits[2*e]};
                end
            end
            default: begin
                next_acc[32:0] = {(fits[0] ? diff[31:0] : acc[31:0]), quo[31]};
                next_quo       = {quo[30:0], fits[0]};
            end
        endcase
    end

    always_comb begin
        init_acc = '0;
        init_quo = '0;
        unique case (vsew_i)
            EW8: begin
                for (int e = 0; e < 4; e++) begin
                    init_acc[10*e]      = quo[(8*e)+7];
                    init_quo[(8*e)+:8]  = {quo[(8*e)+:7], 1'b0};
                end
            end
            EW16: begin
                for (int e = 0; e < 2; e++) begin
                    init_acc[20*e]       = quo[(16*e)+15];
                    init_quo[(16*e)+:16] = {quo[(16*e)+:15], 1'b0};
                end
            end
            default: begin
                init_acc[0] = quo[31];
                init_quo    = {quo[30:0], 1'b0};
            end
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
// Control
//////////////////////////////////////////////////////////////////////////////

    div_states_e state;
    logic [4:0]  counter;
    logic [4:0]  last_iteration;
    logic        busy, valid_result, start;

    always_comb begin
        unique case (vsew_i)
            EW8:     last_iteration = 5'd7;
            EW16:    last_iteration = 5'd15;
            default: last_iteration = 5'd31;
        endcase
    end

    assign start  = (enable_i && !busy && !valid_result);
    assign hold_o = (start || busy);

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state        <= D_IDLE;
            busy         <= 1'b0;
            valid_result <= 1'b0;
            acc          <= '0;
            quo          <= '0;
            b_unsig      <= '0;
            counter      <= '0;
        end
        else if (!enable_i) begin
            valid_result <= 1'b0;
        end
        else begin
            unique case (state)
                /* Loads the slice of the first lane on start, and of the next lane while busy */
                D_IDLE: begin
                    valid_result <= 1'b0;
                    if (start || busy) begin
                        state   <= D_INIT;
                        busy    <= 1'b1;
                        quo     <= negate(first_operand,  sign_a, boundary);
                        b_unsig <= negate(second_operand, sign_b, boundary);
                    end
                end

                D_INIT: begin
                    state   <= D_CALC;
                    counter <= '0;
                    acc     <= init_acc;
                    quo     <= init_quo;
                end

                D_CALC: begin
                    counter <= counter + 1'b1;
                    acc     <= next_acc;
                    quo     <= next_quo;
                    if (counter == last_iteration)
                        state <= D_SIGN;
                end

                D_SIGN: begin
                    state <= D_IDLE;
                    if (last_lane) begin
                        busy         <= 1'b0;
                        valid_result <= 1'b1;
                    end
                end
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Outputs
//////////////////////////////////////////////////////////////////////////////

    /* The remainder is acc >> 1 of each element */
    logic [31:0] rem_unsig;
    logic [31:0] div_signed_result;
    logic [31:0] rem_signed_result;
    logic [3:0]  quo_zero_byte;
    logic [3:0]  quo_zero;
    logic [31:0] div_result;
    logic [31:0] rem_result;
    logic [31:0] result;

    always_comb begin
        rem_unsig = '0;
        unique case (vsew_i)
            EW8:     for (int e = 0; e < 4; e++) rem_unsig[(8*e)+:8]   = acc[((10*e)+1)+:8];
            EW16:    for (int e = 0; e < 2; e++) rem_unsig[(16*e)+:16] = acc[((20*e)+1)+:16];
            default:                             rem_unsig             = acc[32:1];
        endcase
    end

    assign div_signed_result = negate(quo,       sign_a ^ sign_b, boundary);
    assign rem_signed_result = negate(rem_unsig, sign_a,          boundary);

    always_comb begin
        for (int k = 0; k < 4; k++)
            quo_zero_byte[k] = (quo[(8*k)+:8] == 8'h00);
    end

    assign quo_zero = element_all(quo_zero_byte, vsew_i);

    always_comb begin
        for (int k = 0; k < 4; k++) begin
            if (divide_by_zero[k]) begin
                div_result[(8*k)+:8] = 8'hFF;
                rem_result[(8*k)+:8] = first_operand[(8*k)+:8];
            end
            else if (divide_by_one[k] || overflow[k]) begin
                div_result[(8*k)+:8] = first_operand[(8*k)+:8];
                rem_result[(8*k)+:8] = 8'h00;
            end
            else if (quo_zero[k]) begin
                div_result[(8*k)+:8] = 8'h00;
                rem_result[(8*k)+:8] = first_operand[(8*k)+:8];
            end
            else begin
                div_result[(8*k)+:8] = div_signed_result[(8*k)+:8];
                rem_result[(8*k)+:8] = rem_signed_result[(8*k)+:8];
            end
        end
    end

    assign result = remainder_i ? rem_result : div_result;

//////////////////////////////////////////////////////////////////////////////
// Results of the lanes
//////////////////////////////////////////////////////////////////////////////

    if (LANES > 1) begin : v_lanes_gen_on
        /* The result of the first lane, kept while the second one is divided */
        logic [31:0] first_result_r;

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n) begin
                lane           <= '0;
                first_result_r <= '0;
            end
            /* After the cycle the results are read in, before the next start loads the first lane */
            else if (valid_result) begin
                lane           <= '0;
            end
            else if (enable_i && state == D_SIGN && !last_lane) begin
                lane           <= lane + 1'b1;
                first_result_r <= result;
            end
        end

        assign result_o = {result, first_result_r};
    end
    else begin : v_lanes_gen_off
        assign lane     = '0;
        assign result_o = result;
    end

endmodule
