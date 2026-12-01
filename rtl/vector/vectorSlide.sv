/*!\file vectorSlide.sv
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
module vectorSlide
    import RS5_pkg::*;
#(
    parameter int VLEN  = 64
) (
    input  logic                        clk,
    input  logic                        reset_n,

    /* vslideup and vslide1up; vslidedown and vslide1down otherwise */
    input  logic                        slide_up_i,
    /* vslide1up and vslide1down write the scalar to one element */
    input  logic                        slide1_i,
    /* The byte shift and the offset in registers, and the destination */
    /* register                                                         */
    input  logic [$clog2(VLEN/8)-1:0]   shift_i,
    input  logic [5:0]                  offset_regs_i,
    input  logic [3:0]                  dest_reg_i,
    /* The lower-numbered source register and the next one */
    input  logic [VLEN-1:0]             first_operand,
    input  logic [VLEN-1:0]             second_operand,
    input  logic [31:0]                 scalar_operand,
    input  vew_e                        vsew,
    input  vlmul_e                      vlmul,
    /* Elements below vl in the destination register, and in the next ones */
    input  logic[$bits(VLEN)-1:0]       vl,
    input  logic[$bits(VLEN)-1:0]       vl_next,

    output logic [VLEN-1:0]             result_o
);

    localparam int VLENB = VLEN/8;

    /* Registers in the group, and bytes of the source register below */
    /* VLMAX with a fractional LMUL                                   */
    logic [3:0] lmul_regs;
    logic [$clog2(VLENB):0] vlmax_bytes;

    /* Sliding down, a source register past the group is 0, and so are the */
    /* bytes at or above VLMAX of the source register with a fractional     */
    /* LMUL. Sliding up, the elements that come from below the group are    */
    /* not written (vslideup) or get the scalar (vslide1up).                */
    logic            lower_in_group, upper_in_group;
    logic [VLEN-1:0] src_lower, src_upper;

    /* The destination register is the low half of {upper, lower} */
    /* shifted down by shift_i bytes                               */
    /* verilator lint_off UNUSEDSIGNAL */
    logic [(2*VLEN)-1:0] slide_shifted;
    /* verilator lint_on UNUSEDSIGNAL */

    /* The scalar goes to element 0 of the first destination register */
    /* (vslide1up) or to the last element below vl, in the register   */
    /* where vl ends (vslide1down)                                    */
    logic [VLEN-1:0]         scalar_replicated;
    logic                    scalar_in_part;
    logic [$bits(VLEN)-1:0]  scalar_index;
    logic [VLEN-1:0]         result_slide;

    always_comb begin
        unique case (vlmul)
            LMUL_2:   lmul_regs = 4'd2;
            LMUL_4:   lmul_regs = 4'd4;
            LMUL_8:   lmul_regs = 4'd8;
            default:  lmul_regs = 4'd1;
        endcase
        unique case (vlmul)
            LMUL_1_2: vlmax_bytes = VLENB/2;
            LMUL_1_4: vlmax_bytes = VLENB/4;
            LMUL_1_8: vlmax_bytes = VLENB/8;
            default:  vlmax_bytes = VLENB;
        endcase
    end

    assign lower_in_group = ({3'b0, dest_reg_i} + {1'b0, offset_regs_i})        < {3'b0, lmul_regs};
    assign upper_in_group = ({3'b0, dest_reg_i} + {1'b0, offset_regs_i} + 7'd1) < {3'b0, lmul_regs};

    always_comb begin
        src_lower = first_operand;
        src_upper = second_operand;
        if (!slide_up_i) begin
            for (int b = 0; b < VLENB; b++)
                if (!lower_in_group || b >= vlmax_bytes)
                    src_lower[(8*b)+:8] = '0;
            if (!upper_in_group)
                src_upper = '0;
        end
    end

    assign slide_shifted = {src_upper, src_lower} >> {shift_i, 3'b000};

    always_comb begin
        unique case (vsew)
            EW8:     scalar_replicated = {(VLENB)  {scalar_operand[ 7:0]}};
            EW16:    scalar_replicated = {(VLENB/2){scalar_operand[15:0]}};
            default: scalar_replicated = {(VLENB/4){scalar_operand[31:0]}};
        endcase

        if (slide_up_i) begin
            scalar_in_part = slide1_i && dest_reg_i == '0;
            scalar_index   = '0;
        end
        else begin
            scalar_in_part = slide1_i && vl_next == '0;
            scalar_index   = vl - 1;
        end

        result_slide = slide_shifted[VLEN-1:0];
        for (int b = 0; b < VLENB; b++)
            if (scalar_in_part && (b >> vsew) == scalar_index)
                result_slide[(8*b)+:8] = scalar_replicated[(8*b)+:8];
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            result_o <= '0;
        else
            result_o <= result_slide;
    end

endmodule
/* verilator lint_on WIDTHEXPAND */
/* verilator lint_on WIDTHTRUNC */
