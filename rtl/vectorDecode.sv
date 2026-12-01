/*!\file vectorDecode.sv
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
 * Vector instruction decoder, instantiated by the decode stage.
 *
 * \detailed
 * Decodes the OP-V, LOAD-FP and STORE-FP instructions into a vector
 * operation. VNOP means the encoding is reserved or not supported, and
 * vector_invalid_o then raises an illegal instruction. It also tells
 * whether the instruction depends on vtype, so it traps when vill is set.
 */

`include "RS5_pkg.sv"

module vectorDecode
    import RS5_pkg::*;
#(
    parameter bit           VLogicEnable     = 1'b1,
    parameter bit           VMinMaxEnable    = 1'b1,
    parameter bit           VMergeEnable     = 1'b1,
    parameter bit           VCarryEnable     = 1'b1,
    parameter bit           VDivEnable       = 1'b1,
    parameter bit           VRedLogicEnable  = 1'b1,
    parameter bit           VRedMinMaxEnable = 1'b1,
    parameter bit           VRedSumEnable    = 1'b1,
    parameter bit           VMaskBitsEnable  = 1'b1,
    parameter bit           VSlideEnable     = 1'b1,
    parameter bit           VGatherEnable    = 1'b1,
    parameter bit           VFixedPointEnable = 1'b1,
    parameter bit           VIndexedMemEnable = 1'b1,
    parameter bit           VSegmentEnable    = 1'b1
)
(
    /* The opcode (bits 6:0) is decoded by the decode stage, into instruction_operation_i */
    /* verilator lint_off UNUSEDSIGNAL */
    input   logic [31:0]    instruction_i,
    /* verilator lint_on UNUSEDSIGNAL */
    /* VECTOR (OP-V), VLOAD (LOAD-FP), VSTORE (STORE-FP) or any other operation */
    input   iType_e         instruction_operation_i,

    output  iTypeVector_e   vector_operation_o,
    output  logic           vector_invalid_o,
    output  logic           vector_uses_vtype_o,
    /* Registered by the decoder with the operation */
    output  vector_ctrl_t   vector_ctrl_o
);

    logic [2:0] funct3;
    logic [6:0] funct7;

    iTypeVector_e decode_vector_opcfg;
    iTypeVector_e decode_vector_opi;
    iTypeVector_e decode_vector_opm;
    iTypeVector_e decode_vector_arith;
    iTypeVector_e decode_vector_load;
    iTypeVector_e decode_vector_store;

    opCat_e     opCat;
    logic [5:0] funct6;
    logic       vm;
    logic [4:0] vd, vs1, vs2;
    logic       is_mvv;

    assign funct3 = instruction_i[14:12];
    assign funct7 = instruction_i[31:25];

    assign opCat  = opCat_e'(funct3);
    assign funct6 = funct7[6:1];
    assign vm     = funct7[0];
    assign vd     = instruction_i[11:7];
    assign vs1    = instruction_i[19:15];
    assign vs2    = instruction_i[24:20];
    assign is_mvv = (opCat == OPMVV);

    ////////////////////////////////////////////////////////////////////////
    // Instruction classes
    ////////////////////////////////////////////////////////////////////////

    /* An operation of a disabled class decodes as VNOP (illegal) */
    function automatic logic class_enabled(iTypeVector_e op);
        case (op) inside
            VAND, VOR, VXOR:                        return VLogicEnable;
            VMINU, VMIN, VMAXU, VMAX:               return VMinMaxEnable;
            VMERGE:                                 return VMergeEnable;
            VADC, VMADC, VSBC, VMSBC:               return VCarryEnable;
            VDIVU, VDIV, VREMU, VREM:               return VDivEnable;
            VREDAND, VREDOR, VREDXOR:               return VRedLogicEnable;
            VREDMINU, VREDMIN, VREDMAXU, VREDMAX:   return VRedMinMaxEnable;
            VREDSUM, VWREDSUMU, VWREDSUM:           return VRedSumEnable;
            VMSBF, VMSIF, VMSOF,
            VCPOP, VFIRST, VIOTA, VID:              return VMaskBitsEnable;
            VSLIDEUP, VSLIDEDOWN,
            VSLIDE1UP, VSLIDE1DOWN:                 return VSlideEnable;
            VRGATHER, VRGATHEREI16, VCOMPRESS:      return VGatherEnable;
            VSADDU, VSADD, VSSUBU, VSSUB,
            VAADDU, VAADD, VASUBU, VASUB,
            VSSRL, VSSRA, VNCLIPU, VNCLIP, VSMUL:   return VFixedPointEnable;
            default:                                return 1'b1;
        endcase
    endfunction

    ////////////////////////////////////////////////////////////////////////
    // Forms
    ////////////////////////////////////////////////////////////////////////

    /* As in the opcode tables of the spec, each funct6 only exists in some of the forms V (.vv, .vs),
     * X (.vx) and I (.vi). Each table gives the operation of a funct6 and the mask of its forms, and the
     * operation is VNOP when the form of the instruction is not in the mask */

    /* The form of this instruction */
    vForms_e form;

    always_comb begin
        unique case (opCat) inside
            OPIVV, OPMVV:   form = F_V;
            OPIVX, OPMVX:   form = F_X;
            OPIVI:          form = F_I;
            default:        form = F_NONE;
        endcase
    end

    ////////////////////////////////////////////////////////////////////////
    // Configuration
    ////////////////////////////////////////////////////////////////////////

    always_comb begin
        unique case (instruction_i[31:30]) inside
            2'b0?:      decode_vector_opcfg = VSETVLI;
            2'b11:      decode_vector_opcfg = VSETIVLI;
            /* vsetvl requires funct7 = 1000000 */
            2'b10:      decode_vector_opcfg = (instruction_i[29:25] == '0) ? VSETVL : VNOP;
        endcase
    end

    ////////////////////////////////////////////////////////////////////////
    // OPIVV, OPIVX, OPIVI
    ////////////////////////////////////////////////////////////////////////

    /* vmv<nr>r.v: nr - 1 is in simm and must be 0, 1, 3 or 7 */
    logic vmvr_legal;

    /* funct6 100111: vsmul as .vv and .vx, vmv<nr>r as .vi */
    iTypeVector_e vsmul_vmvr;

    /* funct6 010111: vmerge with vm = 0, vmv.v.* with vm = 1 and vs2 = 0 */
    iTypeVector_e vmerge_vmv;

    vForms_e      opi_forms;
    iTypeVector_e opi_op;

    assign vmvr_legal = vm && (vs1 inside {5'd0, 5'd1, 5'd3, 5'd7})
                     && ((vd  & vs1) == '0) && ((vs2 & vs1) == '0);

    always_comb begin
        if (form != F_I)
            vsmul_vmvr = VSMUL;
        else if (vmvr_legal)
            vsmul_vmvr = VMVR;
        else
            vsmul_vmvr = VNOP;
    end

    always_comb begin
        if (!vm)
            vmerge_vmv = VMERGE;
        else if (vs2 == '0)
            vmerge_vmv = VMV;
        else
            vmerge_vmv = VNOP;
    end

    always_comb begin
        unique case (funct6) inside
            6'b000000:     begin opi_forms = F_VXI;  opi_op = VADD;       end
            6'b000010:     begin opi_forms = F_VX;   opi_op = VSUB;       end
            6'b000011:     begin opi_forms = F_XI;   opi_op = VRSUB;      end
            6'b000100:     begin opi_forms = F_VX;   opi_op = VMINU;      end
            6'b000101:     begin opi_forms = F_VX;   opi_op = VMIN;       end
            6'b000110:     begin opi_forms = F_VX;   opi_op = VMAXU;      end
            6'b000111:     begin opi_forms = F_VX;   opi_op = VMAX;       end
            6'b001001:     begin opi_forms = F_VXI;  opi_op = VAND;       end
            6'b001010:     begin opi_forms = F_VXI;  opi_op = VOR;        end
            6'b001011:     begin opi_forms = F_VXI;  opi_op = VXOR;       end
            6'b001100:     begin opi_forms = F_VXI;  opi_op = VRGATHER;   end
            /* The .vv form of 001110 is vrgatherei16 */
            6'b001110:     begin opi_forms = F_VXI;  opi_op = (form == F_V) ? VRGATHEREI16 : VSLIDEUP; end
            6'b001111:     begin opi_forms = F_XI;   opi_op = VSLIDEDOWN; end
            /* vadc and vsbc only exist with vm = 0 (v0 is the carry/borrow) */
            6'b010000:     begin opi_forms = F_VXI;  opi_op = !vm ? VADC : VNOP; end
            /* vmadc and vmsbc with vm = 1 have no carry/borrow-in */
            6'b010001:     begin opi_forms = F_VXI;  opi_op = VMADC;      end
            6'b010010:     begin opi_forms = F_VX;   opi_op = !vm ? VSBC : VNOP; end
            6'b010011:     begin opi_forms = F_VX;   opi_op = VMSBC;      end
            6'b010111:     begin opi_forms = F_VXI;  opi_op = vmerge_vmv; end
            6'b011000:     begin opi_forms = F_VXI;  opi_op = VMSEQ;      end
            6'b011001:     begin opi_forms = F_VXI;  opi_op = VMSNE;      end
            6'b011010:     begin opi_forms = F_VX;   opi_op = VMSLTU;     end
            6'b011011:     begin opi_forms = F_VX;   opi_op = VMSLT;      end
            6'b011100:     begin opi_forms = F_VXI;  opi_op = VMSLEU;     end
            6'b011101:     begin opi_forms = F_VXI;  opi_op = VMSLE;      end
            6'b011110:     begin opi_forms = F_XI;   opi_op = VMSGTU;     end
            6'b011111:     begin opi_forms = F_XI;   opi_op = VMSGT;      end
            6'b100000:     begin opi_forms = F_VXI;  opi_op = VSADDU;     end
            6'b100001:     begin opi_forms = F_VXI;  opi_op = VSADD;      end
            6'b100010:     begin opi_forms = F_VX;   opi_op = VSSUBU;     end
            6'b100011:     begin opi_forms = F_VX;   opi_op = VSSUB;      end
            6'b100101:     begin opi_forms = F_VXI;  opi_op = VSLL;       end
            6'b100111:     begin opi_forms = F_VXI;  opi_op = vsmul_vmvr; end
            6'b101000:     begin opi_forms = F_VXI;  opi_op = VSRL;       end
            6'b101001:     begin opi_forms = F_VXI;  opi_op = VSRA;       end
            6'b101010:     begin opi_forms = F_VXI;  opi_op = VSSRL;      end
            6'b101011:     begin opi_forms = F_VXI;  opi_op = VSSRA;      end
            /* Narrowing shifts: .wv, .wx and .wi */
            6'b101100:     begin opi_forms = F_VXI;  opi_op = VNSRL;      end
            6'b101101:     begin opi_forms = F_VXI;  opi_op = VNSRA;      end
            /* Narrowing clips: .wv, .wx and .wi */
            6'b101110:     begin opi_forms = F_VXI;  opi_op = VNCLIPU;    end
            6'b101111:     begin opi_forms = F_VXI;  opi_op = VNCLIP;     end
            /* The widening sum reductions only exist as .vs (OPIVV) */
            6'b110000:     begin opi_forms = F_V;    opi_op = VWREDSUMU;  end
            6'b110001:     begin opi_forms = F_V;    opi_op = VWREDSUM;   end
            default:       begin opi_forms = F_NONE; opi_op = VNOP;       end
        endcase
    end

    assign decode_vector_opi = ((opi_forms & form) != '0) ? opi_op : VNOP;

    ////////////////////////////////////////////////////////////////////////
    // OPMVV, OPMVX
    ////////////////////////////////////////////////////////////////////////

    /* VXUNARY0 (OPMVV) selects by vs1: vzext and vsext by 4 are 00100 and */

    /* 00101, by 2 are 00110 and 00111. By 8 (00010, 00011) needs SEW = 64 */
    iTypeVector_e vxunary0;

    /* VMUNARY0 (OPMVV) selects by vs1: vmsbf, vmsof and vmsif are 00001, */
    /* 00010 and 00011, viota is 10000 and vid, which requires vs2 = 0,   */
    /* is 10001                                                           */
    iTypeVector_e vmunary0;

    /* VWXUNARY0 (OPMVV) selects by vs1: vmv.x.s, unmasked, is 00000, and  */
    /* vcpop and vfirst are 10000 and 10001. VRXUNARY0 (OPMVX) is vmv.s.x, */
    /* unmasked and with vs2 = 0                                           */
    iTypeVector_e vwxunary0;

    vForms_e      opm_forms;
    iTypeVector_e opm_op;

    always_comb begin
        unique case (vs1)
            5'b00100, 5'b00110: vxunary0 = VZEXT;
            5'b00101, 5'b00111: vxunary0 = VSEXT;
            default:            vxunary0 = VNOP;
        endcase
    end

    always_comb begin
        unique case (vs1)
            5'b00001: vmunary0 = VMSBF;
            5'b00010: vmunary0 = VMSOF;
            5'b00011: vmunary0 = VMSIF;
            5'b10000: vmunary0 = VIOTA;
            5'b10001: vmunary0 = (vs2 == '0) ? VID : VNOP;
            default:  vmunary0 = VNOP;
        endcase
    end

    always_comb begin
        if (!is_mvv) begin
            if (vm && vs2 == '0)
                vwxunary0 = VMVSX;
            else
                vwxunary0 = VNOP;
        end
        else begin
            unique case (vs1)
                5'b00000: vwxunary0 = vm ? VMVXS : VNOP;
                5'b10000: vwxunary0 = VCPOP;
                5'b10001: vwxunary0 = VFIRST;
                default:  vwxunary0 = VNOP;
            endcase
        end
    end

    always_comb begin
        unique case (funct6) inside
            /* Reductions only exist as .vs (OPMVV) */
            6'b000000:     begin opm_forms = F_V;    opm_op = VREDSUM;     end
            6'b000001:     begin opm_forms = F_V;    opm_op = VREDAND;     end
            6'b000010:     begin opm_forms = F_V;    opm_op = VREDOR;      end
            6'b000011:     begin opm_forms = F_V;    opm_op = VREDXOR;     end
            6'b000100:     begin opm_forms = F_V;    opm_op = VREDMINU;    end
            6'b000101:     begin opm_forms = F_V;    opm_op = VREDMIN;     end
            6'b000110:     begin opm_forms = F_V;    opm_op = VREDMAXU;    end
            6'b000111:     begin opm_forms = F_V;    opm_op = VREDMAX;     end
            6'b001000:     begin opm_forms = F_VX;   opm_op = VAADDU;      end
            6'b001001:     begin opm_forms = F_VX;   opm_op = VAADD;       end
            6'b001010:     begin opm_forms = F_VX;   opm_op = VASUBU;      end
            6'b001011:     begin opm_forms = F_VX;   opm_op = VASUB;       end
            6'b001110:     begin opm_forms = F_X;    opm_op = VSLIDE1UP;   end
            6'b001111:     begin opm_forms = F_X;    opm_op = VSLIDE1DOWN; end
            6'b010000:     begin opm_forms = F_VX;   opm_op = vwxunary0;   end
            6'b010010:     begin opm_forms = F_V;    opm_op = vxunary0;    end
            6'b010100:     begin opm_forms = F_V;    opm_op = vmunary0;    end
            /* vcompress only exists as .vm (OPMVV), unmasked */
            6'b010111:     begin opm_forms = F_V;    opm_op = vm ? VCOMPRESS : VNOP; end
            /* Mask logical only exists as .mm (OPMVV), unmasked */
            6'b011000:     begin opm_forms = F_V;    opm_op = vm ? VMANDN : VNOP; end
            6'b011001:     begin opm_forms = F_V;    opm_op = vm ? VMAND  : VNOP; end
            6'b011010:     begin opm_forms = F_V;    opm_op = vm ? VMOR   : VNOP; end
            6'b011011:     begin opm_forms = F_V;    opm_op = vm ? VMXOR  : VNOP; end
            6'b011100:     begin opm_forms = F_V;    opm_op = vm ? VMORN  : VNOP; end
            6'b011101:     begin opm_forms = F_V;    opm_op = vm ? VMNAND : VNOP; end
            6'b011110:     begin opm_forms = F_V;    opm_op = vm ? VMNOR  : VNOP; end
            6'b011111:     begin opm_forms = F_V;    opm_op = vm ? VMXNOR : VNOP; end
            6'b100000:     begin opm_forms = F_VX;   opm_op = VDIVU;       end
            6'b100001:     begin opm_forms = F_VX;   opm_op = VDIV;        end
            6'b100010:     begin opm_forms = F_VX;   opm_op = VREMU;       end
            6'b100011:     begin opm_forms = F_VX;   opm_op = VREM;        end
            6'b100100:     begin opm_forms = F_VX;   opm_op = VMULHU;      end
            6'b100101:     begin opm_forms = F_VX;   opm_op = VMUL;        end
            6'b100110:     begin opm_forms = F_VX;   opm_op = VMULHSU;     end
            6'b100111:     begin opm_forms = F_VX;   opm_op = VMULH;       end
            6'b101101:     begin opm_forms = F_VX;   opm_op = VMACC;       end
            6'b101111:     begin opm_forms = F_VX;   opm_op = VNMSAC;      end
            6'b101001:     begin opm_forms = F_VX;   opm_op = VMADD;       end
            6'b101011:     begin opm_forms = F_VX;   opm_op = VNMSUB;      end
            6'b110000:     begin opm_forms = F_VX;   opm_op = VWADDU;      end
            6'b110001:     begin opm_forms = F_VX;   opm_op = VWADD;       end
            6'b110010:     begin opm_forms = F_VX;   opm_op = VWSUBU;      end
            6'b110011:     begin opm_forms = F_VX;   opm_op = VWSUB;       end
            6'b110100:     begin opm_forms = F_VX;   opm_op = VWADDU_W;    end
            6'b110101:     begin opm_forms = F_VX;   opm_op = VWADD_W;     end
            6'b110110:     begin opm_forms = F_VX;   opm_op = VWSUBU_W;    end
            6'b110111:     begin opm_forms = F_VX;   opm_op = VWSUB_W;     end
            6'b111000:     begin opm_forms = F_VX;   opm_op = VWMULU;      end
            6'b111010:     begin opm_forms = F_VX;   opm_op = VWMULSU;     end
            6'b111011:     begin opm_forms = F_VX;   opm_op = VWMUL;       end
            6'b111100:     begin opm_forms = F_VX;   opm_op = VWMACCU;     end
            6'b111101:     begin opm_forms = F_VX;   opm_op = VWMACC;      end
            /* vwmaccus only exists as .vx */
            6'b111110:     begin opm_forms = F_X;    opm_op = VWMACCUS;    end
            6'b111111:     begin opm_forms = F_VX;   opm_op = VWMACCSU;    end
            default:       begin opm_forms = F_NONE; opm_op = VNOP;        end
        endcase
    end

    assign decode_vector_opm = ((opm_forms & form) != '0) ? opm_op : VNOP;

    ////////////////////////////////////////////////////////////////////////
    // OP-V
    ////////////////////////////////////////////////////////////////////////

    iTypeVector_e decode_vector_opv;

    /* A masked instruction cannot write v0, unless it writes a mask */
    /* (compares) or a scalar element (reductions). vcpop and vfirst */
    /* write the scalar register rd                                  */
    logic writes_v0_masked;

    always_comb begin
        unique case (opCat) inside
            OPCFG:               decode_vector_opv = decode_vector_opcfg;
            OPIVV, OPIVX, OPIVI: decode_vector_opv = decode_vector_opi;
            OPMVV, OPMVX:        decode_vector_opv = decode_vector_opm;
            default:             decode_vector_opv = VNOP;
        endcase
    end

    assign writes_v0_masked = (opCat != OPCFG) && !vm && (vd == '0)
                            && !(is_mask_result(decode_vector_opv) || is_reduction(decode_vector_opv)
                                 || (decode_vector_opv inside {VCPOP, VFIRST}));

    assign decode_vector_arith = (writes_v0_masked || !class_enabled(decode_vector_opv)) ? VNOP : decode_vector_opv;

    ////////////////////////////////////////////////////////////////////////
    // LOAD-FP and STORE-FP
    ////////////////////////////////////////////////////////////////////////

    logic [2:0] nf;
    logic       mew;
    logic [1:0] mop;
    logic [4:0] lumop;
    logic       eew_legal;
    logic       whole_reg_legal;

    /* Segments (nf != 0) of the unit-stride, strided and indexed accesses */
    logic fields_legal;

    assign nf    = instruction_i[31:29];
    assign mew   = instruction_i[28];
    assign mop   = instruction_i[27:26];
    assign lumop = instruction_i[24:20];

    /* EEW 8, 16 and 32. Widths 001-100 are scalar FP (no F/D), 111 is EEW = 64 */
    assign eew_legal = (funct3 inside {3'b000, 3'b101, 3'b110}) && !mew;

    /* NFIELDS = nf + 1 must be 1, 2, 4 or 8, and vd a multiple of it */
    assign whole_reg_legal = vm && (nf inside {3'd0, 3'd1, 3'd3, 3'd7}) && ((vd[2:0] & nf) == '0);
    assign fields_legal = (nf == '0) || VSegmentEnable;

    /* The load and the store of each addressing mode, VNOP when reserved */
    always_comb begin
        decode_vector_load  = VNOP;
        decode_vector_store = VNOP;
        if (eew_legal) begin
            unique case (mop)
                2'b00:
                    unique case (lumop)
                        5'b00000:
                            if (fields_legal) begin
                                decode_vector_load  = VLE;
                                decode_vector_store = VSE;
                            end
                        /* Whole register stores are encoded with EEW = 8 */
                        5'b01000:
                            if (whole_reg_legal) begin
                                decode_vector_load  = VLR;
                                if (funct3 == 3'b000)
                                    decode_vector_store = VSR;
                            end
                        /* vlm.v and vsm.v are encoded with EEW = 8 */
                        5'b01011:
                            if (vm && nf == '0 && funct3 == 3'b000) begin
                                decode_vector_load  = VLM;
                                decode_vector_store = VSM;
                            end
                        /* There is no fault-only-first store */
                        5'b10000:
                            if (fields_legal)
                                decode_vector_load  = VLEFF;
                        default: ;
                    endcase
                2'b10:
                    if (fields_legal) begin
                        decode_vector_load  = VLSE;
                        decode_vector_store = VSSE;
                    end
                /* Indexed, unordered (01) and ordered (11) */
                default:
                    if (fields_legal && VIndexedMemEnable) begin
                        decode_vector_load  = VLXE;
                        decode_vector_store = VSXE;
                    end
            endcase
        end
        /* A masked load cannot write v0 */
        if (!vm && vd == '0)
            decode_vector_load = VNOP;
    end

    always_comb begin
        unique case (instruction_operation_i)
            VECTOR:  vector_operation_o = decode_vector_arith;
            VLOAD:   vector_operation_o = decode_vector_load;
            VSTORE:  vector_operation_o = decode_vector_store;
            default: vector_operation_o = VNOP;
        endcase
    end

    assign vector_invalid_o = (instruction_operation_i inside {VECTOR, VLOAD, VSTORE}) && (vector_operation_o == VNOP);

    /* vset*, whole register loads/stores and vmv<nr>r do not depend on */
    /* vtype, so they do not trap when vill is set                      */
    assign vector_uses_vtype_o = !(vector_operation_o inside {VNOP, VSETVL, VSETVLI, VSETIVLI, VMVR, VLR, VSR});

    ////////////////////////////////////////////////////////////////////////
    // Vector control
    ////////////////////////////////////////////////////////////////////////

    /* The vector unit reads these flags, registered with the operation,  */

    /* instead of decoding the operation in its execute cycle. VNOP gives */
    /* '0, as the decoder bubbles.                                         */
    iTypeVector_e op;

    logic gather_vector;

    logic is_load, is_store;

    assign op = vector_operation_o;
    assign gather_vector = (op == VRGATHER && opCat == OPIVV) || (op == VRGATHEREI16);
    assign is_load  = (op inside {VLE, VLSE, VLXE, VLR, VLM, VLEFF});
    assign is_store = (op inside {VSE, VSSE, VSXE, VSR, VSM});

    always_comb begin
        vector_ctrl_o = '0;

        vector_ctrl_o.load                = is_load;
        vector_ctrl_o.store               = is_store;
        if (is_load || is_store) begin
            if (op inside {VLSE, VSSE})
                vector_ctrl_o.mem_mode    = STRIDED;
            else if (op inside {VLXE, VSXE})
                vector_ctrl_o.mem_mode    = INDEXED;
            else
                vector_ctrl_o.mem_mode    = UNIT_STRIDED;
            vector_ctrl_o.mem_whole_reg   = (op inside {VLR, VSR});
            vector_ctrl_o.mem_mask        = (op inside {VLM, VSM});
            vector_ctrl_o.mem_fault_only_first = (op == VLEFF);
            vector_ctrl_o.mem_nf          = nf;
            unique case (funct3)
                3'b000:  vector_ctrl_o.mem_eew = EW8;
                3'b101:  vector_ctrl_o.mem_eew = EW16;
                default: vector_ctrl_o.mem_eew = EW32;
            endcase
        end
        /* In loads and stores, funct3 is the width, not the form */
        else begin
            vector_ctrl_o.form            = form;
        end
        vector_ctrl_o.vset                = (op inside {VSETVL, VSETVLI, VSETIVLI});
        /* vrgather.vv, vrgatherei16.vv and vcompress do not enter V_EXEC */
        vector_ctrl_o.starts_exec         = !(op inside {VNOP, VSETVL, VSETVLI, VSETIVLI, VCOMPRESS}) && !gather_vector;
        vector_ctrl_o.arith_checked       = !(op inside {VNOP, VSETVL, VSETVLI, VSETIVLI, VMVR, VMVXS, VMVSX}) && !is_load && !is_store;
        vector_ctrl_o.vmv                 = (op == VMV);
        vector_ctrl_o.vmvr                = (op == VMVR);
        vector_ctrl_o.vmvxs               = (op == VMVXS);
        vector_ctrl_o.vmvsx               = (op == VMVSX);
        vector_ctrl_o.accumulate          = (op inside {VMACC, VNMSAC, VMADD, VNMSUB});
        vector_ctrl_o.multiplies_vd       = (op inside {VMADD, VNMSUB});
        vector_ctrl_o.widening_multiply   = (op inside {VWMUL, VWMULU, VWMULSU, VWMACCU, VWMACC, VWMACCSU, VWMACCUS});
        vector_ctrl_o.widening_accumulate = (op inside {VWMACCU, VWMACC, VWMACCSU, VWMACCUS});
        vector_ctrl_o.multiply            = (op inside {VMUL, VMULH, VMULHSU, VMULHU, VSMUL})
                                         || vector_ctrl_o.accumulate || vector_ctrl_o.widening_multiply;
        vector_ctrl_o.widening            = vector_ctrl_o.widening_multiply
                                         || (op inside {VWADDU, VWADD, VWSUBU, VWSUB, VWADDU_W, VWADD_W, VWSUBU_W, VWSUB_W});
        vector_ctrl_o.reduction           = is_reduction(op);
        vector_ctrl_o.widening_reduction  = (op inside {VWREDSUMU, VWREDSUM});
        vector_ctrl_o.narrowing           = (op inside {VNSRL, VNSRA, VNCLIPU, VNCLIP});
        vector_ctrl_o.integer_extension   = (op inside {VZEXT, VSEXT});
        vector_ctrl_o.mask_result         = is_mask_result(op);
        vector_ctrl_o.mask_logical        = is_mask_logical(op);
        vector_ctrl_o.set_first           = is_set_first(op);
        vector_ctrl_o.mask_count          = (op inside {VCPOP, VFIRST, VIOTA, VID});
        vector_ctrl_o.scalar_mask         = (op inside {VCPOP, VFIRST});
        vector_ctrl_o.viota               = (op == VIOTA);
        vector_ctrl_o.slide1              = (op inside {VSLIDE1UP, VSLIDE1DOWN});
        vector_ctrl_o.slide1up            = (op == VSLIDE1UP);
        vector_ctrl_o.slide_rs1_offset    = (op inside {VSLIDEUP, VSLIDEDOWN});
        vector_ctrl_o.slide_up            = (op == VSLIDEUP);
        vector_ctrl_o.gather_vector       = gather_vector;
        vector_ctrl_o.gather_ei16         = (op == VRGATHEREI16);
        vector_ctrl_o.gather_scalar       = (op == VRGATHER && opCat != OPIVV);
        vector_ctrl_o.compress            = (op == VCOMPRESS);
        vector_ctrl_o.shift               = (op inside {VSRL, VSLL, VSRA, VNSRL, VNSRA, VSSRL, VSSRA, VNCLIPU, VNCLIP});
        vector_ctrl_o.fixed_point         = (op inside {VSADDU, VSADD, VSSUBU, VSSUB, VAADDU, VAADD, VASUBU, VASUB,
                                                        VSSRL, VSSRA, VNCLIPU, VNCLIP, VSMUL});
        vector_ctrl_o.fixed_signed        = (op inside {VSADD, VSSUB, VAADD, VASUB, VSSRA, VNCLIP, VSMUL});
        vector_ctrl_o.fixed_saturate      = (op inside {VSADDU, VSADD, VSSUBU, VSSUB});
        vector_ctrl_o.fixed_average       = (op inside {VAADDU, VAADD, VASUBU, VASUB});
        vector_ctrl_o.fixed_shift         = (op inside {VSSRL, VSSRA, VNCLIPU, VNCLIP});
        vector_ctrl_o.fixed_mul           = (op == VSMUL);

        /* The adder computes a - b as a + ~b + 1. The magnitude compares and */
        /* min/max subtract too, and the lanes take a >= b from the carry-out */
        vector_ctrl_o.is_sub              = (op inside {VSUB, VRSUB, VNMSAC, VNMSUB, VSBC, VMSBC,
                                                        VWSUBU, VWSUB, VWSUBU_W, VWSUB_W, VSSUBU, VSSUB, VASUBU, VASUB,
                                                        VMSLTU, VMSLT, VMSLEU, VMSLE, VMSGTU, VMSGT,
                                                        VMINU, VMIN, VMAXU, VMAX});
        /* vadc, vsbc, and vmadc, vmsbc with vm = 0, take each element's carry */
        /* or borrow from v0                                                    */
        vector_ctrl_o.use_carry_in        = !vm && (op inside {VADC, VMADC, VSBC, VMSBC});
        /* v0 is data, not a mask: every body element is written */
        vector_ctrl_o.mask_is_data        = (op == VMERGE)
                                         || (VCarryEnable && (op inside {VADC, VMADC, VSBC, VMSBC}));

        /* The sources are extended to the destination SEW: by 2 for the     */
        /* widening add and subtract; for vzext and vsext, vs1 bit 1 is set  */
        /* for the extension by 2 (00110, 00111) and clear for the extension */
        /* by 4 (00100, 00101)                                               */
        if (vector_ctrl_o.integer_extension) begin
            if (vs1[1])
                vector_ctrl_o.ext_sel = EXT_VF2;
            else
                vector_ctrl_o.ext_sel = EXT_VF4;
        end
        else if ((vector_ctrl_o.widening && !vector_ctrl_o.widening_multiply)
              || vector_ctrl_o.widening_reduction || vector_ctrl_o.narrowing)
            vector_ctrl_o.ext_sel = EXT_VF2;
        else
            vector_ctrl_o.ext_sel = EXT_NONE;

        vector_ctrl_o.ext_signed          = (op inside {VSEXT, VWADD, VWSUB, VWADD_W, VWSUB_W, VWREDSUM});
        vector_ctrl_o.src2_wide           = (op inside {VWADDU_W, VWADD_W, VWSUBU_W, VWSUB_W});
        vector_ctrl_o.logic_inv_b         = (op inside {VMANDN, VMORN});
        vector_ctrl_o.logic_inv_out       = (op inside {VMNAND, VMNOR, VMXNOR});

        /* ALU, lanes, reductions and mask bits */
        unique case (op)
            VREDXOR, VREDSUM, VREDMIN, VREDMINU, VREDMAX, VREDMAXU,
            VREDAND, VREDOR, VWREDSUMU, VWREDSUM:
                vector_ctrl_o.alu_res = ALU_RES_RED;
            VMV, VMVSX, VRGATHER:
                vector_ctrl_o.alu_res = ALU_RES_SECOND;
            VMVR, VZEXT, VSEXT:
                vector_ctrl_o.alu_res = ALU_RES_FIRST;
            VMUL, VMULH, VMULHU, VMULHSU:
                vector_ctrl_o.alu_res = ALU_RES_MULT_LOW;
            VWMUL, VWMULU, VWMULSU:
                vector_ctrl_o.alu_res = ALU_RES_WMUL;
            VSLIDE1UP, VSLIDE1DOWN, VSLIDEUP, VSLIDEDOWN:
                vector_ctrl_o.alu_res = ALU_RES_SLIDE;
            VMSBF, VMSIF, VMSOF, VIOTA, VID:
                vector_ctrl_o.alu_res = ALU_RES_MASK_BITS;
            default:
                vector_ctrl_o.alu_res = ALU_RES_LANES;
        endcase

        unique case (op)
            VMULH, VWMUL, VWMACC, VSMUL: vector_ctrl_o.mult_signed_mode = 2'b11;
            VMULHSU, VWMULSU, VWMACCUS:  vector_ctrl_o.mult_signed_mode = 2'b01;
            VWMACCSU:                    vector_ctrl_o.mult_signed_mode = 2'b10;
            default:                     vector_ctrl_o.mult_signed_mode = 2'b00;
        endcase

        vector_ctrl_o.div                 = (op inside {VDIV, VDIVU, VREM, VREMU});
        vector_ctrl_o.div_signed          = (op inside {VDIV, VREM});

        unique case (op)
            VAND, VMAND, VMNAND, VMANDN:  vector_ctrl_o.lane_res = LANE_RES_AND;
            VOR, VMOR, VMNOR, VMORN:      vector_ctrl_o.lane_res = LANE_RES_OR;
            VXOR, VMXOR, VMXNOR:          vector_ctrl_o.lane_res = LANE_RES_XOR;
            VSLL:                         vector_ctrl_o.lane_res = LANE_RES_SLL;
            VSRL, VNSRL, VSSRL, VNCLIPU:  vector_ctrl_o.lane_res = LANE_RES_SRL;
            VSRA, VNSRA, VSSRA, VNCLIP:   vector_ctrl_o.lane_res = LANE_RES_SRA;
            VMIN:                         vector_ctrl_o.lane_res = LANE_RES_MIN;
            VMINU:                        vector_ctrl_o.lane_res = LANE_RES_MINU;
            VMAX:                         vector_ctrl_o.lane_res = LANE_RES_MAX;
            VMAXU:                        vector_ctrl_o.lane_res = LANE_RES_MAXU;
            VMERGE:                       vector_ctrl_o.lane_res = LANE_RES_MERGE;
            VDIV, VDIVU:                  vector_ctrl_o.lane_res = LANE_RES_DIV;
            VREM, VREMU:                  vector_ctrl_o.lane_res = LANE_RES_REM;
            VMACC, VNMSAC, VMADD, VNMSUB: vector_ctrl_o.lane_res = LANE_RES_ACC;
            default:                      vector_ctrl_o.lane_res = LANE_RES_ADD;
        endcase

        /* vmsle[u] is ~gt: equal elements are never greater */
        vector_ctrl_o.cmp_use_eq          = (op inside {VMSEQ, VMSNE, VMSLTU, VMSLT});
        vector_ctrl_o.cmp_use_gt          = (op inside {VMSLTU, VMSLT, VMSLEU, VMSLE, VMSGTU, VMSGT});
        vector_ctrl_o.cmp_invert          = (op inside {VMSNE, VMSLTU, VMSLT, VMSLEU, VMSLE});
        vector_ctrl_o.cmp_signed          = (op inside {VMSLT, VMSLE, VMSGT});
        vector_ctrl_o.vmadc               = (op == VMADC);
        vector_ctrl_o.vmsbc               = (op == VMSBC);
        vector_ctrl_o.lane_wmul           = (op inside {VWMUL, VWMULU, VWMULSU});
        vector_ctrl_o.mult_low            = (op inside {VMUL, VMACC, VNMSAC, VMADD, VNMSUB});
        vector_ctrl_o.rsub                = (op == VRSUB);

        vector_ctrl_o.red_and             = (op inside {VREDAND, VREDOR});
        vector_ctrl_o.red_or              = (op == VREDOR);
        vector_ctrl_o.red_xor             = (op == VREDXOR);
        vector_ctrl_o.red_sum             = (op inside {VREDSUM, VWREDSUMU, VWREDSUM});
        vector_ctrl_o.red_minmax          = (op inside {VREDMIN, VREDMINU, VREDMAX, VREDMAXU});
        vector_ctrl_o.red_signed          = (op inside {VREDMIN, VREDMAX});
        vector_ctrl_o.red_max             = (op inside {VREDMAX, VREDMAXU});

        unique case (op)
            VMSBF:   vector_ctrl_o.mask_op = MB_SBF;
            VMSIF:   vector_ctrl_o.mask_op = MB_SIF;
            VMSOF:   vector_ctrl_o.mask_op = MB_SOF;
            VIOTA:   vector_ctrl_o.mask_op = MB_IOTA;
            VID:     vector_ctrl_o.mask_op = MB_ID;
            VCPOP:   vector_ctrl_o.mask_op = MB_CPOP;
            VFIRST:  vector_ctrl_o.mask_op = MB_FIRST;
            default: vector_ctrl_o.mask_op = MB_NONE;
        endcase
    end

endmodule
