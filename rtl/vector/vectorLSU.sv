/*!\file vectorLSU.sv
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

module vectorLSU
    import RS5_pkg::*;
#(
    parameter int VLEN      = 64,
    parameter int BUS_WIDTH = 32,
    parameter bit VIndexedMemEnable = 1'b1,
    parameter bit VSegmentEnable    = 1'b1
) (
    input  logic                      clk,
    input  logic                      reset_n,
    input  logic                      stall_i,

    /* Addressing mode; EEW of the data (SEW in the indexed accesses) and of the offsets of the indexed
     * accesses (the width of the instruction) */
    input  addrModes_e                addr_mode_i,
    input  vew_e                      data_width_i,
    input  vew_e                      index_width_i,
    /* Segments: nf of the instruction (0 when it is not a segment access) and the field being accessed */
    input  logic [2:0]                segment_nf_i,
    input  logic [2:0]                field_i,
    input  logic [31:0]               base_address_i,
    input  logic [31:0]               stride_i,
    input  logic [VLEN-1:0]           indexed_offsets_i,
    input  logic [VLEN-1:0]           write_data_i,

    /* The vector unit is not in V_EXEC */
    input  logic                      unit_idle_i,
    input  logic                      hazard_detected_i,

    input  logic                      is_vload_i,
    input  logic                      is_vstore_i,
    input  logic                      whole_reg_load_store_i,
    input  vlmul_e                    vlmul_i,

    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [3:0]                alu_step_i,
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [$clog2(VLEN):0]     vl_i,
    input  logic [$clog2(VLEN):0]     vl_curr_reg_i,
    input  logic                      vm_i,
    input  logic [7:0][(VLEN/ 8)-1:0] mask_sew8_i,
    input  logic [7:0][(VLEN/16)-1:0] mask_sew16_i,
    input  logic [7:0][(VLEN/32)-1:0] mask_sew32_i,

    output logic                      hold_o,
    /* Index of the first element of the access issued in the previous cycle, whose access fault reaches
     * execute in this one */
    output logic [$clog2(VLEN):0]     fault_element_o,

    output logic [31:0]               mem_address_o,
    output logic                      mem_read_enable_o,
    output logic [BUS_WIDTH/8-1:0]    mem_write_enable_o,
    output logic [BUS_WIDTH  -1:0]    mem_write_data_o,
    input  logic [BUS_WIDTH  -1:0]    mem_read_data_i,

    output logic [VLEN-1:0]           read_data_o
);

    localparam int VLENB                    = VLEN/8;
    localparam int ELEMENTS_PER_ACCESS_EW8  = BUS_WIDTH/8;
    localparam int ELEMENTS_PER_ACCESS_EW16 = BUS_WIDTH/16;
    localparam int ELEMENTS_PER_ACCESS_EW32 = BUS_WIDTH/32;
    localparam int VL_BITS                  = $clog2(VLEN) + 1;

    vector_lsu_states_e      next_state, state;

    logic                    vector_process_done;

    /* Elements of the register, of this cycle, already accessed in the register and in the instruction */
    logic [$bits(VLENB)-1:0] elements_per_reg;
    logic [$bits(VLENB)-1:0] cycle_elements, next_reg_elements;
    logic [$bits(VLENB)-1:0] reg_elements;
    logic [$clog2(VLEN):0]   total_elements;
    logic [3:0]              reg_count;

