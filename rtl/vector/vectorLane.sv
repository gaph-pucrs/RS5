/*!\file vectorLane.sv
 *
 * Willian Nunes    <willian.nunes@edu.pucrs.br>
 * Angelo Dal Zotto <angelo.dalzotto@edu.pucrs.br>
 * Marcos Sartori   <marcos.sartori@acad.pucrs.br>
 * Ney Calazans     <ney.calazans@ufsc.br>
 * Fernando Moraes  <fernando.moraes@pucrs.br>
 * GAPH - Hardware Design Support Group
 * PUCRS - Pontifical Catholic University of Rio Grande do Sul <https://pucrs.br/>
 */

`include "../RS5_pkg.sv"

/* verilator lint_off WIDTHEXPAND */
/* verilator lint_off WIDTHTRUNC */
module vectorLane
    import RS5_pkg::*;
#(
    parameter int LLEN          = 32,
    parameter bit VMinMaxEnable = 1'b1,
    parameter bit VMergeEnable  = 1'b1,
    parameter bit VCarryEnable  = 1'b1,
    parameter bit VDivEnable    = 1'b1,
    parameter bit VFixedPointEnable = 1'b1
) (
    input  logic              clk,
    input  logic              reset_n,

    input  logic [LLEN-1:0]    first_operand_i,
    input  logic [LLEN-1:0]    second_operand_i,
    input  logic [LLEN-1:0]    third_operand_i,
    input  logic [LLEN/ 8-1:0] mask_sew8_i,
    input  logic [LLEN/16-1:0] mask_sew16_i,
    input  logic [LLEN/32-1:0] mask_sew32_i,

    /* verilator lint_off UNUSEDSIGNAL */
    input  logic               enable_i,
    /* verilator lint_on  UNUSEDSIGNAL */
    /* Only the fields of the lane are used here */
    /* verilator lint_off UNUSEDSIGNAL */
    input  vector_ctrl_t       vctrl_i,
    /* verilator lint_on  UNUSEDSIGNAL */
    input  vew_e               vsew,
    input  logic               vm,
    /* The rounding mode of the fixed-point instructions; unused with */
    /* VFixedPointEnable = 0                                          */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [ 1:0]        vxrm_i,
    /* verilator lint_on  UNUSEDSIGNAL */

    input  logic               mult_enable,
    input  logic               hold_widening,
    input  logic [ 1:0]        mult_signed_mode,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic               div_enable,    /* unused with VDivEnable = 0 */
    /* verilator lint_on UNUSEDSIGNAL */

    output logic               hold_o,
    output logic [LLEN/8-1:0]  result_mask_o,
    output logic [2*LLEN-1:0]  result_mult_o,
    output logic [  LLEN-1:0]  result_o,
    /* The bytes of the fixed-point elements of result_o that saturated */
    output logic [LLEN/8-1:0]  sat_o
);

    logic hold_mult;
    logic hold_div;

//////////////////////////////////////////////////////////////////////////////
// Operands Control
//////////////////////////////////////////////////////////////////////////////

    localparam ELEMENTS_PER_LANE = LLEN/32;
    /* verilator lint_off ASCRANGE */
    logic [$clog2(LLEN/32)-1:0] cycle;
    logic [$clog2(LLEN/32)-1:0] cycle_r;
    /* verilator lint_on  ASCRANGE */
    logic hold_llen;

    logic [31:0] first_operand;
    logic [31:0] second_operand;
    logic [31:0] third_operand;
    logic [ 3:0] mask_sew8;
    logic [ 1:0] mask_sew16;
    logic        mask_sew32;

    if (LLEN > 32) begin : gen_lane_32
        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n) begin
                cycle <= '0;
            end
            else if (!enable_i) begin
                cycle <= '0;
            end
            else if (enable_i && !hold_mult && !hold_div) begin
                cycle <= cycle + 1;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n) begin
                cycle_r <= '0;
            end
            else begin
                cycle_r <= cycle;
            end
        end

        assign hold_llen = cycle < ELEMENTS_PER_LANE-1 && enable_i ;

    end
    else begin : gen_lane_off
        assign cycle     = 1'b0;
        assign cycle_r   = 1'b0;
        assign hold_llen = 1'b0;
    end

    always_comb begin
        first_operand  = first_operand_i [(32*cycle)+:32];
        second_operand = second_operand_i[(32*cycle)+:32];
        third_operand  = third_operand_i [(32*cycle)+:32];
        mask_sew8      = mask_sew8_i [(4*cycle)+:4];
        mask_sew16     = mask_sew16_i[(2*cycle)+:2];
        mask_sew32     = mask_sew32_i[cycle];
    end

//////////////////////////////////////////////////////////////////////////////
// 8 and 16 Operands
//////////////////////////////////////////////////////////////////////////////

    logic [3:0][ 7:0] second_op_8b;
    logic [1:0][15:0] second_op_16b;

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            second_op_8b [i] = second_operand[(8*i)+:8];
        end
        for (int i = 0; i < 2; i++) begin
            second_op_16b[i] = second_operand[(16*i)+:16];
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Logical
//////////////////////////////////////////////////////////////////////////////

    /* Always present: the mask logical instructions, which have no class */
    /* parameter, use them too. vmandn and vmorn invert the second        */
    /* operand, vmnand, vmnor and vmxnor the result                       */
    logic [31:0] result_and;
    logic [31:0] result_or;
    logic [31:0] result_xor;
    logic [31:0] logic_operand;

    always_comb begin
        logic_operand = second_operand ^ {32{vctrl_i.logic_inv_b}};
        result_and    = (first_operand & logic_operand ) ^ {32{vctrl_i.logic_inv_out}};
        result_or     = (first_operand | logic_operand ) ^ {32{vctrl_i.logic_inv_out}};
        result_xor    = (first_operand ^ second_operand) ^ {32{vctrl_i.logic_inv_out}};
    end

//////////////////////////////////////////////////////////////////////////////
// Shifts
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_sll;
    logic [31:0] result_srl;
    logic [31:0] result_sra;

    always_comb begin
        unique case (vsew)
            EW8:
                for (int i = 0; i < 4; i++) begin
                    result_sll[(8*i)+:8] =         first_operand[(8*i)+:8]  <<  second_op_8b[i][2:0];
                    result_srl[(8*i)+:8] =         first_operand[(8*i)+:8]  >>  second_op_8b[i][2:0];
                    result_sra[(8*i)+:8] = $signed(first_operand[(8*i)+:8]) >>> second_op_8b[i][2:0];
                end
            EW16:
                for (int i = 0; i < 2; i++) begin
                    result_sll[(16*i)+:16] =         first_operand[(16*i)+:16]  <<  second_op_16b[i][3:0];
                    result_srl[(16*i)+:16] =         first_operand[(16*i)+:16]  >>  second_op_16b[i][3:0];
                    result_sra[(16*i)+:16] = $signed(first_operand[(16*i)+:16]) >>> second_op_16b[i][3:0];
                end
            default: begin
                result_sll =         first_operand  <<  second_operand[4:0];
                result_srl =         first_operand  >>  second_operand[4:0];
                result_sra = $signed(first_operand) >>> second_operand[4:0];
            end
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
//  Merge
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_merge;

    if(VMergeEnable) begin : v_merge_gen_on
        always_comb begin
            unique case (vsew)
                EW8: begin
                    for (int i = 0; i < 4; i++) begin
                        result_merge[(8*i)+:8] = (mask_sew8[i]) ? second_operand[(8*i)+:8] : first_operand[(8*i)+:8];
                    end
                end
                EW16: begin
                    for (int i = 0; i < 2; i++) begin
                        result_merge[(16*i)+:16] = (mask_sew16[i]) ? second_operand[(16*i)+:16] : first_operand[(16*i)+:16];
                    end
                end
                default: begin
                    result_merge = (mask_sew32) ? second_operand : first_operand;
                end
            endcase
        end
    end
    else begin : v_merge_gen_off
        assign result_merge = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Compare
//////////////////////////////////////////////////////////////////////////////

    logic [3:0] equal_8b,  greater_than_8b,  greater_than_signed_8b,  result_comparison_8b;
    logic [1:0] equal_16b, greater_than_16b, greater_than_signed_16b, result_comparison_16b;
    logic       equal_32b, greater_than_32b, greater_than_signed_32b, result_comparison_32b;

    /* Equality by bytes; the 16- and 32-bit results are built from them */
    always_comb begin
        for (int i = 0; i < 4; i++)
            equal_8b[i] = first_operand[(8*i)+:8] == second_operand[(8*i)+:8];
        for (int i = 0; i < 2; i++)
            equal_16b[i] = &equal_8b[(2*i)+:2];
        equal_32b = &equal_8b;
    end

    /* Carry-out of each element, from the adder below. The magnitude      */
    /* compares and min/max subtract (a + ~b + 1), so carry-out = a >=u b. */
    /* vmadc writes it and vmsbc its inverse, the borrow-out.              */
    logic [3:0] carry_out_8b;
    logic [1:0] carry_out_16b;
    logic       carry_out_32b;

    /* ((eq & use_eq) | (gt & use_gt)) ^ invert gives every compare: */
    /* vmseq eq, vmsne ~eq, vmsgt[u] gt, vmsle[u] ~gt and vmslt[u]    */
    /* ~(eq | gt)                                                     */
    logic [3:0] gt_8b;
    logic [1:0] gt_16b;
    logic       gt_32b;

    always_comb begin
        if (vctrl_i.cmp_signed) begin
            gt_8b  = greater_than_signed_8b;
            gt_16b = greater_than_signed_16b;
            gt_32b = greater_than_signed_32b;
        end
        else begin
            gt_8b  = greater_than_8b;
            gt_16b = greater_than_16b;
            gt_32b = greater_than_32b;
        end
        result_comparison_8b  = ((equal_8b  & {4{vctrl_i.cmp_use_eq}}) | (gt_8b  & {4{vctrl_i.cmp_use_gt}})) ^ {4{vctrl_i.cmp_invert}};
        result_comparison_16b = ((equal_16b & {2{vctrl_i.cmp_use_eq}}) | (gt_16b & {2{vctrl_i.cmp_use_gt}})) ^ {2{vctrl_i.cmp_invert}};
        result_comparison_32b = ((equal_32b &    vctrl_i.cmp_use_eq  ) | (gt_32b &    vctrl_i.cmp_use_gt  )) ^    vctrl_i.cmp_invert;
    end

    /* v0 is the carry-in of vmadc/vmsbc, not a mask, so it is not ANDed */
    /* in as for the compares                                            */
    logic       is_vmadc, is_vmsbc;

    assign is_vmadc = VCarryEnable && vctrl_i.vmadc;
    assign is_vmsbc = VCarryEnable && vctrl_i.vmsbc;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_mask_o <= '0;
        end
        else begin
            unique case (vsew)
                EW8: begin
                    if (is_vmadc)
                        result_mask_o[(4*cycle)+:4] <=  carry_out_8b;
                    else if (is_vmsbc)
                        result_mask_o[(4*cycle)+:4] <= ~carry_out_8b;
                    else
                        result_mask_o[(4*cycle)+:4] <= result_comparison_8b & ({4{vm}} | mask_sew8);
                end
                EW16: begin
                    if (is_vmadc)
                        result_mask_o[(2*cycle)+:2] <= {2'b0,  carry_out_16b};
                    else if (is_vmsbc)
                        result_mask_o[(2*cycle)+:2] <= {2'b0, ~carry_out_16b};
                    else
                        result_mask_o[(2*cycle)+:2] <= {2'b0, result_comparison_16b & ({2{vm}} | mask_sew16)};
                end
                default: begin
                    if (is_vmadc)
                        result_mask_o[cycle] <= {3'b0,  carry_out_32b};
                    else if (is_vmsbc)
                        result_mask_o[cycle] <= {3'b0, ~carry_out_32b};
                    else
                        result_mask_o[cycle] <= {3'b0, result_comparison_32b & ({1{vm}} | mask_sew32)};
                end
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Min/Max
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_minu;
    logic [31:0] result_min;
    logic [31:0] result_maxu;
    logic [31:0] result_max;

    if (VMinMaxEnable) begin : v_minmax_gen_on
        always_comb begin
            unique case (vsew)
                EW8: begin
                    for (int i = 0; i < 4; i++) begin
                        result_minu[(8*i)+:8] = (greater_than_8b[i])        ? second_operand[(8*i)+:8] : first_operand [(8*i)+:8];
                        result_min [(8*i)+:8] = (greater_than_signed_8b[i]) ? second_operand[(8*i)+:8] : first_operand [(8*i)+:8];
                        result_maxu[(8*i)+:8] = (greater_than_8b[i])        ? first_operand [(8*i)+:8] : second_operand[(8*i)+:8];
                        result_max [(8*i)+:8] = (greater_than_signed_8b[i]) ? first_operand [(8*i)+:8] : second_operand[(8*i)+:8];
                    end
                end

                EW16: begin
                    for (int i = 0; i < 2; i++) begin
                        result_minu[(16*i)+:16] = (greater_than_16b[i])         ? second_operand[(16*i)+:16] : first_operand [(16*i)+:16];
                        result_min [(16*i)+:16] = (greater_than_signed_16b[i])  ? second_operand[(16*i)+:16] : first_operand [(16*i)+:16];
                        result_maxu[(16*i)+:16] = (greater_than_16b[i])         ? first_operand [(16*i)+:16] : second_operand[(16*i)+:16];
                        result_max [(16*i)+:16] = (greater_than_signed_16b[i])  ? first_operand [(16*i)+:16] : second_operand[(16*i)+:16];
                    end
                end

                default: begin
                    result_minu = (greater_than_32b)        ? second_operand : first_operand;
                    result_min  = (greater_than_signed_32b) ? second_operand : first_operand;
                    result_maxu = (greater_than_32b)        ? first_operand  : second_operand;
                    result_max  = (greater_than_signed_32b) ? first_operand  : second_operand;
                end
            endcase
        end
    end
    else begin : v_minmax_gen_off
        always_comb begin
            result_minu = '0;
            result_min  = '0;
            result_maxu = '0;
            result_max  = '0;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Multiplication 32 bits
//////////////////////////////////////////////////////////////////////////////
    logic [31:0] mult_op_a_32b;
    logic [31:0] mult_op_b_32b;
    logic [31:0] mult_result_32b;
    /* p[31], p[30] and the OR of p[29:0] (vsmul); unused with */
    /* VFixedPointEnable = 0                                   */
    /* verilator lint_off UNUSEDSIGNAL */
    logic [ 2:0] mult_round_32b;
    /* verilator lint_on  UNUSEDSIGNAL */

    logic mult_low;

    always_comb begin
        unique case (vsew)
            EW8: begin
                mult_op_a_32b = {{24{first_operand [7]  & mult_signed_mode[0]}}, first_operand [7:0]};
                mult_op_b_32b = {{24{second_operand[7]  & mult_signed_mode[1]}}, second_operand[7:0]};
            end
            EW16: begin
                mult_op_a_32b = {{16{first_operand [15] & mult_signed_mode[0]}}, first_operand [15:0]};
                mult_op_b_32b = {{16{second_operand[15] & mult_signed_mode[1]}}, second_operand[15:0]};
            end
            default: begin
                mult_op_a_32b = first_operand;
                mult_op_b_32b = second_operand;
            end
        endcase
    end

    assign mult_low = vctrl_i.mult_low || vctrl_i.lane_wmul;

    mul mul32b (
        .clk             (clk),
        .reset_n         (reset_n),
        .stall           (1'b0),
        .first_operand_i (mult_op_a_32b),
        .second_operand_i(mult_op_b_32b),
        .signed_mode_i   (mult_signed_mode),
        .enable_i        (mult_enable),
        .mul_low_i       (mult_low),
        .single_cycle_i  (vsew inside {EW8, EW16} || vctrl_i.lane_wmul),
        .hold_o          (hold_mult),
        .result_o        (mult_result_32b),
        .round_o         (mult_round_32b)
    );

//////////////////////////////////////////////////////////////////////////////
// Multiplication 16 bits
//////////////////////////////////////////////////////////////////////////////
    logic [15:0]      mult_op_a_16b;
    logic [15:0]      mult_op_b_16b;
    logic [1:0][31:0] mult_result_16b;

    always_comb begin
        if (vsew == EW8) begin
            mult_op_a_16b = {{8{first_operand [15] & mult_signed_mode[0]}}, first_operand [15:8]};
            mult_op_b_16b = {{8{second_operand[15] & mult_signed_mode[1]}}, second_operand[15:8]};
        end
        else begin
            mult_op_a_16b = first_operand [31:16];
            mult_op_b_16b = second_operand[31:16];
        end
    end

    assign mult_result_16b[0] = {mult_result_32b[31:0]};

    mulNbits #(
        .N(16)
    ) mul16b (
        .first_operand_i (mult_op_a_16b),
        .second_operand_i(mult_op_b_16b),
        .signed_mode_i   (mult_signed_mode),
        .result_o        (mult_result_16b[1])
    );

//////////////////////////////////////////////////////////////////////////////
// Multiplication 8 bits
//////////////////////////////////////////////////////////////////////////////
    logic [3:0][15:0] mult_result_8b;

    assign mult_result_8b[0] = {mult_result_32b   [15:0]};
    assign mult_result_8b[1] = {mult_result_16b[1][15:0]};

    generate
        for (genvar i_mul8b = 2; i_mul8b < 4; i_mul8b++) begin : MUL8B_LOOP
            mulNbits #(
                .N(8)
            ) mul8b (
                .first_operand_i (first_operand [(8*i_mul8b)+:8]),
                .second_operand_i(second_operand[(8*i_mul8b)+:8]),
                .signed_mode_i   (mult_signed_mode),
                .result_o        (mult_result_8b[i_mul8b])
            );
        end
    endgenerate

//////////////////////////////////////////////////////////////////////////////
// Multiplication Demux
//////////////////////////////////////////////////////////////////////////////
    logic [63:0] result_mult;
    logic [31:0] result_mult_r;
    logic [31:0] third_operand_r;

    /* vsmul keeps the product shifted right by SEW - 1 */
    logic        fixed_mul;
    assign fixed_mul = VFixedPointEnable && vctrl_i.fixed_mul;

    always_comb begin
        result_mult = '0;
        unique case (vsew)
            EW8:
                for (int i = 0; i < 4; i++)
                    if (vctrl_i.lane_wmul)
                        result_mult[(16*i)+:16] = mult_result_8b[i][15:0];
                    else if (vctrl_i.mult_low)
                        result_mult[(8*i)+:8]   = mult_result_8b[i][7:0];
                    else if (fixed_mul)
                        result_mult[(8*i)+:8]   = mult_result_8b[i][14:7];
                    else
                        result_mult[(8*i)+:8]   = mult_result_8b[i][15:8];

            EW16:
                for (int i = 0; i < 2; i++)
                    if (vctrl_i.lane_wmul)
                        result_mult[(32*i)+:32] = mult_result_16b[i][31:0];
                    else if (vctrl_i.mult_low)
                        result_mult[(16*i)+:16] = mult_result_16b[i][15:0];
                    else if (fixed_mul)
                        result_mult[(16*i)+:16] = mult_result_16b[i][30:15];
                    else
                        result_mult[(16*i)+:16] = mult_result_16b[i][31:16];

            default:
                if (fixed_mul)
                    result_mult[31:0] = {mult_result_32b[30:0], mult_round_32b[2]};
                else
                    result_mult[31:0] = mult_result_32b;
        endcase
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_mult_r   <= '0;
            third_operand_r <= '0;
        end
        else if (!hold_mult) begin
            result_mult_r   <= result_mult[31:0];
            third_operand_r <= third_operand;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Division
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_div;
    logic [31:0] result_rem;

    if (VDivEnable) begin : v_div_gen_on
        vectorDiv u_vector_div (
            .clk             (clk),
            .reset_n         (reset_n),
            .first_operand_i (first_operand),
            .second_operand_i(second_operand),
            .vsew_i          (vsew),
            .enable_i        (div_enable),
            .signed_i        (vctrl_i.div_signed),
            .hold_o          (hold_div),
            .div_result_o    (result_div),
            .rem_result_o    (result_rem)
        );
    end
    else begin : v_div_gen_off
        assign result_div = '0;
        assign result_rem = '0;
        assign hold_div   = 1'b0;
    end

//////////////////////////////////////////////////////////////////////////////
// Adder
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] subtraend;
    logic [31:0] summand_1;
    logic [31:0] summand_2;
    logic [31:0] summand_2_int;
    /* verilator lint_off UNOPTFLAT */
    logic [ 3:0] adder_carry;
    /* verilator lint_on UNOPTFLAT */
    logic [ 8:0] result_add_bytes[3:0];
    logic [31:0] result_add;

    /* vrsub swaps the addends; the multiply-add adds the product to, or */
    /* subtracts it from, vd or vs2                                     */
    always_comb begin
        if (vctrl_i.rsub) begin
            subtraend     = first_operand;
            summand_1     = second_operand;
            summand_2_int = second_operand;
        end
        else if (vctrl_i.accumulate) begin
            subtraend     = result_mult_r;
            summand_1     = third_operand_r;
            summand_2_int = result_mult_r;
        end
        else begin
            subtraend     = second_operand;
            summand_1     = first_operand;
            summand_2_int = second_operand;
        end
    end

    /* A subtraction inverts the second addend; its +1 is the carry-in */
    assign summand_2 = vctrl_i.is_sub ? ~subtraend : summand_2_int;

    /* Carry-in of the element that starts at each byte: 1 for a        */
    /* subtraction, and for vadc/vsbc the element's v0 bit as carry, or */
    /* its inverse as borrow (a + ~b + ~bin = a - b - bin)              */
    logic [3:0] elem_v0;
    logic [3:0] elem_cin;

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            unique case (vsew)
                EW16:    elem_v0[i] = mask_sew16[i/2];
                EW32:    elem_v0[i] = mask_sew32;
                default: elem_v0[i] = mask_sew8[i];
            endcase
            elem_cin[i] = vctrl_i.is_sub ^ (VCarryEnable && vctrl_i.use_carry_in && elem_v0[i]);
        end
    end

    /* The first byte of each element takes the element carry-in, the */
    /* other bytes take the carry-out of the byte below               */
    always_comb begin
        for (int i = 0; i < 4; i++) begin
            case (vsew)
                EW16:    adder_carry[i] = (i%2 == 0) ? elem_cin[i] : result_add_bytes[i-1][8];
                EW32:    adder_carry[i] = (i%4 == 0) ? elem_cin[i] : result_add_bytes[i-1][8];
                default: adder_carry[i] = elem_cin[i];
            endcase
        end
    end

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            result_add_bytes[i]  = {1'b0, summand_1[(8*i)+:8]} + {1'b0, summand_2[(8*i)+:8]} + adder_carry[i];
        end
    end

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            result_add[(8*i)+:8] = result_add_bytes[i][7:0];
        end
    end

    /* The carry-out of an element is the carry of its most significant byte */
    always_comb begin
        for (int i = 0; i < 4; i++)
            carry_out_8b[i]  = result_add_bytes[i][8];
        for (int i = 0; i < 2; i++)
            carry_out_16b[i] = result_add_bytes[2*i+1][8];
        carry_out_32b = result_add_bytes[3][8];
    end

    /* a > b from the subtraction: unsigned is a >= b and a != b; signed  */
    /* is the same when the signs match, else a > b when b is negative    */
    always_comb begin
        for (int i = 0; i < 4; i++) begin
            greater_than_8b[i]        = carry_out_8b[i] && !equal_8b[i];
            greater_than_signed_8b[i] = (first_operand[8*i+7] != second_operand[8*i+7])
                                      ? second_operand[8*i+7] : greater_than_8b[i];
        end
        for (int i = 0; i < 2; i++) begin
            greater_than_16b[i]        = carry_out_16b[i] && !equal_16b[i];
            greater_than_signed_16b[i] = (first_operand[16*i+15] != second_operand[16*i+15])
                                       ? second_operand[16*i+15] : greater_than_16b[i];
        end
        greater_than_32b        = carry_out_32b && !equal_32b;
        greater_than_signed_32b = (first_operand[31] != second_operand[31])
                                ? second_operand[31] : greater_than_32b;
    end

//////////////////////////////////////////////////////////////////////////////
// Hold generation
//////////////////////////////////////////////////////////////////////////////

    assign hold_o = hold_mult | hold_div | hold_llen;

//////////////////////////////////////////////////////////////////////////////
// Result Demux
//////////////////////////////////////////////////////////////////////////////

    logic [LLEN-1:0] result_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_r <= '0;
        end
        else begin
            unique case (vctrl_i.lane_res)
                LANE_RES_AND:   result_r[(32*cycle)+:32] <= result_and;
                LANE_RES_OR:    result_r[(32*cycle)+:32] <= result_or;
                LANE_RES_XOR:   result_r[(32*cycle)+:32] <= result_xor;
                LANE_RES_SLL:   result_r[(32*cycle)+:32] <= result_sll;
                LANE_RES_SRL:   result_r[(32*cycle)+:32] <= result_srl;
                LANE_RES_SRA:   result_r[(32*cycle)+:32] <= result_sra;
                LANE_RES_MIN:   result_r[(32*cycle)+:32] <= result_min;
                LANE_RES_MINU:  result_r[(32*cycle)+:32] <= result_minu;
                LANE_RES_MAX:   result_r[(32*cycle)+:32] <= result_max;
                LANE_RES_MAXU:  result_r[(32*cycle)+:32] <= result_maxu;
                LANE_RES_MERGE: result_r[(32*cycle)+:32] <= result_merge;
                LANE_RES_DIV:   result_r[(32*cycle)+:32] <= result_div;
                LANE_RES_REM:   result_r[(32*cycle)+:32] <= result_rem;
                LANE_RES_ACC:   result_r[(32*cycle_r)+:32] <= result_add;
                default:        result_r[(32*cycle)  +:32] <= result_add;
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Fixed point
//////////////////////////////////////////////////////////////////////////////

    /* The fixed-point instructions keep the adder output in result_r, as  */
    /* the others do, and for each element the bit SEW of its sum at SEW+1 */
    /* bits (top) and its rounding increment. They are rounded and         */
    /* saturated after the register, in the cycle of the write, so the     */
    /* path from the adder to the register does not change. Each flag is   */
    /* kept in every byte of its element.                                  */
    if (VFixedPointEnable) begin : v_fixed_point_gen_on
        /* The rounding increment of v >> d by vxrm (rnu, rne, rdn, rod), */
        /* from v[d], v[d-1] and the OR of v[d-2:0]                        */
        function automatic logic round_increment(logic [1:0] vxrm, logic bit_d, logic bit_d1, logic sticky);
            logic increment;
            unique case (vxrm)
                2'd0:    increment = bit_d1;
                2'd1:    increment = bit_d1 && (sticky || bit_d);
                2'd2:    increment = 1'b0;
                default: increment = !bit_d && (bit_d1 || sticky);
            endcase
            return increment;
        endfunction

        /* The first and the most significant byte of the element of byte b */
        function automatic int unsigned element_first(int unsigned b, vew_e ew);
            int unsigned first;
            unique case (ew)
                EW8:     first = b;
                EW16:    first = b & ~1;
                default: first = b & ~3;
            endcase
            return first;
        endfunction

        function automatic int unsigned element_last(int unsigned b, vew_e ew);
            int unsigned last;
            unique case (ew)
                EW8:     last = b;
                EW16:    last = b | 1;
                default: last = b | 3;
            endcase
            return last;
        endfunction

        /* The rounding increment of x >> d, from the bits shifted out */
        function automatic logic shift_increment(logic [1:0] vxrm, logic [31:0] x, logic [4:0] d);
            logic increment;
            if (d == '0)
                increment = 1'b0;
            else
                increment = round_increment(vxrm, x[d], x[d-1], (x & ((32'd1 << (d-1)) - 1)) != '0);
            return increment;
        endfunction

        /* vssrl, vssra, vnclipu and vnclip, each element by its shift amount */
        logic [3:0] increment_shift;

        always_comb begin
            unique case (vsew)
                EW8:
                    for (int i = 0; i < 4; i++)
                        increment_shift[i] = shift_increment(vxrm_i, {24'b0, first_operand[(8*i)+:8]}, {2'b0, second_op_8b[i][2:0]});
                EW16:
                    for (int i = 0; i < 2; i++)
                        increment_shift[(2*i)+:2] = {2{shift_increment(vxrm_i, {16'b0, first_operand[(16*i)+:16]}, {1'b0, second_op_16b[i][3:0]})}};
                default:
                    increment_shift = {4{shift_increment(vxrm_i, first_operand, second_operand[4:0])}};
            endcase
        end

        /* vsmul, d = SEW - 1: the product rounds by p[SEW-1], p[SEW-2] and */
        /* the OR of the bits below, and overflows only as the product of  */
        /* two most negative values, when its two upper bits differ        */
        logic [3:0] increment_mul, overflow_mul;

        always_comb begin
            unique case (vsew)
                EW8:
                    for (int i = 0; i < 4; i++) begin
                        increment_mul[i] = round_increment(vxrm_i, mult_result_8b[i][7], mult_result_8b[i][6], |mult_result_8b[i][5:0]);
                        overflow_mul[i]  = mult_result_8b[i][15] != mult_result_8b[i][14];
                    end
                EW16:
                    for (int i = 0; i < 2; i++) begin
                        increment_mul[(2*i)+:2] = {2{round_increment(vxrm_i, mult_result_16b[i][15], mult_result_16b[i][14], |mult_result_16b[i][13:0])}};
                        overflow_mul[(2*i)+:2]  = {2{mult_result_16b[i][31] != mult_result_16b[i][30]}};
                    end
                default: begin
                    increment_mul = {4{round_increment(vxrm_i, mult_round_32b[2], mult_round_32b[1], mult_round_32b[0])}};
                    overflow_mul  = {4{mult_result_32b[31] != mult_result_32b[30]}};
                end
            endcase
        end

        /* top = ext(summand_1) + ext(summand_2) + carry-out at bit SEW: the */
        /* operands are sign-extended by the signed instructions; the       */
        /* inverted subtraend of an unsigned subtraction extends with 1     */
        logic [3:0] top, increment;

        always_comb begin
            for (int unsigned b = 0; b < 4; b++) begin
                int unsigned last;
                int unsigned first;
                logic        ext_1, ext_2;
                last  = element_last(b, vsew);
                first = element_first(b, vsew);
                ext_1 = vctrl_i.fixed_signed && summand_1[8*last+7];
                if (vctrl_i.fixed_signed)
                    ext_2 = summand_2[8*last+7];
                else
                    ext_2 = vctrl_i.is_sub;
                /* vsmul keeps the overflow of its product in top */
                if (vctrl_i.fixed_mul)
                    top[b] = overflow_mul[b];
                else
                    top[b] = ext_1 ^ ext_2 ^ result_add_bytes[last][8];
                /* vaadd*, vasub*: d = 1, v[d] and v[d-1] are sum bits 1 and 0 */
                if (vctrl_i.fixed_mul)
                    increment[b] = increment_mul[b];
                else if (vctrl_i.fixed_average)
                    increment[b] = round_increment(vxrm_i, result_add[8*first+1], result_add[8*first], 1'b0);
                else if (vctrl_i.fixed_shift)
                    increment[b] = increment_shift[b];
                else
                    increment[b] = 1'b0;
            end
        end

        logic [LLEN/8-1:0] top_r, increment_r;
        logic              fixed_r, saturate_r, average_r, clip_r, mul_r, signed_r, sub_r;
        vew_e              vsew_r;

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n) begin
                top_r       <= '0;
                increment_r <= '0;
                fixed_r     <= 1'b0;
                saturate_r  <= 1'b0;
                average_r   <= 1'b0;
                clip_r      <= 1'b0;
                mul_r       <= 1'b0;
                signed_r    <= 1'b0;
                sub_r       <= 1'b0;
                vsew_r      <= EW8;
            end
            else begin
                top_r      [(4*cycle)+:4] <= top;
                increment_r[(4*cycle)+:4] <= increment;
                fixed_r     <= vctrl_i.fixed_point;
                saturate_r  <= vctrl_i.fixed_saturate;
                average_r   <= vctrl_i.fixed_average;
                clip_r      <= vctrl_i.fixed_shift && vctrl_i.narrowing;
                mul_r       <= vctrl_i.fixed_mul;
                signed_r    <= vctrl_i.fixed_signed;
                sub_r       <= vctrl_i.is_sub;
                vsew_r      <= vsew;
            end
        end

        /* vaadd* and vasub* shift {top, sum} right by one; vsmul takes the */
        /* product shifted by the multiplier demux; they and the shifts add */
        /* the increment                                                    */
        logic [LLEN-1:0] rounded;

        always_comb begin
            logic carry;
            carry = 1'b0;
            for (int unsigned b = 0; b < LLEN/8; b++) begin
                int unsigned last;
                int unsigned first;
                logic [7:0]  pre;
                logic [8:0]  sum;
                last  = element_last(b, vsew_r);
                first = element_first(b, vsew_r);

                if (mul_r)
                    pre = result_mult_o[(64*(b/4)+8*(b%4))+:8];
                else if (!average_r)
                    pre = result_r[(8*b)+:8];
                else if (b == last)
                    pre = {top_r[b], result_r[(8*b+1)+:7]};
                else
                    pre = {result_r[8*(b+1)], result_r[(8*b+1)+:7]};

                if (b == first)
                    sum = {1'b0, pre} + increment_r[b];
                else
                    sum = {1'b0, pre} + carry;
                carry = sum[8];
                rounded[(8*b)+:8] = sum[7:0];
            end
        end

        /* vnclipu and vnclip compute at 2*SEW: the rounded element is out */
        /* of range of SEW when its upper half is not zero (unsigned) or   */
        /* not the extension of the sign of its lower half (signed)        */
        logic [LLEN/8-1:0] clip_overflow, clip_negative;

        always_comb begin
            clip_overflow = '0;
            clip_negative = '0;
            for (int s = 0; s < LLEN/32; s++) begin
                unique case (vsew_r)
                    EW16:
                        for (int e = 0; e < 2; e++) begin
                            logic       lower_sign;
                            logic [7:0] upper;
                            lower_sign = rounded[32*s+16*e+7];
                            upper      = rounded[(32*s+16*e+8)+:8];
                            if (signed_r)
                                clip_overflow[(4*s+2*e)+:2] = {2{upper != {8{lower_sign}}}};
                            else
                                clip_overflow[(4*s+2*e)+:2] = {2{upper != '0}};
                            clip_negative[(4*s+2*e)+:2] = {2{upper[7]}};
                        end
                    EW32: begin
                        logic        lower_sign;
                        logic [15:0] upper;
                        lower_sign = rounded[32*s+15];
                        upper      = rounded[(32*s+16)+:16];
                        if (signed_r)
                            clip_overflow[(4*s)+:4] = {4{upper != {16{lower_sign}}}};
                        else
                            clip_overflow[(4*s)+:4] = {4{upper != '0}};
                        clip_negative[(4*s)+:4] = {4{upper[15]}};
                    end
                    default: ;
                endcase
            end
        end

        /* The saturating instructions saturate when the sum overflows:    */
        /* unsigned, when top is set (carry-out of an addition, borrow of  */
        /* a subtraction), to all ones (addition) or zero (subtraction);   */
        /* signed, when top differs from the sign of the sum, to the       */
        /* largest positive (top clear) or negative value. The clips       */
        /* saturate the lower half to the largest value of SEW of its      */
        /* sign, and vsmul to the largest positive value                   */
        logic [LLEN-1:0]   result_fixed;
        logic [LLEN/8-1:0] saturated;

        always_comb begin
            for (int unsigned b = 0; b < LLEN/8; b++) begin
                int unsigned last;
                logic [7:0]  saturation;
                logic        lower_msb;
                last = element_last(b, vsew_r);
                /* The most significant byte of the lower half of a clip */
                if (vsew_r == EW32)
                    lower_msb = (b % 4) == 1;
                else
                    lower_msb = (b % 2) == 0;

                if (saturate_r && signed_r)
                    saturated[b] = top_r[b] != result_r[8*last+7];
                else if (saturate_r)
                    saturated[b] = top_r[b];
                else if (clip_r)
                    saturated[b] = clip_overflow[b];
                else if (mul_r)
                    saturated[b] = top_r[b];
                else
                    saturated[b] = 1'b0;

                if (mul_r && b == last)
                    saturation = 8'h7f;
                else if (mul_r)
                    saturation = 8'hff;
                else if (clip_r && !signed_r)
                    saturation = '1;
                else if (clip_r && lower_msb)
                    saturation = {clip_negative[b], {7{!clip_negative[b]}}};
                else if (clip_r)
                    saturation = {8{!clip_negative[b]}};
                else if (!signed_r)
                    saturation = {8{!sub_r}};
                else if (b == last)
                    saturation = {top_r[b], {7{!top_r[b]}}};
                else
                    saturation = {8{!top_r[b]}};

                if (saturated[b])
                    result_fixed[(8*b)+:8] = saturation;
                else
                    result_fixed[(8*b)+:8] = rounded[(8*b)+:8];
            end
        end

        always_comb begin
            if (fixed_r)
                result_o = result_fixed;
            else
                result_o = result_r;
        end

        assign sat_o = saturated;
    end
    else begin : v_fixed_point_gen_off
        assign result_o = result_r;
        assign sat_o    = '0;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_mult_o <= '0;
        end
        else if (!hold_widening) begin
            result_mult_o[(64*cycle)+:64] <= result_mult;
        end
    end

endmodule
/* verilator lint_on WIDTHEXPAND */
/* verilator lint_on WIDTHTRUNC  */
