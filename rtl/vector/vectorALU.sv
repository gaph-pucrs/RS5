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

/* verilator lint_off WIDTHEXPAND */
/* verilator lint_off WIDTHTRUNC */
module vectorALU
    import RS5_pkg::*;
#(
    parameter int VLEN                  = 64,
    parameter int LLEN                  = 32,
    parameter int VLENB                 = 8,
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
    parameter bit VMultiCycleReductions = 1'b0
) (
    input  logic                        clk,
    input  logic                        reset_n,
    input  logic                        stall,

    input  logic [VLEN-1:0]             first_operand,
    input  logic [VLEN-1:0]             second_operand,
    input  logic [VLEN-1:0]             third_operand,
    /* The scalar of the slides by one, unused with VSlideEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [31:0]                 scalar_operand,
    /* verilator lint_on  UNUSEDSIGNAL */
    /* The vector unit is not in V_EXEC */
    input  logic                        unit_idle_i,
    input  logic [3:0]                  cycle_count,
    input  logic [3:0]                  cycle_count_r,
    input  vlmul_e                      vlmul,
    input  logic[$bits(VLEN)-1:0]       vl,
    /* Used by vslide1down, unused with VSlideEnable = 0 */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic[$bits(VLEN)-1:0]       vl_next,
    /* verilator lint_on  UNUSEDSIGNAL */
    input  logic                        vm,
    input  logic [7:0][ VLENB   -1:0]   mask_sew8,
    input  logic [7:0][(VLENB/2)-1:0]   mask_sew16,
    input  logic [7:0][(VLENB/4)-1:0]   mask_sew32,
    /* Active bits of a mask source: below vl and, when masked, set in v0; */
    /* unused with VMaskBitsEnable = 0                                     */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [VLEN-1:0]             mask_active,
    /* verilator lint_on  UNUSEDSIGNAL */

    input  vector_ctrl_t                vctrl_i,
    input  vew_e                        vsew,
    /* The rounding mode of the fixed-point instructions */
    input  logic [1:0]                  vxrm_i,
    /* Byte shift and offset in registers of the slides; unused with */
    /* VSlideEnable = 0                                              */
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [$clog2(VLENB)-1:0]    slide_shift_i,
    input  logic [5:0]                  slide_offset_regs_i,
    /* verilator lint_on  UNUSEDSIGNAL */

    input  logic                        accumulate_instruction,
    input  logic                        mask_instruction,
    input  logic                        multiply_instruction,
    input  logic                        reduction_instruction,
    input  logic                        widening_instruction,
    input  logic                        widening_accumulate,
    input  logic                        widening_reduction,

    output logic                        hold_o,
    output logic                        hold_widening_o,
    output logic [VLEN-1:0]             result_mask_o,
    output logic [VLEN-1:0]             result_o,
    /* The bytes of the fixed-point elements of result_o that saturated */
    output logic [VLENB-1:0]            result_sat_o,
    /* vcpop and vfirst, valid in their last cycle */
    output logic [31:0]                 result_scalar_o
);

    localparam LANES = VLEN/LLEN;

    logic [LANES-1:0] hold_lanes;
    logic             hold_reductions;
    logic             hold_accumulation;
    logic             hold_mask;
    logic             hold;

//////////////////////////////////////////////////////////////////////////////
// Widening Control
//////////////////////////////////////////////////////////////////////////////
    logic hold_widening_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            hold_widening_r <= 1'b0;
        end
        else if (!stall) begin
            hold_widening_r <= hold_widening_o;
        end
    end

    /* The widening multiply-add adds each half of the registered product  */
    /* to the old destination: WM_MUL multiplies, and its last cycle holds */
    /* while the product is registered; WM_LO adds the low half to vd[2c]  */
    /* and raises hold_widening_o; WM_HI adds the high half to vd[2c+1]    */
    typedef enum logic [1:0] {
        WM_MUL, WM_LO, WM_HI
    } wmacc_phase_e;

    logic         hold_product;
    wmacc_phase_e wmacc_phase;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            wmacc_phase <= WM_MUL;
        end
        else if (!stall) begin
            if (!widening_accumulate)
                wmacc_phase <= WM_MUL;
            else if (!hold) begin
                unique case (wmacc_phase)
                    WM_MUL:  wmacc_phase <= WM_LO;
                    WM_LO:   wmacc_phase <= WM_HI;
                    default: wmacc_phase <= WM_MUL;
                endcase
            end
        end
    end

    assign hold_product = widening_accumulate && (wmacc_phase == WM_MUL) && !hold;

    always_comb begin
        if (widening_accumulate)
            hold_widening_o = (wmacc_phase == WM_LO) && !hold;
        else
            hold_widening_o = widening_instruction && !hold && !hold_widening_r;
    end

    /* In WM_LO and WM_HI the lanes add at 2*SEW: they take a half of the */
    /* product and the old destination (third_operand), and keep the      */
    /* product registered                                                 */
    logic wmacc_add;
    assign wmacc_add = widening_accumulate && (wmacc_phase != WM_MUL);