//////////////////////////////////////////////////////////////////////////////
// Decoding
//////////////////////////////////////////////////////////////////////////////

    /* A unit-stride segment access runs as a strided one, field by field, with a stride of NFIELDS elements;
     * every segment access adds the offset of the field, field_i elements, to the base address */
    logic        segment_unit;
    logic        unit_stride, strided;
    logic [31:0] stride;
    logic [31:0] field_offset;

    /* A unit-stride access of a whole register in one aligned access of the bus */
    logic        reg_in_one_access;

    /* Indexed accesses: each pass covers the elements of one register of the wider of the data and the
     * offsets; the narrower stays on one register for 2 or 4 passes, at slice reg_count of it */
    logic indexed;
    logic index_wider, index_narrower;
    vew_e pass_width;

    /* The slice is reg_count modulo the ratio of the two EEWs, 2 or 4 */
    logic [1:0]              slice;
    logic [$bits(VLENB)-1:0] slice_base;
    logic [$bits(VLENB)-1:0] index_position, data_position;

    assign segment_unit = VSegmentEnable && (addr_mode_i == UNIT_STRIDED) && (segment_nf_i != '0);
    assign unit_stride  = (addr_mode_i == UNIT_STRIDED) && !segment_unit;
    assign strided      = (addr_mode_i == STRIDED) || segment_unit;
    assign field_offset = VSegmentEnable ? (32'(field_i) << data_width_i) : '0;

    assign reg_in_one_access = unit_stride && (base_address_i[1:0] == 2'b00) && (BUS_WIDTH == VLEN);

    always_comb begin
        if (segment_unit)
            stride = (32'(segment_nf_i) + 32'd1) << data_width_i;
        else
            stride = stride_i;
    end

    assign indexed        = VIndexedMemEnable && (addr_mode_i == INDEXED);
    assign index_wider    = indexed && (index_width_i > data_width_i);
    assign index_narrower = indexed && (index_width_i < data_width_i);

    always_comb begin
        if (index_wider)
            pass_width = index_width_i;
        else
            pass_width = data_width_i;
    end

    assign elements_per_reg = VLENB >> pass_width;

    always_comb begin
        if (!index_wider && !index_narrower)
            slice = '0;
        else if ({index_width_i, data_width_i} inside {{EW8, EW32}, {EW32, EW8}})
            slice = reg_count[1:0];
        else
            slice = {1'b0, reg_count[0]};
    end

    assign slice_base = $bits(VLENB)'(slice) * elements_per_reg;

    always_comb begin
        index_position = reg_elements;
        data_position  = reg_elements;
        if (index_narrower)
            index_position = slice_base + reg_elements;
        else if (index_wider)
            data_position  = slice_base + reg_elements;
    end

//////////////////////////////////////////////////////////////////////////////
// Cycle control
//////////////////////////////////////////////////////////////////////////////

    logic next_cycle_is_last;
    logic indexed_wait_update_index_reg;

    assign indexed_wait_update_index_reg = (state == VLSU_FIRST_CYCLE && indexed && hold_o != 1'b1);

    always_comb begin
        if (unit_stride) begin
            unique case(data_width_i)
                EW8:     next_cycle_is_last = ((elements_per_reg - next_reg_elements) <= ELEMENTS_PER_ACCESS_EW8);
                EW16:    next_cycle_is_last = ((elements_per_reg - next_reg_elements) <= ELEMENTS_PER_ACCESS_EW16);
                default: next_cycle_is_last = ((elements_per_reg - next_reg_elements) <= ELEMENTS_PER_ACCESS_EW32);
            endcase
        end
        else begin
            next_cycle_is_last = (next_reg_elements >= elements_per_reg);
        end
    end

    assign vector_process_done = (total_elements >= vl_i && !whole_reg_load_store_i);

//////////////////////////////////////////////////////////////////////////////
// FSM
//////////////////////////////////////////////////////////////////////////////

    /* Registers of the group */
    logic [3:0] group_regs;

    always_comb begin
        unique case (vlmul_i)
            LMUL_2:    group_regs = 4'd2;
            LMUL_4:    group_regs = 4'd4;
            LMUL_8:    group_regs = 4'd8;
            LMUL_RSVD: group_regs = 4'd0;
            default:   group_regs = 4'd1;
        endcase
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= VLSU_IDLE;
        end
        else if (!stall_i) begin
            state <= next_state;
        end
    end

    always_comb begin
        unique case (state)
            VLSU_IDLE:
                if ((is_vload_i || is_vstore_i) && unit_idle_i && !hazard_detected_i)
                    next_state = VLSU_FIRST_CYCLE;
                else
                    next_state = VLSU_IDLE;

            VLSU_FIRST_CYCLE:
                if (indexed_wait_update_index_reg)
                    next_state = VLSU_FIRST_CYCLE;
                else if (next_cycle_is_last || vector_process_done)
                    next_state = VLSU_LAST_CYCLE;
                else
                    next_state = VLSU_EXEC;

            VLSU_EXEC:
                if (next_cycle_is_last || vector_process_done)
                    next_state = VLSU_LAST_CYCLE;
                else
                    next_state = VLSU_EXEC;

            VLSU_LAST_CYCLE:
                next_state = VLSU_DELAY;

            VLSU_DELAY:
                if (reg_count < group_regs && !vector_process_done) begin
                    if (reg_in_one_access)
                        next_state = VLSU_LAST_CYCLE;
                    else
                        next_state = VLSU_FIRST_CYCLE;
                end
                else begin
                    next_state = VLSU_IDLE;
                end

            default:
                next_state = VLSU_IDLE;
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
// Address
//////////////////////////////////////////////////////////////////////////////

    /* Stage 1: the address of the access issued in this cycle */
    logic [31:0] address;
    logic [31:0] offset;
    logic [31:0] offset_strided;
    logic [31:0] offset_indexed;

    assign offset = indexed ? offset_indexed : offset_strided;

    assign address = base_address_i + field_offset + offset;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            offset_strided <= '0;
        end
        else if (!stall_i) begin
            if (state == VLSU_IDLE) begin
                offset_strided <= '0;
            end
            else if (unit_stride && state != VLSU_DELAY) begin
                if (reg_in_one_access) begin
                    if (state == VLSU_LAST_CYCLE) begin
                        offset_strided <= offset_strided + 32'(ELEMENTS_PER_ACCESS_EW8);
                    end
                end
                else begin
                    unique case(data_width_i)
                        EW8:     offset_strided <= offset_strided + cycle_elements;
                        EW16:    offset_strided <= offset_strided + (cycle_elements << 1);
                        default: offset_strided <= offset_strided + 32'(ELEMENTS_PER_ACCESS_EW8);
                    endcase
                end
            end
            else if (strided) begin
                if (!(state inside {VLSU_LAST_CYCLE, VLSU_DELAY}))
                    offset_strided <= offset_strided + stride;
            end
        end
    end

    always_comb begin
        unique case(index_width_i)
            EW8:     offset_indexed = {24'h0, indexed_offsets_i[( 8*index_position)+:8 ]};
            EW16:    offset_indexed = {16'h0, indexed_offsets_i[(16*index_position)+:16]};
            default: offset_indexed =         indexed_offsets_i[(32*index_position)+:32];
        endcase
    end

//////////////////////////////////////////////////////////////////////////////
// Element count
//////////////////////////////////////////////////////////////////////////////

    always_comb begin
        if (state inside {VLSU_IDLE, VLSU_LAST_CYCLE, VLSU_DELAY})
            next_reg_elements = '0;
        else
            next_reg_elements = reg_elements + cycle_elements;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            reg_elements <= '0;
        else if (!stall_i && !indexed_wait_update_index_reg)
            reg_elements <= next_reg_elements;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            fault_element_o <= '0;
        else if (!stall_i)
            fault_element_o <= total_elements;
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            total_elements <= '0;
        else if (!stall_i) begin
            if (state == VLSU_IDLE)
                total_elements <= '0;
            else if (!indexed_wait_update_index_reg && state != VLSU_DELAY)
                total_elements <= VL_BITS'(total_elements + cycle_elements);
        end
    end

    always_comb begin
        if (unit_stride) begin
            if (state == VLSU_FIRST_CYCLE && reg_in_one_access) begin
                cycle_elements = '0;
            end
            else if (data_width_i == EW8) begin
                if(state == VLSU_FIRST_CYCLE) begin
                    unique case(base_address_i[1:0])
                        2'b11:      cycle_elements = ELEMENTS_PER_ACCESS_EW8-3;
                        2'b10:      cycle_elements = ELEMENTS_PER_ACCESS_EW8-2;
                        2'b01:      cycle_elements = ELEMENTS_PER_ACCESS_EW8-1;
                        default:    cycle_elements = ELEMENTS_PER_ACCESS_EW8;
                    endcase
                end
                else if (state == VLSU_LAST_CYCLE) begin
                    unique case(base_address_i[1:0])
                        2'b11:      cycle_elements = 3;
                        2'b10:      cycle_elements = 2;
                        2'b01:      cycle_elements = 1;
                        default:    cycle_elements = ELEMENTS_PER_ACCESS_EW8;
                    endcase
                end
                else begin
                    cycle_elements = ELEMENTS_PER_ACCESS_EW8;
                end
            end
            else if (data_width_i == EW16) begin
                if(state == VLSU_FIRST_CYCLE) begin
                    unique case(base_address_i[1])
                        1'b1:       cycle_elements = ELEMENTS_PER_ACCESS_EW16-1;
                        default:    cycle_elements = ELEMENTS_PER_ACCESS_EW16;
                    endcase
                end
                else if (state == VLSU_LAST_CYCLE) begin
                    unique case(base_address_i[1])
                        1'b1:       cycle_elements = 1;
                        default:    cycle_elements = ELEMENTS_PER_ACCESS_EW16;
                    endcase
                end
                else begin
                    cycle_elements = ELEMENTS_PER_ACCESS_EW16;
                end
            end
            else begin
                cycle_elements = ELEMENTS_PER_ACCESS_EW32;
            end
        end
        else begin
            /* Strided and indexed accesses take one element per cycle in FIRST and EXEC; LAST only drains the
             * pipeline */
            cycle_elements = (state == VLSU_LAST_CYCLE) ? '0 : 1;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            reg_count <= '0;
        else if (!stall_i) begin
            if (next_state == VLSU_IDLE)
                reg_count <= '0;
            else if (next_state == VLSU_DELAY)
                reg_count <= reg_count + 1;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Write enable
//////////////////////////////////////////////////////////////////////////////

    /* Stage 1: the byte enables of a store */
    logic [BUS_WIDTH/8-1:0] mem_write_enable;

    /* Mask bit of a strided or indexed element: element reg_elements of pass alu_step_i, at the pass EEW */
    logic mask_pass;
    logic [4:0] shift_amount;

    always_comb begin
        unique case (pass_width)
            EW8:     mask_pass = mask_sew8_i [alu_step_i][reg_elements];
            EW16:    mask_pass = mask_sew16_i[alu_step_i][reg_elements];
            default: mask_pass = mask_sew32_i[alu_step_i][reg_elements];
        endcase
    end

    always_comb begin
        if (unit_stride) begin
            if (data_width_i == EW8) begin
                if(state == VLSU_FIRST_CYCLE) begin
                    for (int i = 0, int j = 0; i < ELEMENTS_PER_ACCESS_EW8; i++)
                        if (i >= base_address_i[1:0] && j < vl_curr_reg_i) begin
                            mem_write_enable[i] = (vm_i | mask_sew8_i[alu_step_i][j]);
                            j++;
                        end
                        else begin
                            mem_write_enable[i] = 1'b0;
                        end

                    unique case(base_address_i[1:0])
                        2'b11:   shift_amount = 24;
                        2'b10:   shift_amount = 16;
                        2'b01:   shift_amount = 8;
                        default: shift_amount = 0;
                    endcase
                end
                else if (state == VLSU_LAST_CYCLE) begin
                    shift_amount = 0;
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8; i++)
                        if ((i < base_address_i[1:0] || base_address_i[1:0] == 0) && (reg_elements + i) < vl_curr_reg_i)
                            mem_write_enable[i] = (vm_i | mask_sew8_i[alu_step_i][reg_elements + i]);
                        else
                            mem_write_enable[i] = 1'b0;
                end
                else begin
                    shift_amount = 0;
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8; i++)
                        mem_write_enable[i] = (vm_i | mask_sew8_i[alu_step_i][reg_elements+i]) && ((reg_elements + i) < vl_curr_reg_i);
                end
            end
            else if (data_width_i == EW16) begin
                if(state == VLSU_FIRST_CYCLE) begin
                    for (int i = 0, int j = 0; i < ELEMENTS_PER_ACCESS_EW16; i++)
                        if (i >= base_address_i[1] && j < vl_curr_reg_i) begin
                            mem_write_enable[(2*i)+:2] = (vm_i | mask_sew16_i[alu_step_i][j])
                                                        ? 2'b11
                                                        : 2'b00;
                            j++;
                        end
                        else begin
                            mem_write_enable[(2*i)+:2] = 2'b00;
                        end

                    unique case(base_address_i[1])
                        1'b1:    shift_amount = 16;
                        default: shift_amount = 0;
                    endcase
                end
                else if(state == VLSU_LAST_CYCLE) begin
                    shift_amount = 0;
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16; i++)
                        if ((i < base_address_i[1] || base_address_i[1] == 0) && (reg_elements + i) < vl_curr_reg_i)
                            mem_write_enable[(2*i)+:2] = (vm_i | mask_sew16_i[alu_step_i][reg_elements + i])
                                                        ? 2'b11
                                                        : 2'b00;
                        else
                            mem_write_enable[(2*i)+:2] = 2'b00;
                end
                else begin
                    shift_amount = 0;
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16; i++)
                        mem_write_enable[(2*i)+:2] = (vm_i | mask_sew16_i[alu_step_i][reg_elements+i]) && ((reg_elements + i) < vl_curr_reg_i)
                                                    ? 2'b11
                                                    : 2'b00;
                end
            end
            else begin
                shift_amount = 0;
                if(state == VLSU_IDLE) begin
                    mem_write_enable = '0;
                end
                else begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW32; i++)
                        mem_write_enable[(4*i)+:4] = (vm_i | mask_sew32_i[alu_step_i][reg_elements+i]) && ((reg_elements + i) < vl_curr_reg_i)
                                                    ? 4'b1111
                                                    : 4'b0000;
                end
            end
        end
        else begin
            shift_amount = 0;

            if ((data_width_i == EW8) && (vm_i | mask_pass) && (reg_elements < vl_curr_reg_i)) begin
                unique case(address[1:0])
                    2'b11:   mem_write_enable = (BUS_WIDTH/8)'(4'b1000);
                    2'b10:   mem_write_enable = (BUS_WIDTH/8)'(4'b0100);
                    2'b01:   mem_write_enable = (BUS_WIDTH/8)'(4'b0010);
                    default: mem_write_enable = (BUS_WIDTH/8)'(4'b0001);
                endcase
            end
            else if ((data_width_i == EW16) && (vm_i | mask_pass) && (reg_elements < vl_curr_reg_i)) begin
                unique case(address[1])
                    1'b1:       mem_write_enable = (BUS_WIDTH/8)'(4'b1100);
                    default:    mem_write_enable = (BUS_WIDTH/8)'(4'b0011);
                endcase
            end
            else if ((data_width_i == EW32) && (vm_i | mask_pass) && (reg_elements < vl_curr_reg_i)) begin
                mem_write_enable = (BUS_WIDTH/8)'(4'b1111);
            end
            else begin
                mem_write_enable = '0;
            end
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Write data
//////////////////////////////////////////////////////////////////////////////

    /* Stage 1: the data of a store, shifted to its bytes in Outputs */
    logic [BUS_WIDTH-1:0] write_data;

    always_comb begin
        write_data = '0;
        if (unit_stride) begin
            unique case (data_width_i)
                EW8: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8; i++)
                        if (reg_elements+i < VLEN/8)
                            write_data[(8*i)+:8] = write_data_i[(8*(reg_elements+i))+:8];
                end
                EW16: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16; i++)
                        if (reg_elements+i < VLEN/16)
                            write_data[(16*i)+:16] = write_data_i[(16*(reg_elements+i))+:16];
                end
                default: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW32; i++)
                        if (reg_elements+i < VLEN/32)
                            write_data[(32*i)+:32] = write_data_i[(32*(reg_elements+i))+:32];
                end
            endcase
        end
        else begin
            unique case (data_width_i)
                EW8: begin
                    if (data_position < VLEN/8)
                        write_data = BUS_WIDTH'({4{write_data_i[( 8*data_position)+:8 ]}});
                end
                EW16: begin
                    if (data_position < VLEN/16)
                        write_data = BUS_WIDTH'({2{write_data_i[(16*data_position)+:16]}});
                end
                default: begin
                    if (data_position < VLEN/32)
                        write_data = BUS_WIDTH'(    write_data_i[(32*data_position)+:32]);
                end
            endcase
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Read pipeline
//////////////////////////////////////////////////////////////////////////////

    /* The access of stage 1 carried for two cycles, to stage 2, where its read data is captured */
    logic                    unit_stride_r;
    logic [1:0]              address_r;
    logic [1:0]              address_2r;
    vector_lsu_states_e      state_r;
    vector_lsu_states_e      state_2r;
    logic                    capture_2r;
    logic [$bits(VLENB)-1:0] cycle_elements_r;
    logic [$bits(VLENB)-1:0] cycle_elements_2r;
    logic [$bits(VLENB)-1:0] data_position_r;
    logic [$bits(VLENB)-1:0] data_position_2r;

    always_ff @(posedge clk) begin
        if (!stall_i) begin
            address_r  <= address[1:0];
            address_2r <= address_r;
            unit_stride_r <= unit_stride;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_r  <= VLSU_IDLE;
            state_2r <= VLSU_IDLE;
        end
        else if (!stall_i) begin
            state_r  <= state;
            state_2r <= state_r;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            cycle_elements_r <= '0;
            data_position_r  <= '0;
        end
        else if (!stall_i) begin
            if (state == VLSU_IDLE) begin
                cycle_elements_r <= '0;
                data_position_r  <= '0;
            end
            else begin
                cycle_elements_r <= cycle_elements;
                data_position_r  <= data_position;
            end
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            cycle_elements_2r <= '0;
            data_position_2r  <= '0;
        end
        else if (!stall_i) begin
            cycle_elements_2r <= cycle_elements_r;
            data_position_2r  <= data_position_r;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            capture_2r <= 1'b0;
        else if (!stall_i)
            capture_2r <= (state_r != VLSU_IDLE);
        else
            /* The read data was already captured on the first stalled cycle: don't capture the next request's data */
            capture_2r <= 1'b0;
    end

