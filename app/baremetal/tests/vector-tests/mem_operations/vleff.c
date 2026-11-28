// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Fault-only-first loads without a fault: they load like vle and leave vl.
// The faults, which trim vl, are tested on RS5 with XOSVM in
// xosvm/vlff_fault.c.

#include "vector_macros.h"

static volatile uint8_t IN8[32] __attribute__((aligned(16))) = {
    0,  1,  2,  3,  4,  5,  6,  7,  8,  9,  10, 11, 12, 13, 14, 15,
    16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31};

static volatile uint16_t IN16[8] __attribute__((aligned(16))) = {
    0x100, 0x101, 0x102, 0x103, 0x104, 0x105, 0x106, 0x107};

static volatile uint32_t IN32[4] __attribute__((aligned(16))) = {
    0x10000, 0x10001, 0x10002, 0x10003};

#define CHECK_VL(casenum, expected)                                       \
  do {                                                                    \
    unsigned long vl_now = current_vl();                                  \
    printf("Checking vl of the test case %d...\n", casenum);              \
    if (vl_now != (expected)) {                                           \
      printf("FAILED. vl = %lu, expected %lu.\n", vl_now,                 \
             (unsigned long)(expected));                                  \
      num_failed++;                                                       \
    } else {                                                              \
      printf("PASSED.\n");                                                \
    }                                                                     \
  } while (0)

void TEST_CASE1(void) {
  VSET(5, e8, m1);
  asm volatile("vle8ff.v v1, (%0)" ::"r"(&IN8[1]));
  CHECK_VL(1, 5);
  VCMP_U8(2, v1, 1, 2, 3, 4, 5);
}

void TEST_CASE2(void) {
  VSET(3, e16, m1);
  asm volatile("vle16ff.v v1, (%0)" ::"r"(IN16));
  CHECK_VL(3, 3);
  VCMP_U16(4, v1, 0x100, 0x101, 0x102);
}

// EEW = 32 with SEW = 8: EMUL = 4
void TEST_CASE3(void) {
  VSET(3, e8, m1);
  asm volatile("vle32ff.v v4, (%0)" ::"r"(IN32));
  CHECK_VL(5, 3);
  VSET(3, e32, m4);
  VCMP_U32(6, v4, 0x10000, 0x10001, 0x10002);
}

// Masked
void TEST_CASE4(void) {
  VSET(4, e8, m1);
  VLOAD_8(v1, 0x77, 0x77, 0x77, 0x77);
  VLOAD_8(v0, 0x09);
  asm volatile("vle8ff.v v1, (%0), v0.t" ::"r"(IN8));
  CHECK_VL(7, 4);
  VCMP_U8(8, v1, 0, 0x77, 0x77, 3);
}

// Segment, 2 fields
void TEST_CASE5(void) {
  VSET(4, e8, m1);
  asm volatile("vlseg2e8ff.v v2, (%0)" ::"r"(IN8));
  CHECK_VL(9, 4);
  VCMP_U8(10, v2, 0, 2, 4, 6);
  VCMP_U8(11, v3, 1, 3, 5, 7);
}

// LMUL = 2, over two registers at VLEN = 128
void TEST_CASE6(void) {
  VSET(20, e8, m2);
  asm volatile("vle8ff.v v4, (%0)" ::"r"(IN8));
  CHECK_VL(12, 20);
  VCMP_U8(13, v4, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17,
          18, 19);
}

int main(void) {
  INIT_CHECK();
  enable_vec();

  TEST_CASE1();
  TEST_CASE2();
  TEST_CASE3();
  TEST_CASE4();
  TEST_CASE5();
  TEST_CASE6();

  EXIT_CHECK();
}
