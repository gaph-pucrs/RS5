.equ PLIC_IE,       0x30002000
.equ PLIC_CLAIM,    0x30200004
.equ UART_IRQ,      2

.section .text.init
.global _entry
_entry:

    la t0, MEI_handler
    csrw mtvec, t0

    li t3, (1 << UART_IRQ)     # Habilita somente a recepção da UART no PLIC
    li t4, PLIC_IE
    sw t3, 0(t4)

    li t2, 0x800               # MEIE
    csrs mie, t2
    csrsi mstatus, 8           # MIE
loop:
    j loop

.align 4
MEI_handler:
    li t0, PLIC_CLAIM
    lw t3, 0(t0)               # ID capturado pelo PLIC ao entrar na interrupção
    li t1, 0x80005000
    lw t2, 0(t1)               # Lê o byte recebido
    sw t3, 0(t0)               # Confirma a interrupção para liberar o próximo byte
    li t1, 0x80001000
    sw t2, 0(t1)               # Eco pela UART do RS5
    mret