//////////////////////////////////////////////////////////////////////////////
// Read data
//////////////////////////////////////////////////////////////////////////////

    /* Stage 2: the read data, aligned and written to its elements of read_data_o */
    logic [ELEMENTS_PER_ACCESS_EW8 -1:0][ 7:0] read_data_8b;
    logic [ELEMENTS_PER_ACCESS_EW16-1:0][15:0] read_data_16b;
    logic [ELEMENTS_PER_ACCESS_EW32-1:0][31:0] read_data_32b;

    always_comb begin
        read_data_8b = '{default:0};
        if (!unit_stride_r || state_2r == VLSU_FIRST_CYCLE) begin
            case (address_2r[1:0])
                2'b11: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8-3; i++) begin
                        read_data_8b[i] = mem_read_data_i[24+(8*i)+:8];
                    end
                end
                2'b10: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8-2; i++) begin
                        read_data_8b[i] = mem_read_data_i[16+(8*i)+:8];
                    end
                end
                2'b01: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8-1; i++) begin
                        read_data_8b[i] = mem_read_data_i[8+(8*i)+:8];
                    end
                end
                default: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8; i++) begin
                        read_data_8b[i] = mem_read_data_i[(8*i)+:8];
                    end
                end
            endcase
        end
        else begin
            for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8; i++) begin
                read_data_8b[i]  = mem_read_data_i[(8*i)+:8];
            end
        end
    end

    always_comb begin
        read_data_16b = '{default:0};
        if (!unit_stride_r || state_2r == VLSU_FIRST_CYCLE) begin
            case (address_2r[1])
                1'b1:
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16-1; i++) begin
                        read_data_16b[i] = mem_read_data_i[16+(16*i)+:16];
                    end
                default: begin
                    for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16; i++) begin
                        read_data_16b[i] = mem_read_data_i[(16*i)+:16];
                    end
                end
            endcase
        end
        else begin
            for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16; i++) begin
                read_data_16b[i] = mem_read_data_i[(16*i)+:16];
            end
        end
    end

    always_comb begin
        for (int i = 0; i < ELEMENTS_PER_ACCESS_EW32; i++) begin
            read_data_32b[i] = mem_read_data_i[(32*i)+:32];
        end
    end

    always_ff @(posedge clk) begin
        if (state_2r != VLSU_IDLE) begin
            if (capture_2r) begin
                unique case (data_width_i)
                    EW8: begin
                        for (int i = 0; i < ELEMENTS_PER_ACCESS_EW8;  i++) begin
                            if (cycle_elements_2r > i) begin
                                read_data_o[(8*(data_position_2r+i))+:8] <= read_data_8b[i];
                            end
                        end
                    end
                    EW16: begin
                        for (int i = 0; i < ELEMENTS_PER_ACCESS_EW16;  i++) begin
                            if (cycle_elements_2r > i) begin
                                read_data_o[(16*(data_position_2r+i))+:16] <= read_data_16b[i];
                            end
                        end
                    end
                    default: begin
                        for (int i = 0; i < ELEMENTS_PER_ACCESS_EW32;  i++) begin
                            if (cycle_elements_2r > i) begin
                                read_data_o[(32*(data_position_2r+i))+:32] <= read_data_32b[i];
                            end
                        end
                    end
                endcase
            end
        end
        else if (!stall_i) begin
            read_data_o <= '0;
        end
    end

