// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Vector loads that take a data access fault, run on RS5 with XOSVM
// (USE_XOSVM = 1): a plain load traps, and a fault-only-first load traps
// only for element 0 and otherwise trims vl to the faulting element. The XOSVM data window lets user mode access WIN[0..63]
// and faults on WIN[64..127]: WIN is aligned to 128, and the data mask
// clears only address bit 6. Each load runs in user mode, entered with
// mret and left with ecall; the other traps go to trap_handler of test.S,
// which counts them and resumes after the instruction.

#include "vector_macros.h"

static volatile uint8_t WIN[128] __attribute__((aligned(128)));

#define LOAD_ACCESS_FAULT 5

// ecall from user mode returns to machine mode after it; any other trap
// goes to trap_handler
asm(".text\n"
    ".align 2\n"
    "xosvm_handler:\n"
    "  csrw mscratch, t0\n"
    "  csrr t0, mcause\n"
    "  addi t0, t0, -8\n"
    "  bnez t0, 1f\n"
    "  csrr t0, mepc\n"
    "  addi t0, t0, 4\n"
    "  csrw mepc, t0\n"
    "  li   t0, 0x1800\n"
    "  csrs mstatus, t0\n"
    "  csrr t0, mscratch\n"
    "  mret\n"
    "1:\n"
    "  csrr t0, mscratch\n"
    "  j    trap_handler\n");

// XOSVM: no translation, every instruction address legal, data addresses
// legal unless bit 6 is set
static void window_on(void) {
  asm volatile("csrw 0x7c0, zero\n"  // mvmdo
               "csrw 0x7c1, zero\n"  // mvmds
               "csrw 0x7c5, %0\n"    // mvmdm
               "csrw 0x7c2, zero\n"  // mvmio
               "csrw 0x7c3, zero\n"  // mvmis
               "csrw 0x7c6, %1\n"    // mvmim
               "li   t0, 1\n"
               "csrw 0x7c4, t0\n"    // mvmctl
               ::"r"(~0x40ul), "r"(~0ul) : "t0");
}

// Runs the load insn in user mode with a0 = addr, and returns vl after it
#define RUN_USER(insn, addr)                                              \
  ({                                                                      \
    unsigned long vl_out;                                                 \
    asm volatile("la   t0, xosvm_handler\n"                               \
                 "csrw mtvec, t0\n"                                       \
                 "la   t0, 1f\n"                                          \
                 "csrw mepc, t0\n"                                        \
                 "li   t0, 0x1800\n"                                      \
                 "csrc mstatus, t0\n"                                     \
                 "mv   a0, %1\n"                                          \
                 "mret\n"                                                 \
                 "1:\n" insn "\n"                                         \
                 "csrr %0, vl\n"                                          \
                 "ecall\n"                                                \
                 "la   t0, trap_handler\n"                                \
                 "csrw mtvec, t0\n"                                       \
                 : "=&r"(vl_out)                                          \
                 : "r"(addr)                                              \
                 : "t0", "a0", "memory");                                 \
    vl_out;                                                               \
  })

// Checks the traps taken since traps_before: none, or one with mcause
#define CHECK_TRAPS(casenum, traps_before, expected, cause)               \
  do {                                                                    \
    printf("Checking traps of the test case %d...\n", casenum);           \
    if (trap_save[1] != (traps_before) + (expected) ||                    \
        ((expected) && trap_save[2] != (cause))) {                        \
      printf("FAILED. traps = %lu, mcause = %lx.\n",                      \
             trap_save[1] - (traps_before), trap_save[2]);                \
      num_failed++;                                                       \
    } else {                                                              \
      printf("PASSED.\n");                                                \
    }                                                                     \
    traps_expected = trap_save[1];                                        \
  } while (0)

#define CHECK_VL(casenum, got, expected)                                  \
  do {                                                                    \
    printf("Checking vl of the test case %d...\n", casenum);              \
    if ((got) != (expected)) {                                            \
      printf("FAILED. vl = %lu, expected %lu.\n", (unsigned long)(got),   \
             (unsigned long)(expected));                                  \
      num_failed++;                                                       \
    } else {                                                              \
      printf("PASSED.\n");                                                \
    }                                                                     \
  } while (0)

