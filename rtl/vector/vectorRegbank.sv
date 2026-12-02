/*!\file vectorRegbank.sv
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

module vectorRegbank
    import RS5_pkg::*;
#(
    parameter environment_e Environment = ASIC,
    parameter int           VLEN        = 64
) (
    input   logic                clk,
    input   logic                reset_n,

    input   logic [4:0]          vs1_addr_i,
    input   logic [4:0]          vs2_addr_i,

    input   logic [(VLEN/8)-1:0] write_enable_i,
    input   logic [4:0]          write_addr_i,
    input   logic [VLEN-1:0]     write_data_i,

    output  logic [VLEN-1:0]     v0_o,
    output  logic [VLEN-1:0]     vs1_data_o,
    output  logic [VLEN-1:0]     vs2_data_o
);

    localparam int VLENB = VLEN/8;

    if (Environment == FPGA) begin : gen_vector_regbank_fpga
        /* Distributed RAM, one per byte and read port, with v0 also in registers for the mask.
         * DRAM_Vector_RegBank comes from the FPGA flow and is not in this repository */
        logic [VLEN-1:0] v0;

        always_ff @(posedge clk or negedge reset_n) begin
            if (!reset_n) begin
                v0 <= '0;
            end
            else if (write_addr_i == 0) begin
                for (int b = 0; b < VLENB; b++) begin
                    if (write_enable_i[b]) begin
                        v0[(8*b)+:8]  <= write_data_i[(8*b)+:8];
                    end
                end
            end
        end

        assign v0_o = v0;

        for (genvar b = 0; b < VLENB ; b++) begin : gen_vectorRegfile
            DRAM_Vector_RegBank VectorRegBankA (
                .clk        (clk),
                .we         (write_enable_i[b]),
                .a          (write_addr_i),
                .d          (write_data_i[(8*b)+:8]),
                .dpra       (vs1_addr_i),
                .dpo        (vs1_data_o[(8*b)+:8])
            );

            DRAM_Vector_RegBank VectorRegBankB (
                .clk        (clk),
                .we         (write_enable_i[b]),
                .a          (write_addr_i),
                .d          (write_data_i[(8*b)+:8]),
                .dpra       (vs2_addr_i),
                .dpo        (vs2_data_o[(8*b)+:8])
            );
        end
    end
    else begin : gen_vector_regbank_asic
        /* Registers, with v0 also read as the mask */
        logic [31:0][VLEN-1:0] regfile;

        assign vs1_data_o = regfile[vs1_addr_i];
        assign vs2_data_o = regfile[vs2_addr_i];
        assign v0_o       = regfile[0];

        for (genvar r = 0; r < 32 ; r++) begin : gen_vectorRegfile
            always_ff @(posedge clk or negedge reset_n) begin
                if (!reset_n) begin
                    regfile[r] <= '0;
                end
                else if (write_addr_i == r) begin
                    for (int b = 0; b < VLENB; b++) begin
                        if (write_enable_i[b]) begin
                            regfile[r][(8*b)+:8]  <= write_data_i[(8*b)+:8];
                        end
                    end
                end
            end
        end
    end

endmodule
