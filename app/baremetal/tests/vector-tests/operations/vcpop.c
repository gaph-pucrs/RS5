// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: vpopc.m (the name before RVV 1.0) written as vcpop.m and
// enable_fp() removed.
// The counts of cases 2 to 7 depend on VLEN, which caps vl: they are checked
// against mpop_reference, the count of the active source bits below vl saved
// by MPOP_SAVE.
// The last test case is RS5's: SEW = 32 and LMUL = 8 (several parts per
// register group), masked; vl < VLMAX with source bits past vl; vl = 0;
// fractional LMUL.

#include "vector_macros.h"

// masked
void TEST_CASE1(void) {
  VSET(4, e32, m1);
  VCLEAR(v2);
  VLOAD_32(v2, 7, 0, 0, 0);
  VLOAD_32(v0, 5, 0, 0, 0);
  volatile uint32_t scalar = 1337;
  volatile uint32_t OUP[] = {0, 0, 0, 0};
  asm volatile("vcpop.m %[A], v2, v0.t \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(1, OUP[0], 2);

  VSET(32, e32, m1);
  VLOAD_32(v8, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F, 0xFFFFFFF7FFFFFFFF, 0x88,
           0x1, 0x1F, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F, 0xFFFFFFF7FFFFFFFF,
           0x88, 0x1, 0x1F, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_32(v0, 0xffffffffffffffff, 0xfffffffffffffff7, 0xffffffffffffffff,
           0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff,
           0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff,
           0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff,
           0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff,
           0xefffffffffffffff, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  VSET(1024, e8, m8);
  MPOP_SAVE(v8);
  asm volatile("vcpop.m %[A], v8, v0.t \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(2, OUP[0], mpop_reference(1));
}

// unmasked
void TEST_CASE2(void) {
  VSET(4, e32, m1);
  VLOAD_32(v2, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F);
  volatile uint32_t scalar = 1337;
  volatile uint32_t OUP[] = {0, 0, 0, 0};
  VSET(128, e32, m2);
  MPOP_SAVE(v2);
  asm volatile("vcpop.m %[A], v2 \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(3, OUP[0], mpop_reference(0));

  VSET(8, e32, m1);
  VLOAD_32(v0, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F, 0xFFFFFFF7FFFFFFFF, 0x88,
           0x1, 0x1F);
  VSET(256, e8, m8);
  MPOP_SAVE(v0);
  asm volatile("vcpop.m %[A], v0 \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(4, OUP[0], mpop_reference(0));

  VSET(16, e32, m1);
  VLOAD_32(v0, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F, 0xFFFFFFF7FFFFFFFF, 0x88,
           0x1, 0x1F, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F, 0xFFFFFFF7FFFFFFFF,
           0x88, 0x1, 0x1F);
  VSET(1024, e8, m8);
  MPOP_SAVE(v0);
  asm volatile("vcpop.m %[A], v0 \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(5, OUP[0], mpop_reference(0));

  VSET(8, e32, m1);
  VLOAD_32(v2, 0xFFFFFFF7FFFFFFFF, 0x88, 0x1, 0x1F, 0xFFFFFFF7FFFFFFFF, 0x88,
           0x1, 0x1F);
  VSET(256, e8, m1);
  MPOP_SAVE(v2);
  asm volatile("vcpop.m %[A], v2 \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(6, OUP[0], mpop_reference(0));

  VSET(2, e32, m1);
  VLOAD_8(v2, 0xFF, 0x88);
  VSET(16, e16, m1);
  MPOP_SAVE(v2);
  asm volatile("vcpop.m %[A], v2 \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(7, OUP[0], mpop_reference(0));

  VSET(4, e32, m1);
  VLOAD_32(v2, 0xF, 0, 0, 0);
  asm volatile("vcpop.m %[A], v2 \n"
               "sw %[A], (%1) \n"
               :
               : [A] "r"(scalar), "r"(OUP));
  XCMP(8, OUP[0], 4);
}

void TEST_CASE3() {
  volatile uint32_t scalar = 1337;
  volatile uint32_t OUP[] = {0, 0, 0, 0};
  VSET(16, e8, m1);
  VLOAD_8(v3, 0x5A, 0x00, 0x81, 0xFF, 0x00, 0x10, 0x00, 0x00, 0x01, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x80, 0x40);
  VLOAD_8(v0, 0xF0, 0xFF, 0x0F, 0x55, 0xFF, 0xEF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
          0xFF, 0xFF, 0xFF, 0x7F, 0xFF);
  // SEW = 32, LMUL = 8: one part of VLENB / 4 bits per cycle, vl = 29
  VSET(29, e32, m8);
  __asm__ volatile("vcpop.m %[A], v3, v0.t \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(9, OUP[0], 6);
  // SEW = 8, LMUL = 8, vl = 120: the bits past vl are not counted
  VSET(120, e8, m8);
  __asm__ volatile("vcpop.m %[A], v3 \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(10, OUP[0], 17);
  // vl = 0 counts nothing
  asm volatile("vsetivli zero, 0, e8, m1, ta, ma");
  __asm__ volatile("vcpop.m %[A], v3 \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(11, OUP[0], 0);
  // LMUL = 1/4, vl = 3
  VSET(3, e8, mf4);
  __asm__ volatile("vcpop.m %[A], v3 \n"
                   "sw %[A], (%1) \n"
                   :
                   : [A] "r"(scalar), "r"(OUP));
  XCMP(12, OUP[0], 1);
}

int main(void) {
  INIT_CHECK();
  enable_vec();
  TEST_CASE1();
  TEST_CASE2();
  TEST_CASE3();
  EXIT_CHECK();
}
