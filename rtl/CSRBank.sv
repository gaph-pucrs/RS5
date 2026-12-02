/*!\file CSRBank.sv
 * RS5 VERSION - 1.1.0 - Pipeline Simplified and Core Renamed
 *
 * Distribution:  July 2023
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
 * The CSR Bank contains all the Control and Status register.
 *
 * \detailed
 * The CSR Bank contains all the Control and Status register,
 * Each CSR has a associated mask that is used to implement
 * the CSR behaviors. There are three posible operations in CSRs,
 * 1) Write - Writes the given data in the given CRS.
 * 2) Set - Uses the given data as a mask to set bits in the CSR,
 * 3) Clear - Uses the given data as a mask to clear bits in CSR.
 * Each operation applies the CSR mask alongside with the CSR
 * current content in a determined way to generate the new CSR content.
 */

`include "RS5_pkg.sv"

module CSRBank
    import RS5_pkg::*;
#(    
    parameter bit       HPMCOUNTEREnable = 1'b1,
    parameter bit       XOSVMEnable      = 1'b1,
    parameter bit       XKYBEREnable     = 1'b1,
    parameter bit       COMPRESSED       = 1'b1,
    parameter bit       ZKNEEnable       = 1'b1,
    parameter bit       ZKNHEnable       = 1'b1,
    parameter bit       VEnable          = 1'b1,
    parameter mul_e     MULEXT           = MUL_M,
    parameter atomic_e  AMOEXT           = AMO_A,
    parameter int       VLEN             = 64
)
(
    input   logic               clk,
    input   logic               reset_n,
    input   logic               sys_reset,

    input   logic               read_enable_i,
    input   logic               write_enable_i,
    input   csrOperation_e      operation_i,
    input   CSRs                address_i,
    input   logic [31:0]        data_i,
    output  logic [31:0]        data_o,

    /* Some bits of the control signals are not used depending on the ISEs */
    /* verilator lint_off UNUSEDSIGNAL */
    input   exec_ctrl_t         ctrl_i,
    input   logic               stall,
    /* verilator lint_on UNUSEDSIGNAL */
    input   logic               hold,

    input   logic [31:0]        vtype_i,
    input   logic [31:0]        vl_csr_i,
    /* One-cycle pulse when a vector instruction completes without a trap */
    /* Not used without the vector unit */
    /* verilator lint_off UNUSEDSIGNAL */
    input   logic               vector_dirty_i,
    /* verilator lint_on UNUSEDSIGNAL */
    output  logic [1:0]         mstatus_vs_o,
    output  logic               vstart_nonzero_o,
    /* The rounding mode of the fixed-point instructions, and a fixed-point */
    /* write that saturated, which sets vxsat                               */
    output  logic [1:0]         vxrm_o,
    /* Not used without the vector unit */
    /* verilator lint_off UNUSEDSIGNAL */
    input   logic               vxsat_set_i,
    /* verilator lint_on UNUSEDSIGNAL */

    input   logic               raise_exception_i,
    input   logic               machine_return_i,
    input   exceptionCode_e     exception_code_i,
    input   logic [31:0]        pc_i,
    input   logic [31:0]        mem_address_exec_i,
    input   logic [31:0]        mem_address_i,
    input   logic [31:0]        pc_irq_i,
    input   logic [31:0]        pc_exc_i,
    input   logic [31:0]        instruction_i,

    input   logic [31:0]        jump_target_i,

    /* Not used without compressed */
    /* verilator lint_off UNUSEDSIGNAL */
    input   logic               jump_misaligned_i,
    /* verilator lint_on UNUSEDSIGNAL */

    input   logic [63:0]        mtime_i,

    input   logic               tip_i,
    input   logic               eip_i,
    input   logic               interrupt_ack_i,
    output  logic               interrupt_pending_o,

    output  privilegeLevel_e    privilege_o,

    output  logic [31:0]        mepc_o,
    output  logic [31:0]        mtvec_o,

    output  logic               mvmctl_o,
    output  logic [31:0]        mvmdo_o,
    output  logic [31:0]        mvmio_o,
    output  logic [31:0]        mvmds_o,
    output  logic [31:0]        mvmis_o,
    output  logic [31:0]        mvmim_o,
    output  logic [31:0]        mvmdm_o
);

    privilegeLevel_e privilege;

    logic [31:0] wr_data;
    interruptionCode_e irq_code;

////////////////////////////////////////////////////////////////////////////////
// misa
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] misa;
    assign misa = {
        2'b1,                        // MXL
        4'b0,                        // 0
        2'b0,                        // YZ - Reserved
        XOSVMEnable || XKYBEREnable, // X - Non-standard extensions present
        1'b0,                        // W - Reserved
        1'b0,                        // V - Vector extension: only the full V sets it,
                                     //     and the vector unit implements Zve32x
        1'b1,                        // U - User mode implemented
        1'b0,                        // T - Reserved
        1'b0,                        // S - Supervisor mode implemented
        1'b0,                        // R - Reserved
        1'b0,                        // Q - Quad-precision floating-point extension
        1'b0,                        // P - Packed-SIMD extension
        1'b0,                        // O - Reserved
        1'b0,                        // N - User level interrupts supported
        (MULEXT==MUL_M),             // M - Integer Multiply/Divide extension
        3'b0,                        // JKL - Reserved
        1'b1,                        // I - RV32I/64I/128I base ISA
        1'b0,                        // H - Hypervisor extension
        1'b0,                        // G - Reserved
        1'b0,                        // F - Single precision floating-point extension
        1'b0,                        // E - RV32E base ISA
        1'b0,                        // D - Double precision floating-point extension
        (COMPRESSED),                      // C - Compressed extension
        1'b0,                        // B - Bit-Manipulation extension
        (AMOEXT==AMO_A)              // A - Atomic Extension
    };

////////////////////////////////////////////////////////////////////////////////
// mstatus
////////////////////////////////////////////////////////////////////////////////

    /* @todo What if an interrupt occurs during mstatus write? */

    logic mstatus_mie;
    logic mstatus_mpie;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mstatus_mpie <= 1'b0;
        else if (sys_reset)
            mstatus_mpie <= 1'b0;
        else begin 
            if (machine_return_i)
                mstatus_mpie <= 1'b1;
            else if (raise_exception_i || interrupt_ack_i)
                mstatus_mpie <= mstatus_mie;
            else if (write_enable_i && address_i == MSTATUS)
                mstatus_mpie <= wr_data[7];
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mstatus_mie <= 1'b0;
        else if (sys_reset)
            mstatus_mie <= 1'b0;
        else begin 
            if (machine_return_i)
                mstatus_mie <= mstatus_mpie;
            else if (raise_exception_i || interrupt_ack_i)
                mstatus_mie <= 1'b0;
            else if (write_enable_i && address_i == MSTATUS)
                mstatus_mie <= wr_data[3];
        end
    end

    logic [1:0] mstatus_mpp;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mstatus_mpp <= 2'b11;
        else if (sys_reset)
            mstatus_mpp <= 2'b11;
        else begin 
            if (machine_return_i)
                mstatus_mpp <= USER;                /* least privileged supported mode */
            else if (raise_exception_i || interrupt_ack_i)
                mstatus_mpp <= privilege;
            /* MPP is WARL and only M and U are implemented */
            else if (write_enable_i && address_i == MSTATUS && wr_data[12:11] inside {USER, MACHINE})
                mstatus_mpp <= wr_data[12:11];
        end
    end

    /* mstatus.VS: Off (00), Initial (01), Clean (10), Dirty (11). It resets */
    /* to Initial so code that never writes mstatus can use the vector unit. */
    logic [1:0] mstatus_vs;
    if (VEnable) begin : gen_mstatus_vs_on
        /* Writes to the vector CSRs also make the vector state Dirty */
        logic vector_csr_write;
        assign vector_csr_write = write_enable_i && (address_i inside {VSTART, VXSAT, VXRM, VCSR});

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mstatus_vs <= 2'b01;
            else if (sys_reset)
                mstatus_vs <= 2'b01;
            else begin
                if (write_enable_i && address_i == MSTATUS)
                    mstatus_vs <= wr_data[10:9];
                else if (vector_dirty_i || vector_csr_write)
                    mstatus_vs <= 2'b11;
            end
        end
    end
    else begin : gen_mstatus_vs_off
        assign mstatus_vs = 2'b00;
    end

    assign mstatus_vs_o = mstatus_vs;

    logic [31:0] mstatus;
    assign mstatus = {
        (mstatus_vs == 2'b11), // SD: FS and XS are always Off
        8'b0,        // WPRI
        1'b0,        // TSR
        1'b0,        // TW
        1'b0,        // TVM
        1'b0,        // MXR
        1'b0,        // SUM
        1'b0,        // MPRV
        2'b0,        // XS
        2'b0,        // FS
        mstatus_mpp, // MPP
        mstatus_vs,  // VS
        1'b0,        // SPP
        mstatus_mpie,// MPIE
        1'b0,        // UBE
        1'b0,        // SPIE
        1'b0,        // WPRI
        mstatus_mie, // MIE
        1'b0,        // WPRI
        1'b0,        // SIE
        1'b0         // WPRI
    };

////////////////////////////////////////////////////////////////////////////////
// Vector CSRs: vstart, vxrm, vxsat, vcsr (vl, vtype and vlenb come from the vector unit)
////////////////////////////////////////////////////////////////////////////////

    /* vstart holds an element index below VLMAX <= VLEN. The core never     */
    /* writes a nonzero value (a vector instruction with vstart != 0 traps), */
    /* and every vector instruction that completes clears it.                */
    logic [$clog2(VLEN)-1:0] vstart;
    logic [1:0]              vxrm;
    logic                    vxsat;
    /* vxsat as read: set by a saturation in this cycle, which the read */
    /* of the next instruction must see                                  */
    logic                    vxsat_read;

    if (VEnable) begin : gen_vector_csrs_on
        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                vstart <= '0;
            else if (sys_reset)
                vstart <= '0;
            else begin
                if (write_enable_i && address_i == VSTART)
                    vstart <= wr_data[$clog2(VLEN)-1:0];
                else if (vector_dirty_i)
                    vstart <= '0;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n) begin
                vxrm  <= '0;
                vxsat <= '0;
            end
            else if (sys_reset) begin
                vxrm  <= '0;
                vxsat <= '0;
            end
            else begin
                /* vcsr = {vxrm, vxsat} */
                if (write_enable_i && address_i == VCSR)
                    vxrm  <= wr_data[2:1];
                else if (write_enable_i && address_i == VXRM)
                    vxrm  <= wr_data[1:0];

                /* A write of the CSR comes from a younger instruction than */
                /* the saturation of the same cycle, and wins               */
                if (write_enable_i && address_i == VCSR)
                    vxsat <= wr_data[0];
                else if (write_enable_i && address_i == VXSAT)
                    vxsat <= wr_data[0];
                else if (vxsat_set_i)
                    vxsat <= 1'b1;
            end
        end

        assign vxsat_read = vxsat || vxsat_set_i;
    end
    else begin : gen_vector_csrs_off
        assign vstart     = '0;
        assign vxrm       = '0;
        assign vxsat      = '0;
        assign vxsat_read = vxsat;
    end

    assign vxrm_o = vxrm;

    assign vstart_nonzero_o = (vstart != '0);

////////////////////////////////////////////////////////////////////////////////
// mtvec
////////////////////////////////////////////////////////////////////////////////

    logic [31:2] mtvec_base;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mtvec_base <= '0;
        else begin 
            if (write_enable_i && address_i == MTVEC)
                mtvec_base <= wr_data[31:2];
        end
    end

    logic [31:0] mtvec;
    assign mtvec = {
        mtvec_base, // BASE
        2'b0        // MODE
    };

    assign mtvec_o = mtvec;

////////////////////////////////////////////////////////////////////////////////
// mip and mie
////////////////////////////////////////////////////////////////////////////////

    logic mip_msip;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mip_msip <= 1'b0;
        else if (sys_reset)
            mip_msip <= 1'b0;
        else begin
            if (write_enable_i && address_i == MIP)
                mip_msip <= wr_data[3];
        end
    end

    logic mip_mtip;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mip_mtip <= 1'b0;
        else if (sys_reset)
            mip_mtip <= 1'b0;
        else begin
            mip_mtip <= tip_i;
            if (write_enable_i && address_i == MIP)
                mip_mtip <= wr_data[7];
        end
    end

    logic mip_meip;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mip_meip <= 1'b0;
        else if (sys_reset)
            mip_meip <= 1'b0;
        else begin
            mip_meip <= eip_i;
            if (write_enable_i && address_i == MIP)
                mip_meip <= wr_data[11];
        end
    end

    logic [31:0] mip;
    assign mip = {
        16'b0,    // Designated for platform use
        2'b0,     // 0
        1'b0,     // LCOFIP
        1'b0,     // 0
        mip_meip, // MEIP
        1'b0,     // 0
        1'b0,     // SEIP
        1'b0,     // 0
        mip_mtip, // MTIP
        1'b0,     // 0
        1'b0,     // STIP
        1'b0,     // 0
        mip_msip, // MSIP
        1'b0,     // 0
        1'b0,     // SSIP
        1'b0      // 0
    };

    logic mie_msie;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mie_msie <= 1'b0;
        else if (sys_reset)
            mie_msie <= 1'b0;
        else begin 
            if (write_enable_i && address_i == MIE)
                mie_msie <= wr_data[3];
        end
    end

    logic mie_mtie;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mie_mtie <= 1'b0;
        else if (sys_reset)
            mie_mtie <= 1'b0;
        else begin 
            if (write_enable_i && address_i == MIE)
                mie_mtie <= wr_data[7];
        end
    end

    logic mie_meie;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mie_meie <= 1'b0;
        else if (sys_reset)
            mie_meie <= 1'b0;
        else begin 
            if (write_enable_i && address_i == MIE)
                mie_meie <= wr_data[11];
        end
    end

    logic [31:0] mie;
    assign mie = {
        16'b0,    // Designated for platform use
        2'b0,     // 0
        1'b0,     // LCOFIE
        1'b0,     // 0
        mie_meie, // MEIE
        1'b0,     // 0
        1'b0,     // SEIE
        1'b0,     // 0
        mie_mtie, // MTIE
        1'b0,     // 0
        1'b0,     // STIE
        1'b0,     // 0
        mie_msie, // MSIE
        1'b0,     // 0
        1'b0,     // SSIE
        1'b0      // 0
    };

////////////////////////////////////////////////////////////////////////////////
// mcounteren
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] mcounteren;

    /* Allows all reads to shadow performance registers */
    /* @todo Cause illegal instruction on Zicntr/Zihpm when a bit is 0 */
    assign mcounteren = '1;

////////////////////////////////////////////////////////////////////////////////
// mcountinhibit
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] mcountinhibit;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mcountinhibit <= '0;
        else if (sys_reset)
            mcountinhibit <= '0;
        else begin
            if (write_enable_i && address_i == MCOUNTINHIBIT) begin
                mcountinhibit[30:2] <= wr_data[30:2];
                mcountinhibit[0]    <= wr_data[0];
            end
        end
    end

////////////////////////////////////////////////////////////////////////////////
// mcycle and minstret
////////////////////////////////////////////////////////////////////////////////

    logic [63:0] mcycle;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mcycle <= '0;
        else if (sys_reset)
            mcycle <= '0;
        else begin
            if (!mcountinhibit[0])
                mcycle <= mcycle + 1'b1;

            if (write_enable_i) begin
                unique case(address_i)
                    MCYCLE:  mcycle[31:0] <= wr_data;
                    MCYCLEH: mcycle[63:32] <= wr_data;
                    default: ;
                endcase
            end
        end
    end

    logic [63:0] minstret;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            minstret <= '0;
        else if (sys_reset)
            minstret <= '0;
        else begin
            if (!mcountinhibit[2] && !(hold || ctrl_i.is_nop))
                minstret <= minstret + 1'b1;

            if (write_enable_i) begin
                unique case(address_i)
                    MINSTRET:  minstret[31:0] <= wr_data;
                    MINSTRETH: minstret[63:32] <= wr_data;
                    default: ;
                endcase
            end
        end
    end

////////////////////////////////////////////////////////////////////////////////
// Performance counters
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] cntr_killed;           // mhpmcounter3
    logic [31:0] cntr_exception;        // mhpmcounter4
    logic [31:0] cntr_irq;              // mhpmcounter5
    logic [31:0] cntr_hazard;           // mhpmcounter6
    logic [63:0] cntr_stall;            // mhpmcounter7
    logic [31:0] cntr_logic;            // mhpmcounter8
    logic [63:0] cntr_add_sub;          // mhpmcounter9
    logic [31:0] cntr_shift_rotate;     // mhpmcounter10
    logic [31:0] cntr_branch;           // mhpmcounter11
    logic [31:0] cntr_jump;             // mhpmcounter12
    logic [63:0] cntr_load;             // mhpmcounter13
    logic [31:0] cntr_store;            // mhpmcounter14
    logic [31:0] cntr_atomic;           // mhpmcounter15
    logic [31:0] cntr_sys;              // mhpmcounter16
    logic [31:0] cntr_csr;              // mhpmcounter17
    logic [31:0] cntr_lui_slt;          // mhpmcounter18
    logic [31:0] cntr_compressed;       // mhpmcounter19
    logic [31:0] cntr_misaligned_jump;  // mhpmcounter20
    logic [31:0] cntr_mul;              // mhpmcounter21
    logic [31:0] cntr_div_rem;          // mhpmcounter22
    logic [31:0] cntr_aes_sha;          // mhpmcounter23
    logic [31:0] cntr_kyber;            // mhpmcounter24
    logic [31:0] cntr_vadd_sub;         // mhpmcounter25
    logic [31:0] cntr_vmul_mac;         // mhpmcounter26
    logic [31:0] cntr_vdiv_rem;         // mhpmcounter27
    logic [31:0] cntr_vothers;          // mhpmcounter28
    logic [31:0] cntr_vload_store;      // mhpmcounter29
    logic [63:0] cntr_vcycles;          // mhpmcounter30

    if (HPMCOUNTEREnable) begin : gen_hpmcounter_on
        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_killed <= '0;
            else if (sys_reset)
                cntr_killed <= '0;
            else begin
                if (!mcountinhibit[3] && ctrl_i.killed)
                    cntr_killed <= cntr_killed + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER3)
                    cntr_killed <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_exception <= '0;
            else if (sys_reset)
                cntr_exception <= '0;
            else begin
                if (!mcountinhibit[4] && raise_exception_i)
                    cntr_exception <= cntr_exception + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER4)
                    cntr_exception <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_irq <= '0;
            else if (sys_reset)
                cntr_irq <= '0;
            else begin
                if (!mcountinhibit[5] && interrupt_ack_i)
                    cntr_irq <= cntr_irq + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER5)
                    cntr_irq <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_hazard <= '0;
            else if (sys_reset)
                cntr_hazard <= '0;
            else begin
                if (!mcountinhibit[6] && (!hold && ctrl_i.hazard))
                    cntr_hazard <= cntr_hazard + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER6)
                    cntr_hazard <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_stall <= '0;
            else if (sys_reset)
                cntr_stall <= '0;
            else begin
                if (!mcountinhibit[7] && stall)
                    cntr_stall <= cntr_stall + 1'b1;

                if (write_enable_i) begin
                    unique case(address_i)
                        MHPMCOUNTER7:  cntr_stall[31:0]  <= wr_data;
                        MHPMCOUNTER7H: cntr_stall[63:32] <= wr_data;
                        default: ;
                    endcase
                end
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_logic <= '0;
            else if (sys_reset)
                cntr_logic <= '0;
            else begin
                if (!mcountinhibit[8] && (!hold && (ctrl_i.is_xor || ctrl_i.is_or || ctrl_i.is_and || ctrl_i.is_zicond)))
                    cntr_logic <= cntr_logic + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER8)
                    cntr_logic <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_add_sub <= '0;
            else if (sys_reset)
                cntr_add_sub <= '0;
            else begin
                if (!mcountinhibit[9] && (!hold && (ctrl_i.is_add || ctrl_i.is_sub)))
                    cntr_add_sub <= cntr_add_sub + 1'b1;

                if (write_enable_i) begin
                    unique case(address_i)
                        MHPMCOUNTER9:    cntr_add_sub[31:0] <= wr_data;
                        MHPMCOUNTER9H:   cntr_add_sub[63:32] <= wr_data;
                        default: ;
                    endcase
                end
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_shift_rotate <= '0;
            else if (sys_reset)
                cntr_shift_rotate <= '0;
            else begin
                if (!mcountinhibit[10] && (!hold && (ctrl_i.is_sll || ctrl_i.is_srl || ctrl_i.is_sra)))
                    cntr_shift_rotate <= cntr_shift_rotate + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER10)
                    cntr_shift_rotate <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_branch <= '0;
            else if (sys_reset)
                cntr_branch <= '0;
            else begin
                if (!mcountinhibit[11] && (!hold && (ctrl_i.is_beq || ctrl_i.is_bne || ctrl_i.is_blt || ctrl_i.is_bltu || ctrl_i.is_bge || ctrl_i.is_bgeu)))
                    cntr_branch <= cntr_branch + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER11)
                    cntr_branch <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_jump <= '0;
            else if (sys_reset)
                cntr_jump <= '0;
            else begin
                if (!mcountinhibit[12] && (!hold && ctrl_i.is_jal_jalr))
                    cntr_jump <= cntr_jump + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER12)
                    cntr_jump <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_load <= '0;
            else if (sys_reset)
                cntr_load <= '0;
            else begin
                if (!mcountinhibit[13] && (!hold && ctrl_i.is_load))
                    cntr_load <= cntr_load + 1'b1;

                if (write_enable_i) begin
                    unique case(address_i)
                        MHPMCOUNTER13:  cntr_load[31:0]  <= wr_data;
                        MHPMCOUNTER13H: cntr_load[63:32] <= wr_data;
                        default: ;
                    endcase
                end
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_store <= '0;
            else if (sys_reset)
                cntr_store <= '0;
            else begin
                if (!mcountinhibit[14] && (!hold && ctrl_i.is_store))
                    cntr_store <= cntr_store + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER14)
                    cntr_store <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_sys <= '0;
            else if (sys_reset)
                cntr_sys <= '0;
            else begin
                if (!mcountinhibit[16] && (!hold && (ctrl_i.is_mret || ctrl_i.is_sret || ctrl_i.is_wfi || ctrl_i.is_ecall || ctrl_i.is_ebreak)))
                    cntr_sys <= cntr_sys + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER16)
                    cntr_sys <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_csr <= '0;
            else if (sys_reset)
                cntr_csr <= '0;
            else begin
                if (!mcountinhibit[17] && (!hold && ctrl_i.is_csr))
                    cntr_csr <= cntr_csr + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER17)
                    cntr_csr <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                cntr_lui_slt <= '0;
            else if (sys_reset)
                cntr_lui_slt <= '0;
            else begin
                if (!mcountinhibit[18] && (!hold && (ctrl_i.is_lui || ctrl_i.is_auipc || ctrl_i.is_slt || ctrl_i.is_sltu)))
                    cntr_lui_slt <= cntr_lui_slt + 1'b1;

                if (write_enable_i && address_i == MHPMCOUNTER18)
                    cntr_lui_slt <= wr_data;
            end
        end

        if (AMOEXT != AMO_OFF) begin : gen_amocounter_on
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_atomic <= '0;
                else if (sys_reset)
                    cntr_atomic <= '0;
                else begin
                    if (!mcountinhibit[15] && (!hold && (ctrl_i.is_amo || ctrl_i.is_lr || ctrl_i.is_sc)))
                        cntr_atomic <= cntr_atomic + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER15)
                        cntr_atomic <= wr_data;
                end
            end
        end
        else begin : gen_amocounter_off
            assign cntr_atomic = '0;
        end

        if (COMPRESSED) begin : gen_compressedcounter_on
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_compressed <= '0;
                else if (sys_reset)
                    cntr_compressed <= '0;
                else begin
                    if (!mcountinhibit[19] && (!hold && ctrl_i.compressed))
                        cntr_compressed <= cntr_compressed + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER19)
                        cntr_compressed <= wr_data;
                end
            end

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_misaligned_jump <= '0;
                else if (sys_reset)
                    cntr_misaligned_jump <= '0;
                else begin
                    if (!mcountinhibit[20] && (!stall && !hold && !ctrl_i.hazard && jump_misaligned_i))
                        cntr_misaligned_jump <= cntr_misaligned_jump + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER20)
                        cntr_misaligned_jump <= wr_data;
                end
            end
        end
        else begin : gen_compressedcounter_off
            assign cntr_compressed = '0;
            assign cntr_misaligned_jump = '0;
        end

        if (MULEXT inside {MUL_ZMMUL, MUL_M}) begin : gen_zmulcounter_on
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_mul <= '0;
                else if (sys_reset)
                    cntr_mul <= '0;
                else begin
                    if (!mcountinhibit[21] && (!hold && ctrl_i.is_mul))
                        cntr_mul <= cntr_mul + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER21)
                        cntr_mul <= wr_data;
                end
            end
        end
        else begin : gen_zmulcounter_off
            assign cntr_mul = '0;
        end

        if (MULEXT inside {MUL_M}) begin : gen_mulcounter_on
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_div_rem <= '0;
                else if (sys_reset)
                    cntr_div_rem <= '0;
                else begin
                    if (!mcountinhibit[22] && (!hold && (ctrl_i.is_div || ctrl_i.is_rem)))
                        cntr_div_rem <= cntr_div_rem + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER22)
                        cntr_div_rem <= wr_data;
                end
            end
        end
        else begin : gen_mulcounter_off
            assign cntr_div_rem = '0;
        end

        if (ZKNEEnable || ZKNHEnable) begin : gen_zkncounter_on
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_aes_sha <= '0;
                else if (sys_reset)
                    cntr_aes_sha <= '0;
                else begin
                    if (!mcountinhibit[23] && (!hold && (ctrl_i.is_aes || ctrl_i.is_sha2)))
                        cntr_aes_sha <= cntr_aes_sha + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER23)
                        cntr_aes_sha <= wr_data;
                end
            end
        end
        else begin : gen_zkncounter_off
            assign cntr_aes_sha = '0;
        end

        if (XKYBEREnable) begin : gen_kybercounter_on
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_kyber <= '0;
                else if (sys_reset)
                    cntr_kyber <= '0;
                else begin
                    if (!mcountinhibit[24] && (!hold && ctrl_i.is_kyber))
                        cntr_kyber <= cntr_kyber + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER24)
                        cntr_kyber <= wr_data;
                end
            end
        end
        else begin : gen_kybercounter_off
            assign cntr_kyber = '0;
        end

        if (VEnable) begin : gen_vcounter_on
            /* Vector instructions that are not loads or stores, counted by */
            /* datapath: the adder (25), the multiplier (26), the divider   */
            /* (27) and the others (28). Fixed point counts with its        */
            /* datapath: saturating and averaging add/sub on the adder,     */
            /* vsmul on the multiplier, the scaling shifts with the others  */
            logic vector_arith;
            logic vop_add_sub, vop_mul_mac, vop_div_rem;

            assign vector_arith = !hold && ctrl_i.is_vector && !ctrl_i.is_vector_mem;
            assign vop_add_sub  = ctrl_i.vector_op inside {VADD, VSUB, VRSUB,
                                                           VWADDU, VWADD, VWSUBU, VWSUB, VWADDU_W, VWADD_W, VWSUBU_W, VWSUB_W,
                                                           VADC, VMADC, VSBC, VMSBC,
                                                           VSADDU, VSADD, VSSUBU, VSSUB, VAADDU, VAADD, VASUBU, VASUB};
            assign vop_mul_mac  = ctrl_i.vector_op inside {VMUL, VMULH, VMULHU, VMULHSU, VWMUL, VWMULU, VWMULSU,
                                                           VMACC, VNMSAC, VMADD, VNMSUB,
                                                           VWMACCU, VWMACC, VWMACCSU, VWMACCUS,
                                                           VSMUL};
            assign vop_div_rem  = ctrl_i.vector_op inside {VDIV, VDIVU, VREM, VREMU};

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_vadd_sub <= '0;
                else if (sys_reset)
                    cntr_vadd_sub <= '0;
                else begin
                    if (!mcountinhibit[25] && vector_arith && vop_add_sub)
                        cntr_vadd_sub <= cntr_vadd_sub + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER25)
                        cntr_vadd_sub <= wr_data;
                end
            end

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_vmul_mac <= '0;
                else if (sys_reset)
                    cntr_vmul_mac <= '0;
                else begin
                    if (!mcountinhibit[26] && vector_arith && vop_mul_mac)
                        cntr_vmul_mac <= cntr_vmul_mac + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER26)
                        cntr_vmul_mac <= wr_data;
                end
            end

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_vdiv_rem <= '0;
                else if (sys_reset)
                    cntr_vdiv_rem <= '0;
                else begin
                    if (!mcountinhibit[27] && vector_arith && vop_div_rem)
                        cntr_vdiv_rem <= cntr_vdiv_rem + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER27)
                        cntr_vdiv_rem <= wr_data;
                end
            end

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_vothers <= '0;
                else if (sys_reset)
                    cntr_vothers <= '0;
                else begin
                    if (!mcountinhibit[28] && vector_arith && !(vop_add_sub || vop_mul_mac || vop_div_rem))
                        cntr_vothers <= cntr_vothers + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER28)
                        cntr_vothers <= wr_data;
                end
            end

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_vload_store <= '0;
                else if (sys_reset)
                    cntr_vload_store <= '0;
                else begin
                    if (!mcountinhibit[29] && (!hold && ctrl_i.is_vector_mem))
                        cntr_vload_store <= cntr_vload_store + 1'b1;

                    if (write_enable_i && address_i == MHPMCOUNTER29)
                        cntr_vload_store <= wr_data;
                end
            end

            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    cntr_vcycles <= '0;
                else if (sys_reset)
                    cntr_vcycles <= '0;
                else begin
                    if (!mcountinhibit[30] && ctrl_i.is_vector)
                        cntr_vcycles <= cntr_vcycles + 1'b1;

                    if (write_enable_i) begin
                        unique case(address_i)
                            MHPMCOUNTER30:  cntr_vcycles[31:0]  <= wr_data;
                            MHPMCOUNTER30H: cntr_vcycles[63:32] <= wr_data;
                            default: ;
                        endcase
                    end
                end
            end
        end
        else begin : gen_hpmcounter_v_off
            assign cntr_vadd_sub = '0;
            assign cntr_vmul_mac = '0;
            assign cntr_vdiv_rem = '0;
            assign cntr_vothers = '0;
            assign cntr_vload_store = '0;
            assign cntr_vcycles = '0;
        end
    end : gen_hpmcounter_on
    else begin : gen_hpmcounter_off
        assign cntr_killed = '0;
        assign cntr_exception = '0;
        assign cntr_irq = '0;
        assign cntr_hazard = '0;
        assign cntr_stall = '0;
        assign cntr_logic = '0;
        assign cntr_add_sub = '0;
        assign cntr_shift_rotate = '0;
        assign cntr_branch = '0;
        assign cntr_jump = '0;
        assign cntr_load = '0;
        assign cntr_store = '0;
        assign cntr_atomic = '0;
        assign cntr_sys = '0;
        assign cntr_csr = '0;
        assign cntr_lui_slt = '0;
        assign cntr_compressed = '0;
        assign cntr_misaligned_jump = '0;
        assign cntr_mul = '0;
        assign cntr_div_rem = '0;
        assign cntr_aes_sha = '0;
        assign cntr_kyber = '0;
        assign cntr_vadd_sub = '0;
        assign cntr_vmul_mac = '0;
        assign cntr_vdiv_rem = '0;
        assign cntr_vothers = '0;
        assign cntr_vload_store = '0;
        assign cntr_vcycles = '0;
    end : gen_hpmcounter_off

////////////////////////////////////////////////////////////////////////////////
// mhpmcounter and mhpmevent
////////////////////////////////////////////////////////////////////////////////

    logic [63:0] mhpmcounter [3:31];
    assign mhpmcounter = {
        {32'h0,          cntr_killed              }, // mhpmcounter3
        {32'h0,          cntr_exception           }, // mhpmcounter4
        {32'h0,          cntr_irq                 }, // mhpmcounter5
        {32'h0,          cntr_hazard              }, // mhpmcounter6
        {cntr_stall                               }, // mhpmcounter7
        {32'h0,          cntr_logic               }, // mhpmcounter8
        {cntr_add_sub                             }, // mhpmcounter9
        {32'h0,          cntr_shift_rotate        }, // mhpmcounter10
        {32'h0,          cntr_branch              }, // mhpmcounter11
        {32'h0,          cntr_jump                }, // mhpmcounter12
        {cntr_load                                }, // mhpmcounter13
        {32'h0,          cntr_store               }, // mhpmcounter14
        {32'h0,          cntr_atomic              }, // mhpmcounter15
        {32'h0,          cntr_sys                 }, // mhpmcounter16
        {32'h0,          cntr_csr                 }, // mhpmcounter17
        {32'h0,          cntr_lui_slt             }, // mhpmcounter18
        {32'h0,          cntr_compressed          }, // mhpmcounter19
        {32'h0,          cntr_misaligned_jump     }, // mhpmcounter20
        {32'h0,          cntr_mul                 }, // mhpmcounter21
        {32'h0,          cntr_div_rem             }, // mhpmcounter22
        {32'h0,          cntr_aes_sha             }, // mhpmcounter23
        {32'h0,          cntr_kyber               }, // mhpmcounter24
        {32'h0,          cntr_vadd_sub            }, // mhpmcounter25
        {32'h0,          cntr_vmul_mac            }, // mhpmcounter26
        {32'h0,          cntr_vdiv_rem            }, // mhpmcounter27
        {32'h0,          cntr_vothers             }, // mhpmcounter28
        {32'h0,          cntr_vload_store         }, // mhpmcounter29
        {cntr_vcycles                             }, // mhpmcounter30
        {64'h0                                    }  // mhpmcounter31
    };

    logic [63:0] mhpmevent [3:31];
    if (HPMCOUNTEREnable) begin : gen_hpmevent_on
        always_comb begin
            for (int i = 3; i < 31; i++)
                mhpmevent[i] = 64'(i);   /* Non-zero event to indicate counter is present */
            
            mhpmevent[31] = '0; /* Currently disabled */
        end
    end
    else begin : gen_hpmevent_off
        always_comb begin
            for (int i = 3; i < 32; i++)
                mhpmevent[i] = '0;
        end
    end

////////////////////////////////////////////////////////////////////////////////
// mscratch
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] mscratch;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mscratch <= '0;
        else begin
            if (write_enable_i && address_i == MSCRATCH)
                mscratch <= wr_data;
        end
    end

////////////////////////////////////////////////////////////////////////////////
// mepc
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] mepc;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mepc <= '0;
        else begin
            if (raise_exception_i)
                mepc <= pc_exc_i;
            else if (interrupt_ack_i)
                mepc <= pc_irq_i;
            else if (write_enable_i && address_i == MEPC)
                mepc <= wr_data;

            mepc[0] <= 1'b0;
            if (!COMPRESSED)
                mepc[1] <= 1'b0;
        end
    end

    assign mepc_o = mepc;

////////////////////////////////////////////////////////////////////////////////
// mcause
////////////////////////////////////////////////////////////////////////////////

    logic mcause_interrupt;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mcause_interrupt <= 1'b0;
        else begin
            if (raise_exception_i)
                mcause_interrupt <= 1'b0;
            else if (interrupt_ack_i)
                mcause_interrupt <= 1'b1;
            else if (write_enable_i && address_i == MCAUSE)
                mcause_interrupt <= wr_data[31];
        end
    end

    logic [30:0] mcause_exception_code;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mcause_exception_code <= '0;
        else begin
            if (raise_exception_i)
                mcause_exception_code <= {26'b0, exception_code_i};
            else if (interrupt_ack_i)
                mcause_exception_code <= {26'b0, irq_code};
            else if (write_enable_i && address_i == MCAUSE)
                mcause_exception_code <= wr_data[30:0];
        end
    end

    logic [31:0] mcause;
    assign mcause = {
        mcause_interrupt,
        mcause_exception_code
    };

////////////////////////////////////////////////////////////////////////////////
// mtval
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] mtval;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            mtval <= '0;
        else begin
            if (raise_exception_i) begin
                unique case (exception_code_i)
                    LOAD_PAGE_FAULT,
                    STORE_AMO_PAGE_FAULT,
                    LOAD_ADDRESS_MISALIGNED,
                    STORE_AMO_ADDRESS_MISALIGNED:   mtval <= mem_address_exec_i;
                    STORE_AMO_ACCESS_FAULT,
                    LOAD_ACCESS_FAULT:              mtval <= mem_address_i;
                    INSTRUCTION_ADDRESS_MISALIGNED: mtval <= jump_target_i;
                    BREAKPOINT,
                    INSTRUCTION_PAGE_FAULT:         mtval <= pc_i;
                    INSTRUCTION_ACCESS_FAULT:       mtval <= pc_i + (ctrl_i.exc_inst_fault_upper ? 32'd2 : 32'd0);
                    ILLEGAL_INSTRUCTION:            mtval <= instruction_i;
                    default:                        mtval <= '0;
                endcase
            end
            else if (interrupt_ack_i)
                mtval <= '0;
            else if (write_enable_i && address_i == MTVAL)
                mtval <= wr_data;
        end
    end

////////////////////////////////////////////////////////////////////////////////
// menvcfg
////////////////////////////////////////////////////////////////////////////////

    logic [63:0] menvcfg;
    assign menvcfg = {
         1'b0, // STCE
         1'b0, // PBMTE
         1'b0, // ADUE
         1'b0, // CDE
        26'b0, // WPRI
         2'b0, // PMM
        24'b0, // WPRI
         1'b0, // CBZE
         1'b0, // CBCFE
         2'b0, // CBIE
         3'b0, // WPRI
         1'b0  // FIOM
    };

////////////////////////////////////////////////////////////////////////////////
// Xosvm Extension
////////////////////////////////////////////////////////////////////////////////

    logic [31:0] mvmio;
    logic [31:0] mvmis;
    logic [31:0] mvmim;
    logic [31:0] mvmdo;
    logic [31:0] mvmds;
    logic [31:0] mvmdm;

    logic mvmctl_en;

    logic [31:0] mvmctl;
    assign mvmctl = {
        31'b0,
        mvmctl_en
    };
    
    if (XOSVMEnable) begin : gen_xosvm_on

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmio <= '0;
            else begin
                if (write_enable_i && address_i == MVMIO)
                    mvmio <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmis <= '0;
            else begin
                if (write_enable_i && address_i == MVMIS)
                    mvmis <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmim <= '0;
            else begin
                if (write_enable_i && address_i == MVMIM)
                    mvmim <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmdo <= '0;
            else begin
                if (write_enable_i && address_i == MVMDO)
                    mvmdo <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmds <= '0;
            else begin
                if (write_enable_i && address_i == MVMDS)
                    mvmds <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmdm <= '0;
            else begin
                if (write_enable_i && address_i == MVMDM)
                    mvmdm <= wr_data;
            end
        end

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                mvmctl_en <= 1'b0;
            else begin
                if (write_enable_i && address_i == MVMCTL)
                    mvmctl_en <= wr_data[0];
            end
        end

    end
    else begin : gen_xosvm_off
        assign mvmio     = '0;
        assign mvmis     = '0;
        assign mvmim     = '0;
        assign mvmdo     = '0;
        assign mvmds     = '0;
        assign mvmdm     = '0;
        assign mvmctl_en = 1'b0;
    end

    assign mvmctl_o = mvmctl_en;
    assign mvmdo_o  = mvmdo;
    assign mvmds_o  = mvmds;
    assign mvmdm_o  = mvmdm;
    assign mvmio_o  = mvmio;
    assign mvmis_o  = mvmis;
    assign mvmim_o  = mvmim;

////////////////////////////////////////////////////////////////////////////////
// Privilege control
////////////////////////////////////////////////////////////////////////////////

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            privilege <= privilegeLevel_e'(2'b11);
        else if(sys_reset)
            privilege <= privilegeLevel_e'(2'b11);
        else begin
            if (machine_return_i) 
                privilege <= privilegeLevel_e'(mstatus_mpp);
            else if (raise_exception_i || interrupt_ack_i)
                privilege <= privilegeLevel_e'(2'b11);
        end
    end

    assign privilege_o = privilege;

//////////////////////////////////////////////////////////////////////////////
// Read
//////////////////////////////////////////////////////////////////////////////

    logic [31:0] current_val;

    always_comb begin
        unique case(address_i)
            /* Machine-Level CSRs */
            MISA:           current_val = misa;
            MVENDORID:      current_val = '0;
            MARCHID:        current_val = '0;
            MIMPID:         current_val = '0;
            MHARTID:        current_val = '0;
            MSTATUS:        current_val = mstatus;
            MTVEC:          current_val = mtvec;
            MIP:            current_val = mip;
            MIE:            current_val = mie;
            MCOUNTEREN:     current_val = mcounteren;
            MCOUNTINHIBIT:  current_val = mcountinhibit;
            MCYCLE:         current_val = mcycle[31:0];
            MCYCLEH:        current_val = mcycle[63:32];
            MINSTRET:       current_val = minstret[31:0];
            MINSTRETH:      current_val = minstret[63:32];
            MHPMCOUNTER3:   current_val = mhpmcounter[ 3][31: 0];
            MHPMCOUNTER4:   current_val = mhpmcounter[ 4][31: 0];
            MHPMCOUNTER5:   current_val = mhpmcounter[ 5][31: 0];
            MHPMCOUNTER6:   current_val = mhpmcounter[ 6][31: 0];
            MHPMCOUNTER7:   current_val = mhpmcounter[ 7][31: 0];
            MHPMCOUNTER8:   current_val = mhpmcounter[ 8][31: 0];
            MHPMCOUNTER9:   current_val = mhpmcounter[ 9][31: 0];
            MHPMCOUNTER10:  current_val = mhpmcounter[10][31: 0];
            MHPMCOUNTER11:  current_val = mhpmcounter[11][31: 0];
            MHPMCOUNTER12:  current_val = mhpmcounter[12][31: 0];
            MHPMCOUNTER13:  current_val = mhpmcounter[13][31: 0];
            MHPMCOUNTER14:  current_val = mhpmcounter[14][31: 0];
            MHPMCOUNTER15:  current_val = mhpmcounter[15][31: 0];
            MHPMCOUNTER16:  current_val = mhpmcounter[16][31: 0];
            MHPMCOUNTER17:  current_val = mhpmcounter[17][31: 0];
            MHPMCOUNTER18:  current_val = mhpmcounter[18][31: 0];
            MHPMCOUNTER19:  current_val = mhpmcounter[19][31: 0];
            MHPMCOUNTER20:  current_val = mhpmcounter[20][31: 0];
            MHPMCOUNTER21:  current_val = mhpmcounter[21][31: 0];
            MHPMCOUNTER22:  current_val = mhpmcounter[22][31: 0];
            MHPMCOUNTER23:  current_val = mhpmcounter[23][31: 0];
            MHPMCOUNTER24:  current_val = mhpmcounter[24][31: 0];
            MHPMCOUNTER25:  current_val = mhpmcounter[25][31: 0];
            MHPMCOUNTER26:  current_val = mhpmcounter[26][31: 0];
            MHPMCOUNTER27:  current_val = mhpmcounter[27][31: 0];
            MHPMCOUNTER28:  current_val = mhpmcounter[28][31: 0];
            MHPMCOUNTER29:  current_val = mhpmcounter[29][31: 0];
            MHPMCOUNTER30:  current_val = mhpmcounter[30][31: 0];
            MHPMCOUNTER31:  current_val = mhpmcounter[31][31: 0];
            MHPMCOUNTER3H:  current_val = mhpmcounter[ 3][63:32];
            MHPMCOUNTER4H:  current_val = mhpmcounter[ 4][63:32];
            MHPMCOUNTER5H:  current_val = mhpmcounter[ 5][63:32];
            MHPMCOUNTER6H:  current_val = mhpmcounter[ 6][63:32];
            MHPMCOUNTER7H:  current_val = mhpmcounter[ 7][63:32];
            MHPMCOUNTER8H:  current_val = mhpmcounter[ 8][63:32];
            MHPMCOUNTER9H:  current_val = mhpmcounter[ 9][63:32];
            MHPMCOUNTER10H: current_val = mhpmcounter[10][63:32];
            MHPMCOUNTER11H: current_val = mhpmcounter[11][63:32];
            MHPMCOUNTER12H: current_val = mhpmcounter[12][63:32];
            MHPMCOUNTER13H: current_val = mhpmcounter[13][63:32];
            MHPMCOUNTER14H: current_val = mhpmcounter[14][63:32];
            MHPMCOUNTER15H: current_val = mhpmcounter[15][63:32];
            MHPMCOUNTER16H: current_val = mhpmcounter[16][63:32];
            MHPMCOUNTER17H: current_val = mhpmcounter[17][63:32];
            MHPMCOUNTER18H: current_val = mhpmcounter[18][63:32];
            MHPMCOUNTER19H: current_val = mhpmcounter[19][63:32];
            MHPMCOUNTER20H: current_val = mhpmcounter[20][63:32];
            MHPMCOUNTER21H: current_val = mhpmcounter[21][63:32];
            MHPMCOUNTER22H: current_val = mhpmcounter[22][63:32];
            MHPMCOUNTER23H: current_val = mhpmcounter[23][63:32];
            MHPMCOUNTER24H: current_val = mhpmcounter[24][63:32];
            MHPMCOUNTER25H: current_val = mhpmcounter[25][63:32];
            MHPMCOUNTER26H: current_val = mhpmcounter[26][63:32];
            MHPMCOUNTER27H: current_val = mhpmcounter[27][63:32];
            MHPMCOUNTER28H: current_val = mhpmcounter[28][63:32];
            MHPMCOUNTER29H: current_val = mhpmcounter[29][63:32];
            MHPMCOUNTER30H: current_val = mhpmcounter[30][63:32];
            MHPMCOUNTER31H: current_val = mhpmcounter[31][63:32];
            MHPMEVENT3:     current_val = mhpmevent  [ 3][31: 0];
            MHPMEVENT4:     current_val = mhpmevent  [ 4][31: 0];
            MHPMEVENT5:     current_val = mhpmevent  [ 5][31: 0];
            MHPMEVENT6:     current_val = mhpmevent  [ 6][31: 0];
            MHPMEVENT7:     current_val = mhpmevent  [ 7][31: 0];
            MHPMEVENT8:     current_val = mhpmevent  [ 8][31: 0];
            MHPMEVENT9:     current_val = mhpmevent  [ 9][31: 0];
            MHPMEVENT10:    current_val = mhpmevent  [10][31: 0];
            MHPMEVENT11:    current_val = mhpmevent  [11][31: 0];
            MHPMEVENT12:    current_val = mhpmevent  [12][31: 0];
            MHPMEVENT13:    current_val = mhpmevent  [13][31: 0];
            MHPMEVENT14:    current_val = mhpmevent  [14][31: 0];
            MHPMEVENT15:    current_val = mhpmevent  [15][31: 0];
            MHPMEVENT16:    current_val = mhpmevent  [16][31: 0];
            MHPMEVENT17:    current_val = mhpmevent  [17][31: 0];
            MHPMEVENT18:    current_val = mhpmevent  [18][31: 0];
            MHPMEVENT19:    current_val = mhpmevent  [19][31: 0];
            MHPMEVENT20:    current_val = mhpmevent  [20][31: 0];
            MHPMEVENT21:    current_val = mhpmevent  [21][31: 0];
            MHPMEVENT22:    current_val = mhpmevent  [22][31: 0];
            MHPMEVENT23:    current_val = mhpmevent  [23][31: 0];
            MHPMEVENT24:    current_val = mhpmevent  [24][31: 0];
            MHPMEVENT25:    current_val = mhpmevent  [25][31: 0];
            MHPMEVENT26:    current_val = mhpmevent  [26][31: 0];
            MHPMEVENT27:    current_val = mhpmevent  [27][31: 0];
            MHPMEVENT28:    current_val = mhpmevent  [28][31: 0];
            MHPMEVENT29:    current_val = mhpmevent  [29][31: 0];
            MHPMEVENT30:    current_val = mhpmevent  [30][31: 0];
            MHPMEVENT31:    current_val = mhpmevent  [31][31: 0];
            MHPMEVENT3H:    current_val = mhpmevent  [ 3][63:32];
            MHPMEVENT4H:    current_val = mhpmevent  [ 4][63:32];
            MHPMEVENT5H:    current_val = mhpmevent  [ 5][63:32];
            MHPMEVENT6H:    current_val = mhpmevent  [ 6][63:32];
            MHPMEVENT7H:    current_val = mhpmevent  [ 7][63:32];
            MHPMEVENT8H:    current_val = mhpmevent  [ 8][63:32];
            MHPMEVENT9H:    current_val = mhpmevent  [ 9][63:32];
            MHPMEVENT10H:   current_val = mhpmevent  [10][63:32];
            MHPMEVENT11H:   current_val = mhpmevent  [11][63:32];
            MHPMEVENT12H:   current_val = mhpmevent  [12][63:32];
            MHPMEVENT13H:   current_val = mhpmevent  [13][63:32];
            MHPMEVENT14H:   current_val = mhpmevent  [14][63:32];
            MHPMEVENT15H:   current_val = mhpmevent  [15][63:32];
            MHPMEVENT16H:   current_val = mhpmevent  [16][63:32];
            MHPMEVENT17H:   current_val = mhpmevent  [17][63:32];
            MHPMEVENT18H:   current_val = mhpmevent  [18][63:32];
            MHPMEVENT19H:   current_val = mhpmevent  [19][63:32];
            MHPMEVENT20H:   current_val = mhpmevent  [20][63:32];
            MHPMEVENT21H:   current_val = mhpmevent  [21][63:32];
            MHPMEVENT22H:   current_val = mhpmevent  [22][63:32];
            MHPMEVENT23H:   current_val = mhpmevent  [23][63:32];
            MHPMEVENT24H:   current_val = mhpmevent  [24][63:32];
            MHPMEVENT25H:   current_val = mhpmevent  [25][63:32];
            MHPMEVENT26H:   current_val = mhpmevent  [26][63:32];
            MHPMEVENT27H:   current_val = mhpmevent  [27][63:32];
            MHPMEVENT28H:   current_val = mhpmevent  [28][63:32];
            MHPMEVENT29H:   current_val = mhpmevent  [29][63:32];
            MHPMEVENT30H:   current_val = mhpmevent  [30][63:32];
            MHPMEVENT31H:   current_val = mhpmevent  [31][63:32];
            MSCRATCH:       current_val = mscratch;
            MEPC:           current_val = mepc;
            MCAUSE:         current_val = mcause;
            MTVAL:          current_val = mtval;
            MCONFIGPTR:     current_val = '0;
            MENVCFG:        current_val = menvcfg[31:0];
            MENVCFGH:       current_val = menvcfg[63:32];

            /* V CSRs */
            VSTART:         current_val = 32'(vstart);
            VXSAT:          current_val = {31'b0, vxsat_read};
            VXRM:           current_val = {30'b0, vxrm};
            VCSR:           current_val = {29'b0, vxrm, vxsat_read};
            VLENBYTES:      current_val = VEnable ? VLEN/8 : '0;
            VTYPE:          current_val = vtype_i;
            VL:             current_val = vl_csr_i;
            
            /* Zicntr */
            CYCLE:          current_val = mcycle[31:0];
            TIME:           current_val = mtime_i[31:0];
            INSTRET:        current_val = minstret[31:0];
            CYCLEH:         current_val = mcycle[63:32];
            TIMEH:          current_val = mtime_i[63:32];
            INSTRETH:       current_val = minstret[63:32];

            /* Zihpm */
            HPMCOUNTER3:   current_val = mhpmcounter[ 3][31: 0];
            HPMCOUNTER4:   current_val = mhpmcounter[ 4][31: 0];
            HPMCOUNTER5:   current_val = mhpmcounter[ 5][31: 0];
            HPMCOUNTER6:   current_val = mhpmcounter[ 6][31: 0];
            HPMCOUNTER7:   current_val = mhpmcounter[ 7][31: 0];
            HPMCOUNTER8:   current_val = mhpmcounter[ 8][31: 0];
            HPMCOUNTER9:   current_val = mhpmcounter[ 9][31: 0];
            HPMCOUNTER10:  current_val = mhpmcounter[10][31: 0];
            HPMCOUNTER11:  current_val = mhpmcounter[11][31: 0];
            HPMCOUNTER12:  current_val = mhpmcounter[12][31: 0];
            HPMCOUNTER13:  current_val = mhpmcounter[13][31: 0];
            HPMCOUNTER14:  current_val = mhpmcounter[14][31: 0];
            HPMCOUNTER15:  current_val = mhpmcounter[15][31: 0];
            HPMCOUNTER16:  current_val = mhpmcounter[16][31: 0];
            HPMCOUNTER17:  current_val = mhpmcounter[17][31: 0];
            HPMCOUNTER18:  current_val = mhpmcounter[18][31: 0];
            HPMCOUNTER19:  current_val = mhpmcounter[19][31: 0];
            HPMCOUNTER20:  current_val = mhpmcounter[20][31: 0];
            HPMCOUNTER21:  current_val = mhpmcounter[21][31: 0];
            HPMCOUNTER22:  current_val = mhpmcounter[22][31: 0];
            HPMCOUNTER23:  current_val = mhpmcounter[23][31: 0];
            HPMCOUNTER24:  current_val = mhpmcounter[24][31: 0];
            HPMCOUNTER25:  current_val = mhpmcounter[25][31: 0];
            HPMCOUNTER26:  current_val = mhpmcounter[26][31: 0];
            HPMCOUNTER27:  current_val = mhpmcounter[27][31: 0];
            HPMCOUNTER28:  current_val = mhpmcounter[28][31: 0];
            HPMCOUNTER29:  current_val = mhpmcounter[29][31: 0];
            HPMCOUNTER30:  current_val = mhpmcounter[30][31: 0];
            HPMCOUNTER31:  current_val = mhpmcounter[31][31: 0];
            HPMCOUNTER3H:  current_val = mhpmcounter[ 3][63:32];
            HPMCOUNTER4H:  current_val = mhpmcounter[ 4][63:32];
            HPMCOUNTER5H:  current_val = mhpmcounter[ 5][63:32];
            HPMCOUNTER6H:  current_val = mhpmcounter[ 6][63:32];
            HPMCOUNTER7H:  current_val = mhpmcounter[ 7][63:32];
            HPMCOUNTER8H:  current_val = mhpmcounter[ 8][63:32];
            HPMCOUNTER9H:  current_val = mhpmcounter[ 9][63:32];
            HPMCOUNTER10H: current_val = mhpmcounter[10][63:32];
            HPMCOUNTER11H: current_val = mhpmcounter[11][63:32];
            HPMCOUNTER12H: current_val = mhpmcounter[12][63:32];
            HPMCOUNTER13H: current_val = mhpmcounter[13][63:32];
            HPMCOUNTER14H: current_val = mhpmcounter[14][63:32];
            HPMCOUNTER15H: current_val = mhpmcounter[15][63:32];
            HPMCOUNTER16H: current_val = mhpmcounter[16][63:32];
            HPMCOUNTER17H: current_val = mhpmcounter[17][63:32];
            HPMCOUNTER18H: current_val = mhpmcounter[18][63:32];
            HPMCOUNTER19H: current_val = mhpmcounter[19][63:32];
            HPMCOUNTER20H: current_val = mhpmcounter[20][63:32];
            HPMCOUNTER21H: current_val = mhpmcounter[21][63:32];
            HPMCOUNTER22H: current_val = mhpmcounter[22][63:32];
            HPMCOUNTER23H: current_val = mhpmcounter[23][63:32];
            HPMCOUNTER24H: current_val = mhpmcounter[24][63:32];
            HPMCOUNTER25H: current_val = mhpmcounter[25][63:32];
            HPMCOUNTER26H: current_val = mhpmcounter[26][63:32];
            HPMCOUNTER27H: current_val = mhpmcounter[27][63:32];
            HPMCOUNTER28H: current_val = mhpmcounter[28][63:32];
            HPMCOUNTER29H: current_val = mhpmcounter[29][63:32];
            HPMCOUNTER30H: current_val = mhpmcounter[30][63:32];
            HPMCOUNTER31H: current_val = mhpmcounter[31][63:32];

            /* Xosvm */
            MVMCTL:         current_val = mvmctl;
            MVMDO:          current_val = mvmdo;
            MVMDS:          current_val = mvmds;
            MVMDM:          current_val = mvmdm;
            MVMIO:          current_val = mvmio;
            MVMIS:          current_val = mvmis;
            MVMIM:          current_val = mvmim;

            default:        current_val = '0;
        endcase
    end

    assign data_o = read_enable_i ? current_val : '0;

////////////////////////////////////////////////////////////////////////////////
// Operations
////////////////////////////////////////////////////////////////////////////////

    always_comb begin
        case (operation_i)
            SET:     wr_data = (current_val |  data_i);
            CLEAR:   wr_data = (current_val & ~data_i);
            default: wr_data = data_i; // WRITE
        endcase
    end

////////////////////////////////////////////////////////////////////////////////
// Interrupt Control
////////////////////////////////////////////////////////////////////////////////

    always_ff @(posedge clk or negedge reset_n) begin
        if(!reset_n)
            interrupt_pending_o <= 1'b0;
        else if (sys_reset)
            interrupt_pending_o <= 1'b0;
        else begin
            if (!interrupt_ack_i && mstatus_mie && ((mie & mip) != '0))
                interrupt_pending_o <= 1;
            else
                interrupt_pending_o <= 0;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if(!reset_n) 
            irq_code <= NO_INT;
        else begin
            if (!interrupt_ack_i && mstatus_mie && ((mie & mip) != '0)) begin
                if (mie_meie && mip_meip)
                    irq_code <= M_EXT_INT;
                else if (mie_msie && mip_msip)
                    irq_code <= M_SW_INT;
                else if (mie_mtie && mip_mtip)
                    irq_code <= M_TIM_INT;
            end
        end
    end

endmodule
