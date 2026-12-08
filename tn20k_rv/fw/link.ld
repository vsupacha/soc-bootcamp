/* One 32 KB RAM at 0x0 holds code, data and stack (keep in step with RAM_BYTES in soc_top.v). */
MEMORY { RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 32K }

ENTRY(_start)
SECTIONS
{
    .text : {
        KEEP(*(.text.start))
        *(.text .text.*)
        *(.rodata .rodata.* .srodata .srodata.*)
    } > RAM
    .data : {
        *(.data .data.* .sdata .sdata.*)
    } > RAM
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM
    __stack_top = ORIGIN(RAM) + LENGTH(RAM);
    ASSERT(__bss_end <= __stack_top - 1024, "less than 1 KB left for the stack")
}
