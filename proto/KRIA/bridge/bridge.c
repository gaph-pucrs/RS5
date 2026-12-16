// KR260, Cortex-A53 #0. The XSA's psu_init.tcl sets the clocks and pin mux.
// Register definitions follow Zynq UltraScale+ UG1087 (UART and GPIO).
#include <stdint.h>

#define UART0 0xFF000000u  // PL through EMIO
#define UART1 0xFF010000u  // J4 through MIO 36/37
#define REG32(address) (*(volatile uint32_t *)(uintptr_t)(address))

#define CR      0x00u
#define MR      0x04u
#define IDR     0x0Cu
#define BAUDGEN 0x18u
#define STATUS  0x2Cu
#define FIFO    0x30u
#define BAUDDIV 0x34u

#define RX_TX_RESET   ((1u << 0) | (1u << 1))
#define RX_TX_ENABLE  ((1u << 2) | (1u << 4))
#define RX_TX_DISABLE ((1u << 3) | (1u << 5))
#define STOP_BREAK    (1u << 8)
#define RX_EMPTY      (1u << 1)
#define TX_FULL       (1u << 4)

static void uart_init(uintptr_t base)
{
    REG32(base + CR) = RX_TX_DISABLE;
    REG32(base + IDR) = 0x1FFFu;
    REG32(base + MR) = 0x20u;  // Normal mode, 8N1, reference clock
    // 100 MHz / (124 * (6 + 1)) is approximately 115200 baud.
    REG32(base + BAUDGEN) = 124;
    REG32(base + BAUDDIV) = 6;
    REG32(base + CR) = RX_TX_DISABLE | RX_TX_RESET;
    while (REG32(base + CR) & RX_TX_RESET) {
    }
    REG32(base + CR) = RX_TX_ENABLE | STOP_BREAK;
}

static void relay(uintptr_t src, uintptr_t dst)
{
    // Check space before popping a byte. Keep servicing the other direction.
    if (!(REG32(src + STATUS) & RX_EMPTY) && !(REG32(dst + STATUS) & TX_FULL))
        REG32(dst + FIFO) = REG32(src + FIFO) & 0xFFu;
}

void bridge_main(void)
{
    uart_init(UART0);
    uart_init(UART1);

    // run_ps.tcl holds pl_resetn0 low during programming. Release only EMIO
    // bit 95 (GPIO bank 5, bit 31) once both UARTs can receive the first byte.
    __asm__ volatile ("dsb sy" ::: "memory");
    REG32(0xFF0A002Cu) = 0x7FFF8000u;

    for (;;) {
        relay(UART0, UART1);
        relay(UART1, UART0);
    }
}
