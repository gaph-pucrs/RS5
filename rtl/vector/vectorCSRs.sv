/*!\file vectorCSRs.sv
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

module vectorCSRs
    import RS5_pkg::*;
#(
    parameter int VLEN  = 64
) (
    input   logic                   clk,
    input   logic                   reset_n,

    input   logic                   is_vector_op_i,
    input   iTypeVector_e           vector_operation_i,
    /* vsetvl, vsetvli or vsetivli, decoded with the operation */
    input   logic                   vset_i,
    input   logic [31:0]            op1_scalar_i,
    input   logic [31:0]            op2_scalar_i,
    input   logic [10:0]            zimm_i,
    input   logic [4:0]             rs1_i,
    input   logic [4:0]             rd_i,

    output  logic [31:0]            vtype_o,
    /* The value of the vl CSR */
    output  logic [31:0]            vl_csr_o,
    output  logic                   vill_o,

    output  vew_e                   vsew_o,
    output  vlmul_e                 vlmul_o,
    /* log2(LMUL) - SEW in the codes of vew_e, written with vtype: a load or store adds its EEW for log2(EMUL) */
    output  logic signed [3:0]      lmul_minus_sew_o,
    output  logic [$clog2(VLEN):0]  vl_o,
    output  logic [$clog2(VLEN):0]  vl_next_o,
    /* Bit i set for the elements i below vl, written with vl */
    output  logic [VLEN-1:0]        vl_bits_o,
    /* A fault-only-first load trims vl to vl_trim_value_i */
    input   logic                   vl_trim_i,
    input   logic [$clog2(VLEN):0]  vl_trim_value_i
);

    localparam int VLENB   = VLEN/8;
    localparam int VL_BITS = $clog2(VLEN) + 1;

//////////////////////////////////////////////////////////////////////////////
// vtype
//////////////////////////////////////////////////////////////////////////////

    /* The vtype fields of the vset* instruction */
    logic   vma_next, vta_next;
    vew_e   vsew_next;
    vlmul_e vlmul_next;

    /* log2(LMUL) - SEW of the new vtype */
    logic signed [3:0] lmul_minus_sew_next;
    /* vsetvl takes vtype from rs2, where bit 31 (vill) and bits 30:8 are reserved. vsetvli has an 11-bit zimm
     * and vsetivli a 10-bit one (zimm bit 10 is then part of the opcode); bits 8 and up are reserved */
    logic   reserved_bits;
    /* vill is set for SEW > ELEN = 32, the reserved LMUL, the reserved vtype bits, and for fractional LMUL with
     * SEW > LMUL * ELEN (the minimum the spec requires): mf8 never, mf4 only with e8, mf2 with e8 and e16 */
    logic   cfg_error;

    always_comb begin
        if (vector_operation_i == VSETVL) begin
            vma_next   = op2_scalar_i[7];
            vta_next   = op2_scalar_i[6];
            vsew_next  = vew_e'(op2_scalar_i[5:3]);
            vlmul_next = vlmul_e'(op2_scalar_i[2:0]);
        end
        else begin
            vma_next   = zimm_i[7];
            vta_next   = zimm_i[6];
            vsew_next  = vew_e'(zimm_i[5:3]);
            vlmul_next = vlmul_e'(zimm_i[2:0]);
        end
    end

    assign lmul_minus_sew_next = $signed({vlmul_next[2], vlmul_next}) - $signed({1'b0, vsew_next});

    always_comb begin
        unique case (vector_operation_i)
            VSETVL:     reserved_bits = (op2_scalar_i[31:8] != '0);
            VSETIVLI:   reserved_bits = (zimm_i[9:8] != '0);
            default:    reserved_bits = (zimm_i[10:8] != '0);
        endcase
    end

    always_comb begin
        if (reserved_bits || !(vsew_next inside {EW8, EW16, EW32}))
            cfg_error = 1'b1;
        else begin
            unique case (vlmul_next)
                LMUL_RSVD:  cfg_error = 1'b1;
                LMUL_1_8:   cfg_error = 1'b1;
                LMUL_1_4:   cfg_error = (vsew_next != EW8);
                LMUL_1_2:   cfg_error = (vsew_next == EW32);
                default:    cfg_error = 1'b0;
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// vl
//////////////////////////////////////////////////////////////////////////////

    /* Elements of a register at the new SEW, and VLMAX, the elements of a group of LMUL registers */
    logic [$bits(VLENB)-1:0] elements_per_reg;
    logic [$clog2(VLEN):0]   vlmax;
    logic [$clog2(VLEN):0]   vl_requested;

    assign elements_per_reg = VLENB >> vsew_next;

    always_comb begin
        unique case (vlmul_next)
            LMUL_1_2:   vlmax = VL_BITS'(elements_per_reg >> 1);
            LMUL_1_4:   vlmax = VL_BITS'(elements_per_reg >> 2);
            LMUL_1_8:   vlmax = VL_BITS'(elements_per_reg >> 3);
            default:    vlmax = VL_BITS'(elements_per_reg << vlmul_next);
        endcase
    end

    always_comb begin
        if (vector_operation_i == VSETIVLI)
            vl_requested = (32'(rs1_i) > 32'(vlmax)) ? vlmax : VL_BITS'(rs1_i);
        else if (rd_i != '0 && rs1_i == '0)
            vl_requested = vlmax;
        else if (rd_i == '0 && rs1_i == '0)
            vl_requested = vl_o;
        else
            vl_requested = (op1_scalar_i > 32'(vlmax)) ? vlmax : VL_BITS'(op1_scalar_i);
    end

    /* With vill set, vl and rd are 0 */
    assign vl_next_o = cfg_error ? '0 : vl_requested;

//////////////////////////////////////////////////////////////////////////////
// State
//////////////////////////////////////////////////////////////////////////////

    /* vtype resets with vill = 1 and vl = 0, as the spec recommends. With vill set the other vtype fields
     * read as 0 */
    logic vill, vma, vta;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            vill             <= 1'b1;
            vma              <= 1'b0;
            vta              <= 1'b0;
            vsew_o           <= EW8;
            vlmul_o          <= LMUL_1;
            lmul_minus_sew_o <= '0;
            vl_o             <= '0;
            vl_bits_o        <= '0;
        end
        else if (is_vector_op_i && vset_i) begin
            vill             <= cfg_error;
            vma              <= cfg_error ? 1'b0   : vma_next;
            vta              <= cfg_error ? 1'b0   : vta_next;
            vsew_o           <= cfg_error ? EW8    : vsew_next;
            vlmul_o          <= cfg_error ? LMUL_1 : vlmul_next;
            lmul_minus_sew_o <= cfg_error ? '0     : lmul_minus_sew_next;
            vl_o             <= vl_next_o;
            /* VLEN + 1 bits so vl = VLEN fits; truncated */
            vl_bits_o        <= VLEN'(~({(VLEN+1){1'b1}} << vl_next_o));
        end
        else if (vl_trim_i) begin
            vl_o             <= vl_trim_value_i;
            vl_bits_o        <= VLEN'(~({(VLEN+1){1'b1}} << vl_trim_value_i));
        end
    end

//////////////////////////////////////////////////////////////////////////////
// CSR values
//////////////////////////////////////////////////////////////////////////////

    assign vl_csr_o = 32'(vl_o);
    assign vtype_o  = {vill, 23'b0, vma, vta, vsew_o, vlmul_o};
    assign vill_o   = vill;

endmodule
