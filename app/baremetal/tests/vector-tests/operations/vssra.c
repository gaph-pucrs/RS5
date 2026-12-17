// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: without enable_fp (no F). The last test case is RS5's (cases 7 to
// 14).

#include "vector_macros.h"

void TEST_CASE1() {
  VSET(4, e8, m1);
  VLOAD_8(v2, 0xff, 0x00, 0xf0, 0x0f);
  VLOAD_8(v3, 1, 2, 3, 4);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vssra.vv v1, v2, v3");
  VCMP_I8(1, v1, 0xff, 0, 0xfe, 0);
}

void TEST_CASE2() {
  VSET(4, e8, m1);
  VLOAD_8(v2, 0xff, 0x00, 0xf0, 0x0f);
  VLOAD_8(v3, 1, 2, 3, 4);
  VLOAD_8(v0, 5, 0, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vssra.vv v1, v2, v3, v0.t");
  VCMP_I8(2, v1, 0xff, 0, 0xfe, 0);
}

void TEST_CASE3() {
  VSET(4, e8, m1);
  VLOAD_8(v2, 0xff, 0x00, 0xf0, 0x0f);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vssra.vi v1, v2, 2");
  VCMP_I8(3, v1, 0xff, 0, 0xfc, 3);
}

void TEST_CASE4() {
  VSET(4, e8, m1);
  VLOAD_8(v2, 0xff, 0x00, 0xf0, 0x0f);
  VLOAD_8(v0, 5, 0, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vssra.vi v1, v2, 2, v0.t");
  VCMP_I8(4, v1, 0xff, 0, 0xfc, 0);
}

void TEST_CASE5() {
  VSET(4, e8, m1);
  VLOAD_8(v2, 0xff, 0x00, 0xf0, 0x0f);
  uint64_t scalar = 2;
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vssra.vx v1, v2, %[A]" ::[A] "r"(scalar));
  VCMP_I8(5, v1, 0xff, 0, 0xfc, 3);
}

void TEST_CASE6() {
  VSET(4, e8, m1);
  VLOAD_8(v2, 0xff, 0x00, 0xf0, 0x0f);
  uint64_t scalar = 2;
  VLOAD_8(v0, 5, 0, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vssra.vx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VCMP_I8(6, v1, 0xff, 0, 0xfc, 0);
}

// RS5: vssra over register groups of LMUL 1/4 to 8 at any VLEN, .vv, .vx
// and .vi, masked and with vl < VLMAX, in the four rounding modes, with
// vxsat read right after the instruction. Checked up to VLMAX by VFIX_CMP.
void TEST_CASE7(void) {
  unsigned long sat;
  uint32_t scalar;

  // .vv, SEW = 8, LMUL = 1, vxrm = 0
  set_vxrm(0);
  VFIX_PREP(m1, v8, v16, v24);
  VSET(-1, e8, m1);
  VFIX_RUN(sat, "vssra.vv v8, v16, v24");
  VFIX_CMP(7, FIX_SSRA, 8, m1, v8, 0, 0, 0, 0, sat);

  // .vv, SEW = 16, LMUL = 2, masked, vl = VLMAX - 3, vxrm = 1
  set_vxrm(1);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e16, m2);
  VSET(current_vl() - 3, e16, m2);
  VFIX_RUN(sat, "vssra.vv v8, v16, v24, v0.t");
  VFIX_CMP(8, FIX_SSRA, 16, m2, v8, 0, 0, 1, 1, sat);

  // .vv, SEW = 32, LMUL = 8, vxrm = 2
  set_vxrm(2);
  VFIX_PREP(m8, v8, v16, v24);
  VSET(-1, e32, m8);
  VFIX_RUN(sat, "vssra.vv v8, v16, v24");
  VFIX_CMP(9, FIX_SSRA, 32, m8, v8, 0, 0, 0, 2, sat);

  // .vv, SEW = 8, LMUL = 1/4, vxrm = 3
  set_vxrm(3);
  VFIX_PREP(mf4, v1, v2, v3);
  VSET(-1, e8, mf4);
  VFIX_RUN(sat, "vssra.vv v1, v2, v3");
  VFIX_CMP(10, FIX_SSRA, 8, mf4, v1, 0, 0, 0, 3, sat);

  // .vv, SEW = 16, LMUL = 1/2, masked, vxrm = 0
  set_vxrm(0);
  VFIX_PREP(mf2, v1, v2, v3);
  VSET(-1, e16, mf2);
  VFIX_RUN(sat, "vssra.vv v1, v2, v3, v0.t");
  VFIX_CMP(11, FIX_SSRA, 16, mf2, v1, 0, 0, 1, 0, sat);

  // .vx, SEW = 32, LMUL = 4, masked, vxrm = 1
  set_vxrm(1);
  VFIX_PREP(m4, v8, v16, v24);
  VSET(-1, e32, m4);
  scalar = 0x7f3;
  VFIX_RUN(sat, "vssra.vx v8, v16, %1, v0.t", "r"(scalar));
  VFIX_CMP(12, FIX_SSRA, 32, m4, v8, 1, scalar, 1, 1, sat);

  // .vx, SEW = 8, LMUL = 2, vxrm = 3
  set_vxrm(3);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e8, m2);
  scalar = 0x16;
  VFIX_RUN(sat, "vssra.vx v8, v16, %1", "r"(scalar));
  VFIX_CMP(13, FIX_SSRA, 8, m2, v8, 1, scalar, 0, 3, sat);

  // .vi, SEW = 16, LMUL = 1, vl = VLMAX - 3, vxrm = 2
  set_vxrm(2);
  VFIX_PREP(m1, v1, v2, v3);
  VSET(-1, e16, m1);
  VSET(current_vl() - 3, e16, m1);
  VFIX_RUN(sat, "vssra.vi v1, v2, 13");
  VFIX_CMP(14, FIX_SSRA, 16, m1, v1, 1, 13, 0, 2, sat);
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
  EXIT_CHECK();
}
