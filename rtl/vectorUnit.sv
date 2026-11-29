/*!\file vectorUnit.sv
 *
 * Willian Nunes    <willian.nunes@edu.pucrs.br>
 * Angelo Dal Zotto <angelo.dalzotto@edu.pucrs.br>
 * Marcos Sartori   <marcos.sartori@acad.pucrs.br>
 * Ney Calazans     <ney.calazans@ufsc.br>
 * Fernando Moraes  <fernando.moraes@pucrs.br>
 * GAPH - Hardware Design Support Group
 * PUCRS - Pontifical Catholic University of Rio Grande do Sul <https://pucrs.br/>
 */

`include "RS5_pkg.sv"

/* verilator lint_off WIDTHEXPAND */
/* verilator lint_off WIDTHTRUNC */
module vectorUnit
    import RS5_pkg::*;
#(
    parameter environment_e Environment           = ASIC,
    parameter int           VLEN                  = 64,
    parameter int           LLEN                  = 32,
    parameter int           BUS_WIDTH             = 32,
    parameter bit           VMinMaxEnable         = 1'b1,
    parameter bit           VMergeEnable          = 1'b1,
    parameter bit           VCarryEnable          = 1'b1,
    parameter bit           VDivEnable            = 1'b1,
    parameter bit           VRedLogicEnable       = 1'b1,
    parameter bit           VRedMinMaxEnable      = 1'b1,
    parameter bit           VRedSumEnable         = 1'b1,
    parameter bit           VMaskBitsEnable       = 1'b1,
    parameter bit           VSlideEnable          = 1'b1,
    parameter bit           VGatherEnable         = 1'b1,
    parameter bit           VFixedPointEnable     = 1'b1,
    parameter bit           VIndexedMemEnable     = 1'b1,
    parameter bit           VSegmentEnable        = 1'b1,
    parameter bit           VMultiCycleReductions = 1'b0
)
(
    input   logic                  clk,
    input   logic                  reset_n,
    input   logic                  stall,

    /* Only the register fields, vm and zimm: the other fields come */
    /* decoded in vctrl_i                                            */
    /* verilator lint_off UNUSEDSIGNAL */
    input   logic [31:0]           instruction_i,
    /* verilator lint_on UNUSEDSIGNAL */
    input   logic                  enable_i,
    /* Only passed to the CSRs: the vector unit reads the control */
    /* decoded with it in vectorDecode                             */
    input   iTypeVector_e          vector_operation_i,
    input   vector_ctrl_t          vctrl_i,

    input   logic [31:0]           op1_scalar_i,
    input   logic [31:0]           op2_scalar_i,

    output  logic                  hold_o,

    output  logic [31:0]           vtype_o,
    output  logic [31:0]           vlen_o,
    output  logic                  vill_o,
    /* Reserved register group or SEW/LMUL for the instruction (traps) */
    output  logic                  illegal_cfg_o,

    output logic [31:0]            mem_address_o,
    output logic                   mem_read_enable_o,
    output logic [BUS_WIDTH/8-1:0] mem_write_enable_o,
    output logic [BUS_WIDTH-1:0]   mem_write_data_o,
    input  logic [BUS_WIDTH-1:0]   mem_read_data_i,

    output  logic [31:0]           res_scalar_o,
    output  logic                  wr_en_scalar_o,

    /* The rounding mode of the fixed-point instructions, and a write of */
    /* an element that saturated (vxsat)                                  */
    input   logic [1:0]            vxrm_i,
    output  logic                  vxsat_set_o,

    /* An access fault of a vector load reaches execute; the unit tells */
    /* whether it suppresses it (fault-only-first, element other than 0) */
    input   logic                  load_fault_i,
    output  logic                  load_fault_suppressed_o
);

    localparam VLENB = VLEN/8;

    // Decoding signals
    logic [ 4:0] rd, rs1, rs2;
    logic [10:0] zimm;
    logic        vm;
    logic        op_vector, op_vload, op_vstore;
    logic        mask_full_result;
    logic        whole_reg_load_store;
    logic        whole_reg_instruction;
    logic        mask_load_store;

    logic        accumulate_instruction_r;
    logic        mask_instruction_nr;
    logic        multiply_instruction_r;
    logic        reduction_instruction_r;
    logic        widening_multiply_r;
    logic        widening_accumulate_r;
    logic        widening_reduction_r;

    vew_e   vsew, vsew_effective;
    vlmul_e vlmul, vlmul_effective;
    logic[$bits(VLEN )-1:0] vl, vl_curr_reg, vl_next_reg, vl_next;
    logic [VLEN-1:0]        vl_bits;
    logic[$bits(VLENB)-1:0] elements_per_reg;
    logic[$bits(VLEN )-1:0] total_elements_processed;
    logic                   vector_process_done;

    vector_states_e  state, next_state;

    logic [VLEN-1:0]  scalar_replicated, imm_replicated;
    logic [VLEN-1:0]  v0_mask;

    logic [4:0]       rs1_addr, rs2_addr, rd_addr;
    logic [4:0]       vs1_addr, vs2_addr;
    logic [VLEN-1:0]  vs1_data, vs2_data;
    logic [3:0]       cycle_count, cycle_count_r;
    /* Up to 16: vwredsum with LMUL = 8 reads each source register twice */
    logic [4:0]       cycle_count_vd;
    logic             hazard_detected;
    logic             hold, hold_widening, hold_alu, hold_lsu;
    /* Fault-only-first: vl trimmed when the instruction ends */
    logic                   vl_trim_write;
    logic [$bits(VLEN)-1:0] vl_trim;
    logic             should_stall;

    logic [VLEN-1:0]  first_operand, second_operand, third_operand;

    logic [4:0]       vd_addr, vd_addr_r;
    logic [VLEN-1:0]  result_alu, result_alu_mask, result_lsu, result;
    logic [VLENB-1:0] result_alu_sat;
    logic [31:0]      result_scalar_alu;
    logic [VLENB-1:0] write_enable;

    assign hold = hold_alu | hold_lsu;

//////////////////////////////////////////////////////////////////////////////
// Decoding
//////////////////////////////////////////////////////////////////////////////

    assign rd  = instruction_i[11:7];
    assign rs1 = instruction_i[19:15];
    assign rs2 = instruction_i[24:20];
    assign vm  = instruction_i[25];

    assign zimm     = {instruction_i[30:20]};

    assign op_vload  = enable_i && vctrl_i.load;
    assign op_vstore = enable_i && vctrl_i.store;
    assign op_vector = enable_i && !vctrl_i.load && !vctrl_i.store;

    assign whole_reg_load_store   = (op_vload || op_vstore) && vctrl_i.mem_whole_reg;
    assign mask_load_store        = (op_vload || op_vstore) && vctrl_i.mem_mask;
    /* Whole register loads/stores and vmv<nr>r ignore vl and vtype */
    assign whole_reg_instruction  = whole_reg_load_store || (op_vector && vctrl_i.vmvr);
    /* Mask results computed for the whole register at once, on result_alu, */
    /* instead of element by element on result_alu_mask                     */
    assign mask_full_result       = vctrl_i.mask_logical || vctrl_i.set_first;

    logic vm_effective;
    assign vm_effective = vm || vctrl_i.mask_is_data;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            accumulate_instruction_r <= 1'b0;
            mask_instruction_nr      <= 1'b0;
            multiply_instruction_r   <= 1'b0;
            reduction_instruction_r  <= 1'b0;
            widening_multiply_r      <= 1'b0;
            widening_accumulate_r    <= 1'b0;
            widening_reduction_r     <= 1'b0;
        end
        else if (!should_stall) begin
            if (next_state == V_EXEC) begin
                accumulate_instruction_r <= vctrl_i.accumulate;
                mask_instruction_nr      <= vctrl_i.mask_result;
                multiply_instruction_r   <= vctrl_i.multiply;
                reduction_instruction_r  <= vctrl_i.reduction;
                widening_multiply_r      <= vctrl_i.widening_multiply;
                widening_accumulate_r    <= vctrl_i.widening_accumulate;
                widening_reduction_r     <= vctrl_i.widening_reduction;
            end
            else begin
                accumulate_instruction_r <= 1'b0;
                mask_instruction_nr      <= 1'b0;
                multiply_instruction_r   <= 1'b0;
                reduction_instruction_r  <= 1'b0;
                widening_multiply_r      <= 1'b0;
                widening_accumulate_r    <= 1'b0;
                widening_reduction_r     <= 1'b0;
            end
        end
    end

//////////////////////////////////////////////////////////////////////////////
// CSRs
//////////////////////////////////////////////////////////////////////////////

    vectorCSRs #(
        .VLEN   (VLEN),
        .VLENB  (VLENB)
    ) vectorCSRs1 (
        .clk                    (clk),
        .reset_n                (reset_n),
        .is_vector_op_i         (enable_i),
        .vector_operation_i     (vector_operation_i),
        .vset_i                 (vctrl_i.vset),
        .op1_scalar_i           (op1_scalar_i),
        .op2_scalar_i           (op2_scalar_i),
        .zimm                   (zimm),
        .rs1                    (rs1),
        .rd                     (rd),
        .vtype_o                (vtype_o),
        .vlen_o                 (vlen_o),
        .vill_o                 (vill_o),
        .vsew                   (vsew),
        .vlmul                  (vlmul),
        .vl                     (vl),
        .vl_next                (vl_next),
        .vl_bits                (vl_bits),
        .vl_trim_i              (vl_trim_write),
        .vl_trim_value_i        (vl_trim)
    );

//////////////////////////////////////////////////////////////////////////////
// Illegal configurations: checks that depend on vtype (the encoding-only
// checks are in the decoder). Does not depend on enable_i, which execute
// gates with this output.
//////////////////////////////////////////////////////////////////////////////

    /* Registers in a group of LMUL; a fractional LMUL uses one register */
    logic [3:0] lmul_regs;
    logic       lmul_ge1;
    always_comb begin
        unique case (vlmul)
            LMUL_2:  lmul_regs = 4'd2;
            LMUL_4:  lmul_regs = 4'd4;
            LMUL_8:  lmul_regs = 4'd8;
            default: lmul_regs = 4'd1;
        endcase
    end
    assign lmul_ge1 = (vlmul inside {LMUL_1, LMUL_2, LMUL_4, LMUL_8});

    /* Group sizes are powers of two, so alignment is a mask of the low bits */
    function automatic logic misaligned(logic [4:0] reg_num, logic [4:0] group_regs);
        return (reg_num & (group_regs - 5'd1)) != '0;
    endfunction

    function automatic logic groups_overlap(logic [4:0] a, logic [4:0] a_regs, logic [4:0] b, logic [4:0] b_regs);
        return ({1'b0, a} < {1'b0, b} + {1'b0, b_regs}) && ({1'b0, b} < {1'b0, a} + {1'b0, a_regs});
    endfunction

    /* Widening: EEW = 2*SEW and EMUL = 2*LMUL must be legal (SEW <= 16, LMUL <= 4). */
    logic [4:0] vd_regs;
    assign vd_regs = vctrl_i.widening ? (lmul_ge1 ? {lmul_regs, 1'b0} : 5'd1) : {1'b0, lmul_regs};

    /* The destination may overlap a source of a narrower EEW (widening,  */
    /* extension) only in its highest-numbered part, and only when the    */
    /* source EMUL is at least 1                                          */
    function automatic logic widening_overlap(logic [4:0] dst, logic [4:0] dst_regs, logic [4:0] src, logic [4:0] src_regs, logic src_emul_ge1);
        return groups_overlap(dst, dst_regs, src, src_regs)
            && !(src_emul_ge1 && ({1'b0, src} + {1'b0, src_regs} == {1'b0, dst} + {1'b0, dst_regs}));
    endfunction

    /* vzext and vsext read vs2 with EEW = SEW/f and EMUL = LMUL/f: a group of */
    /* LMUL/f registers, or one register when EMUL < 1. In vwadd.w* and        */
    /* vwsub.w* vs2 has the destination EEW and EMUL                           */
    logic [4:0] vs2_regs;
    logic       vs2_emul_ge1;
    always_comb begin
        vs2_regs     = {1'b0, lmul_regs};
        vs2_emul_ge1 = lmul_ge1;
        if (vctrl_i.integer_extension) begin
            unique case (vctrl_i.ext_sel)
                EXT_VF2: begin
                    vs2_emul_ge1 = (vlmul inside {LMUL_2, LMUL_4, LMUL_8});
                    if (vs2_emul_ge1)
                        vs2_regs = {2'b0, lmul_regs[3:1]};
                    else
                        vs2_regs = 5'd1;
                end
                EXT_VF4: begin
                    vs2_emul_ge1 = (vlmul inside {LMUL_4, LMUL_8});
                    if (vs2_emul_ge1)
                        vs2_regs = {3'b0, lmul_regs[3:2]};
                    else
                        vs2_regs = 5'd1;
                end
                default: ;
            endcase
        end
        else if (vctrl_i.src2_wide) begin
            vs2_regs = vd_regs;
        end
        /* Narrowing: EMUL = 2*LMUL, one register when LMUL < 1 */
        else if (vctrl_i.narrowing) begin
            if (lmul_ge1)
                vs2_regs = {lmul_regs, 1'b0};
            else
                vs2_regs = 5'd1;
        end
    end

    /* Compares write one mask register, which may only overlap the lowest-numbered */
    /* register of a source group                                                   */
    function automatic logic mask_dest_overlap(logic [4:0] dst, logic [4:0] src, logic [4:0] src_regs);
        return (dst > src) && ({1'b0, dst} < {1'b0, src} + {1'b0, src_regs});
    endfunction

    /* The index group of vrgatherei16 has EEW = 16 and EMUL = 16/SEW*LMUL: */
    /* 2*LMUL for SEW = 8 (reserved with LMUL = 8), LMUL for SEW = 16 and   */
    /* LMUL/2 for SEW = 32, and one register when EMUL < 1                   */
    logic [4:0] vs1_regs;
    always_comb begin
        vs1_regs = {1'b0, lmul_regs};
        if (vctrl_i.gather_ei16) begin
            unique case (vsew)
                EW8: begin
                    if (lmul_ge1)
                        vs1_regs = {lmul_regs, 1'b0};
                    else
                        vs1_regs = 5'd1;
                end
                EW16:
                    vs1_regs = {1'b0, lmul_regs};
                default: begin
                    if (lmul_regs > 4'd1)
                        vs1_regs = {2'b0, lmul_regs[3:1]};
                    else
                        vs1_regs = 5'd1;
                end
            endcase
        end
    end

    logic vs1_is_vector;
    logic check_vd, check_vs2, check_vs1;
    logic arith_illegal;

    assign vs1_is_vector = (vctrl_i.form == F_V);
    assign check_vd      = !(vctrl_i.mask_result || vctrl_i.reduction || vctrl_i.scalar_mask);
    /* The mask logical, set-first and counting sources are single mask */
    /* registers                                                         */
    assign check_vs2     = !vctrl_i.vmv && !mask_full_result && !vctrl_i.mask_count;
    /* In vzext, vsext and the mask bit instructions the vs1 field selects */
    /* the operation                                                       */
    assign check_vs1     = vs1_is_vector && !vctrl_i.reduction && !vctrl_i.integer_extension && !mask_full_result && !vctrl_i.mask_count
                        && !vctrl_i.compress;

    always_comb begin
        arith_illegal = 1'b0;
        if (check_vd  && misaligned(rd,  vd_regs))           arith_illegal = 1'b1;
        if (check_vs2 && misaligned(rs2, vs2_regs))          arith_illegal = 1'b1;
        if (check_vs1 && misaligned(rs1, vs1_regs))          arith_illegal = 1'b1;

        if (vctrl_i.widening) begin
            if (vsew != EW8 && vsew != EW16)                 arith_illegal = 1'b1;
            if (vlmul == LMUL_8)                             arith_illegal = 1'b1;
            /* vs2 of vwadd.w* and vwsub.w* has the destination EEW: it may overlap vd */
            if (!vctrl_i.src2_wide && widening_overlap(rd, vd_regs, rs2, {1'b0, lmul_regs}, lmul_ge1))
                                                             arith_illegal = 1'b1;
            if (vs1_is_vector && widening_overlap(rd, vd_regs, rs1, {1'b0, lmul_regs}, lmul_ge1))
                                                             arith_illegal = 1'b1;
        end

        /* Narrowing: EEW = 2*SEW and EMUL = 2*LMUL of vs2 must be legal; vd may */
        /* overlap vs2 only in its lowest-numbered part                         */
        if (vctrl_i.narrowing) begin
            if (vsew != EW8 && vsew != EW16)                 arith_illegal = 1'b1;
            if (vlmul == LMUL_8)                             arith_illegal = 1'b1;
            if (rd != rs2 && groups_overlap(rd, vd_regs, rs2, vs2_regs))
                                                             arith_illegal = 1'b1;
        end

        /* The source EEW = SEW/f must be at least 8 */
        /* The widening sum reductions take any LMUL: vd is one element */
        if (vctrl_i.widening_reduction && vsew == EW32)      arith_illegal = 1'b1;

        if (vctrl_i.integer_extension) begin
            if (vctrl_i.ext_sel == EXT_VF2 && vsew == EW8)   arith_illegal = 1'b1;
            if (vctrl_i.ext_sel == EXT_VF4 && vsew != EW32)  arith_illegal = 1'b1;
            if (widening_overlap(rd, vd_regs, rs2, vs2_regs, vs2_emul_ge1))
                                                             arith_illegal = 1'b1;
        end

        /* The mask logical sources and destination may overlap in any way; */
        /* set-first has the rule below                                       */
        if (vctrl_i.mask_result && !mask_full_result) begin
            if (mask_dest_overlap(rd, rs2, {1'b0, lmul_regs}))                  arith_illegal = 1'b1;
            if (vs1_is_vector && mask_dest_overlap(rd, rs1, {1'b0, lmul_regs})) arith_illegal = 1'b1;
        end

        /* The set-first destination cannot be the source, nor v0 when masked */
        if (vctrl_i.set_first && (rd == rs2 || (!vm && rd == '0)))
                                                             arith_illegal = 1'b1;

        /* The viota destination group cannot overlap the source */
        if (vctrl_i.viota && groups_overlap(rd, vd_regs, rs2, 5'd1))
                                                             arith_illegal = 1'b1;

        /* vslideup and vslide1up cannot write over their source */
        if ((vctrl_i.slide_up || vctrl_i.slide1up) && groups_overlap(rd, {1'b0, lmul_regs}, rs2, {1'b0, lmul_regs}))
                                                             arith_illegal = 1'b1;

        /* The gathers cannot write over their sources */
        if ((vctrl_i.gather_vector || vctrl_i.gather_scalar) && groups_overlap(rd, {1'b0, lmul_regs}, rs2, {1'b0, lmul_regs}))
                                                             arith_illegal = 1'b1;
        if (vctrl_i.gather_vector && groups_overlap(rd, {1'b0, lmul_regs}, rs1, vs1_regs))
                                                             arith_illegal = 1'b1;
        if (vctrl_i.gather_ei16 && vsew == EW8 && vlmul == LMUL_8)
                                                             arith_illegal = 1'b1;

        /* vcompress cannot write over its source nor its mask register vs1 */
        if (vctrl_i.compress && (groups_overlap(rd, {1'b0, lmul_regs}, rs2, {1'b0, lmul_regs})
                              || groups_overlap(rd, {1'b0, lmul_regs}, rs1, 5'd1)))
                                                             arith_illegal = 1'b1;
    end

    /* Loads and stores: the data of all but the indexed has EEW = width */
    /* and EMUL = (EEW/SEW)*LMUL, so log2(EMUL) = log2(LMUL) + EEW - SEW  */
    /* in the codes of vew_e. The indexed data has EEW = SEW.             */
    logic                mem_indexed;
    logic                mem_data_eew_is_width;
    logic signed [3:0]   mem_emul_log2;
    logic                mem_emul_legal;
    vlmul_e              mem_emul;
    logic [4:0]          mem_emul_regs;

    assign mem_indexed           = VIndexedMemEnable && (vctrl_i.mem_mode == INDEXED);
    assign mem_data_eew_is_width = (vctrl_i.load || vctrl_i.store) && !mem_indexed;
    assign mem_emul_log2         = $signed({vlmul[2], vlmul}) + $signed({1'b0, vctrl_i.mem_eew}) - $signed({1'b0, vsew});
    assign mem_emul_legal        = (mem_emul_log2 >= -4'sd3) && (mem_emul_log2 <= 4'sd3);
    assign mem_emul              = vlmul_e'(mem_emul_log2[2:0]);

    always_comb begin
        unique case (mem_emul)
            LMUL_2:  mem_emul_regs = 5'd2;
            LMUL_4:  mem_emul_regs = 5'd4;
            LMUL_8:  mem_emul_regs = 5'd8;
            default: mem_emul_regs = 5'd1;
        endcase
    end

    /* Indexed: mem_emul is the EMUL of the offsets. With an index EEW over */
    /* or under SEW, the passes go over the registers of the wider of the   */
    /* data and the offsets; the narrower stays on one register for 2 or 4  */
    /* passes (the ratio of the EEWs, 2^mem_slice_shift), at a slice of it  */
    logic       mem_index_wider, mem_index_narrower;
    logic [1:0] mem_slice_shift;
    logic       mem_emul_ge1;

    assign mem_index_wider    = mem_indexed && (vctrl_i.mem_eew > vsew);
    assign mem_index_narrower = mem_indexed && (vctrl_i.mem_eew < vsew);
    assign mem_emul_ge1       = (mem_emul_log2 >= 4'sd0);

    always_comb begin
        if (mem_index_wider)
            mem_slice_shift = 2'(vctrl_i.mem_eew - vsew);
        else if (mem_index_narrower)
            mem_slice_shift = 2'(vsew - vctrl_i.mem_eew);
        else
            mem_slice_shift = '0;
    end

    /* Segments: NFIELDS = nf + 1 fields, each a data group of EMUL         */
    /* registers (one for a fractional EMUL) right after the previous one.  */
    /* The instruction runs once per field, field_count, going through      */
    /* V_IDLE between them, with the address and the registers of the field */
    logic       mem_segment;
    logic       segment_more_fields;
    logic [4:0] mem_data_regs;
    logic [6:0] mem_segment_regs;
    logic [2:0] field_count;
    logic [4:0] field_rd, field_rd_r;

    assign mem_segment         = VSegmentEnable && (vctrl_i.load || vctrl_i.store) && !vctrl_i.mem_whole_reg
                              && (vctrl_i.mem_nf != '0);
    assign segment_more_fields = mem_segment && (field_count < vctrl_i.mem_nf);

    always_comb begin
        if (mem_indexed)
            mem_data_regs = {1'b0, lmul_regs};
        else
            mem_data_regs = mem_emul_regs;
    end

    always_comb begin
        if (mem_segment)
            mem_segment_regs = 7'(mem_data_regs) * 7'({1'b0, vctrl_i.mem_nf} + 4'd1);
        else
            mem_segment_regs = 7'(mem_data_regs);
    end

    /* The first register of the field: rd for field 0, and for the     */
    /* others rd + field_count*mem_data_regs, added up in field_rd_r as */
    /* the fields go by, so that no sum is on the register addresses    */
    assign field_rd = (field_count == '0) ? rd : field_rd_r;

    /* Segments: EMUL*NFIELDS at most 8 and the last field below v32; an   */
    /* indexed segment load cannot write over its offsets.                */
    /* Unit-stride and strided: EMUL from 1/8 to 8 and the data group     */
    /* aligned to it. Indexed: data aligned to LMUL, offsets with EMUL    */
    /* from 1/8 to 8 and aligned to it. A load may write over its offsets */
    /* only as a destination over a source of another EEW: a narrower vd  */
    /* in the lowest-numbered part of the offsets, a wider vd with the    */
    /* offsets in its highest-numbered part and an offset EMUL of at      */
    /* least 1. The data and the offsets of a store are sources, which    */
    /* cannot overlap with different EEWs. Whole register and mask        */
    /* accesses are not checked here. From the control, not enable_i.     */
    logic mem_illegal;
    logic mem_eew_is_sew;
    logic mem_checked;
    assign mem_eew_is_sew = (vctrl_i.mem_eew == vsew);
    assign mem_checked    = (vctrl_i.load || vctrl_i.store) && !vctrl_i.mem_whole_reg && !vctrl_i.mem_mask;
    assign mem_illegal    = mem_checked && (
                                (!mem_indexed && (!mem_emul_legal || misaligned(rd, mem_emul_regs)))
                            ||  ( mem_indexed && misaligned(rd, {1'b0, lmul_regs}))
                            ||  ( mem_indexed && (!mem_emul_legal || misaligned(rs2, mem_emul_regs)))
                            ||  ( mem_index_wider && vctrl_i.load && rd != rs2
                                && groups_overlap(rd, {1'b0, lmul_regs}, rs2, mem_emul_regs))
                            ||  ( mem_index_narrower && vctrl_i.load
                                && widening_overlap(rd, {1'b0, lmul_regs}, rs2, mem_emul_regs, mem_emul_ge1))
                            ||  ( mem_indexed && vctrl_i.store && !mem_eew_is_sew
                                && groups_overlap(rd, mem_segment_regs[4:0], rs2, mem_emul_regs))
                            ||  ( mem_segment && (mem_segment_regs > 7'd8 || 7'(rd) + mem_segment_regs > 7'd32))
                            ||  ( mem_segment && mem_indexed && vctrl_i.load
                                && groups_overlap(rd, mem_segment_regs[4:0], rs2, mem_emul_regs))
                            );

    /* Elements done per cycle: one destination register, one source     */
    /* register for the widening multiply, which writes two per cycle,    */
    /* or one register of offsets when they are wider than the data       */
    always_comb begin
        if (vctrl_i.widening_multiply)
            elements_per_reg = VLENB >> vsew;
        else if (mem_index_wider)
            elements_per_reg = VLENB >> vctrl_i.mem_eew;
        else
            elements_per_reg = VLENB >> vsew_effective;
    end

    assign illegal_cfg_o = (vctrl_i.arith_checked && arith_illegal) || mem_illegal;

//////////////////////////////////////////////////////////////////////////////
// MASKs
//////////////////////////////////////////////////////////////////////////////

    logic [7:0][ VLENB   -1:0] mask_sew8;
    logic [7:0][(VLENB/2)-1:0] mask_sew16;
    logic [7:0][(VLENB/4)-1:0] mask_sew32;

    /* A compare can write v0 while v0 is its mask, and with LMUL > 1 it    */
    /* writes the destination once per source register. The mask then comes */
    /* from the copy of the old destination taken before the first write.   */
    logic [VLEN-1:0] mask_source;
    logic            old_vd_valid;

    /* old_vd_valid is set only by a mask instruction and cleared when it */
    /* ends, so it implies vctrl_i.mask_result                            */
    assign mask_source = (rd == '0 && old_vd_valid) ? third_operand : v0_mask;

    /* Active bits of the mask source of the mask bit instructions: below */
    /* vl and, when masked, set in v0                                      */
    logic [VLEN-1:0] mask_bits_active;
    assign mask_bits_active = vl_bits & (vm ? '1 : v0_mask);

    always_comb begin
        for (int i = 0; i < 8; i++) begin
            mask_sew8 [i] = mask_source[( VLENB   *(i+1))-1-:VLENB];
            mask_sew16[i] = mask_source[((VLENB/2)*(i+1))-1-:VLENB/2];
            mask_sew32[i] = mask_source[((VLENB/4)*(i+1))-1-:VLENB/4];
        end
    end

//////////////////////////////////////////////////////////////////////////////
// FSM
//////////////////////////////////////////////////////////////////////////////

    assign hazard_detected = (state == V_IDLE && |write_enable == 1'b1 && (vs1_addr == vd_addr_r || vs2_addr == vd_addr_r));

    /* vslideup and vslidedown stay one more cycle in V_IDLE, held like a */
    /* hazard, while their offset is registered                          */
    logic slide_setup;
    logic slide_offset_valid;

    /* The gathers and vcompress stay in V_IDLE while vectorPermute runs */
    /* them                                                               */
    logic gather_hold;

    /* A segment access goes back to V_IDLE after each field but the last, */
    /* so it holds the pipeline through V_EXEC whatever next_state is      */
    logic segment_field_hold;
    assign segment_field_hold = (state == V_EXEC) && segment_more_fields;

    assign hold_o = enable_i && (next_state == V_EXEC || hazard_detected == 1'b1 || slide_setup || gather_hold || segment_field_hold);

    /* Fault-only-first: an access fault on an element other than 0 is not */
    /* a trap; vl is trimmed to the lowest such element when the           */
    /* instruction ends. The other elements are loaded as usual, and the   */
    /* faulting accesses write unspecified values, which the spec allows   */
    /* past the trimmed vl.                                                */
    logic                   instruction_done;
    logic [$bits(VLEN)-1:0] fault_element;
    logic                   vl_trim_valid;

    assign instruction_done        = !should_stall && !hold && state == V_EXEC && next_state == V_IDLE
                                  && !segment_more_fields;
    assign load_fault_suppressed_o = load_fault_i && op_vload && vctrl_i.mem_fault_only_first
                                  && (fault_element != '0);
    assign vl_trim_write           = instruction_done && vl_trim_valid;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            vl_trim_valid <= 1'b0;
            vl_trim       <= '0;
        end
        else if (!enable_i || instruction_done) begin
            vl_trim_valid <= 1'b0;
        end
        else if (load_fault_suppressed_o && (!vl_trim_valid || fault_element < vl_trim)) begin
            vl_trim_valid <= 1'b1;
            vl_trim       <= fault_element;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            field_count <= '0;
        else if (!enable_i)
            field_count <= '0;
        else if (!should_stall && !hold && state == V_EXEC && next_state == V_IDLE) begin
            if (segment_more_fields)
                field_count <= field_count + 3'd1;
            else
                field_count <= '0;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            field_rd_r <= '0;
        else if (!should_stall && !hold && state == V_EXEC && next_state == V_IDLE && segment_more_fields)
            field_rd_r <= field_rd + mem_data_regs;
    end

    /* The instruction stays in execute while the bus is stalled: hold its last
     * cycle so it is not restarted; earlier cycles keep computing. Loads and
     * stores hold every cycle: they wait for the bus, and this FSM sequences
     * the LSU (register count, store data). */
    assign should_stall = stall && (op_vload || op_vstore || (state == V_EXEC && next_state == V_IDLE));

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= V_IDLE;
        end
        else if (!should_stall && !hold) begin
            state <= next_state;
        end
    end

    always_comb begin
        unique case (state)
            V_IDLE:
                if ((
                    (op_vector && vctrl_i.starts_exec)
                ||  (op_vload || op_vstore)
                ) && !hazard_detected && !slide_setup && !gather_hold)
                    next_state = V_EXEC;
                else
                    next_state = V_IDLE;

            V_EXEC:
                if ((
                    (vlmul_effective inside {LMUL_1, LMUL_1_2, LMUL_1_4, LMUL_1_8}  && cycle_count_vd < 1)
                ||  (vlmul_effective == LMUL_2  && cycle_count_vd < 2)
                ||  (vlmul_effective == LMUL_4  && cycle_count_vd < 4)
                ||  (vlmul_effective == LMUL_8  && cycle_count_vd < 8)
                /* vwredsum with LMUL = 8 reads each source register twice */
                ||  (vctrl_i.widening_reduction && vlmul == LMUL_8 && cycle_count_vd < 16)
                )
                && (!vector_process_done)
                )
                    next_state = V_EXEC;
                else if (!hold)
                    next_state = V_IDLE;
                else
                    next_state = V_EXEC;

            default:
                next_state = V_IDLE;
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
// Slide offset
//////////////////////////////////////////////////////////////////////////////

    /* The offset of vslideup and vslidedown, in elements, is x[rs1],       */
    /* unsigned, or the immediate, clamped to VLEN, which is not below      */
    /* VLMAX. In bytes it is slide_offset_regs whole registers and          */
    /* slide_offset_bytes bytes. Each destination register c is the low     */
    /* half of {upper, lower}, two consecutive source registers read on the */
    /* two ports (lower on the vs2 port, upper on the vs1 port), shifted    */
    /* down by bytes. vslidedown reads lower = vs2[c + offset_regs] and     */
    /* upper = vs2[c + offset_regs + 1], shifted down by offset_bytes;      */
    /* vslideup reads upper = vs2[c - offset_regs] and lower = the register */
    /* below it, or the same register when offset_bytes is 0, shifted down  */
    /* by VLENB - offset_bytes. The register numbers are kept as bases to   */
    /* add to cycle_count. A register read outside the group is zeroed by   */
    /* vectorSlide (vslidedown) or only feeds elements that are not written */
    /* (vslideup).                                                          */
    localparam int SLIDE_BYTE_BITS = $clog2(VLENB);

    /* The offset up to VLEN, and up to 4*VLEN bytes: 32 registers */
    logic [$clog2(VLEN):0]      slide_offset;
    logic [SLIDE_BYTE_BITS+5:0] slide_offset_total_bytes;
    logic [5:0]                 slide_offset_regs;
    logic [SLIDE_BYTE_BITS-1:0] slide_offset_bytes;

    logic [5:0]                 slide_offset_regs_r;
    logic [SLIDE_BYTE_BITS-1:0] slide_offset_bytes_r;
    logic [SLIDE_BYTE_BITS-1:0] slide_shift_r;
    logic [4:0]                 src_lower_base_r;
    logic [4:0]                 src_upper_base_r;

    assign slide_setup = VSlideEnable && state == V_IDLE && op_vector && vctrl_i.slide_rs1_offset && !slide_offset_valid;

    always_comb begin
        if (vctrl_i.form == F_I)
            slide_offset = {27'b0, rs1};
        else if (op1_scalar_i >= VLEN)
            slide_offset = VLEN;
        else
            slide_offset = op1_scalar_i;

        unique case (vsew)
            EW8:     slide_offset_total_bytes = slide_offset;
            EW16:    slide_offset_total_bytes = slide_offset << 1;
            default: slide_offset_total_bytes = slide_offset << 2;
        endcase
    end

    assign slide_offset_regs  = slide_offset_total_bytes[SLIDE_BYTE_BITS+:6];
    assign slide_offset_bytes = slide_offset_total_bytes[SLIDE_BYTE_BITS-1:0];

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            slide_offset_regs_r  <= '0;
            slide_offset_bytes_r <= '0;
            slide_shift_r        <= '0;
            src_lower_base_r     <= '0;
            src_upper_base_r     <= '0;
        end
        else if (!should_stall && slide_setup) begin
            slide_offset_regs_r  <= slide_offset_regs;
            slide_offset_bytes_r <= slide_offset_bytes;
            if (vctrl_i.slide_up) begin
                slide_shift_r    <= -slide_offset_bytes;
                src_upper_base_r <= rs2 - slide_offset_regs[4:0];
                src_lower_base_r <= rs2 - slide_offset_regs[4:0] - (slide_offset_bytes != '0);
            end
            else begin
                slide_shift_r    <= slide_offset_bytes;
                src_lower_base_r <= rs2 + slide_offset_regs[4:0];
                src_upper_base_r <= rs2 + slide_offset_regs[4:0] + 5'd1;
            end
        end
    end

    /* Set from the cycle after the setup while the slide waits in V_IDLE */
    /* (a hazard keeps it waiting), cleared when it starts V_EXEC          */
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            slide_offset_valid <= 1'b0;
        else if (!should_stall)
            slide_offset_valid <= VSlideEnable && state == V_IDLE && op_vector && vctrl_i.slide_rs1_offset && next_state == V_IDLE;
    end

    /* vslideup does not write the elements below the offset: the     */
    /* destination registers before offset_regs and, in register      */
    /* offset_regs, the bytes below offset_bytes                      */
    logic [VLENB-1:0] slide_up_write;
    always_comb begin
        for (int b = 0; b < VLENB; b++) begin
            if (!(VSlideEnable && vctrl_i.slide_up))
                slide_up_write[b] = 1'b1;
            else if ({2'b0, cycle_count_r} == slide_offset_regs_r)
                slide_up_write[b] = (b >= slide_offset_bytes_r);
            else
                slide_up_write[b] = ({2'b0, cycle_count_r} > slide_offset_regs_r);
        end
    end

    /* vslide1up and vslide1down move one element, with no setup cycle: */
    /* the offset in registers is 0 and the shift is SEW bytes down, or */
    /* VLENB - SEW bytes for vslide1up, which reads upper = vs2[c] and   */
    /* lower = vs2[c - 1]                                               */
    logic [SLIDE_BYTE_BITS-1:0] slide_sew_bytes;
    logic [SLIDE_BYTE_BITS-1:0] slide_shift;
    logic [5:0]                 slide_alu_offset_regs;
    always_comb begin
        unique case (vsew)
            EW8:     slide_sew_bytes = 1;
            EW16:    slide_sew_bytes = 2;
            default: slide_sew_bytes = 4;
        endcase

        if (!vctrl_i.slide1) begin
            slide_shift       = slide_shift_r;
            slide_alu_offset_regs = slide_offset_regs_r;
        end
        else if (vctrl_i.slide1up) begin
            slide_shift       = -slide_sew_bytes;
            slide_alu_offset_regs = '0;
        end
        else begin
            slide_shift       = slide_sew_bytes;
            slide_alu_offset_regs = '0;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// SEW and VLMUL Control
//////////////////////////////////////////////////////////////////////////////

    always_comb begin
        if (vctrl_i.widening || vctrl_i.widening_reduction || vctrl_i.narrowing) begin
            unique case (vsew)
                EW8:
                    vsew_effective = EW16;
                EW16:
                    vsew_effective = EW32;
                default: begin
                    vsew_effective = vsew;
                    //$error("Widening operations with VSEW=32b are not supported");
                end
            endcase
        end
        else if (mem_data_eew_is_width) begin
            vsew_effective = vctrl_i.mem_eew;
        end
        else begin
            vsew_effective = vsew;
        end
    end

    always_comb begin
        if (vctrl_i.vmvxs || vctrl_i.vmvsx || mask_full_result) begin
            vlmul_effective = LMUL_1;
        end
        else if (vctrl_i.vmvr) begin
            unique case (instruction_i[17:15])
                3'h1:    vlmul_effective = LMUL_2;
                3'h3:    vlmul_effective = LMUL_4;
                3'h7:    vlmul_effective = LMUL_8;
                default: vlmul_effective = LMUL_1;
            endcase
        end
        else if (whole_reg_load_store) begin
            unique case (vctrl_i.mem_nf)
                3'h1:    vlmul_effective = LMUL_2;
                3'h3:    vlmul_effective = LMUL_4;
                3'h7:    vlmul_effective = LMUL_8;
                default: vlmul_effective = LMUL_1;
            endcase
        end
        else if (mask_load_store) begin
            vlmul_effective = LMUL_1;
        end
        else if (mem_data_eew_is_width) begin
            vlmul_effective = mem_emul;
        end
        /* Indexed with wider offsets: one pass per register of offsets */
        else if (mem_index_wider) begin
            vlmul_effective = mem_emul;
        end
        else if (vctrl_i.widening || vctrl_i.widening_reduction || vctrl_i.narrowing) begin
            unique case (vlmul)
                LMUL_1:
                    vlmul_effective = LMUL_2;
                LMUL_2:
                    vlmul_effective = LMUL_4;
                LMUL_4:
                    vlmul_effective = LMUL_8;
                LMUL_8: begin
                    vlmul_effective = LMUL_8;
                    //$error("Widening operations with LMUL=8 are not supported");
                end
                default:
                    vlmul_effective = vlmul;
            endcase
        end
        else begin
            vlmul_effective = vlmul;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Cycle Count Control
//////////////////////////////////////////////////////////////////////////////

    always_ff @(posedge clk or negedge reset_n)
        if (!reset_n)
            cycle_count <= 0;
        else if (!should_stall) begin
            if (next_state == V_IDLE)
                cycle_count <= 0;
            else if (next_state == V_EXEC && !hold)
                cycle_count <= cycle_count + 1;
        end

    always_ff @(posedge clk or negedge reset_n)
        if (!reset_n)
            cycle_count_vd <= 0;
        else if (!should_stall) begin
            if (next_state == V_IDLE)
                cycle_count_vd <= 0;
            else if (next_state == V_EXEC && (!hold || hold_widening))
                cycle_count_vd <= cycle_count_vd + 1;
        end

    always_ff @(posedge clk or negedge reset_n)
        if (!reset_n)
            cycle_count_r <= 0;
        else if (!should_stall) begin
            if (vctrl_i.widening_multiply && (!hold || hold_widening))
                cycle_count_r <= cycle_count_vd;
            else if (!hold)
                cycle_count_r <= cycle_count;
        end

//////////////////////////////////////////////////////////////////////////////
// Vector Length Control
//////////////////////////////////////////////////////////////////////////////

    assign vl_next_reg = ($signed(vl_curr_reg - elements_per_reg) >= 0)
                        ? vl_curr_reg - elements_per_reg
                        : 0;

    always_ff @(posedge clk or negedge reset_n)
        if (!reset_n)
            vl_curr_reg <= '0;
        else if (!should_stall) begin
            if (next_state == V_IDLE)
                vl_curr_reg <= 0;
            else if (whole_reg_instruction)
                vl_curr_reg <= '1;
            else if (mask_load_store)
                vl_curr_reg <= (vl >> 3) + ((vl[2:0] & 3'h7) != 3'h0 ? 1 : 0);
            else if (state == V_IDLE && next_state == V_EXEC)
                vl_curr_reg <= vl;
            else if (next_state == V_EXEC && !hold)
                vl_curr_reg <= vl_next_reg;
        end

    always_ff @(posedge clk or negedge reset_n)
        if (!reset_n)
            total_elements_processed <= 0;
        else if (!should_stall) begin
            if (next_state == V_IDLE)
                total_elements_processed <= 0;
            else if (!hold)
                total_elements_processed <= total_elements_processed + elements_per_reg;
        end

    assign vector_process_done = (total_elements_processed >= vl && !whole_reg_instruction && op_vector);

//////////////////////////////////////////////////////////////////////////////
// Register Bank
//////////////////////////////////////////////////////////////////////////////

    // ADDRESS CALCULATION
    /* Operations that extend their sources iterate over the destination */
    /* registers: each source register is read for f of them, one slice  */
    /* of it each time                                                   */
    logic [3:0] src_reg_offset;
    logic [1:0] ext_slice;
    always_comb begin
        unique case (vctrl_i.ext_sel)
            EXT_VF2: begin
                src_reg_offset = {1'b0, cycle_count[3:1]};
                ext_slice      = {1'b0, cycle_count[0]};
            end
            EXT_VF4: begin
                src_reg_offset = {2'b0, cycle_count[3:2]};
                ext_slice      = cycle_count[1:0];
            end
            default: begin
                src_reg_offset = cycle_count;
                ext_slice      = '0;
            end
        endcase
    end

    /* The 2*SEW vs2 of vwadd.w*, vwsub.w* and the narrowing shifts is read */
    /* register by register and not extended                               */
    logic vs2_wide;
    assign vs2_wide = vctrl_i.src2_wide || vctrl_i.narrowing;

    logic [3:0] src2_reg_offset;
    /* The mask source of vcpop, vfirst and viota is one register */
    always_comb begin
        if (vctrl_i.mask_count)
            src2_reg_offset = '0;
        else if (vs2_wide)
            src2_reg_offset = cycle_count;
        /* Narrower offsets: one register of them for 2 or 4 passes */
        else if (mem_index_narrower)
            src2_reg_offset = cycle_count >> mem_slice_shift;
        else
            src2_reg_offset = src_reg_offset;
    end

    assign rs1_addr = src_reg_offset + rs1;
    assign rs2_addr = src2_reg_offset + rs2;
    assign rd_addr  = cycle_count + field_rd;

    /* vectorPermute takes over the register bank while it runs a gather */
    logic             gather_active;
    logic [4:0]       gather_vs1_addr, gather_vs2_addr, gather_vd_addr;
    logic [VLENB-1:0] gather_write_enable;
    logic [VLEN-1:0]  gather_result;
    logic [VLEN-1:0]  gather_element;

    always_comb begin
        // VS1 Address
        if (gather_active) begin
            vs1_addr = gather_vs1_addr;
        end
        /* Wider offsets: one register of data for 2 or 4 passes */
        else if (op_vstore && mem_index_wider) begin
            vs1_addr = field_rd + 5'(cycle_count >> mem_slice_shift);
        end
        else if (op_vstore) begin
            vs1_addr = rd_addr;
        end
        else if (VSlideEnable && vctrl_i.slide1) begin
            if (vctrl_i.slide1up)
                vs1_addr = rs2_addr;
            else
                vs1_addr = rs2_addr + 1;
        end
        else if (VSlideEnable && vctrl_i.slide_rs1_offset) begin
            vs1_addr = src_upper_base_r + cycle_count;
        end
        else begin
            vs1_addr = rs1_addr;
        end

        // VS2 Address
        if (gather_active) begin
            vs2_addr = gather_vs2_addr;
        end
        else if (vctrl_i.accumulate) begin
            if (!hold) begin
                if (vctrl_i.multiplies_vd)
                    vs2_addr = rd_addr;
                else
                    vs2_addr = rs2_addr;
            end
            else begin
                if (vctrl_i.multiplies_vd)
                    vs2_addr = rs2_addr - 1;
                else
                    vs2_addr = vd_addr;
            end
        end
        /* Compares read the old destination on their first hold cycle */
        else if (vctrl_i.mask_result && hold) begin
            vs2_addr = rd;
        end
        /* The widening multiply-add reads the old vd[2c] while it multiplies, */
        /* and vd[2c+1] in the hold_widening cycle, when it adds to vd[2c]     */
        else if (vctrl_i.widening_accumulate && hold) begin
            vs2_addr = vd_addr + hold_widening;
        end
        else if (VSlideEnable && vctrl_i.slide_rs1_offset) begin
            vs2_addr = src_lower_base_r + cycle_count;
        end
        else if (VSlideEnable && vctrl_i.slide1up) begin
            vs2_addr = rs2_addr - 1;
        end
        else begin
            vs2_addr = rs2_addr;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            vd_addr   <= '0;
            vd_addr_r <= '0;
        end
        else if (!should_stall && (!hold || hold_widening)) begin
            if (vctrl_i.reduction || vctrl_i.mask_result)
                vd_addr <= rd;
            /* Narrowing: two source registers per destination register */
            else if (vctrl_i.narrowing)
                vd_addr <= rd + (cycle_count_vd >> 1);
            /* Indexed with wider offsets: 2 or 4 passes per destination register */
            else if (mem_index_wider)
                vd_addr <= field_rd + 5'(cycle_count_vd >> mem_slice_shift);
            else
                vd_addr <= field_rd + cycle_count_vd;
            vd_addr_r <= vd_addr;
        end
    end

    // WRITE ENABLE GENERATION
    /* Elements below vl in the destination register being written. In   */
    /* the hold_widening scheme, vl_curr_reg counts from the first       */
    /* element of the source register, so the second destination         */
    /* register (odd cycle_count_r) starts half a source register later  */
    logic [$bits(VLEN)-1:0] vl_write;
    always_comb begin
        if (!(vctrl_i.widening_multiply && cycle_count_r[0]))
            vl_write = vl_curr_reg;
        else if (vl_curr_reg > (elements_per_reg >> 1))
            vl_write = vl_curr_reg - (elements_per_reg >> 1);
        else
            vl_write = '0;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            write_enable <= '0;
        end
        else if (!should_stall && (state == V_EXEC) && (!hold || hold_widening) && !op_vstore && !vctrl_i.vmvxs && !vctrl_i.scalar_mask) begin
            if (vctrl_i.reduction || vctrl_i.vmvsx) begin
                /* With vl = 0 they do not write the destination */
                if (vl == '0)
                    write_enable <= '0;
                else begin
                    unique case (vsew_effective)
                        EW8:     write_enable <= {'0, 1'b1};
                        EW16:    write_enable <= {'0, 2'b11};
                        default: write_enable <= {'0, 4'b1111};
                    endcase
                end
            end
            else if (whole_reg_instruction || vctrl_i.mask_result) begin
                write_enable <= '1;
            end
            /* Indexed load with wider offsets: the elements of pass       */
            /* cycle_count_r go to slice cycle_count_r mod 2^mem_slice_shift */
            /* of the destination register, SEW each, with the mask bits at  */
            /* the offset EEW                                                */
            else if (mem_index_wider) begin
                write_enable <= '0;
                if (vctrl_i.mem_eew == EW16) begin
                    for (int i = 0; i < VLENB/2; i++)
                        write_enable[(cycle_count_r[0] * (VLENB/2)) + i]
                            <= (vm_effective || mask_sew16[cycle_count_r][i]) && (i < vl_write);
                end
                else if (vsew == EW8) begin
                    for (int i = 0; i < VLENB/4; i++)
                        write_enable[(cycle_count_r[1:0] * (VLENB/4)) + i]
                            <= (vm_effective || mask_sew32[cycle_count_r][i]) && (i < vl_write);
                end
                else begin
                    for (int i = 0; i < VLENB/4; i++)
                        write_enable[(cycle_count_r[0] * (VLENB/2)) + (2*i)+:2]
                            <= {2{(vm_effective || mask_sew32[cycle_count_r][i]) && (i < vl_write)}};
                end
            end
            /* Narrowing: the elements of source register cycle_count_r go to */
            /* half cycle_count_r[0] of the destination register, SEW each    */
            else if (vctrl_i.narrowing) begin
                write_enable <= '0;
                if (vsew_effective == EW16) begin
                    for (int i = 0; i < VLENB/2; i++)
                        write_enable[(cycle_count_r[0] * (VLENB/2)) + i]
                            <= (vm_effective || mask_sew16[cycle_count_r][i]) && (i < vl_write);
                end
                else begin
                    for (int i = 0; i < VLENB/4; i++)
                        write_enable[(cycle_count_r[0] * (VLENB/2)) + (2*i)+:2]
                            <= {2{(vm_effective || mask_sew32[cycle_count_r][i]) && (i < vl_write)}};
                end
            end
            else begin
                unique case (vsew_effective)
                    EW8:
                        for (int i = 0; i < VLENB; i++)
                            if ((vm_effective || mask_sew8[cycle_count_r][i]) && (i < vl_write) && slide_up_write[i])
                                write_enable[i] <= 1'b1;
                            else
                                write_enable[i] <= 1'b0;

                    EW16:
                        for (int i = 0; i < VLENB/2; i++)
                            if ((vm_effective || mask_sew16[cycle_count_r][i]) && (i < vl_write) && slide_up_write[i*2])
                                write_enable[(i*2)+:2] <= 2'b11;
                            else
                                write_enable[(i*2)+:2] <= 2'b00;

                    default:
                        for (int i = 0; i < VLENB/4; i++)
                            if ((vm_effective || mask_sew32[cycle_count_r][i]) && (i < vl_write) && slide_up_write[i*4])
                                write_enable[(i*4)+:4] <= 4'b1111;
                            else
                                write_enable[(i*4)+:4] <= 4'b0000;
                endcase
            end
        end
        else begin
            write_enable <= '0;
        end
    end

    /* A gather starts with no write of the instruction before pending, */
    /* and the vector unit does not write while it runs                  */
    logic [VLENB-1:0] regbank_enable;
    logic [4:0]       regbank_vd_addr;
    logic [VLEN-1:0]  regbank_result;

    always_comb begin
        if (gather_active) begin
            regbank_enable  = gather_write_enable;
            regbank_vd_addr = gather_vd_addr;
            regbank_result  = gather_result;
        end
        else begin
            regbank_enable  = write_enable;
            regbank_vd_addr = vd_addr_r;
            regbank_result  = result;
        end
    end

    vectorRegbank #(
        .Environment (Environment),
        .VLEN        (VLEN),
        .VLENB       (VLENB)
    ) vectorRegbank1 (
        .clk      (clk),
        .reset_n  (reset_n),
        .vs1_addr (vs1_addr),
        .vs2_addr (vs2_addr),
        .enable   (regbank_enable),
        .vd_addr  (regbank_vd_addr),
        .result   (regbank_result),
        .v0_mask  (v0_mask),
        .vs1_data (vs1_data),
        .vs2_data (vs2_data)
    );

//////////////////////////////////////////////////////////////////////////////
// Replicate Immediate and Scalar
//////////////////////////////////////////////////////////////////////////////

    /* The widening add and subtract truncate the scalar to SEW and extend */
    /* it to 2*SEW, like their vector sources                              */
    always_comb begin
        if (vctrl_i.ext_sel == EXT_NONE) begin
            unique case (vsew)
                EW8:     scalar_replicated = {(VLENB)  {op1_scalar_i[ 7:0]}};
                EW16:    scalar_replicated = {(VLENB/2){op1_scalar_i[15:0]}};
                default: scalar_replicated = {(VLENB/4){op1_scalar_i[31:0]}};
            endcase
        end
        else begin
            unique case (vsew)
                EW8:     scalar_replicated = {(VLENB/2){{ 8{vctrl_i.ext_signed && op1_scalar_i[ 7]}}, op1_scalar_i[ 7:0]}};
                default: scalar_replicated = {(VLENB/4){{16{vctrl_i.ext_signed && op1_scalar_i[15]}}, op1_scalar_i[15:0]}};
            endcase
        end
    end

    always_comb begin
        // unsigned
        if (vctrl_i.shift) begin
            unique case (vsew_effective)
                EW8:     imm_replicated = {(VLENB  ){ 3'h0, rs1}};
                EW16:    imm_replicated = {(VLENB/2){11'h0, rs1}};
                default: imm_replicated = {(VLENB/4){27'h0, rs1}};
            endcase
        // signed
        end
        else begin
            unique case (vsew)
                EW8:     imm_replicated = {(VLENB  ){{ 3{rs1[4]}}, rs1}};
                EW16:    imm_replicated = {(VLENB/2){{11{rs1[4]}}, rs1}};
                default: imm_replicated = {(VLENB/4){{27{rs1[4]}}, rs1}};
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Operands
//////////////////////////////////////////////////////////////////////////////

    /* The sources extended to the destination SEW (vzext, vsext, widening */
    /* add and subtract); unchanged for the other operations               */
    logic [VLEN-1:0] vs2_extended, vs1_extended;
    vext_sel_e       vs2_ext_sel, vs1_ext_sel;

    /* vs2 of vwadd.w* and vwsub.w* is not extended, and neither is vs1[0] */
    /* of vwredsum, which already has EEW = 2*SEW                          */
    assign vs2_ext_sel = vs2_wide           ? EXT_NONE : vctrl_i.ext_sel;
    assign vs1_ext_sel = vctrl_i.widening_reduction ? EXT_NONE : vctrl_i.ext_sel;

    vectorExtend #(
        .VLEN (VLEN)
    ) vectorExtendVs2 (
        .data_i       (vs2_data),
        .ext_sel_i    (vs2_ext_sel),
        .ext_signed_i (vctrl_i.ext_signed),
        .slice_i      (ext_slice),
        .vsew_i       (vsew_effective),
        .data_o       (vs2_extended)
    );

    /* vs1 is only extended by 2 (widening add and subtract) */
    vectorExtend #(
        .VLEN         (VLEN),
        .ExtendByFour (1'b0)
    ) vectorExtendVs1 (
        .data_i       (vs1_data),
        .ext_sel_i    (vs1_ext_sel),
        .ext_signed_i (vctrl_i.ext_signed),
        .slice_i      (ext_slice),
        .vsew_i       (vsew_effective),
        .data_o       (vs1_extended)
    );

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            first_operand <= '0;
        end
        else if (!should_stall && !hold) begin
            first_operand  <= vs2_extended;
        end
    end

    /* For compares, third_operand keeps the old destination: it is taken */
    /* on the first hold cycle, before the instruction writes vd.          */
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            third_operand <= '0;
        end
        else if (!should_stall && hold && !old_vd_valid) begin
            third_operand <= vs2_data;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            old_vd_valid <= 1'b0;
        end
        else if (!should_stall) begin
            if (next_state == V_IDLE)
                old_vd_valid <= 1'b0;
            else if (vctrl_i.mask_result && hold)
                old_vd_valid <= 1'b1;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            second_operand <= '0;
        end
        else if (!should_stall && !hold) begin
            if (op_vstore) begin
                second_operand <= vs1_data;
            end
            else if (VSlideEnable && op_vector && (vctrl_i.slide1 || vctrl_i.slide_rs1_offset)) begin
                second_operand <= vs1_data;
            end
            /* vrgather.vx and .vi run as vmv.v.x with the gathered element */
            else if (VGatherEnable && op_vector && vctrl_i.gather_scalar) begin
                second_operand <= gather_element;
            end
            else begin
                unique case (vctrl_i.form)
                    F_X:     second_operand <= scalar_replicated;
                    F_I:     second_operand <= imm_replicated;
                    default: second_operand <= vs1_extended;
                endcase
            end
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Gathers
//////////////////////////////////////////////////////////////////////////////

    if (VGatherEnable) begin : v_gather_gen_on
        vectorPermute #(
            .VLEN (VLEN)
        ) vectorPermute1 (
            .clk                  (clk),
            .reset_n              (reset_n),
            .stall                (stall),
            .enable_i             (op_vector),
            .gather_vector_i      (vctrl_i.gather_vector),
            .gather_ei16_i        (vctrl_i.gather_ei16),
            .gather_scalar_i      (vctrl_i.gather_scalar),
            .compress_i           (vctrl_i.compress),
            .form                 (vctrl_i.form),
            .rd                   (rd),
            .rs1                  (rs1),
            .rs2                  (rs2),
            .vm                   (vm),
            .op1_scalar_i         (op1_scalar_i),
            .vsew                 (vsew),
            .vlmul                (vlmul),
            .vl                   (vl),
            .v0_mask              (v0_mask),
            .unit_idle_i          (state == V_IDLE),
            .unit_free_i          (write_enable == '0),
            .hold_o               (gather_hold),
            .element_replicated_o (gather_element),
            .active_o             (gather_active),
            .vs1_addr_o           (gather_vs1_addr),
            .vs2_addr_o           (gather_vs2_addr),
            .vs1_data_i           (vs1_data),
            .vs2_data_i           (vs2_data),
            .write_enable_o       (gather_write_enable),
            .vd_addr_o            (gather_vd_addr),
            .result_o             (gather_result)
        );
    end
    else begin : v_gather_gen_off
        assign gather_hold         = 1'b0;
        assign gather_element      = '0;
        assign gather_active       = 1'b0;
        assign gather_vs1_addr     = '0;
        assign gather_vs2_addr     = '0;
        assign gather_write_enable = '0;
        assign gather_vd_addr      = '0;
        assign gather_result       = '0;
    end

//////////////////////////////////////////////////////////////////////////////
// LOAD AND STORE UNIT
//////////////////////////////////////////////////////////////////////////////

    vectorLSU #(
        .VLEN              (VLEN             ),
        .VLENB             (VLENB            ),
        .BUS_WIDTH         (BUS_WIDTH        ),
        .VIndexedMemEnable (VIndexedMemEnable),
        .VSegmentEnable    (VSegmentEnable   )
    ) vectorLSU1 (
        .clk                    (clk),
        .reset_n                (reset_n),
        .stall                  (stall),
        .addrMode               (vctrl_i.mem_mode),
        .data_width             (vsew_effective),
        .index_width            (vctrl_i.mem_eew),
        .segment_nf_i           (mem_segment ? vctrl_i.mem_nf : 3'd0),
        .field_i                (field_count),
        .base_address_i         (op1_scalar_i),
        .stride_i               (op2_scalar_i),
        .indexed_offsets_i      (first_operand),
        .write_data_i           (second_operand),
        .current_state          (state),
        .hazard_detected_i      (hazard_detected),
        .is_vload_i             (op_vload),
        .is_vstore_i            (op_vstore),
        .whole_reg_load_store   (whole_reg_load_store),
        .vlmul                  (vlmul_effective),
        .cycle_count_r          (cycle_count_r),
        .vl                     (vl),
        .vl_curr_reg            (vl_curr_reg),
        .vm                     (vm),
        .mask_sew8              (mask_sew8),
        .mask_sew16             (mask_sew16),
        .mask_sew32             (mask_sew32),
        .hold_o                 (hold_lsu),
        .fault_element_o        (fault_element),

        .mem_address_o          (mem_address_o),
        .mem_read_enable_o      (mem_read_enable_o),
        .mem_write_enable_o     (mem_write_enable_o),
        .mem_write_data_o       (mem_write_data_o),
        .mem_read_data_i        (mem_read_data_i),
        .read_data_o            (result_lsu)
    );

//////////////////////////////////////////////////////////////////////////////
// ALU
//////////////////////////////////////////////////////////////////////////////

    /* The operations that extend their sources compute at the destination SEW */
    vew_e vsew_alu;
    assign vsew_alu = (vctrl_i.ext_sel == EXT_NONE) ? vsew : vsew_effective;

    /* Constant during an instruction: registered when it starts, so that */
    /* the ALU takes them from flip-flops instead of from the decode of   */
    /* the operation                                                      */
    vew_e                    vsew_alu_r;
    logic [$bits(VLENB)-1:0] elements_per_reg_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            vsew_alu_r         <= EW8;
            elements_per_reg_r <= '0;
        end
        else if (!should_stall && next_state == V_EXEC) begin
            vsew_alu_r         <= vsew_alu;
            elements_per_reg_r <= elements_per_reg;
        end
    end

    logic [$bits(VLEN )-1:0] vl_reductions;
    assign vl_reductions = (vl_curr_reg > elements_per_reg_r)
                            ? elements_per_reg_r
                            : vl_curr_reg;

    vectorALU #(
        .VLEN                  (VLEN                 ),
        .LLEN                  (LLEN                 ),
        .VLENB                 (VLENB                ),
        .VMinMaxEnable         (VMinMaxEnable        ),
        .VRedLogicEnable       (VRedLogicEnable      ),
        .VRedMinMaxEnable      (VRedMinMaxEnable     ),
        .VRedSumEnable         (VRedSumEnable        ),
        .VMaskBitsEnable       (VMaskBitsEnable      ),
        .VSlideEnable          (VSlideEnable         ),
        .VMergeEnable          (VMergeEnable         ),
        .VCarryEnable          (VCarryEnable         ),
        .VDivEnable            (VDivEnable           ),
        .VFixedPointEnable     (VFixedPointEnable    ),
        .VMultiCycleReductions (VMultiCycleReductions)
    ) vectorALU1 (
        .clk                   (clk),
        .reset_n               (reset_n),
        .stall                 (should_stall),
        .first_operand         (first_operand),
        .second_operand        (second_operand),
        .third_operand         (third_operand),
        .scalar_operand        (op1_scalar_i),
        .vctrl_i               (vctrl_i),
        .slide_shift_i         (slide_shift),
        .slide_offset_regs_i   (slide_alu_offset_regs),
        .cycle_count           (cycle_count),
        .cycle_count_r         (cycle_count_r),
        .vlmul                 (vlmul),
        .vl                    (vl_reductions),
        .vl_next               (vl_next_reg),
        .vm                    (vm),
        .mask_sew8             (mask_sew8),
        .mask_sew16            (mask_sew16),
        .mask_sew32            (mask_sew32),
        .mask_active           (mask_bits_active),
        .accumulate_instruction(accumulate_instruction_r),
        .mask_instruction      (mask_instruction_nr),
        .multiply_instruction  (multiply_instruction_r),
        .reduction_instruction (reduction_instruction_r),
        .widening_instruction  (widening_multiply_r),
        .widening_accumulate   (widening_accumulate_r),
        .widening_reduction    (widening_reduction_r),
        .current_state         (state),
        .vsew                  (vsew_alu_r),
        .vxrm_i                (vxrm_i),
        .hold_o                (hold_alu),
        .hold_widening_o       (hold_widening),
        .result_mask_o         (result_alu_mask),
        .result_o              (result_alu),
        .result_sat_o          (result_alu_sat),
        .result_scalar_o       (result_scalar_alu)
    );

//////////////////////////////////////////////////////////////////////////////
// Result Demux
//////////////////////////////////////////////////////////////////////////////

    logic   op_vload_r;
    logic   mask_instruction_r;
    logic   mask_full_result_r;
    logic   narrowing_instruction_r;
    vew_e   vsew_effective_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            op_vload_r              <= 1'b0;
            mask_instruction_r      <= '0;
            mask_full_result_r      <= 1'b0;
            narrowing_instruction_r <= 1'b0;
            vsew_effective_r        <= EW8;
        end
        else if (!should_stall) begin
            op_vload_r              <= op_vload;
            mask_instruction_r      <= vctrl_i.mask_result;
            mask_full_result_r      <= mask_full_result;
            narrowing_instruction_r <= vctrl_i.narrowing;
            vsew_effective_r        <= vsew_effective;
        end
    end

    /* A compare writes only its active body elements: masked-off elements */
    /* and the tail keep the old destination (undisturbed is always legal). */
    /* The write happens one cycle after the compare computed it, when the  */
    /* next instruction may already be in execute, so vm and the mask      */
    /* source are registered like mask_instruction_r.                       */
    logic            compare_vm_r;
    logic            compare_v0_copy_r;
    logic [VLEN-1:0] compare_body;
    logic [VLEN-1:0] compare_active;
    logic [VLEN-1:0] result_compare;
    logic [VLEN-1:0] result_mask_new;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            compare_vm_r      <= 1'b0;
            compare_v0_copy_r <= 1'b0;
        end
        else if (!should_stall) begin
            compare_vm_r      <= vm_effective;
            compare_v0_copy_r <= rd == '0 && old_vd_valid;
        end
    end

    /* Elements below vl */
    assign compare_body   = vl_bits;
    assign compare_active = compare_body & (compare_vm_r ? '1 : (compare_v0_copy_r ? third_operand : v0_mask));
    /* The mask logical and set-first results are whole registers, the */
    /* compares come from the mask bits of the ALU                      */
    assign result_mask_new = mask_full_result_r ? result_alu : result_alu_mask;
    assign result_compare  = (third_operand & ~compare_active) | (result_mask_new & compare_active);

    /* The narrowing shifts write the low half of each 2*SEW result: packed */
    /* in VLEN/2 bits, in both halves of the result, and the write enable   */
    /* selects the half of the destination register                         */
    logic [(VLEN/2)-1:0] result_narrow;

    always_comb begin
        result_narrow = '0;
        if (vsew_effective_r == EW16) begin
            for (int i = 0; i < VLENB/2; i++)
                result_narrow[(8*i)+:8] = result_alu[(16*i)+:8];
        end
        else begin
            for (int i = 0; i < VLENB/4; i++)
                result_narrow[(16*i)+:16] = result_alu[(32*i)+:16];
        end
    end

    /* vxsat is set by the write of an active body element that saturated; */
    /* the clips are packed as their result                               */
    logic [(VLENB/2)-1:0] sat_narrow;
    logic [VLENB-1:0]     result_sat;

    always_comb begin
        sat_narrow = '0;
        if (vsew_effective_r == EW16) begin
            for (int i = 0; i < VLENB/2; i++)
                sat_narrow[i] = result_alu_sat[2*i];
        end
        else begin
            for (int i = 0; i < VLENB/4; i++)
                sat_narrow[(2*i)+:2] = result_alu_sat[(4*i)+:2];
        end

        if (narrowing_instruction_r)
            result_sat = {sat_narrow, sat_narrow};
        else
            result_sat = result_alu_sat;
    end

    assign vxsat_set_o = |(result_sat & write_enable);

    always_comb begin
        if (op_vload_r)
            result = result_lsu;
        else if (mask_instruction_r)
            result = result_compare;
        else if (narrowing_instruction_r)
            result = {result_narrow, result_narrow};
        else
            result = result_alu;
    end

//////////////////////////////////////////////////////////////////////////////
// Scalar Result
//////////////////////////////////////////////////////////////////////////////

    always_comb begin
        if (vctrl_i.vset) begin
            res_scalar_o   = vl_next;
            wr_en_scalar_o = 1'b1;
        end
        else if (vctrl_i.vmvxs) begin
            /* SEW < XLEN is sign-extended */
            unique case (vsew_effective)
                EW8:     res_scalar_o = {{24{first_operand[ 7]}}, first_operand[ 7:0]};
                EW16:    res_scalar_o = {{16{first_operand[15]}}, first_operand[15:0]};
                default: res_scalar_o =                           first_operand[31:0];
            endcase
            wr_en_scalar_o = 1'b1;
        end
        /* vcpop and vfirst: valid in their last cycle */
        else if (vctrl_i.scalar_mask) begin
            res_scalar_o   = result_scalar_alu;
            wr_en_scalar_o = 1'b1;
        end
        else begin
            res_scalar_o   = '0;
            wr_en_scalar_o = 1'b0;
        end
    end

endmodule
/* verilator lint_on WIDTHEXPAND */
/* verilator lint_on WIDTHTRUNC */
