// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: the Ara cases are unchanged; the last two test cases are RS5's
// (cases 5 to 13).

#include "vector_macros.h"

void TEST_CASE1(void) {
  set_vxrm(0); // setting vxrm to rnu rounding mode
  VSET(4, e8, m1);
  VLOAD_8(v1, 1, 2, 3, 5);
  VLOAD_8(v2, 1, 3, 8, 4);
  __asm__ volatile("vaaddu.vv v3, v1, v2" ::);
  VCMP_U8(1, v3, 1, 3, 6, 5);
}

void TEST_CASE2(void) {
  set_vxrm(1); // setting vxrm to rne rounding mode
  VSET(4, e8, m1);
  VLOAD_8(v1, 5, 8, 3, 7);
  VLOAD_8(v2, 7, 5, 3, 5);
  VLOAD_8(v0, 0x0A, 0x00, 0x00, 0x00);
  VCLEAR(v3);
  __asm__ volatile("vaaddu.vv v3, v1, v2, v0.t" ::);
  VCMP_U8(2, v3, 0, 6, 0, 6);
}

void TEST_CASE3(void) {
  set_vxrm(2); // setting vxrm to rdn rounding mode
  VSET(4, e32, m1);
  VLOAD_32(v1, 1, 2, 3, 4);
  const uint32_t scalar = 5;
  __asm__ volatile("vaaddu.vx v3, v1, %[A]" ::[A] "r"(scalar));
  VCMP_U32(3, v3, 3, 3, 4, 4);
}

// Dont use VCLEAR here, it results in a glitch where are values are off by 1
void TEST_CASE4(void) {
  set_vxrm(3); // setting vxrm to rod rounding mode
  VSET(4, e32, m1);
  VLOAD_32(v1, 1, 2, 3, 4);
  const uint32_t scalar = 5;
  VLOAD_32(v0, 0xA, 0x0, 0x0, 0x0);
  VCLEAR(v3);
  __asm__ volatile("vaaddu.vx v3, v1, %[A], v0.t" ::[A] "r"(scalar));
  VCMP_U32(4, v3, 0, 3, 0, 5);
}

// RS5: vaaddu over register groups of LMUL 1/4 to 8 at any VLEN, .vv and .vx,
// masked and with vl < VLMAX, in the four rounding modes, with vxsat read right after the
// instruction. Checked up to VLMAX by VFIX_CMP.
void TEST_CASE5(void) {
  unsigned long sat;
  uint32_t scalar;

  // .vv, SEW = 8, LMUL = 1, vxrm = 0
  set_vxrm(0);
  VFIX_PREP(m1, v8, v16, v24);
  VSET(-1, e8, m1);
  VFIX_RUN(sat, "vaaddu.vv v8, v16, v24");
  VFIX_CMP(5, FIX_AADDU, 8, m1, v8, 0, 0, 0, 0, sat);

  // .vv, SEW = 16, LMUL = 2, masked, vl = VLMAX - 3, vxrm = 1
  set_vxrm(1);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e16, m2);
  VSET(current_vl() - 3, e16, m2);
  VFIX_RUN(sat, "vaaddu.vv v8, v16, v24, v0.t");
  VFIX_CMP(6, FIX_AADDU, 16, m2, v8, 0, 0, 1, 1, sat);

  // .vv, SEW = 32, LMUL = 8, vxrm = 2
  set_vxrm(2);
  VFIX_PREP(m8, v8, v16, v24);
  VSET(-1, e32, m8);
  VFIX_RUN(sat, "vaaddu.vv v8, v16, v24");
  VFIX_CMP(7, FIX_AADDU, 32, m8, v8, 0, 0, 0, 2, sat);

  // .vv, SEW = 8, LMUL = 1/4, vxrm = 3
  set_vxrm(3);
  VFIX_PREP(mf4, v1, v2, v3);
  VSET(-1, e8, mf4);
  VFIX_RUN(sat, "vaaddu.vv v1, v2, v3");
  VFIX_CMP(8, FIX_AADDU, 8, mf4, v1, 0, 0, 0, 3, sat);

  // .vv, SEW = 16, LMUL = 1/2, masked, vxrm = 0
  set_vxrm(0);
  VFIX_PREP(mf2, v1, v2, v3);
  VSET(-1, e16, mf2);
  VFIX_RUN(sat, "vaaddu.vv v1, v2, v3, v0.t");
  VFIX_CMP(9, FIX_AADDU, 16, mf2, v1, 0, 0, 1, 0, sat);

  // .vx, SEW = 32, LMUL = 4, masked, vxrm = 1
  set_vxrm(1);
  VFIX_PREP(m4, v8, v16, v24);
  VSET(-1, e32, m4);
  scalar = 0x80000005;
  VFIX_RUN(sat, "vaaddu.vx v8, v16, %1, v0.t", "r"(scalar));
  VFIX_CMP(10, FIX_AADDU, 32, m4, v8, 1, scalar, 1, 1, sat);

  // .vx, SEW = 8, LMUL = 2, vxrm = 3
  set_vxrm(3);
  VFIX_PREP(m2, v8, v16, v24);
  VSET(-1, e8, m2);
  scalar = 0x17f;
  VFIX_RUN(sat, "vaaddu.vx v8, v16, %1", "r"(scalar));
  VFIX_CMP(11, FIX_AADDU, 8, m2, v8, 1, scalar, 0, 3, sat);
}

// RS5: a csrw of vxrm right before the instruction sets its rounding mode
// (rne, then rdn)
void TEST_CASE6(void) {
  VSET(4, e8, m1);
  VLOAD_8(v1, 1, 1, 3, 5);
  VLOAD_8(v2, 0, 2, 0, 2);
  asm volatile("csrwi vxrm, 1\n\tvaaddu.vv v3, v1, v2");
  VCMP_U8(12, v3, 0, 2, 2, 4);
  asm volatile("csrwi vxrm, 2\n\tvaaddu.vv v3, v1, v2");
  VCMP_U8(13, v3, 0, 1, 1, 3);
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