//////////////////////////////////////////////////////////////////////////////
// Outputs
//////////////////////////////////////////////////////////////////////////////

    assign hold_o = (is_vstore_i)
                    ? (state inside {VLSU_FIRST_CYCLE, VLSU_EXEC, VLSU_LAST_CYCLE})
                    : ((state == VLSU_FIRST_CYCLE && state_r == VLSU_IDLE) || (state_r inside {VLSU_FIRST_CYCLE, VLSU_EXEC, VLSU_LAST_CYCLE}));

    assign mem_address_o      = address;
    assign mem_read_enable_o  = is_vload_i && (state inside {VLSU_FIRST_CYCLE, VLSU_EXEC, VLSU_LAST_CYCLE});
    assign mem_write_data_o   = write_data << shift_amount;

    always_comb begin
        if (is_vstore_i) begin
            if (unit_stride)
                mem_write_enable_o = (state inside{VLSU_FIRST_CYCLE, VLSU_EXEC, VLSU_LAST_CYCLE})
                                    ? mem_write_enable
                                    : '0;
            else
                mem_write_enable_o = (state inside{VLSU_FIRST_CYCLE, VLSU_EXEC})
                                    ? mem_write_enable
                                    : '0;
        end
        else begin
            mem_write_enable_o = '0;
        end
    end

endmodule