//////////////////////////////////////////////////////////////////////////////
// Accumulation Control
//////////////////////////////////////////////////////////////////////////////
    logic hold_accumulation_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            hold_accumulation_r <= 1'b0;
        end
        else begin
            hold_accumulation_r <= hold_accumulation;
        end
    end

    assign hold_accumulation = accumulate_instruction && !hold && !hold_accumulation_r;

//////////////////////////////////////////////////////////////////////////////
// Mask Control
//////////////////////////////////////////////////////////////////////////////
    logic hold_mask_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            hold_mask_r <= 1'b0;
        end
        else begin
            hold_mask_r <= hold_mask;
        end
    end

    assign hold_mask = mask_instruction && !hold && !hold_mask_r ;

//////////////////////////////////////////////////////////////////////////////
// Reductions
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] second_operand_reductions;
    logic [31:0] result_reductions;

    assign second_operand_reductions = (cycle_count_r > 0)
                                     ?  result_reductions
                                     :  second_operand[31:0];

    vectorReductions #(
            .VLEN                  (VLEN),
            .VLENB                 (VLENB),
            .VRedSumEnable         (VRedSumEnable),
            .VRedLogicEnable       (VRedLogicEnable),
            .VRedMinMaxEnable      (VRedMinMaxEnable),
            .VMultiCycleReductions (VMultiCycleReductions)
    )   u_vector_reductions (
            .clk               (clk),
            .reset_n           (reset_n),
            .stall             (stall),
            .enable_i          (reduction_instruction),
            .vctrl_i           (vctrl_i),
            .widening_reduction(widening_reduction),
            .first_operand     (first_operand),
            .second_operand    (second_operand_reductions),
            .vsew              (vsew),
            .cycle_count_r     (cycle_count_r),
            .vl                (vl),
            .vm                (vm),
            .mask_sew8         (mask_sew8),
            .mask_sew16        (mask_sew16),
            .mask_sew32        (mask_sew32),
            .hold_o            (hold_reductions),
            .result_o          (result_reductions)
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
            .dest_reg_i        (cycle_count_r),
            .first_operand     (first_operand),
            .second_operand    (second_operand),
            .scalar_operand    (scalar_operand),
            .vsew              (vsew),
            .vlmul             (vlmul),
            .vl                (vl),
            .vl_next           (vl_next),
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
            .stall              (stall),
            .mask_op_i          (vctrl_i.mask_op),
            .unit_idle_i        (unit_idle_i),
            .part_index_i       (cycle_count_r[2:0]),
            .vsew               (vsew),
            .source_i           (first_operand),
            .active_i           (mask_active),
            .result_o           (result_mask_bits),
            .result_scalar_o    (result_scalar_o)
        );
    end
    else begin : v_maskbits_gen_off
        assign result_mask_bits = '0;
        assign result_scalar_o  = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Multiplication_common
