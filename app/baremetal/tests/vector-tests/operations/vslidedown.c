// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: the cases with SEW = 64 commented out (not in Zve32x), and the
// compares done by VSLIDEDOWN_CMP, since with a smaller VLEN the elements
// whose source is at or above VLMAX are 0.
// The last test case is RS5's: register groups of LMUL 2, 4 and 8 with the
// offset across registers, offsets of 0, VLMAX, above VLMAX and of 2^31,
// vl < VLMAX, fractional LMUL (0 above VLMAX in the source register),
// masked, vd = vs2 and .vi with uimm = 31, checked at any VLEN up to VLMAX
// by VGROUP_CMP.

#include "vector_macros.h"

void TEST_CASE1() {
  VSET(32, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
          20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e8, m1);
  VLOAD_8(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vi v1, v2, 3");
  VSLIDEDOWN_CMP(1, uint8_t, 8, v1, 3, 0, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19);

  VSET(32, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e16, m1);
  VLOAD_16(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vi v1, v2, 4");
  VSLIDEDOWN_CMP(2, uint16_t, 16, v1, 4, 0, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20);

  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e32, m1);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vi v1, v2, 5");
  VSLIDEDOWN_CMP(3, uint32_t, 32, v1, 5, 0, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21);

  // VSET(32, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
  //          19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  // VSET(16, e64, m1);
  // VLOAD_64(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  // asm volatile("vslidedown.vi v1, v2, 6");
  // VCMP_U64(4, v1, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22);
}

void TEST_CASE2() {
  VSET(32, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
          20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e8, m1);
  VLOAD_8(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0xAA, 0xAA);
  asm volatile("vslidedown.vi v1, v2, 3, v0.t");
  VSLIDEDOWN_CMP(5, uint8_t, 8, v1, 3, 1, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 17, -1, 19);

  VSET(32, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e16, m1);
  VLOAD_16(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vi v1, v2, 4, v0.t");
  VSLIDEDOWN_CMP(6, uint16_t, 16, v1, 4, 1, -1, 6, -1, 8, -1, 10, -1, 12, -1, 14, -1, 16, -1, 18, -1, 20);

  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e32, m1);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vi v1, v2, 5, v0.t");
  VSLIDEDOWN_CMP(7, uint32_t, 32, v1, 5, 1, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 17, -1, 19, -1, 21);

  // VSET(32, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
  //          19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  // VSET(16, e64, m1);
  // VLOAD_64(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  // asm volatile("vslidedown.vi v1, v2, 6, v0.t");
  // VCMP_U64(8, v1, -1, 8, -1, 10, -1, 12, -1, 14, -1, 16, -1, 18, -1, 20, -1,
  //          22);
}

void TEST_CASE3() {
  uint64_t scalar = 3;

  VSET(32, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
          20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e8, m1);
  VLOAD_8(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vx v1, v2, %[A]" ::[A] "r"(scalar));
  VSLIDEDOWN_CMP(9, uint8_t, 8, v1, scalar, 0, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19);

  VSET(32, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e16, m1);
  VLOAD_16(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vx v1, v2, %[A]" ::[A] "r"(scalar));
  VSLIDEDOWN_CMP(10, uint16_t, 16, v1, scalar, 0, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19);

  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e32, m1);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vx v1, v2, %[A]" ::[A] "r"(scalar));
  VSLIDEDOWN_CMP(11, uint32_t, 32, v1, scalar, 0, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19);

  // VSET(32, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
  //          19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  // VSET(16, e64, m1);
  // VLOAD_64(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  // asm volatile("vslidedown.vx v1, v2, %[A]" ::[A] "r"(scalar));
  // VCMP_U64(12, v1, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19);
}

void TEST_CASE4() {
  uint64_t scalar = 3;

  VSET(32, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
          20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e8, m1);
  VLOAD_8(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0xAA, 0xAA);
  asm volatile("vslidedown.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VSLIDEDOWN_CMP(13, uint8_t, 8, v1, scalar, 1, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 17, -1, 19);

  VSET(32, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e16, m1);
  VLOAD_16(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0xAA, 0xAA);
  asm volatile("vslidedown.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VSLIDEDOWN_CMP(14, uint16_t, 16, v1, scalar, 1, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 17, -1, 19);

  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e32, m1);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0xAA, 0xAA);
  asm volatile("vslidedown.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VSLIDEDOWN_CMP(15, uint32_t, 32, v1, scalar, 1, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 17, -1, 19);

  // VSET(32, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
  //          19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  // VSET(16, e64, m1);
  // VLOAD_64(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  // VLOAD_8(v0, 0xAA, 0xAA);
  // asm volatile("vslidedown.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  // VCMP_U64(16, v1, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 17, -1, 19);
}

// Corner case: NrLanes divides vl, but the stride requires the operand
// requester to request an additional 64-bit packet per lane, and not only an
// additional 32-bit element per lane. Otherwise, it gets stuck
void TEST_CASE5() {
  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(12, e32, m1);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslidedown.vi v1, v2, 7");
  VSLIDEDOWN_CMP(17, uint32_t, 32, v1, 7, 0, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19);
}

void TEST_CASE6() {
  unsigned long off;

  // SEW = 8, LMUL = 8: the offset is one register and 5 elements
  VGROUP_PREP(m8, v8, v16);
  VSET(-1, e8, m8);
  off = current_vlenb() + 5;
  asm volatile("vslidedown.vx v8, v16, %[A]" ::[A] "r"(off));
  VGROUP_CMP(18, SLIDE_DOWN, 8, m8, v8, off, 0, 0);

  // SEW = 16, LMUL = 4, masked, vl = VLMAX - 3: two registers and 1 element
  VGROUP_PREP(m4, v4, v12);
  VSET(-1, e16, m4);
  VSET(current_vl() - 3, e16, m4);
  off = current_vlenb() + 1;
  asm volatile("vslidedown.vx v4, v12, %[A], v0.t" ::[A] "r"(off));
  VGROUP_CMP(19, SLIDE_DOWN, 16, m4, v4, off, 0, 1);

  // SEW = 32, LMUL = 2: offset 0 copies vs2
  VGROUP_PREP(m2, v2, v6);
  VSET(-1, e32, m2);
  off = 0;
  asm volatile("vslidedown.vx v2, v6, %[A]" ::[A] "r"(off));
  VGROUP_CMP(20, SLIDE_DOWN, 32, m2, v2, off, 0, 0);

  // Offset VLMAX: the body is 0
  VGROUP_PREP(m2, v2, v6);
  VSET(-1, e32, m2);
  off = current_vl();
  asm volatile("vslidedown.vx v2, v6, %[A]" ::[A] "r"(off));
  VGROUP_CMP(21, SLIDE_DOWN, 32, m2, v2, off, 0, 0);

  // Offset above VLMAX
  VGROUP_PREP(m4, v4, v12);
  VSET(-1, e16, m4);
  off = current_vl() + 7;
  asm volatile("vslidedown.vx v4, v12, %[A]" ::[A] "r"(off));
  VGROUP_CMP(22, SLIDE_DOWN, 16, m4, v4, off, 0, 0);

  // Offset 2^31: x[rs1] is unsigned
  VGROUP_PREP(m1, v1, v2);
  VSET(-1, e8, m1);
  off = 0x80000000ul;
  asm volatile("vslidedown.vx v1, v2, %[A]" ::[A] "r"(off));
  VGROUP_CMP(23, SLIDE_DOWN, 8, m1, v1, off, 0, 0);

  // SEW = 8, LMUL = 1/2, .vi: the source elements at or above VLMAX are 0,
  // although the source register holds data there
  VGROUP_PREP(mf2, v1, v2);
  VSET(-1, e8, mf2);
  asm volatile("vslidedown.vi v1, v2, 3");
  VGROUP_CMP(24, SLIDE_DOWN, 8, mf2, v1, 3, 0, 0);

  // SEW = 8, LMUL = 1/4, masked
  VGROUP_PREP(mf4, v1, v2);
  VSET(-1, e8, mf4);
  off = 1;
  asm volatile("vslidedown.vx v1, v2, %[A], v0.t" ::[A] "r"(off));
  VGROUP_CMP(25, SLIDE_DOWN, 8, mf4, v1, off, 0, 1);

  // vd = vs2, one register and 1 element
  VGROUP_PREP(m4, v8, v8);
  VSET(-1, e32, m4);
  off = current_vlenb() / 4 + 1;
  asm volatile("vslidedown.vx v8, v8, %[A]" ::[A] "r"(off));
  VGROUP_CMP(26, SLIDE_DOWN, 32, m4, v8, off, 0, 0);

  // vd = vs2, offset 0
  VGROUP_PREP(m2, v4, v4);
  VSET(-1, e16, m2);
  off = 0;
  asm volatile("vslidedown.vx v4, v4, %[A]" ::[A] "r"(off));
  VGROUP_CMP(27, SLIDE_DOWN, 16, m2, v4, off, 0, 0);

  // SEW = 16, LMUL = 8, .vi with uimm = 31
  VGROUP_PREP(m8, v8, v16);
  VSET(-1, e16, m8);
  asm volatile("vslidedown.vi v8, v16, 31");
  VGROUP_CMP(28, SLIDE_DOWN, 16, m8, v8, 31, 0, 0);

  // SEW = 32, LMUL = 8, masked: the offset is exactly three registers
  VGROUP_PREP(m8, v16, v24);
  VSET(-1, e32, m8);
  off = 3 * (current_vlenb() / 4);
  asm volatile("vslidedown.vx v16, v24, %[A], v0.t" ::[A] "r"(off));
  VGROUP_CMP(29, SLIDE_DOWN, 32, m8, v16, off, 0, 1);

  // SEW = 8, LMUL = 4, masked, vl = VLMAX - 1: the last element of a register
  VGROUP_PREP(m4, v8, v12);
  VSET(-1, e8, m4);
  VSET(current_vl() - 1, e8, m4);
  off = current_vlenb() - 1;
  asm volatile("vslidedown.vx v8, v12, %[A], v0.t" ::[A] "r"(off));
  VGROUP_CMP(30, SLIDE_DOWN, 8, m4, v8, off, 0, 1);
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
