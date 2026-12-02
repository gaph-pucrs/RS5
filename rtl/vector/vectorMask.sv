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
    input  logic                stall_i,

    input  vmask_op_e           mask_op_i,
    /* The vector unit is not in V_EXEC */
    input  logic                unit_idle_i,
    /* Destination register of the group (alu_step, at most 7) */
    input  logic [2:0]          part_index_i,
    input  vew_e                vsew_i,
    /* vs2 and its active bits (below vl and, when masked, set in v0) */
    input  logic [VLEN-1:0]     source_i,
    input  logic [VLEN-1:0]     active_i,

    output logic [VLEN-1:0]     result_o,
    output logic [31:0]         result_scalar_o
);

    localparam int LEVELS       = $clog2(VLEN);
    /* Source bits of one destination register: one per element at SEW = 8 */
    localparam int PART_BITS    = VLEN/8;
    localparam int PART_LEVELS  = $clog2(PART_BITS);
    localparam int PART_COUNT_W = PART_LEVELS + 1;
    /* Counts up to VLEN (vl <= VLEN) */
    localparam int COUNT_W      = LEVELS + 1;

//////////////////////////////////////////////////////////////////////////////
// Prefix OR (vmsbf, vmsif, vmsof, vfirst)
//////////////////////////////////////////////////////////////////////////////

    logic [VLEN-1:0] set_bits;
    logic [VLEN-1:0] set_at_or_below;
    logic [VLEN-1:0] set_below;

    assign set_bits = source_i & active_i;

    /* set_at_or_below[i] is set when a source bit at index i or below is set: a prefix OR in log2(VLEN)
     * levels (Sklansky). At level s, each index with bit s set takes the last index of the lower half of its
     * block of 2^(s+1), whose bit s is clear and is not updated at that level */
    always_comb begin
        set_at_or_below = set_bits;
        for (int s = 0; s < LEVELS; s++) begin
            for (int i = 0; i < VLEN; i++) begin
                if (((i >> s) & 1) == 1)
                    set_at_or_below[i] = set_at_or_below[i] | set_at_or_below[((i >> s) << s) - 1];
            end
        end
    end

    assign set_below = {set_at_or_below[VLEN-2:0], 1'b0};

//////////////////////////////////////////////////////////////////////////////
// Prefix count (vcpop, vfirst, viota, vid)
//////////////////////////////////////////////////////////////////////////////

    /* vfirst counts the bits before the first active set bit, vid every bit */
    logic [VLEN-1:0] count_source;

    /* The part of the current destination register, zero above its elements */
    logic [PART_BITS-1:0] part;

    /* part_count[i] is the number of set bits of the part at index i or below: a prefix sum in
     * log2(PART_BITS) levels, as the prefix OR */
    logic [PART_COUNT_W-1:0] part_count [PART_BITS];

    /* Count of the parts already walked: cleared between instructions */
    logic [COUNT_W-1:0] base;
    logic [COUNT_W-1:0] total;

    /* viota and vid: element i gets base + the count below it, at SEW */
    logic [COUNT_W-1:0] element_count [PART_BITS];
    logic [VLEN-1:0]   result_count;

    always_comb begin
        unique case (mask_op_i)
            MB_FIRST: count_source = ~set_at_or_below;
            MB_ID:    count_source = '1;
            default:  count_source = set_bits;
        endcase
    end

    always_comb begin
        part = '0;
        unique case (vsew_i)
            EW8:     part                 = count_source[(PART_BITS*part_index_i)+:PART_BITS];
            EW16:    part[PART_BITS/2-1:0] = count_source[((PART_BITS/2)*part_index_i)+:PART_BITS/2];
            default: part[PART_BITS/4-1:0] = count_source[((PART_BITS/4)*part_index_i)+:PART_BITS/4];
        endcase
    end

    always_comb begin
        for (int i = 0; i < PART_BITS; i++)
            part_count[i] = PART_COUNT_W'(part[i]);
        for (int s = 0; s < PART_LEVELS; s++) begin
            for (int i = 0; i < PART_BITS; i++) begin
                if (((i >> s) & 1) == 1)
                    part_count[i] = part_count[i] + part_count[((i >> s) << s) - 1];
            end
        end
    end

    assign total = base + COUNT_W'(part_count[PART_BITS-1]);

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            base <= '0;
        else if (unit_idle_i)
            base <= '0;
        else if (!stall_i)
            base <= total;
    end

    always_comb begin
        element_count[0] = base;
        for (int i = 1; i < PART_BITS; i++)
            element_count[i] = base + COUNT_W'(part_count[i-1]);
    end

    always_comb begin
        result_count = '0;
        unique case (vsew_i)
            EW8:
                for (int i = 0; i < PART_BITS; i++)
                    result_count[(8*i)+:8]   = 8'(element_count[i]);
            EW16:
                for (int i = 0; i < PART_BITS/2; i++)
                    result_count[(16*i)+:16] = 16'(element_count[i]);
            default:
                for (int i = 0; i < PART_BITS/4; i++)
                    result_count[(32*i)+:32] = 32'(element_count[i]);
        endcase
    end

    /* vfirst is -1 without an active set bit */
    always_comb begin
        if (mask_op_i == MB_FIRST && !set_at_or_below[VLEN-1])
            result_scalar_o = '1;
        else
            result_scalar_o = 32'(total);
    end

//////////////////////////////////////////////////////////////////////////////
// Result
//////////////////////////////////////////////////////////////////////////////

    /* Registered like the lane results: the vector unit writes it after the cycle that computes it */
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_o <= '0;
        end
        else begin
            unique case (mask_op_i)
                MB_SBF:    result_o <= ~set_at_or_below;
                MB_SIF:    result_o <= ~set_below;
                MB_SOF:    result_o <=  set_at_or_below & ~set_below;
                MB_IOTA,
                MB_ID:     result_o <= result_count;
                default:   result_o <= '0;
            endcase
        end
    end

endmodule
