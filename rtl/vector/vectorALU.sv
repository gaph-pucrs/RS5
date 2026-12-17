/*!\file vectorALU.sv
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

module vectorALU
    import RS5_pkg::*;
#(
    parameter int VLEN                  = 64,
    parameter int LLEN                  = 32,
    parameter bit VMinMaxEnable         = 1'b1,
    parameter bit VRedLogicEnable       = 1'b1,
    parameter bit VRedMinMaxEnable      = 1'b1,
    parameter bit VRedSumEnable         = 1'b1,
    parameter bit VMaskBitsEnable       = 1'b1,
    parameter bit VSlideEnable          = 1'b1,
    parameter bit VMergeEnable          = 1'b1,
    parameter bit VCarryEnable          = 1'b1,
    parameter bit VDivEnable            = 1'b1,
    parameter bit VFixedPointEnable     = 1'b1,
    parameter bit VMultiCycleReductions = 1'b1
) (
    input  logic                        clk,
    input  logic                        reset_n,
    input  logic                        stall_i,

    input  logic [VLEN-1:0]             first_operand_i,
    input  logic [VLEN-1:0]             second_operand_i,
    input  logic [VLEN-1:0]             third_operand_i,
    /* The scalar of the slides by one, unused with VSlideEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [31:0]                 scalar_operand_i,
    /* verilator lint_on  UNUSEDSIGNAL */
    /* The vector unit is not in V_EXEC */
    input  logic                        unit_idle_i,
    input  logic [3:0]                  read_step_i,
    input  logic [3:0]                  alu_step_i,
    input  vlmul_e                      vlmul_i,
    input  logic [$clog2(VLEN):0]       vl_i,
    /* Used by vslide1down, unused with VSlideEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [$clog2(VLEN):0]       vl_next_i,
    /* verilator lint_on  UNUSEDSIGNAL */
    input  logic                        vm_i,
    input  logic [7:0][(VLEN/ 8)-1:0]   mask_sew8_i,
    input  logic [7:0][(VLEN/16)-1:0]   mask_sew16_i,
    input  logic [7:0][(VLEN/32)-1:0]   mask_sew32_i,
    /* Active bits of a mask source: below vl and, when masked, set in v0; unused with VMaskBitsEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [VLEN-1:0]             mask_active_i,
    /* verilator lint_on  UNUSEDSIGNAL */

    input  vector_ctrl_t                vctrl_i,
    input  vew_e                        vsew_i,
    /* The rounding mode of the fixed-point instructions */
    input  logic [1:0]                  vxrm_i,
    /* Byte shift and offset in registers of the slides, unused with VSlideEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [$clog2(VLEN/8)-1:0]   slide_shift_i,
    input  logic [5:0]                  slide_offset_regs_i,
    /* verilator lint_on  UNUSEDSIGNAL */

    input  logic                        accumulate_instruction_i,
    input  logic                        mask_instruction_i,
    input  logic                        multiply_instruction_i,
    input  logic                        reduction_instruction_i,
    input  logic                        widening_instruction_i,
    input  logic                        widening_accumulate_i,
    input  logic                        widening_reduction_i,

    output logic                        hold_o,
    output logic                        hold_widening_o,
    output logic [VLEN-1:0]             result_mask_o,
    output logic [VLEN-1:0]             result_o,
    /* The bytes of the fixed-point elements of result_o that saturated */
    output logic [(VLEN/8)-1:0]         result_sat_o,
    /* vcpop and vfirst, valid in their last cycle */
    output logic [31:0]                 result_scalar_o
);

    localparam int VLENB = VLEN/8;
    localparam int LANES = VLEN/LLEN;

    logic [LANES-1:0] hold_lanes;
    logic             any_lane_hold;
    logic             hold_reductions;
    logic             hold_accumulation;
    logic             hold_mask;

