// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Segment loads and stores: unit-stride, strided and indexed (ordered and
// unordered), with 2, 3 and 8 fields, masked, with each field over two
// registers, with a fractional EMUL, with EEW != SEW and with offsets wider
// than the data. Field f of segment i is at the address of element i plus f
// elements, and goes to the register group vd + f*EMUL.

#include "vector_macros.h"

static volatile uint8_t IN8[64] __attribute__((aligned(16))) = {
    0,  1,  2,  3,  4,  5,  6,  7,  8,  9,  10, 11, 12, 13, 14, 15,
    16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
    32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47,
    48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63};

static volatile uint16_t IN16[16] __attribute__((aligned(16))) = {
    0x100, 0x101, 0x102, 0x103, 0x104, 0x105, 0x106, 0x107,
    0x108, 0x109, 0x10a, 0x10b, 0x10c, 0x10d, 0x10e, 0x10f};

static volatile uint32_t IN32[8] __attribute__((aligned(16))) = {
    0x10000, 0x10001, 0x10002, 0x10003, 0x10004, 0x10005, 0x10006, 0x10007};

// Unit-stride, 2 fields
void TEST_CASE1(void) {
  VSET(4, e8, m1);
  asm volatile("vlseg2e8.v v1, (%0)" ::"r"(IN8));
  VCMP_U8(1, v1, 0, 2, 4, 6);
  VCMP_U8(2, v2, 1, 3, 5, 7);
}

// Unit-stride, 3 fields of 16 bits
void TEST_CASE2(void) {
  VSET(3, e16, m1);
  asm volatile("vlseg3e16.v v4, (%0)" ::"r"(IN16));
  VCMP_U16(3, v4, 0x100, 0x103, 0x106);
  VCMP_U16(4, v5, 0x101, 0x104, 0x107);
  VCMP_U16(5, v6, 0x102, 0x105, 0x108);
}

// Unit-stride with EEW = 32 and SEW = 8: EMUL = 4, the fields at v4 and v8
void TEST_CASE3(void) {
  VSET(3, e8, m1);
  asm volatile("vlseg2e32.v v4, (%0)" ::"r"(IN32));
  VSET(3, e32, m4);
  VCMP_U32(6, v4, 0x10000, 0x10002, 0x10004);
  VCMP_U32(7, v8, 0x10001, 0x10003, 0x10005);
}

// Strided, 2 fields
void TEST_CASE4(void) {
  uint32_t stride = 5;
  VSET(3, e8, m1);
  asm volatile("vlsseg2e8.v v1, (%0), %1" ::"r"(IN8), "r"(stride));
  VCMP_U8(8, v1, 0, 5, 10);
  VCMP_U8(9, v2, 1, 6, 11);
}

// Indexed, 2 fields of 16 bits: field 1 is 2 bytes after the offset
void TEST_CASE5(void) {
  VSET(3, e16, m1);
  VLOAD_16(v8, 6, 0, 12);
  asm volatile("vluxseg2ei16.v v1, (%0), v8" ::"r"(IN16));
  VCMP_U16(10, v1, 0x103, 0x100, 0x106);
  VCMP_U16(11, v2, 0x104, 0x101, 0x107);
}

// Unit-stride store, 2 fields
void TEST_CASE6(void) {
  volatile uint8_t OUT8[8] = {0};
  VSET(4, e8, m1);
  VLOAD_8(v1, 0xa0, 0xa1, 0xa2, 0xa3);
  VLOAD_8(v2, 0xb0, 0xb1, 0xb2, 0xb3);
  asm volatile("vsseg2e8.v v1, (%0)" ::"r"(OUT8));
  VSET(8, e8, m1);
  VVCMP_U8(12, OUT8, 0xa0, 0xb0, 0xa1, 0xb1, 0xa2, 0xb2, 0xa3, 0xb3);
}

