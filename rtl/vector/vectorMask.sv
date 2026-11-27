/*!\file vectorMask.sv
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
 * Mask bit instructions (VMaskBitsEnable).
 *
 * \detailed
 * The source is the mask register vs2 restricted to its active bits: below
 * vl and, when masked, set in v0. vmsbf, vmsif and vmsof take a prefix OR
 * of the active source bits over the whole register, in one cycle. The
 * masked-off and tail bits keep the old destination through the compare
 * merge in the vector unit.
 */

`include "../RS5_pkg.sv"

module vectorMask
    import RS5_pkg::*;
#(
    parameter int VLEN = 64
) (
    input  logic                clk,
    input  logic                reset_n,

    input  iTypeVector_e        vector_operation_i,
    /* vs2 and its active bits (below vl and, when masked, set in v0) */
    input  logic [VLEN-1:0]     source_i,
    input  logic [VLEN-1:0]     active_i,

    output logic [VLEN-1:0]     result_o
);

    localparam int Levels = $clog2(VLEN);

    logic [VLEN-1:0] set_bits;
    logic [VLEN-1:0] before_incl;
    logic [VLEN-1:0] before_excl;

    assign set_bits = source_i & active_i;

    /* before_incl[i] is set when a source bit at index i or below is set:  */
    /* a prefix OR in log2(VLEN) levels (Sklansky). At level s, each index  */
    /* with bit s set takes the last index of the lower half of its block   */
    /* of 2^(s+1), whose bit s is clear and is not updated at that level    */
    always_comb begin
        before_incl = set_bits;
        for (int s = 0; s < Levels; s++) begin
            for (int i = 0; i < VLEN; i++) begin
                if (((i >> s) & 1) == 1)
                    before_incl[i] = before_incl[i] | before_incl[((i >> s) << s) - 1];
            end
        end
    end

    assign before_excl = {before_incl[VLEN-2:0], 1'b0};

    /* Registered like the lane results: the vector unit writes it after */
    /* the cycle that reads the old destination                          */
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_o <= '0;
        end
        else begin
            unique case (vector_operation_i)
                VMSBF:   result_o <= ~before_incl;
                VMSIF:   result_o <= ~before_excl;
                VMSOF:   result_o <=  before_incl & ~before_excl;
                default: result_o <= '0;
            endcase
        end
    end

endmodule