//////////////////////////////////////////////////////////////////////////////
// ALU phases
//////////////////////////////////////////////////////////////////////////////

    /* Each destination register takes PH_FIRST and, for some instructions, extra cycles. The widening
     * multiply, the multiply-add and the compare take PH_EXTRA: the second destination register of the
     * widening multiply, the add to the old destination and the write of the mask */

    /* The widening multiply-add adds each half of the registered product to the old destination: PH_FIRST
     * multiplies and holds while the product is registered, PH_WM_LO adds the low half to vd[2c] and raises
     * hold_widening_o, PH_WM_HI adds the high half to vd[2c+1]. The phase stays while the unit stalls */
    typedef enum logic [1:0] {
        PH_FIRST, PH_EXTRA, PH_WM_LO, PH_WM_HI
    } alu_phase_e;

    alu_phase_e alu_phase;

    logic hold_product;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            alu_phase <= PH_FIRST;
        end
        else if (!stall_i) begin
            if (widening_accumulate_i) begin
                if (!any_lane_hold) begin
                    unique case (alu_phase)
                        PH_FIRST: alu_phase <= PH_WM_LO;
                        PH_WM_LO: alu_phase <= PH_WM_HI;
                        default:  alu_phase <= PH_FIRST;
                    endcase
                end
            end
            else if (widening_instruction_i || accumulate_instruction_i || mask_instruction_i) begin
                if (alu_phase == PH_FIRST && !any_lane_hold)
                    alu_phase <= PH_EXTRA;
                else
                    alu_phase <= PH_FIRST;
            end
            else begin
                alu_phase <= PH_FIRST;
            end
        end
    end

    assign hold_product      = widening_accumulate_i    && alu_phase == PH_FIRST && !any_lane_hold;
    assign hold_accumulation = accumulate_instruction_i && alu_phase == PH_FIRST && !any_lane_hold;
    assign hold_mask         = mask_instruction_i       && alu_phase == PH_FIRST && !any_lane_hold;

    always_comb begin
        if (widening_accumulate_i)
            hold_widening_o = (alu_phase == PH_WM_LO) && !any_lane_hold;
        else
            hold_widening_o = widening_instruction_i && (alu_phase == PH_FIRST) && !any_lane_hold;
    end

//////////////////////////////////////////////////////////////////////////////
// Reductions
//////////////////////////////////////////////////////////////////////////////

    /* vs1[0] in the first step, then the result so far */
    logic [31:0] reduction_scalar;
    logic [31:0] result_reductions;

    assign reduction_scalar = (alu_step_i > 0)
                            ?  result_reductions
                            :  second_operand_i[31:0];

    vectorReductions #(
            .VLEN                  (VLEN),
            .VRedSumEnable         (VRedSumEnable),
            .VRedLogicEnable       (VRedLogicEnable),
            .VRedMinMaxEnable      (VRedMinMaxEnable),
            .VMultiCycleReductions (VMultiCycleReductions)
    )   u_vector_reductions (
            .clk                  (clk),
            .reset_n              (reset_n),
            .stall_i              (stall_i),
            .enable_i             (reduction_instruction_i),
            .vctrl_i              (vctrl_i),
            .widening_reduction_i (widening_reduction_i),
            .first_operand_i      (first_operand_i),
            .second_operand_i     (reduction_scalar),
            .vsew_i               (vsew_i),
            .alu_step_i           (alu_step_i),
            .vl_i                 (vl_i),
            .vm_i                 (vm_i),
            .mask_sew8_i          (mask_sew8_i),
            .mask_sew16_i         (mask_sew16_i),
            .mask_sew32_i         (mask_sew32_i),
            .hold_o               (hold_reductions),
            .result_o             (result_reductions)
        );

//////////////////////////////////////////////////////////////////////////////
// Slides
//////////////////////////////////////////////////////////////////////////////

    logic [VLEN-1:0] result_slide;

    if (VSlideEnable) begin : v_slide_gen_on
        vectorSlide #(
            .VLEN (VLEN)
        ) u_vector_slides (
            .clk               (clk),
            .reset_n           (reset_n),
            .slide_up_i        (vctrl_i.slide_up || vctrl_i.slide1up),
            .slide1_i          (vctrl_i.slide1),
            .shift_i           (slide_shift_i),
            .offset_regs_i     (slide_offset_regs_i),
            .dest_reg_i        (alu_step_i),
            .lower_i           (first_operand_i),
            .upper_i           (second_operand_i),
            .scalar_i          (scalar_operand_i),
            .vsew_i            (vsew_i),
            .vlmul_i           (vlmul_i),
            .vl_i              (vl_i),
            .vl_next_i         (vl_next_i),
            .result_o          (result_slide)
        );
    end
    else begin : v_slide_gen_off
        assign result_slide = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Mask bits
