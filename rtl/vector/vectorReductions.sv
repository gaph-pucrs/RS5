/*!\file vectorReductions.sv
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

module vectorReductions
    import RS5_pkg::*;
#(
    parameter int VLEN                  = 64,
    parameter bit VRedSumEnable         = 1'b1,
    parameter bit VRedLogicEnable       = 1'b1,
    parameter bit VRedMinMaxEnable      = 1'b1,
    parameter bit VMultiCycleReductions = 1'b1
) (
    input  logic                        clk,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic                        reset_n,
    input  logic                        enable_i,
    /* verilator lint_on UNUSEDSIGNAL  */
    input  logic                        stall_i,
    /* Only the fields of the reductions are used here */
    /* verilator lint_off UNUSEDSIGNAL */
    input  vector_ctrl_t                vctrl_i,
    /* verilator lint_on  UNUSEDSIGNAL */
    /* vwredsum, vwredsumu: each source register is reduced in two passes */
    input  logic                        widening_reduction_i,

    input  logic [VLEN-1:0]             first_operand_i,
    input  logic [31:0]                 second_operand_i,

    input  vew_e                        vsew_i,
    input  logic [3:0]                  alu_step_i,
    input  logic [$clog2(VLEN):0]       vl_i,
    input  logic                        vm_i,

    input  logic [7:0][(VLEN/ 8)-1:0]   mask_sew8_i,
    input  logic [7:0][(VLEN/16)-1:0]   mask_sew16_i,
    input  logic [7:0][(VLEN/32)-1:0]   mask_sew32_i,

    output logic                        hold_o,
    output logic [31:0]                 result_o
);

    localparam int VLENB   = VLEN/8;
    localparam int VL_BITS = $clog2(VLEN) + 1;

//////////////////////////////////////////////////////////////////////////////
// Mask
//////////////////////////////////////////////////////////////////////////////

    logic [ VLENB   -1:0] mask_8b;
    logic [(VLENB/2)-1:0] mask_16b;
    logic [(VLENB/4)-1:0] mask_32b;

    /* The widening sum reductions read each source register in two passes of 2*SEW elements: pass c takes
     * half c[0] of the SEW mask of source register c >> 1 */
    logic [2:0] src_reg;

    assign src_reg = alu_step_i[3:1];

    assign mask_8b = mask_sew8_i[alu_step_i];

    always_comb begin
        if (!widening_reduction_i)
            mask_16b = mask_sew16_i[alu_step_i];
        else if (alu_step_i[0])
            mask_16b = mask_sew8_i[src_reg][VLENB-1:VLENB/2];
        else
            mask_16b = mask_sew8_i[src_reg][(VLENB/2)-1:0];
    end

    always_comb begin
        if (!widening_reduction_i)
            mask_32b = mask_sew32_i[alu_step_i];
        else if (alu_step_i[0])
            mask_32b = mask_sew16_i[src_reg][(VLENB/2)-1:VLENB/4];
        else
            mask_32b = mask_sew16_i[src_reg][(VLENB/4)-1:0];
    end