// A load inside the window
void TEST_CASE1(void) {
  unsigned long traps = trap_save[1];
  VSET(32, e8, m2);
  unsigned long vl = RUN_USER("vle8.v v8, (a0)", &WIN[0]);
  CHECK_TRAPS(1, traps, 0, 0);
  CHECK_VL(2, vl, 32);
  VSET(4, e8, m2);
  VCMP_U8(3, v8, 0, 1, 2, 3);
}

// A load across the end of the window: the access fault at element 16 traps
void TEST_CASE2(void) {
  unsigned long traps = trap_save[1];
  VSET(32, e8, m2);
  unsigned long vl = RUN_USER("vle8.v v8, (a0)", &WIN[48]);
  CHECK_TRAPS(4, traps, 1, LOAD_ACCESS_FAULT);
  CHECK_VL(5, vl, 32);
}

// Fault-only-first: the fault at element 16 trims vl to 16, whatever the
// bus width, since the load starts aligned to it
void TEST_CASE3(void) {
  unsigned long traps = trap_save[1];
  VSET(32, e8, m2);
  unsigned long vl = RUN_USER("vle8ff.v v8, (a0)", &WIN[48]);
  CHECK_TRAPS(6, traps, 0, 0);
  CHECK_VL(7, vl, 16);
  VCMP_U8(8, v8, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62,
          63);
}

// The first word holds 2 elements: the fault is at element 14
void TEST_CASE4(void) {
  unsigned long traps = trap_save[1];
  VSET(32, e8, m2);
  unsigned long vl = RUN_USER("vle8ff.v v8, (a0)", &WIN[50]);
  CHECK_TRAPS(9, traps, 0, 0);
  CHECK_VL(10, vl, 14);
  VCMP_U8(11, v8, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63);
}

// A fault on element 0 traps and leaves vl
void TEST_CASE5(void) {
  unsigned long traps = trap_save[1];
  VSET(32, e8, m2);
  unsigned long vl = RUN_USER("vle8ff.v v8, (a0)", &WIN[64]);
  CHECK_TRAPS(12, traps, 1, LOAD_ACCESS_FAULT);
  CHECK_VL(13, vl, 32);
}

// No fault: vl stays
void TEST_CASE6(void) {
  unsigned long traps = trap_save[1];
  VSET(32, e8, m2);
  unsigned long vl = RUN_USER("vle8ff.v v8, (a0)", &WIN[0]);
  CHECK_TRAPS(14, traps, 0, 0);
  CHECK_VL(15, vl, 32);
  VSET(4, e8, m2);
  VCMP_U8(16, v8, 0, 1, 2, 3);
}

// 32-bit elements: the fault at WIN[64] is element 12
void TEST_CASE7(void) {
  unsigned long traps = trap_save[1];
  VSET(16, e32, m4);
  unsigned long vl = RUN_USER("vle32ff.v v8, (a0)", &WIN[16]);
  CHECK_TRAPS(17, traps, 0, 0);
  CHECK_VL(18, vl, 12);
  VCMP_U32(19, v8, 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c, 0x23222120,
           0x27262524, 0x2b2a2928, 0x2f2e2d2c, 0x33323130, 0x37363534,
           0x3b3a3938, 0x3f3e3d3c);
}

// Segment, 2 fields: field 0 faults first at segment 8 (WIN[64]), and
// both fields are loaded below it
void TEST_CASE8(void) {
  unsigned long traps = trap_save[1];
  VSET(16, e8, m1);
  unsigned long vl = RUN_USER("vlseg2e8ff.v v8, (a0)", &WIN[48]);
  CHECK_TRAPS(20, traps, 0, 0);
  CHECK_VL(21, vl, 8);
  VCMP_U8(22, v8, 48, 50, 52, 54, 56, 58, 60, 62);
  VCMP_U8(23, v9, 49, 51, 53, 55, 57, 59, 61, 63);
}

int main(void) {
  INIT_CHECK();
  enable_vec();

  for (int i = 0; i < 128; i++)
    WIN[i] = i;
  window_on();

  TEST_CASE1();
  TEST_CASE2();
  TEST_CASE3();
  TEST_CASE4();
  TEST_CASE5();
  TEST_CASE6();
  TEST_CASE7();
  TEST_CASE8();

  EXIT_CHECK();
}
