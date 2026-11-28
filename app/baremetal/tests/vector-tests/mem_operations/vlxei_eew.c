// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Indexed loads and stores with an index EEW != SEW: the data has EEW = SEW
// and EMUL = LMUL, the offsets the EEW of the instruction and EMUL =
// (EEW/SEW)*LMUL. Offsets wider than the data (2 and 4 times) and narrower
// (1/2 and 1/4), crossing registers at VLEN = 128, masked, stores, the
// ordered forms, and the two legal overlaps of vd and the offsets: a
// narrower vd at the lowest-numbered part of the offsets, and a wider vd
// with the offsets at its highest-numbered part. Sail 0.12 traps on both
// overlaps, which the general overlap rule of the spec allows (as Spike
// does), so they run only on RS5.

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

// Offsets 4 times wider: SEW = 8, LMUL = 1, offsets EMUL = 4
void TEST_CASE1(void) {
  VSET(6, e8, m1);
  VLOAD_32(v4, 15, 0, 7, 3, 12, 9);
  asm volatile("vluxei32.v v1, (%0), v4" ::"r"(IN8));
  VCMP_U8(1, v1, 0x89, 0xe0, 0x88, 0xd1, 0x02, 0xae);
}

// Offsets 2 times wider: SEW = 8, LMUL = 2, offsets EMUL = 4
void TEST_CASE2(void) {
  VSET(10, e8, m2);
  VLOAD_16(v8, 14, 13, 1, 0, 6, 11, 2, 15, 8, 5);
  asm volatile("vluxei16.v v2, (%0), v8" ::"r"(IN8));
  VCMP_U8(2, v2, 0x11, 0x59, 0xd3, 0xe0, 0x89, 0x91, 0x40, 0x89, 0x88, 0x48);
}

// Offsets 4 times narrower: SEW = 32, LMUL = 2, offsets EMUL = 1/2
void TEST_CASE3(void) {
  VSET(6, e32, m2);
  VLOAD_8(v1, 60, 0, 4, 32, 12, 56);
  asm volatile("vluxei8.v v4, (%0), v1" ::"r"(IN32));
  VCMP_U32(3, v4, 0x89139848, 0x9fe41920, 0xf9aa71f0, 0x18747547, 0x99991348,
           0x83195999);
}

// Offsets 2 times narrower: SEW = 32, LMUL = 4, offsets EMUL = 2
void TEST_CASE4(void) {
  VSET(10, e32, m4);
  VLOAD_16(v2, 4, 8, 0, 60, 20, 44, 28, 36, 52, 12);
  asm volatile("vluxei16.v v8, (%0), v2" ::"r"(IN32));
  VCMP_U32(4, v8, 0xf9aa71f0, 0xa11a9384, 0x9fe41920, 0x89139848, 0x38197598,
           0xab8b9148, 0x81937598, 0x3eeeeeee, 0x31897598, 0x99991348);
}

// Masked, offsets 4 times wider: the mask bit of element i is v0[i]
void TEST_CASE5(void) {
  VSET(6, e8, m1);
  VLOAD_8(v1, 0x77, 0x77, 0x77, 0x77, 0x77, 0x77);
  VLOAD_32(v4, 15, 0, 7, 3, 12, 9);
  VLOAD_8(v0, 0x2d);
  asm volatile("vluxei32.v v1, (%0), v4, v0.t" ::"r"(IN8));
  VCMP_U8(5, v1, 0x89, 0x77, 0x88, 0xd1, 0x77, 0xae);
}

// Store, offsets 2 times wider: SEW = 16, offsets EMUL = 2
void TEST_CASE6(void) {
  volatile uint16_t OUT16[8] = {0};
  VSET(6, e16, m1);
  VLOAD_16(v1, 0x1111, 0x2222, 0x3333, 0x4444, 0x5555, 0x6666);
  VLOAD_32(v4, 10, 0, 6, 14, 2, 8);
  asm volatile("vsuxei32.v v1, (%0), v4" ::"r"(OUT16));
  VSET(8, e16, m1);
  VVCMP_U16(6, OUT16, 0x2222, 0x5555, 0, 0x3333, 0x6666, 0x1111, 0, 0x4444);
}

