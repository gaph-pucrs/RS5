// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: without enable_fp (no F). The last two test cases are RS5's
// (cases 5 to 20).

#include "vector_macros.h"

void TEST_CASE1() {
  VSET(3, e8, m1);
  VLOAD_8(v2, 127, 127, -50);
  VLOAD_8(v3, 127, 10, 127);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vsmul.vv v1, v2, v3");
  VCMP_I8(1, v1, 126, 9, -50);
}

void TEST_CASE2() {
  VSET(3, e8, m1);
  VLOAD_8(v2, 127, 127, -50);
  VLOAD_8(v3, 127, 10, 127);
  VLOAD_8(v0, 5, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vsmul.vv v1, v2, v3, v0.t");
  VCMP_I8(2, v1, 126, 0, -50);
}

void TEST_CASE3() {
  VSET(3, e8, m1);
  VLOAD_8(v2, 127, 63, -50);
  int8_t scalar = 55;
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vsmul.vx v1, v2, %[A]" ::[A] "r"(scalar));
  VCMP_I8(3, v1, 54, 27, -22);
}

void TEST_CASE4() {
  VSET(3, e8, m1);
  VLOAD_8(v2, 127, 127, -50);
  int8_t scalar = 55;
  VLOAD_8(v0, 5, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vsmul.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VCMP_I8(4, v1, 54, 0, -22);
}

// RS5: vsmul over register groups of LMUL 1/4 to 8 at any VLEN, .vv and .vx,
// masked and with vl < VLMAX, in the four rounding modes, with vxsat read
// right after the instruction. Checked up to VLMAX by VFIX_CMP.
void TEST_CASE5(void) {
  unsigned long sat;
  uint32_t scalar;

  // .vv, SEW = 8, LMUL = 1, vxrm = 0
  set_vxrm(0);
  VFIX_PREP(m1, v8, v16, v24);
  VSET(-1, e8, m1);
  VFIX_RUN(sat, "vsmul.vv v8, v16, v24");
  VFIX_CMP(5, FIX_SMUL, 8, m1, v8, 0, 0, 0, 0, sat);

  // .vv, SEW = 16, LMUL = 2, masked, vl = VLMAX - 3, vxrm = 1
  set_vxrm(1);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e16, m2);
  VSET(current_vl() - 3, e16, m2);
  VFIX_RUN(sat, "vsmul.vv v8, v16, v24, v0.t");
  VFIX_CMP(6, FIX_SMUL, 16, m2, v8, 0, 0, 1, 1, sat);

  // .vv, SEW = 32, LMUL = 8, vxrm = 2
  set_vxrm(2);
  VFIX_PREP(m8, v8, v16, v24);
  VSET(-1, e32, m8);
  VFIX_RUN(sat, "vsmul.vv v8, v16, v24");
  VFIX_CMP(7, FIX_SMUL, 32, m8, v8, 0, 0, 0, 2, sat);

  // .vv, SEW = 8, LMUL = 1/4, vxrm = 3
  set_vxrm(3);
  VFIX_PREP(mf4, v1, v2, v3);
  VSET(-1, e8, mf4);
  VFIX_RUN(sat, "vsmul.vv v1, v2, v3");
  VFIX_CMP(8, FIX_SMUL, 8, mf4, v1, 0, 0, 0, 3, sat);

  // .vv, SEW = 32, LMUL = 1, masked, vxrm = 0
  set_vxrm(0);
  VFIX_PREP(m1, v1, v2, v3);
  VSET(-1, e32, m1);
  VFIX_RUN(sat, "vsmul.vv v1, v2, v3, v0.t");
  VFIX_CMP(9, FIX_SMUL, 32, m1, v1, 0, 0, 1, 0, sat);

  // .vx, SEW = 32, LMUL = 4, masked, vxrm = 3
  set_vxrm(3);
  VFIX_PREP(m4, v8, v16, v24);
  VSET(-1, e32, m4);
  scalar = 0x9abcdef1;
  VFIX_RUN(sat, "vsmul.vx v8, v16, %1, v0.t", "r"(scalar));
  VFIX_CMP(10, FIX_SMUL, 32, m4, v8, 1, scalar, 1, 3, sat);

  // .vx, SEW = 16, LMUL = 1/2, vxrm = 1
  set_vxrm(1);
  VFIX_PREP(mf2, v1, v2, v3);
  VSET(-1, e16, mf2);
  scalar = 0x8001;
  VFIX_RUN(sat, "vsmul.vx v1, v2, %1", "r"(scalar));
  VFIX_CMP(11, FIX_SMUL, 16, mf2, v1, 1, scalar, 0, 1, sat);

  // .vx, SEW = 8, LMUL = 2, vl = VLMAX - 3, vxrm = 2
  set_vxrm(2);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e8, m2);
  VSET(current_vl() - 3, e8, m2);
  scalar = 0x80;
  VFIX_RUN(sat, "vsmul.vx v8, v16, %1", "r"(scalar));
  VFIX_CMP(12, FIX_SMUL, 8, m2, v8, 1, scalar, 0, 2, sat);
}

// RS5: the product of two most negative values saturates to the largest
// positive one and sets vxsat, at each SEW; the other products round
void TEST_CASE6(void) {
  unsigned long sat;
  set_vxrm(0);
  VSET(4, e8, m1);
  VLOAD_8(v2, 0x80, 0x80, 0x7f, 0x80);
  VLOAD_8(v3, 0x80, 0x7f, 0x80, 0x01);
  VFIX_RUN(sat, "vsmul.vv v1, v2, v3");
  VCMP_U8(13, v1, 0x7f, 0x81, 0x81, 0xff);
  check_vxsat(14, sat, 1);

  VSET(2, e16, m1);
  VLOAD_16(v2, 0x8000, 0x8000);
  VLOAD_16(v3, 0x8000, 0x0001);
  VFIX_RUN(sat, "vsmul.vv v1, v2, v3");
  VCMP_U16(15, v1, 0x7fff, 0xffff);
  check_vxsat(16, sat, 1);

  VSET(3, e32, m1);
  VLOAD_32(v2, 0x80000000, 0x80000000, 0x40000000);
  VLOAD_32(v3, 0x80000000, 0x00000001, 0x40000000);
  VFIX_RUN(sat, "vsmul.vv v1, v2, v3");
  VCMP_U32(17, v1, 0x7fffffff, 0xffffffff, 0x20000000);
  check_vxsat(18, sat, 1);

  // rne at SEW = 32, where only p[15:0] makes the sticky bit: half (0) and
  // above half (1)
  set_vxrm(1);
  VSET(2, e32, m1);
  VLOAD_32(v2, 0x40000001, 0x40000000);
  VLOAD_32(v3, 1, 1);
  VFIX_RUN(sat, "vsmul.vv v1, v2, v3");
  VCMP_U32(19, v1, 1, 0);
  check_vxsat(20, sat, 0);
  set_vxrm(0);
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