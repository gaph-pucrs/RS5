// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Unit-stride and strided loads and stores with EEW != SEW: the data has
// the EEW of the instruction and EMUL = (EEW/SEW)*LMUL, from 1/4 to 8.
// Loads with a fractional EMUL, with an EMUL of several registers (crossing
// registers at VLEN = 128), masked and strided; stores with the same
// shapes. The results are read back with SEW = EEW, independent of VLEN.

#include "vector_macros.h"

static volatile uint8_t IN8[16] __attribute__((aligned(16))) = {
    0xe0, 0xd3, 0x40, 0xd1, 0x84, 0x48, 0x89, 0x88,
    0x88, 0xae, 0x08, 0x91, 0x02, 0x59, 0x11, 0x89};

static volatile uint16_t IN16[16] __attribute__((aligned(16))) = {
    0x05e0, 0xbbd3, 0x3840, 0x8cd1, 0x9384, 0x7548, 0x3489, 0x9388,
    0x8188, 0x11ae, 0x5808, 0x4891, 0x4902, 0x8759, 0x1111, 0x1989};

static volatile uint32_t IN32[16] __attribute__((aligned(16))) = {
    0x9fe41920, 0xf9aa71f0, 0xa11a9384, 0x99991348, 0x9fa831c7, 0x38197598,
    0x18931795, 0x81937598, 0x18747547, 0x3eeeeeee, 0x90139301, 0xab8b9148,
    0x90318509, 0x31897598, 0x83195999, 0x89139848};

// vle8 with SEW = 32: EMUL = 1/4
void TEST_CASE1(void) {
  VSET(4, e32, m1);
  asm volatile("vle8.v v1, (%0)" ::"r"(IN8));
  VSET(4, e8, m1);
  VCMP_U8(1, v1, 0xe0, 0xd3, 0x40, 0xd1);
}

// vle32 with SEW = 8: EMUL = 4, 6 elements over two registers at VLEN = 128
void TEST_CASE2(void) {
  VSET(6, e8, m1);
  asm volatile("vle32.v v4, (%0)" ::"r"(IN32));
  VSET(6, e32, m2);
  VCMP_U32(2, v4, 0x9fe41920, 0xf9aa71f0, 0xa11a9384, 0x99991348, 0x9fa831c7,
           0x38197598);
}

// Masked vle16 with SEW = 8: EMUL = 2, the mask bit of element i is v0[i]
void TEST_CASE3(void) {
  VSET(8, e16, m1);
  VCLEAR(v8);
  VSET(8, e8, m1);
  VLOAD_8(v0, 0x55);
  asm volatile("vle16.v v8, (%0), v0.t" ::"r"(IN16));
  VSET(8, e16, m1);
  VCMP_U16(3, v8, 0x05e0, 0, 0x3840, 0, 0x9384, 0, 0x3489, 0);
}

// vlse16 with SEW = 8: EMUL = 2
void TEST_CASE4(void) {
  VSET(4, e8, m1);
  uint32_t stride = 6;
  asm volatile("vlse16.v v2, (%0), %1" ::"r"(IN16), "r"(stride));
  VSET(4, e16, m1);
  VCMP_U16(4, v2, 0x05e0, 0x8cd1, 0x3489, 0x11ae);
}

// vse8 with SEW = 32: EMUL = 1/4
void TEST_CASE5(void) {
  volatile uint8_t OUT8[8] = {0};
  VSET(4, e32, m1);
  VLOAD_8(v1, 0x9f, 0xe4, 0x19, 0x20);
  asm volatile("vse8.v v1, (%0)" ::"r"(OUT8));
  VSET(8, e8, m1);
  VVCMP_U8(5, OUT8, 0x9f, 0xe4, 0x19, 0x20, 0, 0, 0, 0);
}

// vse32 with SEW = 8: EMUL = 4, 6 elements over two registers at VLEN = 128
void TEST_CASE6(void) {
  volatile uint32_t OUT32[8] = {0};
  VSET(6, e8, m1);
  VLOAD_32(v4, 0x9fe41920, 0xf9aa71f0, 0xa11a9384, 0x99991348, 0x9fa831c7,
           0x38197598);
  asm volatile("vse32.v v4, (%0)" ::"r"(OUT32));
  VSET(8, e32, m2);
  VVCMP_U32(6, OUT32, 0x9fe41920, 0xf9aa71f0, 0xa11a9384, 0x99991348,
            0x9fa831c7, 0x38197598, 0, 0);
}

// vsse8 with SEW = 16: EMUL = 1/2
void TEST_CASE7(void) {
  volatile uint8_t OUT8[12] = {0};
  uint32_t stride = 3;
  VSET(4, e16, m1);
  VLOAD_8(v1, 0x9f, 0xe4, 0x19, 0x20);
  asm volatile("vsse8.v v1, (%0), %1" ::"r"(OUT8), "r"(stride));
  VSET(12, e8, m1);
  VVCMP_U8(7, OUT8, 0x9f, 0, 0, 0xe4, 0, 0, 0x19, 0, 0, 0x20, 0, 0);
}

// Masked vse16 with SEW = 8: EMUL = 2
void TEST_CASE8(void) {
  volatile uint16_t OUT16[4] = {0};
  VSET(4, e8, m1);
  VLOAD_8(v0, 0x05);
  VLOAD_16(v2, 0x9f11, 0xe478, 0x1549, 0x3240);
  asm volatile("vse16.v v2, (%0), v0.t" ::"r"(OUT16));
  VSET(4, e16, m1);
  VVCMP_U16(8, OUT16, 0x9f11, 0, 0x1549, 0);
}

// vle32 with SEW = 16 and LMUL = 1/2: EMUL = 1
void TEST_CASE9(void) {
  VSET(2, e16, mf2);
  asm volatile("vle32.v v1, (%0)" ::"r"(IN32));
  VSET(2, e32, m1);
  VCMP_U32(9, v1, 0x9fe41920, 0xf9aa71f0);
}

// vle8 with SEW = 32 and LMUL = 8: EMUL = 2
void TEST_CASE10(void) {
  VSET(10, e32, m8);
  asm volatile("vle8.v v8, (%0)" ::"r"(IN8));
  VSET(10, e8, m2);
  VCMP_U8(10, v8, 0xe0, 0xd3, 0x40, 0xd1, 0x84, 0x48, 0x89, 0x88, 0x88, 0xae);
}

// vlse32 with SEW = 8 and LMUL = 2: EMUL = 8
void TEST_CASE11(void) {
  VSET(8, e8, m2);
  uint32_t stride = 8;
  asm volatile("vlse32.v v8, (%0), %1" ::"r"(IN32), "r"(stride));
  VSET(8, e32, m8);
  VCMP_U32(11, v8, 0x9fe41920, 0xa11a9384, 0x9fa831c7, 0x18931795, 0x18747547,
           0x90139301, 0x90318509, 0x83195999);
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
  TEST_CASE7();
  TEST_CASE8();
  TEST_CASE9();
  TEST_CASE10();
  TEST_CASE11();

  EXIT_CHECK();
}