// Store, offsets 4 times narrower: SEW = 32, LMUL = 2, offsets EMUL = 1/2
void TEST_CASE7(void) {
  volatile uint32_t OUT32[8] = {0};
  VSET(6, e32, m2);
  VLOAD_32(v4, 0x11111111, 0x22222222, 0x33333333, 0x44444444, 0x55555555,
           0x66666666);
  VLOAD_8(v1, 20, 4, 0, 28, 12, 8);
  asm volatile("vsuxei8.v v4, (%0), v1" ::"r"(OUT32));
  VSET(8, e32, m2);
  VVCMP_U32(7, OUT32, 0x33333333, 0x22222222, 0x66666666, 0x55555555, 0,
            0x11111111, 0, 0x44444444);
}

// Masked store, offsets 4 times narrower
void TEST_CASE8(void) {
  volatile uint32_t OUT32[8] = {0};
  VSET(6, e32, m2);
  VLOAD_32(v4, 0x11111111, 0x22222222, 0x33333333, 0x44444444, 0x55555555,
           0x66666666);
  VLOAD_8(v1, 20, 4, 0, 28, 12, 8);
  VLOAD_8(v0, 0x15);
  asm volatile("vsuxei8.v v4, (%0), v1, v0.t" ::"r"(OUT32));
  VSET(8, e32, m2);
  VVCMP_U32(8, OUT32, 0x33333333, 0, 0, 0x55555555, 0, 0x11111111, 0, 0);
}

// Ordered load and store, offsets 2 times wider
void TEST_CASE9(void) {
  volatile uint8_t OUT8[16] = {0};
  VSET(6, e8, m1);
  VLOAD_16(v2, 15, 0, 7, 3, 12, 9);
  asm volatile("vloxei16.v v1, (%0), v2" ::"r"(IN8));
  VCMP_U8(9, v1, 0x89, 0xe0, 0x88, 0xd1, 0x02, 0xae);
  VSET(6, e8, m1);
  asm volatile("vsoxei16.v v1, (%0), v2" ::"r"(OUT8));
  VSET(16, e8, m1);
  VVCMP_U8(10, OUT8, 0xe0, 0, 0, 0xd1, 0, 0, 0, 0x88, 0, 0xae, 0, 0, 0x02, 0,
           0, 0x89);
}

// Masked store, offsets 4 times wider: the mask bit of element i is v0[i]
void TEST_CASE12(void) {
  volatile uint8_t OUT8[16] = {0};
  VSET(6, e8, m1);
  VLOAD_8(v1, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66);
  VLOAD_32(v4, 15, 0, 7, 3, 12, 9);
  VLOAD_8(v0, 0x2d);
  asm volatile("vsuxei32.v v1, (%0), v4, v0.t" ::"r"(OUT8));
  VSET(16, e8, m1);
  VVCMP_U8(13, OUT8, 0, 0, 0, 0x44, 0, 0, 0, 0x33, 0, 0x66, 0, 0, 0, 0, 0,
           0x11);
}

// vd = the offsets: a narrower vd at the lowest-numbered part of them
void TEST_CASE10(void) {
  VSET(10, e8, m1);
  VLOAD_16(v2, 14, 13, 1, 0, 6, 11, 2, 15, 8, 5);
  asm volatile("vluxei16.v v2, (%0), v2" ::"r"(IN8));
  VCMP_U8(11, v2, 0x11, 0x59, 0xd3, 0xe0, 0x89, 0x91, 0x40, 0x89, 0x88, 0x48);
}

// A wider vd over the offsets at its highest-numbered part: SEW = 16,
// LMUL = 2, offsets EMUL = 1 in v3
void TEST_CASE11(void) {
  VSET(12, e16, m2);
  VLOAD_8(v3, 2, 4, 6, 0, 8, 10, 30, 28, 12, 14, 16, 18);
  asm volatile("vluxei8.v v2, (%0), v3" ::"r"(IN16));
  VCMP_U16(12, v2, 0xbbd3, 0x3840, 0x8cd1, 0x05e0, 0x9384, 0x7548, 0x1989,
           0x1111, 0x3489, 0x9388, 0x8188, 0x11ae);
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
  TEST_CASE12();
  SKIP_ON_SAIL(TEST_CASE10());
  SKIP_ON_SAIL(TEST_CASE11());

  EXIT_CHECK();
}
