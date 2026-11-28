// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Muhammad Ijaz
//
// RS5 port: without enable_fp (no F); the 2*SEW source is loaded with SEW
// equal to its EEW, since RS5 loads still take EEW = SEW. The last two test
// cases are RS5's (cases 7 to 16).

#include "vector_macros.h"

void TEST_CASE1() {
  VSET(4, e8, m1);
  VSET(4, e16, m2);
  VLOAD_16(v2, 800, 65535, -50, 25);
  VSET(4, e8, m1);
  VLOAD_8(v4, 7, 7, 7, 7);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vnclipu.wv v1, v2, v4");
  VCMP_U8(1, v1, 6, 0xff, 0xff, 0);
}

void TEST_CASE2() {
  VSET(4, e8, m1);
  VSET(4, e16, m2);
  VLOAD_16(v2, 800, 65535, -50, 25);
  VSET(4, e8, m1);
  VLOAD_8(v4, 7, 7, 7, 7);
  VLOAD_8(v0, 0x5, 0, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vnclipu.wv v1, v2, v4, v0.t");
  VCMP_U8(2, v1, 6, 0, 0xff, 0);
}

void TEST_CASE3() {
  VSET(4, e8, m1);
  VSET(4, e16, m2);
  VLOAD_16(v2, 800, 65535, -50, 25);
  VSET(4, e8, m1);
  int8_t scalar = 7;
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vnclipu.wx v1, v2, %[A]" ::[A] "r"(scalar));
  VCMP_U8(3, v1, 6, 0xff, 0xff, 0);
}

void TEST_CASE4() {
  VSET(4, e8, m1);
  VSET(4, e16, m2);
  VLOAD_16(v2, 800, 65535, -50, 25);
  VSET(4, e8, m1);
  int8_t scalar = 7;
  VLOAD_8(v0, 0x5, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vnclipu.wx v1, v2, %[A], v0.t" ::[A] "r"(scalar));
  VCMP_U8(4, v1, 6, 0, 0xff, 0);
}

void TEST_CASE5() {
  VSET(4, e8, m1);
  VSET(4, e16, m2);
  VLOAD_16(v2, 800, 65535, -50, 25);
  VSET(4, e8, m1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vnclipu.wi v1, v2, 7");
  VCMP_U8(5, v1, 6, 0xff, 0xff, 0);
}

void TEST_CASE6() {
  VSET(4, e8, m1);
  VSET(4, e16, m2);
  VLOAD_16(v2, 800, 65535, -50, 25);
  VSET(4, e8, m1);
  VLOAD_8(v0, 0x5, 0, 0, 0);
  VCLEAR(v1);
  __asm__ volatile("csrw vxrm, 2");
  __asm__ volatile("vnclipu.wi v1, v2, 7, v0.t");
  VCMP_U8(6, v1, 6, 0, 0xff, 0);
}

// RS5: vnclipu over register groups of LMUL 1/4 to 4 at any VLEN, .wv, .wx
// and .wi, masked and with vl < VLMAX, in the four rounding modes, with
// vxsat read right after the instruction. Checked up to VLMAX by VFIX_CMP.
void TEST_CASE7(void) {
  unsigned long sat;
  uint32_t scalar;

  // .wv, SEW = 8, LMUL = 1, vxrm = 0
  set_vxrm(0);
  VFIX_PREP_WIDE(m1, m2, v8, v16, v24);
  VSET(-1, e8, m1);
  VFIX_RUN(sat, "vnclipu.wv v8, v16, v24");
  VFIX_CMP(7, FIX_NCLIPU, 8, m1, v8, 0, 0, 0, 0, sat);

  // .wv, SEW = 16, LMUL = 2, masked, vl = VLMAX - 3, vxrm = 1
  set_vxrm(1);
  VFIX_PREP_WIDE(m2, m4, v8, v16, v24);
  VSET(-1, e16, m2);
  VSET(current_vl() - 3, e16, m2);
  VFIX_RUN(sat, "vnclipu.wv v8, v16, v24, v0.t");
  VFIX_CMP(8, FIX_NCLIPU, 16, m2, v8, 0, 0, 1, 1, sat);

  // .wv, SEW = 16, LMUL = 4, vxrm = 2
  set_vxrm(2);
  VFIX_PREP_WIDE(m4, m8, v8, v16, v24);
  VSET(-1, e16, m4);
  VFIX_RUN(sat, "vnclipu.wv v8, v16, v24");
  VFIX_CMP(9, FIX_NCLIPU, 16, m4, v8, 0, 0, 0, 2, sat);

  // .wv, SEW = 8, LMUL = 1/4, vxrm = 3
  set_vxrm(3);
  VFIX_PREP_WIDE(mf4, mf2, v1, v2, v3);
  VSET(-1, e8, mf4);
  VFIX_RUN(sat, "vnclipu.wv v1, v2, v3");
  VFIX_CMP(10, FIX_NCLIPU, 8, mf4, v1, 0, 0, 0, 3, sat);

  // .wv, SEW = 16, LMUL = 1/2, masked, vxrm = 0
  set_vxrm(0);
  VFIX_PREP_WIDE(mf2, m1, v1, v2, v3);
  VSET(-1, e16, mf2);
  VFIX_RUN(sat, "vnclipu.wv v1, v2, v3, v0.t");
  VFIX_CMP(11, FIX_NCLIPU, 16, mf2, v1, 0, 0, 1, 0, sat);

  // .wx, SEW = 16, LMUL = 1, masked, vxrm = 1
  set_vxrm(1);
  VFIX_PREP_WIDE(m1, m2, v8, v16, v24);
  VSET(-1, e16, m1);
  scalar = 0x13;
  VFIX_RUN(sat, "vnclipu.wx v8, v16, %1, v0.t", "r"(scalar));
  VFIX_CMP(12, FIX_NCLIPU, 16, m1, v8, 1, scalar, 1, 1, sat);

  // .wx, SEW = 8, LMUL = 2, vxrm = 3
  set_vxrm(3);
  VFIX_PREP_WIDE(m2, m4, v8, v16, v24);
  VSET(-1, e8, m2);
  scalar = 0x29;
  VFIX_RUN(sat, "vnclipu.wx v8, v16, %1", "r"(scalar));
  VFIX_CMP(13, FIX_NCLIPU, 8, m2, v8, 1, scalar, 0, 3, sat);

  // .wi, SEW = 16, LMUL = 1, vl = VLMAX - 3, vxrm = 2
  set_vxrm(2);
  VFIX_PREP_WIDE(m1, m2, v1, v2, v4);
  VSET(-1, e16, m1);
  VSET(current_vl() - 3, e16, m1);
  VFIX_RUN(sat, "vnclipu.wi v1, v2, 5");
  VFIX_CMP(14, FIX_NCLIPU, 16, m1, v1, 1, 5, 0, 2, sat);
}

// RS5: vxsat comes from the clipped elements as packed into vd: only
// element 5 saturates, whose 2*SEW source bytes are past those written; then
// only the masked-off element 1 does, whose source bytes are those of the
// active elements 2 and 3
void TEST_CASE8(void) {
  unsigned long sat;
  VSET(8, e16, m1);
  VLOAD_16(v8, 1, 2, 3, 4, 5, 0x1234, 7, 8);
  VSET(8, e8, m1);
  asm volatile("csrwi vxsat, 0\n\tvnclipu.wi v4, v8, 0\n\tcsrr %0, vxsat" : "=r"(sat));
  check_vxsat(15, sat, 1);

  VSET(8, e16, m1);
  VLOAD_16(v8, 1, 0x1234, 3, 4, 5, 6, 7, 8);
  VSET(8, e8, m1);
  VLOAD_8(v0, 0xFD);
  asm volatile("csrwi vxsat, 0\n\tvnclipu.wi v4, v8, 0, v0.t\n\tcsrr %0, vxsat" : "=r"(sat));
  check_vxsat(16, sat, 0);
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
  EXIT_CHECK();
}
