// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: enable_fp() removed.
// The last test case is RS5's: the first set bit in a later part of the
// register group (SEW = 32, LMUL = 4), masked with an earlier inactive set
// bit, the only set bit past vl and vl = 0.

#include "vector_macros.h"

void TEST_CASE1() {
  VSET(4, e32, m1);
  VLOAD_32(v2, 3);
  VLOAD_32(v0, 2, 0, 0, 0);
  volatile uint32_t scalar = 1337;
  volatile uint32_t OUP[] = {0};
  __asm__ volatile("vfirst.m %[A], v2, v0.t \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(1, OUP[0], 1);
}

void TEST_CASE2() {
  VSET(4, e32, m1);
  VLOAD_32(v2, 1, 2, 3, 4);
  VLOAD_32(v0, 0, 0, 0, 0);
  volatile int32_t scalar = 1337;
  volatile int32_t OUP[] = {0};
  __asm__ volatile("vfirst.m %[A], v2, v0.t \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(2, OUP[0], -1);
}

void TEST_CASE3() {
  volatile int32_t scalar = 1337;
  volatile int32_t OUP[] = {0};
  VSET(16, e8, m1);
  VLOAD_8(v3, 0x00, 0x02, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x00, 0x00);
  VLOAD_8(v0, 0xFF, 0xFD, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
          0xFF, 0xFF, 0xFF, 0xFF, 0xFF);
  VLOAD_8(v5, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x00, 0x00);
  // SEW = 32, LMUL = 4: the first set bit (9) is in a later part (the third
  // at VLEN = 128)
  VSET(16, e32, m4);
  __asm__ volatile("vfirst.m %[A], v3 \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(3, OUP[0], 9);
  // masked: bit 9 is inactive, the first active set bit is 20
  VSET(32, e8, m2);
  __asm__ volatile("vfirst.m %[A], v3, v0.t \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(4, OUP[0], 20);
  // the only set bit (31) is past vl = 31
  VSET(31, e8, m2);
  __asm__ volatile("vfirst.m %[A], v5 \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(5, OUP[0], -1);
  // vl = 0
  asm volatile("vsetivli zero, 0, e8, m1, ta, ma");
  __asm__ volatile("vfirst.m %[A], v3 \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(6, OUP[0], -1);
}

int main(void) {
  INIT_CHECK();
  enable_vec();
  TEST_CASE1();
  TEST_CASE2();
  TEST_CASE3();
  EXIT_CHECK();
}