//////////////////////////////////////////////////////////////////////////////

    logic            mask_bits_instruction;
    logic [VLEN-1:0] result_mask_bits;

    assign mask_bits_instruction = vctrl_i.set_first || vctrl_i.mask_count;

    if (VMaskBitsEnable) begin : v_maskbits_gen_on
        vectorMask #(
            .VLEN (VLEN)
        ) u_vector_mask (
            .clk                (clk),
            .reset_n            (reset_n),
            .stall_i            (stall_i),
            .mask_op_i          (vctrl_i.mask_op),
            .unit_idle_i        (unit_idle_i),
            .part_index_i       (alu_step_i[2:0]),
            .vsew_i             (vsew_i),
            .source_i           (first_operand_i),
            .active_i           (mask_active_i),
            .result_o           (result_mask_bits),
            .result_scalar_o    (result_scalar_o)
        );
    end
    else begin : v_maskbits_gen_off
        assign result_mask_bits = '0;
        assign result_scalar_o  = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Multiplication
//////////////////////////////////////////////////////////////////////////////

    logic ended_acc;
    logic mult_enable;

    assign ended_acc   = vctrl_i.accumulate && read_step_i > regs_in_group(vlmul_i);
    assign mult_enable = multiply_instruction_i && !ended_acc && (alu_phase == PH_FIRST);

//////////////////////////////////////////////////////////////////////////////
// Division
//////////////////////////////////////////////////////////////////////////////

    /* One divider for each two lanes, which divides the slice of one lane after the other */
    localparam int LANES_PER_DIVIDER = (LANES > 1) ? 2 : 1;
    localparam int DIVIDERS          = LANES/LANES_PER_DIVIDER;

    /* The 32 bit slices of the cycle of the lanes, unused with VDivEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    logic [32*LANES-1:0] div_first_operand;
    logic [32*LANES-1:0] div_second_operand;
    /* verilator lint_on  UNUSEDSIGNAL */
    logic [32*LANES-1:0] div_result;
    logic [LANES-1:0]    hold_div;

    if (VDivEnable) begin : v_div_gen_on
        logic div_enable;
        logic div_remainder;

        assign div_enable    = vctrl_i.div && !unit_idle_i;
        assign div_remainder = (vctrl_i.lane_res == LANE_RES_REM);

        for (genvar i_div = 0; i_div < DIVIDERS; i_div++) begin : DIVIDER_LOOP
            localparam int FIRST_BIT = 32*LANES_PER_DIVIDER*i_div;

            logic hold_divider;

            vectorDiv #(
                .LANES           (LANES_PER_DIVIDER)
            ) u_vectorDiv (
                .clk             (clk),
                .reset_n         (reset_n),
                .first_operand_i (div_first_operand [FIRST_BIT+:32*LANES_PER_DIVIDER]),
                .second_operand_i(div_second_operand[FIRST_BIT+:32*LANES_PER_DIVIDER]),
                .vsew_i          (vsew_i),
                .enable_i        (div_enable),
                .signed_i        (vctrl_i.div_signed),
                .remainder_i     (div_remainder),
                .hold_o          (hold_divider),
                .result_o        (div_result[FIRST_BIT+:32*LANES_PER_DIVIDER])
            );

            assign hold_div[(LANES_PER_DIVIDER*i_div)+:LANES_PER_DIVIDER] = {LANES_PER_DIVIDER{hold_divider}};
        end
    end
    else begin : v_div_gen_off
        assign div_result = '0;
        assign hold_div   = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Lanes
