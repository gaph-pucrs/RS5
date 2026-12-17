ENTRY(_start)

MEMORY {
    OCM (rwx) : ORIGIN = 0xFFFC0000, LENGTH = 256K
}

SECTIONS {
    .text : { KEEP(*(.text.boot)) *(.text*) } > OCM
    .rodata : { *(.rodata*) } > OCM
    .data : { *(.data*) } > OCM
    .bss (NOLOAD) : { *(.bss*) *(COMMON) } > OCM
    .stack (NOLOAD) : {
        . = ALIGN(16);
        . += 4096;
        __stack_top = .;
    } > OCM
}
