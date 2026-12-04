/*!\file vectorPermute.sv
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

module vectorPermute
    import RS5_pkg::*;
#(
    parameter int VLEN  = 64
) (
    input  logic                        clk,
    input  logic                        reset_n,
    input  logic                        stall_i,

    /* The instruction in execute */
    input  logic                        enable_i,
    /* vrgather.vv or vrgatherei16.vv; vrgatherei16.vv; vrgather.vx or .vi; vcompress.vm */
    input  logic                        gather_vector_i,
    input  logic                        gather_ei16_i,
    input  logic                        gather_scalar_i,
    input  logic                        compress_i,
    input  vForms_e                     form_i,
    input  logic [4:0]                  rd_i,
    input  logic [4:0]                  rs1_i,
    input  logic [4:0]                  rs2_i,
    input  logic                        vm_i,
    input  logic [31:0]                 op1_scalar_i,
    input  vew_e                        vsew_i,
    input  vlmul_e                      vlmul_i,
    input  logic [$clog2(VLEN):0]       vl_i,
    input  logic [VLEN-1:0]             v0_mask_i,

    /* The vector unit is not in V_EXEC, with no write of the instruction before still to be done */
    input  logic                        unit_idle_i,
    input  logic                        unit_free_i,

    /* Held until the gather or vcompress is done; vrgather.vx and .vi then run in V_EXEC as vmv.v.x with
     * element_replicated_o */
    output logic                        hold_o,
    output logic [VLEN-1:0]             element_replicated_o,

    /* The register bank, while active_o */
    output logic                        active_o,
    output logic [4:0]                  vs1_addr_o,
    output logic [4:0]                  vs2_addr_o,
    input  logic [VLEN-1:0]             vs1_data_i,
    input  logic [VLEN-1:0]             vs2_data_i,
    output logic [(VLEN/8)-1:0]         write_enable_o,
    output logic [4:0]                  vd_addr_o,
    output logic [VLEN-1:0]             result_o
);

    localparam int VLENB     = VLEN/8;
    localparam int BYTE_BITS = $clog2(VLENB);
    /* Element counter: up to VLEN elements (SEW = 8, LMUL = 8) */
    localparam int ELEM_BITS = $clog2(VLEN) + 1;

    /* Byte offset in a group of up to 32 registers */
    typedef logic [BYTE_BITS+4:0] byte_offset_t;