//////////////////////////////////////////////////////////////////////////////

    logic                         enable_lane;
    logic [LANES-1:0][LLEN/8-1:0] result_lanes_mask;
    logic [(2*VLEN)-1:0]          result_lanes_mult;
    logic [VLEN-1:0]              result_lanes;
    logic [VLEN-1:0]              result_mult_low;

    /* Lane inputs of the widening multiply-add: a widening multiply in PH_FIRST, then an add at 2*SEW of a
     * product half and the old vd */
    logic [VLEN-1:0] lane_first_operand, lane_second_operand;
    vector_ctrl_t    lane_vctrl;
    vew_e            lane_vsew, vsew_wide;
    logic            lane_hold_widening;

    /* The lanes are off in the extra cycle of a compare (PH_EXTRA), which with LLEN > 32 would never end, in
     * loads and stores, whose sequencing a running lane breaks, and in the mask bit instructions (vectorMask).
     * The widening multiply-add keeps them running in PH_WM_HI, which follows its hold_widening_o */
    assign enable_lane = !unit_idle_i
                      && vctrl_i.starts_exec
                      && !vctrl_i.load
                      && !vctrl_i.store
                      && (alu_phase != PH_EXTRA)
                      && !reduction_instruction_i
                      && !vctrl_i.slide1
                      && !vctrl_i.slide_rs1_offset
                      && !mask_bits_instruction;

    always_comb begin
        if (vsew_i == EW8)
            vsew_wide = EW16;
        else
            vsew_wide = EW32;
    end

    /* The widening multiply-add runs a widening multiply in PH_FIRST and an add in PH_WM_LO and PH_WM_HI: its
     * own lane fields are those of the add, and PH_FIRST sets lane_wmul */
    always_comb begin
        lane_vctrl           = vctrl_i;
        lane_vctrl.lane_wmul = vctrl_i.lane_wmul || (widening_accumulate_i && alu_phase == PH_FIRST);
    end

    always_comb begin
        if (!widening_accumulate_i || alu_phase == PH_FIRST) begin
            lane_vsew           = vsew_i;
            lane_first_operand  = first_operand_i;
            lane_second_operand = second_operand_i;
        end
        else if (alu_phase == PH_WM_LO) begin
            lane_vsew           = vsew_wide;
            lane_first_operand  = result_lanes_mult[VLEN-1:0];
            lane_second_operand = third_operand_i;
        end
        else begin
            lane_vsew           = vsew_wide;
            lane_first_operand  = result_lanes_mult[(2*VLEN)-1:VLEN];
            lane_second_operand = third_operand_i;
        end
    end

    /* The second destination register of a widening multiply, and the adds of the widening multiply-add */
    assign lane_hold_widening = widening_instruction_i && (alu_phase != PH_FIRST);

    generate
        for (genvar i_lane = 0; i_lane < LANES; i_lane++) begin : LANE_LOOP
            vectorLane #(
                .LLEN          (LLEN),
                .VMinMaxEnable (VMinMaxEnable),
                .VMergeEnable  (VMergeEnable),
                .VCarryEnable  (VCarryEnable),
                .VFixedPointEnable (VFixedPointEnable)
            )   u_vectorLane (
                .clk                  (clk),
                .reset_n              (reset_n),
                .first_operand_i      (lane_first_operand [(LLEN*i_lane)+:LLEN]),
                .second_operand_i     (lane_second_operand[(LLEN*i_lane)+:LLEN]),
                .third_operand_i      (third_operand_i    [(LLEN*i_lane)+:LLEN]),
                .mask_sew8_i          (mask_sew8_i [alu_step_i][((LLEN/ 8)*i_lane)+:LLEN/8]),
                .mask_sew16_i         (mask_sew16_i[alu_step_i][((LLEN/16)*i_lane)+:LLEN/16]),
                .mask_sew32_i         (mask_sew32_i[alu_step_i][((LLEN/32)*i_lane)+:LLEN/32]),
                .enable_i             (enable_lane),
                .vctrl_i              (lane_vctrl),
                .vsew_i               (lane_vsew),
                .vm_i                 (vm_i),
                .vxrm_i               (vxrm_i),
                .mult_enable_i        (mult_enable),
                .hold_widening_i      (lane_hold_widening),
                .div_first_operand_o  (div_first_operand [(32*i_lane)+:32]),
                .div_second_operand_o (div_second_operand[(32*i_lane)+:32]),
                .div_result_i         (div_result[(32*i_lane)+:32]),
                .hold_div_i           (hold_div[i_lane]),
                .hold_o               (hold_lanes[i_lane]),
                .result_mask_o        (result_lanes_mask[i_lane]),
                .result_mult_o        (result_lanes_mult[(2*LLEN*i_lane)+:2*LLEN]),
                .result_o             (result_lanes[(LLEN*i_lane)+:LLEN]),
                .sat_o                (result_sat_o[((LLEN/8)*i_lane)+:LLEN/8])
            );
        end
    endgenerate

    assign any_lane_hold = |hold_lanes;

    always_comb begin
        result_mult_low = '0;
        for (int i = 0; i < VLEN/32; i++) begin
            result_mult_low[(32*i)+:32] = result_lanes_mult[(64*i)+:32];
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Mask results
//////////////////////////////////////////////////////////////////////////////

    logic [VLENB-1:0] result_mask;

    always_comb begin
        result_mask = '0;
        unique case (vsew_i)
            EW8:
                for (int i = 0; i < LANES; i++)
                    result_mask[(LLEN/8)*i+:LLEN/8] = result_lanes_mask[i];

            EW16:
                for (int i = 0; i < LANES; i++)
                    result_mask[(LLEN/16)*i+:LLEN/16] = result_lanes_mask[i][(LLEN/16)-1:0];

            default:
                for (int i = 0; i < LANES; i++)
                    result_mask[(LLEN/32)*i+:LLEN/32] = result_lanes_mask[i][(LLEN/32)-1:0];
        endcase
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_mask_o <= '0;
        end
        else begin
            unique case (vsew_i)
                EW8:
                    for (int i = 0; i < 8; i++)
                        if (i == 32'(alu_step_i))
                            result_mask_o[(VLENB*i)+:VLENB] <= result_mask[VLENB-1:0];

                EW16:
                    for (int i = 0; i < 8; i++)
                        if (i == 32'(alu_step_i))
                            result_mask_o[((VLENB/2)*i)+:VLENB/2] <= result_mask[(VLENB/2)-1:0];

                default:
                    for (int i = 0; i < 8; i++)
                        if (i == 32'(alu_step_i))
                            result_mask_o[((VLENB/4)*i)+:VLENB/4] <= result_mask[(VLENB/4)-1:0];
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Result
//////////////////////////////////////////////////////////////////////////////

    logic [VLEN-1:0] first_operand_r;
    logic [VLEN-1:0] second_operand_r;
    valu_res_e       alu_res_r;
    logic            wmul_upper_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            first_operand_r  <= '0;
            second_operand_r <= '0;
            alu_res_r        <= ALU_RES_LANES;
            wmul_upper_r     <= 1'b0;
        end
        else begin
            first_operand_r  <= first_operand_i;
            second_operand_r <= second_operand_i;
            alu_res_r        <= vctrl_i.alu_res;
            wmul_upper_r     <= (alu_phase == PH_EXTRA);
        end
    end

    always_comb begin
        unique case (alu_res_r)
            ALU_RES_RED:       result_o = VLEN'(result_reductions);
            ALU_RES_SECOND:    result_o = second_operand_r;
            ALU_RES_FIRST:     result_o = first_operand_r;
            ALU_RES_MULT_LOW:  result_o = result_mult_low;
            ALU_RES_WMUL:      result_o = wmul_upper_r ? result_lanes_mult[(2*VLEN)-1:VLEN] : result_lanes_mult[VLEN-1:0];
            ALU_RES_SLIDE:     result_o = result_slide;
            ALU_RES_MASK_BITS: result_o = result_mask_bits;
            default:           result_o = result_lanes;
        endcase
    end

    assign hold_o = any_lane_hold | hold_widening_o | hold_product | hold_accumulation | hold_reductions | hold_mask;

endmodule
