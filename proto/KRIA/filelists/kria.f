# KR260 synthesis entry point.
-f ../../../rtl/rtl.f
-f ../../common/rtl/fpga_common.f

# The AES FPGA S-box is required by aes_unit when Environment=FPGA.
../../../rtl/aes/riscv_crypto_aes_sbox.sv

../RS5_FPGA_Platform_KRIA_Core.sv
../RS5_FPGA_Platform_KRIA.sv
