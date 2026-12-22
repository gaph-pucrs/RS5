// KR260 J4 USB console via the PS, with a second copy on PMOD1 (J2).
module RS5_KRIA_TOP #(
    parameter int CLK_HZ = 200_000_000
) (
    input  logic pmod_uart_rx,
    output wire  pmod_uart_tx
);
    logic pl_clk;
    logic pl_resetn;
    logic uart0_txd;

    kria_ps_wrapper ps_wrapper (
        .pl_clk    (pl_clk),
        .pl_resetn (pl_resetn),
        .uart0_rxd (pmod_uart_tx),
        .uart0_txd (uart0_txd)
    );

    // Both inputs idle high. Send from only one terminal at a time.
    // UART_RX_CTRL synchronizes the resulting signal to pl_clk.
    localparam int BAUD = 115_200;
    RS5_FPGA_Platform_KRIA_Core #(
        .CLKS_PER_BIT_UART((CLK_HZ + BAUD / 2) / BAUD)
    ) rs5 (
        .clk     (pl_clk),
        .reset_n (pl_resetn),
        .UART_RX (pmod_uart_rx & uart0_txd),
        .UART_TX (pmod_uart_tx)
    );
endmodule
