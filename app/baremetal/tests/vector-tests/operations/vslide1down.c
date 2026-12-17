// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: the cases with SEW = 64 commented out (not in Zve32x).
// The last two test cases are RS5's: an LMUL = 2 group, and register
// groups of LMUL 2, 4 and 8, fractional LMUL, vl < VLMAX and masked with
// LMUL > 1, checked at any VLEN up to VLMAX by VGROUP_CMP.

#include "vector_macros.h"

void TEST_CASE1() {
  uint64_t scalar = 99;

  VSET(32, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
          20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  VLOAD_8(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslide1down.vx v1, v2, %[A]" ::[A] "r"(scalar));
  CMP_VL();
  VSLIDE1DOWN_CMP(1, uint8_t, 8, v1, scalar, 0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 99);

  VSET(32, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  VLOAD_16(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslide1down.vx v1, v2, %[A]" ::[A] "r"(scalar));
  CMP_VL();
  VSLIDE1DOWN_CMP(2, uint16_t, 16, v1, scalar, 0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 99);

  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslide1down.vx v1, v2, %[A]" ::[A] "r"(scalar));
  CMP_VL();
  VSLIDE1DOWN_CMP(3, uint32_t, 32, v1, scalar, 0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 99);

  // VSET(32, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
  //          19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  // VSET(16, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  // VLOAD_64(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  // asm volatile("vslide1down.vx v1, v2, %[A]" ::[A] "r"(scalar));
  // VCMP_U64(4, v1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 99);
}

void TEST_CASE2() {
  uint64_t scalar = 99;

  VSET(32, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
          20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e8, m1);
  VLOAD_8(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  VLOAD_8(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0xAA, 0xAA);
  asm volatile("vslide1down.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  CMP_VL();
  VSLIDE1DOWN_CMP(5, uint8_t, 8, v1, scalar, 1, -1, 3, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 99);

  VSET(32, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e16, m1);
  VLOAD_16(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  VLOAD_16(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0x55, 0x55);
  asm volatile("vslide1down.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  CMP_VL();
  VSLIDE1DOWN_CMP(6, uint16_t, 16, v1, scalar, 1, 2, -1, 4, -1, 6, -1, 8, -1, 10, -1, 12, -1, 14, -1, 16, -1);

  VSET(32, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VSET(16, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  VLOAD_32(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  VLOAD_8(v0, 0xAA, 0xAA);
  asm volatile("vslide1down.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  CMP_VL();
  VSLIDE1DOWN_CMP(7, uint32_t, 32, v1, scalar, 1, -1, 3, -1, 5, -1, 7, -1, 9, -1, 11, -1, 13, -1, 15, -1, 99);

  // VSET(32, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
  //          19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  // VSET(16, e64, m1);
  // VLOAD_64(v2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
  // VLOAD_64(v1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  // VLOAD_8(v0, 0x55, 0x55);
  // asm volatile("vslide1down.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  // VCMP_U64(8, v1, 2, -1, 4, -1, 6, -1, 8, -1, 10, -1, 12, -1, 14, -1, 16, -1);
}

void TEST_CASE3() {
  uint64_t scalar = 99;

  VSET(32, e32, m2);
  VLOAD_32(v20, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32);
  VLOAD_32(v10, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1);
  asm volatile("vslide1down.vx v10, v20, %[A]" ::[A] "r"(scalar));
  CMP_VL();
  // RS5: the whole LMUL = 2 group is checked at the slide's vtype, so the
  // element that crosses into the second register is covered at any VLEN
  VSLIDE1DOWN_CMP(9, uint32_t, 32, v10, scalar, 0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17,
                  18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 99);
}

// RS5: register groups, fractional LMUL, vl < VLMAX and masked with
// LMUL > 1, checked at any VLEN up to VLMAX
void TEST_CASE4() {
  uint32_t scalar = 0xCAFEBA5E;

  // SEW = 8, LMUL = 8
  VGROUP_PREP(m8, v8, v16);
  VSET(-1, e8, m8);
  asm volatile("vslide1down.vx v8, v16, %[A]" ::[A] "r"(scalar));
  VGROUP_CMP(10, SLIDE_1DOWN, 8, m8, v8, 1, scalar, 0);

  // SEW = 16, LMUL = 4, masked, vl = VLMAX - 3
  VGROUP_PREP(m4, v4, v12);
  VSET(-1, e16, m4);
  VSET(current_vl() - 3, e16, m4);
  asm volatile("vslide1down.vx v4, v12, %[A], v0.t" ::[A] "r"(scalar));
  VGROUP_CMP(11, SLIDE_1DOWN, 16, m4, v4, 1, scalar, 1);

  // SEW = 32, LMUL = 2, masked, vl = VLMAX - 1
  VGROUP_PREP(m2, v2, v6);
  VSET(-1, e32, m2);
  VSET(current_vl() - 1, e32, m2);
  asm volatile("vslide1down.vx v2, v6, %[A], v0.t" ::[A] "r"(scalar));
  VGROUP_CMP(12, SLIDE_1DOWN, 32, m2, v2, 1, scalar, 1);

  // SEW = 32, LMUL = 4, vl ends 3 elements into the second register
  VGROUP_PREP(m4, v4, v12);
  VSET(-1, e32, m4);
  VSET(current_vlenb() / 4 + 3, e32, m4);
  asm volatile("vslide1down.vx v4, v12, %[A]" ::[A] "r"(scalar));
  VGROUP_CMP(13, SLIDE_1DOWN, 32, m4, v4, 1, scalar, 0);

  // SEW = 32, LMUL = 8, masked, vl ends at the end of the second register
  VGROUP_PREP(m8, v16, v24);
  VSET(-1, e32, m8);
  VSET(current_vlenb() / 2, e32, m8);
  asm volatile("vslide1down.vx v16, v24, %[A], v0.t" ::[A] "r"(scalar));
  VGROUP_CMP(14, SLIDE_1DOWN, 32, m8, v16, 1, scalar, 1);

  // SEW = 8, LMUL = 1/2
  VGROUP_PREP(mf2, v1, v2);
  VSET(-1, e8, mf2);
  asm volatile("vslide1down.vx v1, v2, %[A]" ::[A] "r"(scalar));
  VGROUP_CMP(15, SLIDE_1DOWN, 8, mf2, v1, 1, scalar, 0);

  // SEW = 16, LMUL = 1/2, masked, vl = VLMAX - 1
  VGROUP_PREP(mf2, v1, v2);
  VSET(-1, e16, mf2);
  VSET(current_vl() - 1, e16, mf2);
  asm volatile("vslide1down.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VGROUP_CMP(16, SLIDE_1DOWN, 16, mf2, v1, 1, scalar, 1);

  // vd = vs2, SEW = 16, LMUL = 2
  VGROUP_PREP(m2, v4, v4);
  VSET(-1, e16, m2);
  asm volatile("vslide1down.vx v4, v4, %[A]" ::[A] "r"(scalar));
  VGROUP_CMP(17, SLIDE_1DOWN, 16, m2, v4, 1, scalar, 0);
}

int main(void) {
  INIT_CHECK();
  enable_vec();

  TEST_CASE1();
  TEST_CASE2();
  TEST_CASE3();
  TEST_CASE4();

  EXIT_CHECK();
}
