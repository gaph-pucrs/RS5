// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: vxsat is read into an unsigned long; without enable_fp (no F). The
// last test case is RS5's (cases 7 to 14).

#include "vector_macros.h"

void TEST_CASE1(void) {
  unsigned long vxsat;
  VSET(4, e8, m1);
  VLOAD_8(v1, -80, 2, 100, 4);
  VLOAD_8(v2, -90, 2, 50, 4);
  __asm__ volatile("vsadd.vv v3, v1, v2" ::);
  VCMP_U8(1, v3, 0x80, 4, 127, 8);
  read_vxsat(vxsat);
  check_vxsat(1, vxsat, 1);
  reset_vxsat;
}

void TEST_CASE2(void) {
  unsigned long vxsat;
  VSET(4, e8, m1);
  VLOAD_8(v1, -80, 2, 100, 4);
  VLOAD_8(v2, -90, 2, 50, 4);
  VLOAD_8(v0, 0xA, 0x0, 0x0, 0x0);
  VCLEAR(v3);
  __asm__ volatile("vsadd.vv v3, v1, v2, v0.t" ::);
  VCMP_U8(2, v3, 0, 4, 0, 8);
  read_vxsat(vxsat);
  check_vxsat(2, vxsat, 0);
  reset_vxsat;
}

void TEST_CASE3(void) {
  unsigned long vxsat;
  VSET(4, e32, m1);
  VLOAD_32(v1, 1, 0x7FFFFFFB, 3, 4);
  __asm__ volatile("vsadd.vi v3, v1, 5" ::);
  VCMP_U32(3, v3, 6, 0x7FFFFFFF, 8, 9);
  read_vxsat(vxsat);
  check_vxsat(3, vxsat, 1);
  reset_vxsat;
}

// Dont use VCLEAR here, it results in a glitch where are values are off by 1
void TEST_CASE4(void) {
  unsigned long vxsat;
  VSET(4, e32, m1);
  VLOAD_32(v1, 1, 2, 0xFFFFFFFD, 0x7FFFFFFC);
  VLOAD_32(v0, 0xA, 0x0, 0x0, 0x0);
  VCLEAR(v3);
  __asm__ volatile("vsadd.vi v3, v1, 5, v0.t" ::);
  VCMP_U32(4, v3, 0, 7, 0, 0x7FFFFFFF);
  read_vxsat(vxsat);
  check_vxsat(4, vxsat, 1);
  reset_vxsat;
}

void TEST_CASE5(void) {
  unsigned long vxsat;
  VSET(4, e32, m1);
  VLOAD_32(v1, 0x7FFFFFFD, 2, 3, 4);
  const uint32_t scalar = 5;
  __asm__ volatile("vsadd.vx v3, v1, %[A]" ::[A] "r"(scalar));
  VCMP_U32(5, v3, 0x7FFFFFFF, 7, 8, 9);
  read_vxsat(vxsat);
  check_vxsat(5, vxsat, 1);
  reset_vxsat;
}

// Dont use VCLEAR here, it results in a glitch where are values are off by 1
void TEST_CASE6(void) {
  unsigned long vxsat;
  VSET(4, e32, m1);
  VLOAD_32(v1, 1, 0x7ffffffC, 3, 4);
  const uint32_t scalar = 5;
  VLOAD_32(v0, 0xA, 0x0, 0x0, 0x0);
  VCLEAR(v3);
  __asm__ volatile("vsadd.vx v3, v1, %[A], v0.t" ::[A] "r"(scalar));
  VCMP_U32(6, v3, 0, 0x7FFFFFFF, 0, 9);
  read_vxsat(vxsat);
  check_vxsat(6, vxsat, 1);
  reset_vxsat;
}

// RS5: vsadd over register groups of LMUL 1/4 to 8 at any VLEN, .vv, .vx and .vi,
// masked and with vl < VLMAX, with vxsat read right after the
// instruction. Checked up to VLMAX by VFIX_CMP.
void TEST_CASE7(void) {
  unsigned long sat;
  uint32_t scalar;

  // .vv, SEW = 8, LMUL = 1
  set_vxrm(0);
  VFIX_PREP(m1, v8, v16, v24);
  VSET(-1, e8, m1);
  VFIX_RUN(sat, "vsadd.vv v8, v16, v24");
  VFIX_CMP(7, FIX_SADD, 8, m1, v8, 0, 0, 0, 0, sat);

  // .vv, SEW = 16, LMUL = 2, masked, vl = VLMAX - 3
  set_vxrm(1);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e16, m2);
  VSET(current_vl() - 3, e16, m2);
  VFIX_RUN(sat, "vsadd.vv v8, v16, v24, v0.t");
  VFIX_CMP(8, FIX_SADD, 16, m2, v8, 0, 0, 1, 1, sat);

  // .vv, SEW = 32, LMUL = 8
  set_vxrm(2);
  VFIX_PREP(m8, v8, v16, v24);
  VSET(-1, e32, m8);
  VFIX_RUN(sat, "vsadd.vv v8, v16, v24");
  VFIX_CMP(9, FIX_SADD, 32, m8, v8, 0, 0, 0, 2, sat);

  // .vv, SEW = 8, LMUL = 1/4
  set_vxrm(3);
  VFIX_PREP(mf4, v1, v2, v3);
  VSET(-1, e8, mf4);
  VFIX_RUN(sat, "vsadd.vv v1, v2, v3");
  VFIX_CMP(10, FIX_SADD, 8, mf4, v1, 0, 0, 0, 3, sat);

  // .vv, SEW = 16, LMUL = 1/2, masked
  set_vxrm(0);
  VFIX_PREP(mf2, v1, v2, v3);
  VSET(-1, e16, mf2);
  VFIX_RUN(sat, "vsadd.vv v1, v2, v3, v0.t");
  VFIX_CMP(11, FIX_SADD, 16, mf2, v1, 0, 0, 1, 0, sat);

  // .vx, SEW = 32, LMUL = 4, masked
  set_vxrm(1);
  VFIX_PREP(m4, v8, v16, v24);
  VSET(-1, e32, m4);
  scalar = 0x80000005;
  VFIX_RUN(sat, "vsadd.vx v8, v16, %1, v0.t", "r"(scalar));
  VFIX_CMP(12, FIX_SADD, 32, m4, v8, 1, scalar, 1, 1, sat);

  // .vx, SEW = 8, LMUL = 2
  set_vxrm(3);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e8, m2);
  scalar = 0x17f;
  VFIX_RUN(sat, "vsadd.vx v8, v16, %1", "r"(scalar));
  VFIX_CMP(13, FIX_SADD, 8, m2, v8, 1, scalar, 0, 3, sat);

  // .vi, SEW = 16, LMUL = 1, vl = VLMAX - 3
  set_vxrm(2);
  VFIX_PREP(m1, v1, v2, v3);
  VSET(-1, e16, m1);
  VSET(current_vl() - 3, e16, m1);
  VFIX_RUN(sat, "vsadd.vi v1, v2, -7");
  VFIX_CMP(14, FIX_SADD, 16, m1, v1, 1, (uint32_t)(-7), 0, 2, sat);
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
