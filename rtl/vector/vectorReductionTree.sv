/*!\file vectorReductionTree.sv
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

module vectorReductionTree
    import RS5_pkg::*;
#(
    parameter int      SEW    = 8,
    parameter int      VLEN   = 64,
    parameter red_op_e RED_OP = RED_SUM
) (
    input  logic [(VLEN/SEW)-1:0][SEW-1:0] elements_i,
    input  logic [SEW-1:0]                 accumulator_i,

    input  vl_t                            vl_i,
    input  logic                           vm_i,
    /* Mask of the elements of this pass */
    input  logic [(VLEN/SEW)-1:0]          mask_i,

    output logic [SEW-1:0]                 result_o
);

    localparam int ELEMENTS_PER_REG = VLEN/SEW;
    localparam int STAGES           = $clog2(ELEMENTS_PER_REG);

    logic [ELEMENTS_PER_REG-1:0][SEW-1:0] level [STAGES:0];

    assign result_o = level[STAGES][0];

    always_comb begin
        /* Level 0: element 0 combined with the accumulator, then the other active elements; inactive ones get
         * the identity of RED_OP */
        for (int i = 0; i < ELEMENTS_PER_REG; i++) begin
            if (i == 0) begin
                if ((vm_i || mask_i[0]) && i < vl_i) begin
                    if (RED_OP == RED_MINU) begin
                        level[0][i] = (elements_i[0] > accumulator_i)
                                        ? accumulator_i
                                        : elements_i[0];
                    end
                    else if (RED_OP == RED_AND) begin
                        level[0][i] = elements_i[0] & accumulator_i;
                    end
                    else if (RED_OP == RED_XOR) begin
                        level[0][i] = elements_i[0] ^ accumulator_i;
                    end
                    else begin
                        level[0][i] = elements_i[0] + accumulator_i;
                    end
                end
                else begin
                    level[0][i] = accumulator_i;
                end
            end
            else begin
                if ((vm_i || mask_i[i]) && i < vl_i) begin
                    level[0][i] = elements_i[i];
                end
                else begin
                    if (RED_OP inside {RED_AND, RED_MINU}) begin
                        level[0][i] = '1;
                    end
                    else begin
                        level[0][i] = '0;
                    end
                end
            end
        end

        /* Each level combines pairs of the level below */
        for (int i = 0; i < STAGES; i++) begin
            for (int j = 0; j < ELEMENTS_PER_REG/(2**(i+1)); j++) begin
                if (RED_OP == RED_MINU) begin
                    level[i+1][j] = (level[i][2*j] > level[i][2*j+1])
                                        ? level[i][2*j+1]
                                        : level[i][2*j];
                end
                else if (RED_OP == RED_AND) begin
                    level[i+1][j] = level[i][2*j] & level[i][2*j+1];
                end
                else if (RED_OP == RED_XOR) begin
                    level[i+1][j] = level[i][2*j] ^ level[i][2*j+1];
                end
                else begin
                    level[i+1][j] = level[i][2*j] + level[i][2*j+1];
                end
            end
        end
    end

endmodule
