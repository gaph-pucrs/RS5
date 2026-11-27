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
    input  logic                        stall,

    input  logic                        slide1down_i,
    /* vslideup and vslidedown: the byte shift and the offset in registers */
    /* registered by the vector unit, and the destination register         */
    input  logic                        slide_rs1_offset_i,
    input  logic                        slide_up_i,
    input  logic [$clog2(VLEN/8)-1:0]   shift_i,
    input  logic [5:0]                  offset_regs_i,
    input  logic [3:0]                  dest_reg_i,
    /* vslideup and vslidedown: the lower-numbered source register and */
    /* the next one; the slides by one take the next source register    */
    /* from second_operand                                              */
    input  logic [VLEN-1:0]             first_operand,
    input  logic [VLEN-1:0]             second_operand,
    input  logic [31:0]                 scalar_operand,
    input  logic [3:0]                  cycle_count,
    input  vew_e                        vsew,
    input  vlmul_e                      vlmul,
    input  logic[$bits(VLEN)-1:0]       vl,
    input  logic[$bits(VLEN)-1:0]       vl_next,

    output logic [VLEN-1:0]             result_o
);

    localparam int VLENB = VLEN/8;

    logic [VLEN-1:0] result_slide1up;
    logic [VLEN-1:0] result_slide1down;
    logic [VLEN-1:0] result_slide;

    // *********************************
    // Slide by an offset
    // *********************************

    /* Registers in the group, and bytes of the source register below */
    /* VLMAX with a fractional LMUL                                   */
    logic [3:0] lmul_regs;
    logic [$clog2(VLENB):0] vlmax_bytes;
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

    /* vslidedown: a source register past the group is 0, and so are the */
    /* bytes at or above VLMAX of the source register with a fractional  */
    /* LMUL. vslideup does not write the elements that come from below   */
    /* the group.                                                        */
    logic            lower_in_group, upper_in_group;
    logic [VLEN-1:0] src_lower, src_upper;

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

    /* The destination register is the low half of {upper, lower} */
    /* shifted down by shift_i bytes                               */
    /* verilator lint_off UNUSEDSIGNAL */
    logic [(2*VLEN)-1:0] slide_shifted;
    /* verilator lint_on UNUSEDSIGNAL */

    assign slide_shifted = {src_upper, src_lower} >> {shift_i, 3'b000};
    assign result_slide  = slide_shifted[VLEN-1:0];

    // *********************************
    // Slide Down
    // *********************************
    always_comb begin
        unique case (vsew)
            EW8: begin
                for (int i = 0; i < (VLEN/8); i++) begin
                    if (i < (vl-1)) begin
                        if (i < (VLEN/8)-1) begin
                            result_slide1down[(8*i)+:8] = first_operand[(8*(i+1))+:8];
                        end
                        else begin
                            result_slide1down[(8*i)+:8] = '0;
                        end
                    end
                    else if (i == (vl-1)) begin // last element
                        if ( vl_next == 0
                         || (vlmul == LMUL_1 && cycle_count == 1)
                         || (vlmul == LMUL_2 && cycle_count == 2)
                         || (vlmul == LMUL_4 && cycle_count == 4)
                         || (vlmul == LMUL_8 && cycle_count == 8)
                         ) begin
                            result_slide1down[(8*i)+:8] = scalar_operand[7:0];
                         end
                         else begin
                            result_slide1down[(8*i)+:8] = second_operand[7:0];
                         end
                    end
                    else begin // tail
                        result_slide1down[(8*i)+:8] = first_operand[(8*i)+:8];
                    end
                end
            end
            EW16: begin
                for (int i = 0; i < (VLEN/16); i++) begin
                    if (i < (vl-1)) begin
                        if (i < (VLEN/16)-1) begin
                            result_slide1down[(16*i)+:16] = first_operand[(16*(i+1))+:16];
                        end
                        else begin
                            result_slide1down[(16*i)+:16] = '0;
                        end
                    end
                    else if (i == (vl-1)) begin // last element
                        if ( vl_next == 0
                         || (vlmul == LMUL_1 && cycle_count == 1)
                         || (vlmul == LMUL_2 && cycle_count == 2)
                         || (vlmul == LMUL_4 && cycle_count == 4)
                         || (vlmul == LMUL_8 && cycle_count == 8)) begin
                            result_slide1down[(16*i)+:16] = scalar_operand[15:0];
                         end
                         else begin
                            result_slide1down[(16*i)+:16] = second_operand[15:0];
                         end
                    end
                    else begin // tail
                        result_slide1down[(16*i)+:16] = first_operand[(16*i)+:16];
                    end
                end
            end
            default: begin
                for (int i = 0; i < (VLEN/32); i++) begin
                    if (i < (vl-1)) begin
                        if (i < (VLEN/32)-1) begin
                            result_slide1down[(32*i)+:32] = first_operand[(32*(i+1))+:32];
                        end
                        else begin
                            result_slide1down[(32*i)+:32] = '0;
                        end
                    end
                    else if (i == (vl-1)) begin // last element
                        if ( vl_next == 0
                         || (vlmul == LMUL_1 && cycle_count == 1)
                         || (vlmul == LMUL_2 && cycle_count == 2)
                         || (vlmul == LMUL_4 && cycle_count == 4)
                         || (vlmul == LMUL_8 && cycle_count == 8)) begin
                            result_slide1down[(32*i)+:32] = scalar_operand;
                         end
                         else begin
                            result_slide1down[(32*i)+:32] = second_operand[31:0];
                         end
                    end
                    else begin // tail
                        result_slide1down[(32*i)+:32] = first_operand[(32*i)+:32];
                    end
                end
            end
        endcase
    end

    // *********************************
    // Slide Up
    // *********************************
    logic [31:0] last_operand_r;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            last_operand_r <= '0;
        else if (!stall)
            last_operand_r <= first_operand[VLEN-1-:32];
    end

    always_comb begin
        unique case (vsew)
            EW8: begin
                for (int i = 0; i < (VLEN/8); i++) begin
                    if (i == 0) begin // first element
                        if (cycle_count == 1) begin
                            result_slide1up[(8*i)+:8] = scalar_operand[7:0];
                        end
                        else begin
                            result_slide1up[(8*i)+:8] = last_operand_r[31:24];
                        end
                    end
                    else if (i < vl) begin
                        result_slide1up[(8*i)+:8] = first_operand[(8*(i-1))+:8];
                    end
                    else begin // tail
                        result_slide1up[(8*i)+:8] = first_operand[(8*i)+:8];
                    end
                end
            end
            EW16: begin
                for (int i = 0; i < (VLEN/16); i++) begin
                    if (i == 0) begin // first element
                        if (cycle_count == 1) begin
                            result_slide1up[(16*i)+:16] = scalar_operand[15:0];
                        end
                        else begin
                            result_slide1up[(16*i)+:16] = last_operand_r[31:16];
                        end
                    end
                    else if (i < vl) begin
                        result_slide1up[(16*i)+:16] = first_operand[(16*(i-1))+:16];
                    end
                    else begin // tail
                        result_slide1up[(16*i)+:16] = first_operand[(16*i)+:16];
                    end
                end
            end
            default: begin
                for (int i = 0; i < (VLEN/32); i++) begin
                    if (i == 0) begin // first element
                        if (cycle_count == 1) begin
                            result_slide1up[(32*i)+:32] = scalar_operand[31:0];
                        end
                        else begin
                            result_slide1up[(32*i)+:32] = last_operand_r[31:0];
                        end
                    end
                    else if (i < vl) begin
                        result_slide1up[(32*i)+:32] = first_operand[(32*(i-1))+:32];
                    end
                    else begin // tail
                        result_slide1up[(32*i)+:32] = first_operand[(32*i)+:32];
                    end
                end
            end
        endcase
    end

    // *********************************
    // Result Demux
    // *********************************
        always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            result_o <= '0;
        else if (slide_rs1_offset_i)
            result_o <= result_slide;
        else if (slide1down_i)
            result_o <= result_slide1down;
        else
            result_o <= result_slide1up;
    end

endmodule
