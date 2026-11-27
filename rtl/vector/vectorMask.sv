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
 * vl and, when masked, set in v0.
 *
 * vmsbf, vmsif and vmsof take a prefix OR of the active source bits over
 * the whole register, in one cycle. The masked-off and tail bits keep the
 * old destination through the compare merge in the vector unit.
 *
 * vcpop, vfirst, viota and vid share a prefix count over the part of the
 * source of one destination register (VLENB >> SEW bits) and a base
 * register with the count of the parts before it: the vector unit walks
 * the register group, one part per cycle (part_index_i). viota writes
 * base + the count of the active source bits below each element, vid the
 * same with every bit set (the element index), vcpop the total count and
 * vfirst the count of the bits before the first active set bit (the ones
 * of vmsbf), or -1 when there is none. The scalar results are valid in the
 * last cycle.
 */

`include "../RS5_pkg.sv"

module vectorMask
    import RS5_pkg::*;
#(
    parameter int VLEN = 64
) (
    input  logic                clk,
    input  logic                reset_n,
    input  logic                stall,

    input  iTypeVector_e        vector_operation_i,
    input  vector_states_e      current_state,
    /* Destination register of the group (cycle_count_r, at most 7) */
    input  logic [2:0]          part_index_i,
    input  vew_e                vsew,
    /* vs2 and its active bits (below vl and, when masked, set in v0) */
    input  logic [VLEN-1:0]     source_i,
    input  logic [VLEN-1:0]     active_i,

    output logic [VLEN-1:0]     result_o,
    output logic [31:0]         result_scalar_o
);

    localparam int Levels = $clog2(VLEN);
    /* Source bits of one destination register: one per element at SEW = 8 */
    localparam int PartBits   = VLEN/8;
    localparam int PartLevels = $clog2(PartBits);
    localparam int PartCountW = PartLevels + 1;
    /* Counts up to VLEN (vl <= VLEN) */
    localparam int CountW     = Levels + 1;

//////////////////////////////////////////////////////////////////////////////
// Prefix OR (vmsbf, vmsif, vmsof, vfirst)
//////////////////////////////////////////////////////////////////////////////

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

//////////////////////////////////////////////////////////////////////////////
// Prefix count (vcpop, vfirst, viota, vid)
//////////////////////////////////////////////////////////////////////////////

    /* vfirst counts the bits before the first active set bit, vid every bit */
    logic [VLEN-1:0] count_source;
    always_comb begin
        unique case (vector_operation_i)
            VFIRST:  count_source = ~before_incl;
            VID:     count_source = '1;
            default: count_source = set_bits;
        endcase
    end

    /* The part of the current destination register, zero above its elements */
    logic [2:0]          part_index;
    logic [PartBits-1:0] part;

    assign part_index = part_index_i;

    always_comb begin
        part = '0;
        unique case (vsew)
            EW8:     part                 = count_source[(PartBits*part_index)+:PartBits];
            EW16:    part[PartBits/2-1:0] = count_source[((PartBits/2)*part_index)+:PartBits/2];
            default: part[PartBits/4-1:0] = count_source[((PartBits/4)*part_index)+:PartBits/4];
        endcase
    end

    /* part_count[i] is the number of set bits of the part at index i or */
    /* below: a prefix sum in log2(PartBits) levels, as the prefix OR     */
    logic [PartCountW-1:0] part_count [PartBits];
    always_comb begin
        for (int i = 0; i < PartBits; i++)
            part_count[i] = PartCountW'(part[i]);
        for (int s = 0; s < PartLevels; s++) begin
            for (int i = 0; i < PartBits; i++) begin
                if (((i >> s) & 1) == 1)
                    part_count[i] = part_count[i] + part_count[((i >> s) << s) - 1];
            end
        end
    end

    /* Count of the parts already walked: cleared between instructions */
    logic [CountW-1:0] base;
    logic [CountW-1:0] total;

    assign total = base + CountW'(part_count[PartBits-1]);

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            base <= '0;
        else if (current_state == V_IDLE)
            base <= '0;
        else if (!stall)
            base <= total;
    end

    /* viota and vid: element i gets base + the count below it, at SEW */
    logic [CountW-1:0] element_count [PartBits];
    logic [VLEN-1:0]   result_count;

    always_comb begin
        element_count[0] = base;
        for (int i = 1; i < PartBits; i++)
            element_count[i] = base + CountW'(part_count[i-1]);
    end

    always_comb begin
        result_count = '0;
        unique case (vsew)
            EW8:
                for (int i = 0; i < PartBits; i++)
                    result_count[(8*i)+:8]   = element_count[i][7:0];
            EW16:
                for (int i = 0; i < PartBits/2; i++)
                    result_count[(16*i)+:16] = 16'(element_count[i]);
            default:
                for (int i = 0; i < PartBits/4; i++)
                    result_count[(32*i)+:32] = 32'(element_count[i]);
        endcase
    end

    /* vfirst is -1 without an active set bit */
    always_comb begin
        if (vector_operation_i == VFIRST && !before_incl[VLEN-1])
            result_scalar_o = '1;
        else
            result_scalar_o = 32'(total);
    end

//////////////////////////////////////////////////////////////////////////////
// Result
//////////////////////////////////////////////////////////////////////////////

    /* Registered like the lane results: the vector unit writes it after */
    /* the cycle that computes it                                        */
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_o <= '0;
        end
        else begin
            unique case (vector_operation_i)
                VMSBF:     result_o <= ~before_incl;
                VMSIF:     result_o <= ~before_excl;
                VMSOF:     result_o <=  before_incl & ~before_excl;
                VIOTA,
                VID:       result_o <= result_count;
                default:   result_o <= '0;
            endcase
        end
    end

endmodule
