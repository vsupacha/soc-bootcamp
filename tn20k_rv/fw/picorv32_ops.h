/* PicoRV32 custom IRQ instructions (opcode custom-0 = 0x0B), see the PicoRV32 README.
 * q0..q3 are extra registers that only these instructions can reach.
 *   getq    rd, qs   funct7=0  funct3=4   rd <- qs
 *   setq    qd, rs   funct7=1  funct3=2   qd <- rs
 *   retirq           funct7=2  funct3=0   return from IRQ (pc <- q0, IRQs re-enabled)
 *   maskirq rd, rs   funct7=3  funct3=6   rd <- old mask, mask <- rs (1 = IRQ line masked)
 * Usable from both assembly (.S) and C. */
#ifndef PICORV32_OPS_H
#define PICORV32_OPS_H

#define PICORV32_R(f7, rs1, f3, rd) \
    (((f7) << 25) | ((rs1) << 15) | ((f3) << 12) | ((rd) << 7) | 0x0B)

/* register numbers: a0 = x10, a1 = x11 */
#define GETQ_A0_Q1  .word PICORV32_R(0, 1, 4, 10)
#define GETQ_A1_Q0  .word PICORV32_R(0, 0, 4, 11)
#define RETIRQ      .word PICORV32_R(2, 0, 0, 0)

#ifndef __ASSEMBLER__
#include <stdint.h>
/* Set the IRQ mask (bit n = 1 masks line n); returns the previous mask. */
static inline uint32_t maskirq(uint32_t mask)
{
    register uint32_t a0 __asm__("a0") = mask;
    /* .insn r opcode, funct3, funct7, rd, rs1, rs2 */
    __asm__ volatile (".insn r 0x0B, 6, 3, a0, a0, x0" : "+r"(a0) : : "memory");
    return a0;
}
#endif
#endif