//////////////////////////////////////////////////////////////////////////////
// Elements
//////////////////////////////////////////////////////////////////////////////

    /* Elements in one register and in the group */
    logic [ELEM_BITS-1:0] elements_per_reg;
    logic [ELEM_BITS-1:0] vlmax;

    /* The element of width ew at byte byte_pos of data (aligned to ew), zero-extended */
    function automatic logic [31:0] element_at(logic [VLEN-1:0] data, logic [BYTE_BITS-1:0] byte_pos, vew_e ew);
        logic [31:0] word;
        logic [15:0] half;
        logic [ 7:0] one_byte;
        logic [31:0] element;
        word     = data[(32*byte_pos[BYTE_BITS-1:2])+:32];
        half     = byte_pos[1] ? word[31:16] : word[15:0];
        one_byte = byte_pos[0] ? half[15:8]  : half[7:0];
        unique case (ew)
            EW8:     element = {24'b0, one_byte};
            EW16:    element = {16'b0, half};
            default: element = word;
        endcase
        return element;
    endfunction

    function automatic logic [VLEN-1:0] replicate(logic [31:0] element, vew_e ew);
        logic [VLEN-1:0] replicated;
        unique case (ew)
            EW8:     replicated = {(VLENB)  {element[ 7:0]}};
            EW16:    replicated = {(VLENB/2){element[15:0]}};
            default: replicated = {(VLENB/4){element[31:0]}};
        endcase
        return replicated;
    endfunction

    assign elements_per_reg = ELEM_BITS'(VLENB >> vsew_i);

    always_comb begin
        unique case (vlmul_i)
            LMUL_2:   vlmax = elements_per_reg << 1;
            LMUL_4:   vlmax = elements_per_reg << 2;
            LMUL_8:   vlmax = elements_per_reg << 3;
            LMUL_1_2: vlmax = elements_per_reg >> 1;
            LMUL_1_4: vlmax = elements_per_reg >> 2;
            LMUL_1_8: vlmax = elements_per_reg >> 3;
            default:  vlmax = elements_per_reg;
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
// FSM
//////////////////////////////////////////////////////////////////////////////

    /* P_GATHER runs the three stages over the elements. P_DONE releases the hold: the instructions that write
     * vd wait there for the end of a bus stall, and vrgather.vx and .vi until they start V_EXEC */
    typedef enum logic [1:0] {
        P_IDLE, P_GATHER, P_DONE
    } permute_states_e;

    permute_states_e state, next_state;

    logic                   permute_instr;
    logic                   writes_vd;
    logic                   start;
    /* Elements that stage 0 fetches: vl, or one for vrgather.vx and .vi */
    logic [$clog2(VLEN):0]  fetch_count;
    logic [ELEM_BITS-1:0]   stage0_elem;
    logic                   stage0_fire;
    logic                   stage1_valid, stage2_valid;

    assign writes_vd     = gather_vector_i || compress_i;
    assign permute_instr = enable_i && (writes_vd || gather_scalar_i);
    assign start         = state == P_IDLE && permute_instr && unit_idle_i && unit_free_i;
    assign fetch_count   = gather_scalar_i ? 1 : vl_i;

    assign stage0_fire = state == P_GATHER && 32'(stage0_elem) < fetch_count;

    always_comb begin
        unique case (state)
            P_IDLE:
                if (start)
                    next_state = P_GATHER;
                else
                    next_state = P_IDLE;

            /* The last element is written when stage 0 and 1 are empty */
            P_GATHER:
                if (!stage0_fire && !stage1_valid)
                    next_state = P_DONE;
                else
                    next_state = P_GATHER;

            P_DONE:
                if (enable_i && gather_scalar_i && unit_idle_i)
                    next_state = P_DONE;
                else if (enable_i && writes_vd && stall_i)
                    next_state = P_DONE;
                else
                    next_state = P_IDLE;

            default:
                next_state = P_IDLE;
        endcase
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            state <= P_IDLE;
        else
            state <= next_state;
    end

    /* vrgather.vx and .vi are not held here once they run in V_EXEC */
    assign hold_o   = permute_instr && (state == P_GATHER || (state == P_IDLE && unit_idle_i));
    assign active_o = state == P_GATHER;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            stage0_elem <= '0;
        else if (state != P_GATHER)
            stage0_elem <= '0;
        else if (stage0_fire)
            stage0_elem <= stage0_elem + 1'b1;
    end

//////////////////////////////////////////////////////////////////////////////
// Stage 0
//////////////////////////////////////////////////////////////////////////////

    /* The index of the element, from vs1, x[rs1] or the immediate. vcompress gathers element i, active when bit
     * i of vs1 is set, to element j of vd, the count of the set bits before it */

    vew_e                 index_ew;
    byte_offset_t         index_bytes;
    logic [31:0]          index;

    /* The destination element of vcompress */
    logic [ELEM_BITS-1:0] compress_count;

    logic [31:0]          stage1_index;
    logic [ELEM_BITS-1:0] stage1_elem;
    logic                 stage1_active;

    /* vrgatherei16 has 16-bit indices */
    assign index_ew    = gather_ei16_i ? EW16 : vsew_i;
    assign index_bytes = byte_offset_t'(stage0_elem) << index_ew;

    /* The mask of vcompress is the single register vs1 */
    always_comb begin
        if (compress_i)
            vs1_addr_o = rs1_i;
        else
            vs1_addr_o = rs1_i + index_bytes[BYTE_BITS+:5];
    end

    always_comb begin
        if (compress_i)
            index = 32'(stage0_elem);
        else if (gather_vector_i)
            index = element_at(vs1_data_i, index_bytes[BYTE_BITS-1:0], index_ew);
        else if (form_i == F_I)
            index = {27'b0, rs1_i};
        else
            index = op1_scalar_i;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            compress_count <= '0;
        else if (state != P_GATHER)
            compress_count <= '0;
        else if (stage0_fire && compress_i && vs1_data_i[stage0_elem[ELEM_BITS-2:0]])
            compress_count <= compress_count + 1'b1;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            stage1_valid  <= 1'b0;
            stage1_index  <= '0;
            stage1_elem   <= '0;
            stage1_active <= 1'b0;
        end
        else begin
            stage1_valid  <= stage0_fire;
            stage1_index  <= index;
            if (compress_i) begin
                stage1_elem   <= compress_count;
                stage1_active <= vs1_data_i[stage0_elem[ELEM_BITS-2:0]];
            end
            else begin
                stage1_elem   <= stage0_elem;
                stage1_active <= vm_i || v0_mask_i[stage0_elem[ELEM_BITS-2:0]];
            end
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Stage 1
//////////////////////////////////////////////////////////////////////////////

    /* The source register and byte of the index; the element is 0 at or above VLMAX */

    byte_offset_t         source_bytes;

    logic [VLEN-1:0]      stage2_data;
    logic [BYTE_BITS-1:0] stage2_byte;
    logic                 stage2_zero;
    logic [ELEM_BITS-1:0] stage2_elem;
    logic                 stage2_active;

    assign source_bytes = byte_offset_t'(stage1_index << vsew_i);
    assign vs2_addr_o   = rs2_i + source_bytes[BYTE_BITS+:5];

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            stage2_valid  <= 1'b0;
            stage2_data   <= '0;
            stage2_byte   <= '0;
            stage2_zero   <= 1'b0;
            stage2_elem   <= '0;
            stage2_active <= 1'b0;
        end
        else begin
            stage2_valid  <= stage1_valid;
            stage2_data   <= vs2_data_i;
            stage2_byte   <= source_bytes[BYTE_BITS-1:0];
            stage2_zero   <= stage1_index >= vlmax;
            stage2_elem   <= stage1_elem;
            stage2_active <= stage1_active;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Stage 2
//////////////////////////////////////////////////////////////////////////////

    /* The element, written to its place in vd with the other bytes disabled, or kept for vrgather.vx and .vi */

    logic [31:0]  element;
    byte_offset_t dest_bytes;

    /* The element of vrgather.vx and .vi, replicated while it runs as vmv.v.x */
    logic [31:0]  gathered_r;

    always_comb begin
        if (stage2_zero)
            element = '0;
        else
            element = element_at(stage2_data, stage2_byte, vsew_i);
    end

    assign dest_bytes = byte_offset_t'(stage2_elem) << vsew_i;
    assign vd_addr_o  = rd_i + dest_bytes[BYTE_BITS+:5];
    assign result_o   = replicate(element, vsew_i);

    always_comb begin
        for (int b = 0; b < VLENB; b++)
            write_enable_o[b] = stage2_valid && stage2_active && writes_vd
                             && ((BYTE_BITS'(b) >> vsew_i) == (dest_bytes[BYTE_BITS-1:0] >> vsew_i));
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            gathered_r <= '0;
        else if (stage2_valid && gather_scalar_i)
            gathered_r <= element;
    end

    assign element_replicated_o = replicate(gathered_r, vsew_i);

endmodule