// Strided store, 3 fields of 16 bits with a stride of 8 bytes
void TEST_CASE7(void) {
  volatile uint16_t OUT16[8] = {0};
  uint32_t stride = 8;
  VSET(2, e16, m1);
  VLOAD_16(v4, 1, 2);
  VLOAD_16(v5, 3, 4);
  VLOAD_16(v6, 5, 6);
  asm volatile("vssseg3e16.v v4, (%0), %1" ::"r"(OUT16), "r"(stride));
  VSET(8, e16, m1);
  VVCMP_U16(13, OUT16, 1, 3, 5, 0, 2, 4, 6, 0);
}

// Indexed store, 2 fields, offsets of 16 bits
void TEST_CASE8(void) {
  volatile uint8_t OUT8[12] = {0};
  VSET(3, e8, m1);
  VLOAD_8(v1, 0x11, 0x22, 0x33);
  VLOAD_8(v2, 0x44, 0x55, 0x66);
  VLOAD_16(v4, 4, 0, 8);
  asm volatile("vsuxseg2ei16.v v1, (%0), v4" ::"r"(OUT8));
  VSET(12, e8, m1);
  VVCMP_U8(14, OUT8, 0x22, 0x55, 0, 0, 0x11, 0x44, 0, 0, 0x33, 0x66, 0, 0);
}

// Masked unit-stride: the masked-off segments keep every field
void TEST_CASE9(void) {
  VSET(4, e8, m1);
  VLOAD_8(v1, 0x77, 0x77, 0x77, 0x77);
  VLOAD_8(v2, 0x77, 0x77, 0x77, 0x77);
  VLOAD_8(v0, 0x05);
  asm volatile("vlseg2e8.v v1, (%0), v0.t" ::"r"(IN8));
  VCMP_U8(15, v1, 0, 0x77, 4, 0x77);
  VCMP_U8(16, v2, 1, 0x77, 5, 0x77);
}

// LMUL = 2: each field over two registers at VLEN = 128
void TEST_CASE10(void) {
  VSET(20, e8, m2);
  asm volatile("vlseg2e8.v v2, (%0)" ::"r"(IN8));
  VCMP_U8(17, v2, 0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32,
          34, 36, 38);
  VCMP_U8(18, v4, 1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 31, 33,
          35, 37, 39);
}

// 8 fields
void TEST_CASE11(void) {
  VSET(2, e8, m1);
  asm volatile("vlseg8e8.v v8, (%0)" ::"r"(IN8));
  VCMP_U8(19, v8, 0, 8);
  VCMP_U8(20, v9, 1, 9);
  VCMP_U8(21, v12, 4, 12);
  VCMP_U8(22, v15, 7, 15);
}

// EEW = 8 with SEW = 32: EMUL = 1/4, one register per field
void TEST_CASE12(void) {
  VSET(3, e32, m1);
  asm volatile("vlseg2e8.v v1, (%0)" ::"r"(IN8));
  VSET(3, e8, m1);
  VCMP_U8(23, v1, 0, 2, 4);
  VCMP_U8(24, v2, 1, 3, 5);
}

// Indexed with offsets 4 times wider than the data
void TEST_CASE13(void) {
  VSET(3, e8, m1);
  VLOAD_32(v4, 9, 0, 20);
  asm volatile("vluxseg2ei32.v v1, (%0), v4" ::"r"(IN8));
  VCMP_U8(25, v1, 9, 0, 20);
  VCMP_U8(26, v2, 10, 1, 21);
}

// Ordered indexed
void TEST_CASE14(void) {
  VSET(3, e8, m1);
  VLOAD_16(v4, 9, 0, 20);
  asm volatile("vloxseg2ei16.v v1, (%0), v4" ::"r"(IN8));
  VCMP_U8(27, v1, 9, 0, 20);
  VCMP_U8(28, v2, 10, 1, 21);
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
  TEST_CASE12();
  TEST_CASE13();
  TEST_CASE14();

  EXIT_CHECK();
}
