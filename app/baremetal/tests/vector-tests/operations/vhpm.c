// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// The vector HPM counters of RS5, one vector instruction at a time:
// mhpmcounter25 counts the adder (add/sub, widening, carry, saturating and
// averaging), mhpmcounter26 the multiplier (multiply, multiply-add,
// widening, vsmul), mhpmcounter27 the divider and mhpmcounter28 the other
// vector instructions; loads and stores go to mhpmcounter29. The counters
// are RS5's, so the cases do not run on Sail.

#include "vector_macros.h"

// The increments of mhpmcounter25 to 28 across insn
#define COUNT(insn, d)                                                    \
  do {                                                                    \
    unsigned long b0, b1, b2, b3, a0, a1, a2, a3;                         \
    asm volatile("csrr %0, 0xb19\n"                                       \
                 "csrr %1, 0xb1a\n"                                       \
                 "csrr %2, 0xb1b\n"                                       \
                 "csrr %3, 0xb1c\n" insn "\n"                             \
                 "csrr %4, 0xb19\n"                                       \
                 "csrr %5, 0xb1a\n"                                       \
                 "csrr %6, 0xb1b\n"                                       \
                 "csrr %7, 0xb1c\n"                                       \
                 : "=&r"(b0), "=&r"(b1), "=&r"(b2), "=&r"(b3), "=&r"(a0), \
                   "=&r"(a1), "=&r"(a2), "=&r"(a3)                        \
                 : "r"(IN8)                                               \
                 : "memory");                                             \
    d[0] = a0 - b0;                                                       \
    d[1] = a1 - b1;                                                       \
    d[2] = a2 - b2;                                                       \
    d[3] = a3 - b3;                                                       \
  } while (0)

#define CHECK_COUNTS(casenum, insn, e25, e26, e27, e28)                   \
  do {                                                                    \
    unsigned long d[4];                                                   \
    COUNT(insn, d);                                                       \
    printf("Checking the counters of the test case %d...\n", casenum);    \
    if (d[0] != (e25) || d[1] != (e26) || d[2] != (e27) ||                \
        d[3] != (e28)) {                                                  \
      printf("FAILED. Got %lu %lu %lu %lu, expected %d %d %d %d.\n",      \
             d[0], d[1], d[2], d[3], e25, e26, e27, e28);                 \
      num_failed++;                                                       \
    } else {                                                              \
      printf("PASSED.\n");                                                \
    }                                                                     \
  } while (0)

static volatile uint8_t IN8[16] __attribute__((aligned(16))) = {
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16};

// The adder
void TEST_CASE1(void) {
  VSET(4, e8, m1);
  CHECK_COUNTS(1, "vadd.vv v3, v1, v2", 1, 0, 0, 0);
  CHECK_COUNTS(2, "vwadd.vv v4, v1, v2", 1, 0, 0, 0);
  CHECK_COUNTS(3, "vadc.vvm v3, v1, v2, v0", 1, 0, 0, 0);
  CHECK_COUNTS(4, "vmsbc.vv v3, v1, v2", 1, 0, 0, 0);
  CHECK_COUNTS(5, "vsadd.vv v3, v1, v2", 1, 0, 0, 0);
  CHECK_COUNTS(6, "vaaddu.vv v3, v1, v2", 1, 0, 0, 0);
}

// The multiplier
void TEST_CASE2(void) {
  VSET(4, e8, m1);
  CHECK_COUNTS(7, "vmul.vv v3, v1, v2", 0, 1, 0, 0);
  CHECK_COUNTS(8, "vwmul.vv v4, v1, v2", 0, 1, 0, 0);
  CHECK_COUNTS(9, "vmacc.vv v3, v1, v2", 0, 1, 0, 0);
  CHECK_COUNTS(10, "vwmacc.vv v4, v1, v2", 0, 1, 0, 0);
  CHECK_COUNTS(11, "vsmul.vv v3, v1, v2", 0, 1, 0, 0);
}

// The divider
void TEST_CASE3(void) {
  VSET(4, e8, m1);
  CHECK_COUNTS(12, "vdivu.vv v3, v1, v2", 0, 0, 1, 0);
  CHECK_COUNTS(13, "vrem.vv v3, v1, v2", 0, 0, 1, 0);
}

// The others, and a load, which none of the four counts
void TEST_CASE4(void) {
  VSET(4, e8, m1);
  CHECK_COUNTS(14, "vand.vv v3, v1, v2", 0, 0, 0, 1);
  CHECK_COUNTS(15, "vssrl.vv v3, v1, v2", 0, 0, 0, 1);
  CHECK_COUNTS(16, "vredsum.vs v3, v1, v2", 0, 0, 0, 1);
  CHECK_COUNTS(17, "vle8.v v3, (%8)", 0, 0, 0, 0);
}

int main(void) {
  INIT_CHECK();
  enable_vec();

  SKIP_ON_SAIL(TEST_CASE1());
  SKIP_ON_SAIL(TEST_CASE2());
  SKIP_ON_SAIL(TEST_CASE3());
  SKIP_ON_SAIL(TEST_CASE4());

  EXIT_CHECK();
}
