/* Minimal Cortex-M3 startup: vector table + C runtime init */
#include <stdint.h>

extern uint32_t _estack, _sidata, _sdata, _edata, _sbss, _ebss;
int main(void);
void SysTick_Handler(void);

void Reset_Handler(void)
{
    uint32_t *src = &_sidata, *dst = &_sdata;
    while (dst < &_edata) *dst++ = *src++;           /* copy .data FLASH -> SRAM */
    for (dst = &_sbss; dst < &_ebss; ) *dst++ = 0;   /* zero .bss */
    main();
    for (;;) ;
}

void Default_Handler(void) { for (;;) ; }
void NMI_Handler(void)       __attribute__((weak, alias("Default_Handler")));
void HardFault_Handler(void) __attribute__((weak, alias("Default_Handler")));

/* Core vectors only; add device IRQs (UART, timers...) after index 15. */
__attribute__((section(".isr_vector"), used))
const void *const vector_table[16] = {
    &_estack,              /* 0  initial SP   */
    Reset_Handler,         /* 1  reset        */
    NMI_Handler,           /* 2               */
    HardFault_Handler,     /* 3               */
    0, 0, 0, 0, 0, 0, 0,   /* 4-10 MemManage/BusFault/UsageFault/reserved */
    0,                     /* 11 SVCall       */
    0, 0,                  /* 12-13           */
    0,                     /* 14 PendSV       */
    SysTick_Handler,       /* 15 SysTick      */
};