//////////////////////////////////////////////////////////////////////////////
// Sum
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_redsum;

    if (VRedSumEnable && !VMultiCycleReductions) begin : v_redsum_gen_on
        logic [ 7:0] result_redsum_8b;
        logic [15:0] result_redsum_16b;
        logic [31:0] result_redsum_32b;

        /* first_operand_i goes into each tree as its elements of SEW bits */
        vectorReductionTree #(
            .SEW    (8),
            .VLEN   (VLEN),
            .RED_OP (RED_SUM)
        )   reduction_tree_sum_8b (
            .elements_i    (first_operand_i),
            .accumulator_i (second_operand_i[7:0]),
            .vl_i          (vl_i),
            .vm_i          (vm_i),
            .mask_i        (mask_8b),
            .result_o      (result_redsum_8b)
        );

        vectorReductionTree #(
            .SEW    (16),
            .VLEN   (VLEN),
            .RED_OP (RED_SUM)
        )   reduction_tree_sum_16b (
            .elements_i    (first_operand_i),
            .accumulator_i (second_operand_i[15:0]),
            .vl_i          (vl_i),
            .vm_i          (vm_i),
            .mask_i        (mask_16b),
            .result_o      (result_redsum_16b)
        );

        vectorReductionTree #(
            .SEW    (32),
            .VLEN   (VLEN),
            .RED_OP (RED_SUM)
        )   reduction_tree_sum_32b (
            .elements_i    (first_operand_i),
            .accumulator_i (second_operand_i[31:0]),
            .vl_i          (vl_i),
            .vm_i          (vm_i),
            .mask_i        (mask_32b),
            .result_o      (result_redsum_32b)
        );

        /* The result of the tree of SEW */
        always_comb begin
            unique case (vsew_i)
                EW8:     result_redsum = 32'(result_redsum_8b);
                EW16:    result_redsum = 32'(result_redsum_16b);
                default: result_redsum = result_redsum_32b;
            endcase
        end
    end
    else begin : v_redsum_gen_off
        assign result_redsum = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Logic
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_redand;
    logic [31:0] result_redor;
    logic [31:0] result_redxor;

    if (VRedLogicEnable && !VMultiCycleReductions) begin : v_redlogic_gen_on
        /* AND, OR and XOR are bitwise, so the 8 and 16 bit reductions run on the 32 bit trees: each inactive
         * element takes the identity of its operation, the accumulator goes in the low SEW bits of word 0 with
         * the identity above, and the 32 bit result is folded to SEW at the end */
        logic [VLENB-1:0] active_byte;
        logic [VLEN-1:0]  active_bits;
        logic [VLEN-1:0]  inverted_operand;
        logic [31:0]      sew_bits;

        logic [(VLENB/4)-1:0][31:0] and_operand;
        logic [(VLENB/4)-1:0][31:0] xor_operand;
        logic [31:0]                and_accumulator;
        logic [31:0]                xor_accumulator;
        logic [31:0]                result_and_32b;
        logic [31:0]                result_xor_32b;

        always_comb begin
            for (int i = 0; i < VLENB; i++) begin
                unique case (vsew_i)
                    EW8:     active_byte[i] = (vm_i || mask_8b [i  ]) && (i   < vl_i);
                    EW16:    active_byte[i] = (vm_i || mask_16b[i/2]) && (i/2 < vl_i);
                    default: active_byte[i] = (vm_i || mask_32b[i/4]) && (i/4 < vl_i);
                endcase
                active_bits[(8*i)+:8] = {8{active_byte[i]}};
            end
        end

        always_comb begin
            unique case (vsew_i)
                EW8:     sew_bits = 32'h0000_00FF;
                EW16:    sew_bits = 32'h0000_FFFF;
                default: sew_bits = 32'hFFFF_FFFF;
            endcase
        end

        /* OR runs on the AND tree with inputs and result inverted (De Morgan: or(x) = ~and(~x)) */
        assign inverted_operand = first_operand_i ^ {VLEN{vctrl_i.red_or}};

        always_comb begin
            for (int i = 0; i < VLENB/4; i++) begin
                and_operand[i] = inverted_operand[(32*i)+:32] | ~active_bits[(32*i)+:32];
                xor_operand[i] = first_operand_i [(32*i)+:32] &  active_bits[(32*i)+:32];
            end
        end

        assign and_accumulator = ((second_operand_i ^ {32{vctrl_i.red_or}}) & sew_bits) | ~sew_bits;
        assign xor_accumulator =   second_operand_i                 & sew_bits;

        vectorReductionTree #(
            .SEW    (32),
            .VLEN   (VLEN),
            .RED_OP (RED_AND)
        )   reduction_tree_and (
            .elements_i    (and_operand),
            .accumulator_i (and_accumulator),
            .vl_i          (VL_BITS'(VLEN/32)),
            .vm_i          (1'b1),
            .mask_i        ('1),
            .result_o      (result_and_32b)
        );

        vectorReductionTree #(
            .SEW    (32),
            .VLEN   (VLEN),
            .RED_OP (RED_XOR)
        )   reduction_tree_xor (
            .elements_i    (xor_operand),
            .accumulator_i (xor_accumulator),
            .vl_i          (VL_BITS'(VLEN/32)),
            .vm_i          (1'b1),
            .mask_i        ('1),
            .result_o      (result_xor_32b)
        );

        /* The 32 bit results folded to SEW */
        always_comb begin
            unique case (vsew_i)
                EW8: begin
                    result_redand = {24'b0, result_and_32b[7:0]   & result_and_32b[15:8]
                                          & result_and_32b[23:16] & result_and_32b[31:24]};
                    result_redxor = {24'b0, result_xor_32b[7:0]   ^ result_xor_32b[15:8]
                                          ^ result_xor_32b[23:16] ^ result_xor_32b[31:24]};
                end
                EW16: begin
                    result_redand = {16'b0, result_and_32b[15:0] & result_and_32b[31:16]};
                    result_redxor = {16'b0, result_xor_32b[15:0] ^ result_xor_32b[31:16]};
                end
                default: begin
                    result_redand = result_and_32b;
                    result_redxor = result_xor_32b;
                end
            endcase
        end

        assign result_redor = result_redand ^ sew_bits;
    end
    else begin : v_redlogic_gen_off
        assign result_redand = '0;
        assign result_redor  = '0;
        assign result_redxor = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Min and max
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] result_redminmax;

    if (VRedMinMaxEnable && !VMultiCycleReductions) begin : v_redminmax_gen_on
        /* One minu tree per width covers the four operations: flipping the MSB of each element turns the signed
         * order into the unsigned one, and inverting every bit turns max into min (max(a,b) = ~min(~a,~b)) */
        logic [31:0]     minmax_pattern;
        logic [VLEN-1:0] minmax_operand;
        logic [31:0]     minmax_accumulator;

        logic [ 7:0] result_minu_8b;
        logic [15:0] result_minu_16b;
        logic [31:0] result_minu_32b;

        /* The same XOR pattern goes into the elements and the accumulator and comes out of the result; the
         * identity of the inactive elements ('1 for minu) is the right one after the transform */
        always_comb begin
            unique case (vsew_i)
                EW8:     minmax_pattern = {4{{8{vctrl_i.red_max}}  ^ {vctrl_i.red_signed, 7'b0}}};
                EW16:    minmax_pattern = {2{{16{vctrl_i.red_max}} ^ {vctrl_i.red_signed, 15'b0}}};
                default: minmax_pattern =     {32{vctrl_i.red_max}} ^ {vctrl_i.red_signed, 31'b0};
            endcase
        end

        assign minmax_operand     = first_operand_i  ^ {(VLEN/32){minmax_pattern}};
        assign minmax_accumulator = second_operand_i ^ minmax_pattern;

        /* minmax_operand goes into each tree as its elements of SEW bits */
        vectorReductionTree #(
            .SEW    (8),
            .VLEN   (VLEN),
            .RED_OP (RED_MINU)
        )   reduction_tree_minu_8b (
            .elements_i    (minmax_operand),
            .accumulator_i (minmax_accumulator[7:0]),
            .vl_i          (vl_i),
            .vm_i          (vm_i),
            .mask_i        (mask_8b),
            .result_o      (result_minu_8b)
        );

        vectorReductionTree #(
            .SEW    (16),
            .VLEN   (VLEN),
            .RED_OP (RED_MINU)
        )   reduction_tree_minu_16b (
            .elements_i    (minmax_operand),
            .accumulator_i (minmax_accumulator[15:0]),
            .vl_i          (vl_i),
            .vm_i          (vm_i),
            .mask_i        (mask_16b),
            .result_o      (result_minu_16b)
        );

        vectorReductionTree #(
            .SEW    (32),
            .VLEN   (VLEN),
            .RED_OP (RED_MINU)
        )   reduction_tree_minu_32b (
            .elements_i    (minmax_operand),
            .accumulator_i (minmax_accumulator),
            .vl_i          (vl_i),
            .vm_i          (vm_i),
            .mask_i        (mask_32b),
            .result_o      (result_minu_32b)
        );

        /* The result of the tree of SEW, with the inverse transform */
        always_comb begin
            unique case (vsew_i)
                EW8:     result_redminmax = {24'b0, result_minu_8b  ^ minmax_pattern[7:0]};
                EW16:    result_redminmax = {16'b0, result_minu_16b ^ minmax_pattern[15:0]};
                default: result_redminmax =         result_minu_32b ^ minmax_pattern;
            endcase
        end
    end
    else begin : v_redminmax_gen_off
        assign result_redminmax = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Multi-cycle
//////////////////////////////////////////////////////////////////////////////

    /* The source register is reduced 32 bits per cycle: each step combines one 32 bit chunk of first_operand_i,
     * element by element, into a 32 bit accumulator, and after the last chunk the accumulator is folded to one
     * element (2 steps with SEW = 8, 1 with SEW = 16) */
    logic [31:0] result_multi_cycle;

    /* Element by element add of two 32 bit slices: a separator bit between bytes stops the carry at an element
     * boundary (a = b = 0) or lets it through inside an element (a = 1, b = 0) */
    function automatic logic [31:0] simd_add(input logic [31:0] a, input logic [31:0] b,
                                             input logic [2:0] bnd);
        /* verilator lint_off UNUSEDSIGNAL */
        logic [34:0] s;     /* the separator bits are dropped */
        /* verilator lint_on UNUSEDSIGNAL */
        s = {a[31:24], ~bnd[2], a[23:16], ~bnd[1], a[15:8], ~bnd[0], a[7:0]}
          + {b[31:24],    1'b0, b[23:16],    1'b0, b[15:8],    1'b0, b[7:0]};
        return {s[34:27], s[25:18], s[16:9], s[7:0]};
    endfunction

    /* Element by element unsigned minimum: a - b with the same separators, which at a boundary (a = b = 1) also
     * add the +1 of the next element; the sum bit of a boundary separator is the carry out of the element below
     * it, which is 1 when a >= b */
    function automatic logic [31:0] simd_minu(input logic [31:0] a, input logic [31:0] b,
                                              input logic [2:0] bnd, input vew_e sew);
        /* verilator lint_off UNUSEDSIGNAL */
        logic [35:0] d;     /* only the carries are used */
        /* verilator lint_on UNUSEDSIGNAL */
        logic [3:0]  carry, a_ge_b;
        logic [31:0] nb, r;
        nb = ~b;
        d = {1'b0, a[31:24],   1'b1, a[23:16],   1'b1, a[15:8],   1'b1, a[7:0]}
          + {1'b0, nb[31:24], bnd[2], nb[23:16], bnd[1], nb[15:8], bnd[0], nb[7:0]}
          + 36'd1;
        carry = {d[35], d[26], d[17], d[8]};
        unique case (sew)
            EW8:     a_ge_b = carry;
            EW16:    a_ge_b = {{2{carry[3]}}, {2{carry[1]}}};
            default: a_ge_b = {4{carry[3]}};
        endcase
        for (int k = 0; k < 4; k++)
            r[(8*k)+:8] = a_ge_b[k] ? b[(8*k)+:8] : a[(8*k)+:8];
        return r;
    endfunction

    if (VMultiCycleReductions) begin : multi_cycle_reduction_on
        localparam int CHUNKS    = VLEN/32;
        localparam int STEP_BITS = $clog2(CHUNKS+2);

        logic [STEP_BITS-1:0] step;
        logic [STEP_BITS-1:0] last_step;
        logic                 last_cycle;

        /* Operation */
        logic [2:0]  boundary;
        logic [31:0] pattern, identity, sew_bits;

        /* Active elements of the chunk of this step, one bit per byte */
        logic [3:0]  active_byte;
        logic [31:0] active_bits;

        /* Operands of the step */
        logic [31:0] accumulator, initial_value, chunk, chunk_operand, fold_operand;
        logic [31:0] operand_a, operand_b, step_result;

        /* Element by element operation on the 32 bits */
        logic [31:0] sum, smaller;

        always_comb begin
            unique case (vsew_i)
                EW8:     last_step = STEP_BITS'(CHUNKS + 1);
                EW16:    last_step = STEP_BITS'(CHUNKS);
                default: last_step = STEP_BITS'(CHUNKS - 1);
            endcase
        end

        /* The last step is combinational, in the cycle hold_o falls */
        assign last_cycle = (step == last_step);
        assign hold_o     = enable_i && !last_cycle;

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                step <= '0;
            else if (enable_i && !last_cycle)
                step <= step + 1'b1;
            else
                step <= '0;
        end

        assign identity = {32{vctrl_i.red_and || vctrl_i.red_minmax}};

        /* OR runs as AND with inputs and result inverted, and min/max as minu with the pattern of the
         * single-cycle trees */
        always_comb begin
            unique case (vsew_i)
                EW8: begin
                    boundary = 3'b111;
                    pattern  = {4{{8{vctrl_i.red_max || vctrl_i.red_or}} ^ {vctrl_i.red_signed, 7'b0}}};
                    sew_bits = 32'h0000_00FF;
                end
                EW16: begin
                    boundary = 3'b010;
                    pattern  = {2{{16{vctrl_i.red_max || vctrl_i.red_or}} ^ {vctrl_i.red_signed, 15'b0}}};
                    sew_bits = 32'h0000_FFFF;
                end
                default: begin
                    boundary = 3'b000;
                    pattern  = {32{vctrl_i.red_max || vctrl_i.red_or}} ^ {vctrl_i.red_signed, 31'b0};
                    sew_bits = 32'hFFFF_FFFF;
                end
            endcase
        end

        always_comb begin
            for (int j = 0; j < 4; j++) begin
                unique case (vsew_i)
                    EW8:     active_byte[j] = (vm_i || mask_8b [(4*step) + j    ]) && (((4*step) + j    ) < vl_i);
                    EW16:    active_byte[j] = (vm_i || mask_16b[(2*step) + (j/2)]) && (((2*step) + (j/2)) < vl_i);
                    default: active_byte[j] = (vm_i || mask_32b[step[$clog2(CHUNKS)-1:0]]) && (32'(step) < vl_i);
                endcase
                active_bits[(8*j)+:8] = {8{active_byte[j]}};
            end
        end

        /* The accumulator starts with the scalar operand in element 0 and the identity of the operation
         * elsewhere, as do the inactive elements */
        assign chunk         = (step < STEP_BITS'(CHUNKS)) ? first_operand_i[(32*step)+:32] : '0;
        assign chunk_operand = ((chunk ^ pattern) & active_bits) | (identity & ~active_bits);
        assign initial_value = ((second_operand_i ^ pattern) & sew_bits) | (identity & ~sew_bits);
        assign fold_operand  = (step == STEP_BITS'(CHUNKS)) ? (accumulator >> 16) : (accumulator >> 8);

        assign operand_a = (step == '0)                 ? initial_value : accumulator;
        assign operand_b = (step < STEP_BITS'(CHUNKS)) ? chunk_operand : fold_operand;

        assign sum     = (VRedSumEnable)    ? simd_add(operand_a, operand_b, boundary)     : '0;
        assign smaller = (VRedMinMaxEnable) ? simd_minu(operand_a, operand_b, boundary, vsew_i) : '0;

        always_comb begin
            if (vctrl_i.red_sum)
                step_result = sum;
            else if (vctrl_i.red_minmax)
                step_result = smaller;
            else if (vctrl_i.red_and)
                step_result = (VRedLogicEnable) ? (operand_a & operand_b) : '0;
            else
                step_result = (VRedLogicEnable) ? (operand_a ^ operand_b) : '0;
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                accumulator <= '0;
            else if (enable_i)
                accumulator <= step_result;
        end

        assign result_multi_cycle = (step_result ^ pattern) & sew_bits;
    end
    else begin : multi_cycle_reduction_off
        assign hold_o             = 1'b0;
        assign result_multi_cycle = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// Result
//////////////////////////////////////////////////////////////////////////////

    always_ff @(posedge clk) begin
        if (!stall_i) begin
            if (VMultiCycleReductions) begin
                result_o <= result_multi_cycle;
            end
            else begin
                if (vctrl_i.red_or)
                    result_o <= result_redor;
                else if (vctrl_i.red_xor)
                    result_o <= result_redxor;
                else if (vctrl_i.red_sum)
                    result_o <= result_redsum;
                else if (vctrl_i.red_minmax)
                    result_o <= result_redminmax;
                else
                    result_o <= result_redand;
            end
        end
    end

endmodule