//////////////////////////////////////////////////////////////////////////////

    logic       ended_acc;
    logic       mult_enable;

    assign ended_acc = vctrl_i.accumulate
                        &&  (
                                (vlmul == LMUL_1_2  && cycle_count > 1)
                            ||  (vlmul == LMUL_1    && cycle_count > 1)
                            ||  (vlmul == LMUL_2    && cycle_count > 2)
                            ||  (vlmul == LMUL_4    && cycle_count > 4)
                            ||  (vlmul == LMUL_8    && cycle_count > 8)
                            );

    assign mult_enable = (
                            multiply_instruction
                        &&  (!ended_acc)
                        &&  (!hold_widening_r == 1'b1)
                        &&  (!hold_accumulation_r)
                        &&  (!wmacc_add)
                        );

//////////////////////////////////////////////////////////////////////////////
// Division Common
//////////////////////////////////////////////////////////////////////////////

    logic div_enable;

    if (VDivEnable) begin : v_div_common_gen_on
        assign div_enable = (vctrl_i.div && !unit_idle_i);
    end
    else begin : v_div_common_gen_off
        assign div_enable = 1'b0;
    end

//////////////////////////////////////////////////////////////////////////////
// Lanes
//////////////////////////////////////////////////////////////////////////////

    logic enable_lane;
    logic [LANES-1:0][LLEN/8-1:0] result_lanes_mask;
    logic [(2*VLEN)-1:0]    result_lanes_mult;
    logic [   VLEN -1:0]    result_lanes;
    logic [   VLEN -1:0]    result_mult_low;

    /* The lanes stop in the extra cycle of a compare (hold_mask_r): with      */
    /* LLEN > 32 a lane that kept running would restart its element counter, */
    /* raise hold_llen again and re-arm hold_mask, so the compare never ends. */
    /* Loads and stores do not use the lanes: with LLEN > 32 a running lane */
    /* raises hold_llen and breaks the LSU sequencing. Neither do the mask  */
    /* bit instructions, computed in vectorMask.                            */
    /* The widening multiply-add keeps the lanes running in WM_HI, which */
    /* follows its hold_widening_o                                       */
    assign enable_lane = !unit_idle_i && vctrl_i.starts_exec && !vctrl_i.load && !vctrl_i.store && !(hold_widening_r && !widening_accumulate) && !hold_accumulation_r && !hold_mask_r && !reduction_instruction && !vctrl_i.slide1 && !vctrl_i.slide_rs1_offset && !mask_bits_instruction;

    /* Lane inputs of the widening multiply-add: a widening multiply in */
    /* WM_MUL, then an add at 2*SEW of a product half and the old vd    */
    logic [VLEN-1:0] lane_first_operand, lane_second_operand;
    vector_ctrl_t    lane_vctrl;
    vew_e            lane_vsew, vsew_wide;
    logic            lane_hold_widening;

    always_comb begin
        if (vsew == EW8)
            vsew_wide = EW16;
        else
            vsew_wide = EW32;
    end

    /* The widening multiply-add runs a widening multiply in WM_MUL and an */
    /* add in WM_LO and WM_HI: its own lane fields are those of the add,   */
    /* and WM_MUL sets lane_wmul                                           */
    always_comb begin
        lane_vctrl           = vctrl_i;
        lane_vctrl.lane_wmul = vctrl_i.lane_wmul || (widening_accumulate && wmacc_phase == WM_MUL);
    end

    always_comb begin
        if (!widening_accumulate) begin
            lane_vsew           = vsew;
            lane_first_operand  = first_operand;
            lane_second_operand = second_operand;
        end
        else if (wmacc_phase == WM_MUL) begin
            lane_vsew           = vsew;
            lane_first_operand  = first_operand;
            lane_second_operand = second_operand;
        end
        else if (wmacc_phase == WM_LO) begin
            lane_vsew           = vsew_wide;
            lane_first_operand  = result_lanes_mult[VLEN-1:0];
            lane_second_operand = third_operand;
        end
        else begin
            lane_vsew           = vsew_wide;
            lane_first_operand  = result_lanes_mult[(2*VLEN)-1:VLEN];
            lane_second_operand = third_operand;
        end
    end

    assign lane_hold_widening = hold_widening_r || wmacc_add;

    generate
        for (genvar i_lane = 0; i_lane < LANES; i_lane++) begin : LANE_LOOP
            vectorLane #(
                .LLEN          (LLEN),
                .VMinMaxEnable (VMinMaxEnable),
                .VMergeEnable  (VMergeEnable),
                .VCarryEnable  (VCarryEnable),
                .VDivEnable    (VDivEnable),
                .VFixedPointEnable (VFixedPointEnable)
            )   u_vectorLane (
                .clk               (clk),
                .reset_n           (reset_n),
                .first_operand_i   (lane_first_operand [(LLEN*i_lane)+:LLEN]),
                .second_operand_i  (lane_second_operand[(LLEN*i_lane)+:LLEN]),
                .third_operand_i   (third_operand [(LLEN*i_lane)+:LLEN]),
                .mask_sew8_i       (mask_sew8 [cycle_count_r][((LLEN/ 8)*i_lane)+:LLEN/8]),
                .mask_sew16_i      (mask_sew16[cycle_count_r][((LLEN/16)*i_lane)+:LLEN/16]),
                .mask_sew32_i      (mask_sew32[cycle_count_r][((LLEN/32)*i_lane)+:LLEN/32]),
                .enable_i          (enable_lane),
                .vctrl_i           (lane_vctrl),
                .vsew              (lane_vsew),
                .vm                (vm),
                .vxrm_i            (vxrm_i),
                .mult_enable       (mult_enable),
                .hold_widening     (lane_hold_widening),
                .mult_signed_mode  (vctrl_i.mult_signed_mode),
                .div_enable        (div_enable),
                .hold_o            (hold_lanes[i_lane]),
                .result_mask_o     (result_lanes_mask[i_lane]),
                .result_mult_o     (result_lanes_mult[(2*LLEN*i_lane)+:2*LLEN]),
                .result_o          (result_lanes[(LLEN*i_lane)+:LLEN]),
                .sat_o             (result_sat_o[((LLEN/8)*i_lane)+:LLEN/8])
            );
        end
    endgenerate

    always_comb begin
        result_mult_low = '0;
        for (int i = 0; i < VLEN/32; i++) begin
            result_mult_low[(32*i)+:32] = result_lanes_mult[(64*i)+:64];
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Mask Instructions
//////////////////////////////////////////////////////////////////////////////
    logic [VLENB-1:0] result_mask;

    always_comb begin
        result_mask = '0;
        unique case (vsew)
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
            unique case (vsew)
                EW8:
                    for (int i = 0; i < 8; i++)
                        if (i == cycle_count_r)
                            result_mask_o[(VLENB*i)+:VLENB] <= result_mask[VLENB-1:0];

                EW16:
                    for (int i = 0; i < 8; i++)
                        if (i == cycle_count_r)
                            result_mask_o[((VLENB/2)*i)+:VLENB/2] <= result_mask[(VLENB/2)-1:0];

                default:
                    for (int i = 0; i < 8; i++)
                        if (i == cycle_count_r)
                            result_mask_o[((VLENB/4)*i)+:VLENB/4] <= result_mask[(VLENB/4)-1:0];
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Hold generation
//////////////////////////////////////////////////////////////////////////////

    assign hold = |hold_lanes;

    assign hold_o = hold | hold_widening_o | hold_product | hold_accumulation | hold_reductions | hold_mask;

