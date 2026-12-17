// Copyright 2021 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Matheus Cavalcante <matheusd@iis.ee.ethz.ch>
//         Basile Bougenot <bbougenot@student.ethz.ch>
//
// RS5 port: the cases with SEW = 64 commented out (not in Zve32x),
// enable_fp() removed and VCLEAR_AT_ONE written as vmv.v.i -1.
// TEST_CASE6 is RS5's: masked with vl < VLMAX and the masked-off and tail
// bits keeping the old vd, source bits past vl ignored, no active set
// bit, sources not aligned to LMUL and vd = v0 unmasked.

#include "vector_macros.h"

void TEST_CASE1() {
  VSET(16, e8, m1);
  VLOAD_8(v3, 8, 0, 0, 0, 0, 0, 0, 0);
  asm volatile("vmsbf.m v2, v3");
  VSET(2, e8, m1);
  VCMP_U8(1, v2, 7, 0);
}

void TEST_CASE2() {
  VSET(16, e8, m1);
  VLOAD_8(v3, 4, 0, 0, 0, 0, 0, 0, 0);
  asm volatile("vmsbf.m v2, v3");
  VSET(2, e8, m1);
  VCMP_U8(2, v2, 3, 0);
}

void TEST_CASE3() {
  VSET(16, e8, m1);
  VLOAD_8(v3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  asm volatile("vmsbf.m v2, v3");
  VSET(2, e8, m1);
  VCMP_U8(3, v2, 0xff, 0xff);

  VSET(16, e8, m1);
  VLOAD_8(v3, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  asm volatile("vmsbf.m v2, v3");
  VSET(2, e8, m1);
  VCMP_U8(4, v2, 0, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 0x08, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  VSET(16, e32, m1);
  asm volatile("vmsbf.m v2, v3");
  VSET(2, e8, m1);
  VCMP_U8(5, v2, 0x07, 0x00);

  // VSET(8, e64, m2);
  // VLOAD_64(v4, 0, 0, 0, 0, 0, 1, 0, 0);
  // VSET(512, e8, m2);
  // asm volatile("vmsbf.m v2, v4");
  // VSET(16, e32, m2);
  // VCMP_U32(6, v2, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff,
  //          0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0, 0, 0,
  //          0, 0, 0);

  // VSET(16, e64, m2);
  // VLOAD_64(v4, 0, 0, 0, 0, 0, 1, 0, 0, 1685, 0, 0, 1, 0, 0, 0, 0);
  // VSET(1024, e8, m2);
  // asm volatile("vmsbf.m v2, v4");
  // VSET(32, e32, m2);
  // VCMP_U32(7, v2, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff,
  //          0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0, 0, 0,
  //          0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
}

void TEST_CASE4() {
  VSET(16, e8, m1);
  VLOAD_8(v3, 8, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 3, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  VSET(2, e8, m1);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VCMP_U8(8, v2, 3, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 8, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 5, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  VSET(16, e8, m1);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(9, v2, 5, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 0x18, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 0xf7, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(10, v2, 0x07, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 0x18, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 0xef, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(11, v2, 0x07, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 0x8, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 0xf7, 0xff, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(12, v2, 0xf7, 0xff);

  VSET(16, e8, m1);
  VLOAD_8(v3, 0x38, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 0xf7, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(13, v2, 0x7, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 8, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 5, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  VSET(16, e8, m1);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VCMP_U8(14, v2, 5, 0);
}

void TEST_CASE5() {
  VSET(16, e8, m1);
  VLOAD_8(v3, 8, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 11, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(15, v2, 3, 0);

  VSET(16, e8, m1);
  VLOAD_8(v3, 8, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 11, 0, 0, 0, 0, 0, 0, 0);
  asm volatile("vmv.v.i v2, -1");
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(2, e8, m1);
  VCMP_U8(16, v2, 0xf7, 0xff);

  VSET(8, e8, m1);
  VLOAD_8(v3, 0x94, 0, 0, 0, 0, 0, 0, 0);
  VLOAD_8(v0, 0xC3, 0, 0, 0, 0, 0, 0, 0);
  VCLEAR(v2);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(1, e8, m1);
  VCMP_U8(17, v2, 0x43);
}

void TEST_CASE6() {
  VSET(16, e8, m1);
  VLOAD_8(v3, 0x00, 0x20, 0x04, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x00, 0x00);
  VLOAD_8(v0, 0xFF, 0xDF, 0xFF, 0xFF, 0xFF, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55,
          0x55, 0x55, 0x55, 0x55, 0x55);
  VLOAD_8(v2, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A,
          0x5A, 0x5A, 0x5A, 0x5A, 0x5A);
  VSET(37, e8, m4);
  asm volatile("vmsbf.m v2, v3, v0.t");
  VSET(16, e8, m1);
  VCMP_U8(18, v2, 0xFF, 0xDF, 0x03, 0x00, 0x40, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A,
          0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A);

  VSET(16, e8, m1);
  VLOAD_8(v5, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x00, 0x00);
  VLOAD_8(v1, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A,
          0x5A, 0x5A, 0x5A, 0x5A, 0x5A);
  VSET(20, e32, m8);
  asm volatile("vmsbf.m v1, v5");
  VSET(16, e8, m1);
  VCMP_U8(19, v1, 0xFF, 0xFF, 0x5F, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A,
          0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A);

  VSET(16, e8, m1);
  VLOAD_8(v3, 0x0C, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x00, 0x00);
  VLOAD_8(v0, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A,
          0x5A, 0x5A, 0x5A, 0x5A, 0x5A);
  VSET(3, e8, mf4);
  asm volatile("vmsbf.m v0, v3");
  VSET(16, e8, m1);
  VCMP_U8(20, v0, 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A,
          0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A);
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