//////////////////////////////////////////////////////////////////////////////
// Result Demux
//////////////////////////////////////////////////////////////////////////////

    logic [VLEN-1:0] first_operand_r;
    logic [VLEN-1:0] second_operand_r;
    valu_res_e       alu_res_r;
    logic            hold_widening_2r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            first_operand_r    <= '0;
            second_operand_r   <= '0;
            alu_res_r          <= ALU_RES_LANES;
            hold_widening_2r   <= '0;
        end
        else begin
            first_operand_r    <= first_operand;
            second_operand_r   <= second_operand;
            alu_res_r          <= vctrl_i.alu_res;
            hold_widening_2r   <= hold_widening_r;
        end
    end

    always_comb begin
        unique case (alu_res_r)
            ALU_RES_RED:       result_o = {'0, result_reductions};
            ALU_RES_SECOND:    result_o = second_operand_r;
            ALU_RES_FIRST:     result_o = first_operand_r;
            ALU_RES_MULT_LOW:  result_o = result_mult_low;
            ALU_RES_WMUL:      result_o = (hold_widening_2r == 1'b1) ? result_lanes_mult[(2*VLEN)-1:VLEN] : result_lanes_mult[VLEN-1:0];
            ALU_RES_SLIDE:     result_o = result_slide;
            ALU_RES_MASK_BITS: result_o = result_mask_bits;
            default:           result_o = result_lanes;
        endcase
    end

endmodule
/* verilator lint_on WIDTHEXPAND */
/* verilator lint_on WIDTHTRUNC  */
