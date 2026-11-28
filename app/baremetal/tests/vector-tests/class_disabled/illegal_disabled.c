// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Runs with every vector class parameter of the existing instructions set to
// 0 (see vector_regression.py). Instructions of a disabled class must raise
// an illegal-instruction trap; the remaining ones must still execute.

#include <stdint.h>

#include "vector_macros.h"

void TEST_CASE1(void) {
  VSET(16, e8, m1);
  EXPECT_ILLEGAL(1, 0x262180d7); // vand.vv v1, v2, v3 (VLogicEnable)
  EXPECT_ILLEGAL(2, 0x2a21b0d7); // vor.vi v1, v2, 3 (VLogicEnable)
  EXPECT_ILLEGAL(3, 0x2e25c0d7); // vxor.vx v1, v2, a1 (VLogicEnable)
  EXPECT_ILLEGAL(4, 0x122180d7); // vminu.vv v1, v2, v3 (VMinMaxEnable)
  EXPECT_ILLEGAL(5, 0x1e25c0d7); // vmax.vx v1, v2, a1 (VMinMaxEnable)
  EXPECT_ILLEGAL(6, 0x5c2180d7); // vmerge.vvm v1, v2, v3, v0 (VMergeEnable)
  EXPECT_ILLEGAL(7, 0x8221a0d7); // vdivu.vv v1, v2, v3 (VDivEnable)
  EXPECT_ILLEGAL(8, 0x8e25e0d7); // vrem.vx v1, v2, a1 (VDivEnable)
  EXPECT_ILLEGAL(9, 0x0621a0d7); // vredand.vs v1, v2, v3 (VRedLogicEnable)
  EXPECT_ILLEGAL(10, 0x0e21a0d7); // vredxor.vs v1, v2, v3 (VRedLogicEnable)
  EXPECT_ILLEGAL(11, 0x1221a0d7); // vredminu.vs v1, v2, v3 (VRedMinMaxEnable)
  EXPECT_ILLEGAL(12, 0x1e21a0d7); // vredmax.vs v1, v2, v3 (VRedMinMaxEnable)
  EXPECT_ILLEGAL(13, 0x0221a0d7); // vredsum.vs v1, v2, v3 (VRedSumEnable)
  EXPECT_LEGAL(14, 0x022180d7); // vadd.vv v1, v2, v3
  EXPECT_LEGAL(15, 0x5e0180d7); // vmv.v.v v1, v3
  EXPECT_LEGAL(16, 0x9621a0d7); // vmul.vv v1, v2, v3
  EXPECT_ILLEGAL(17, 0x402180d7); // vadc.vvm v1, v2, v3, v0 (VCarryEnable)
  EXPECT_ILLEGAL(18, 0x4825c0d7); // vsbc.vxm v1, v2, a1, v0 (VCarryEnable)
  EXPECT_ILLEGAL(19, 0x442180d7); // vmadc.vvm v1, v2, v3, v0 (VCarryEnable)
  EXPECT_ILLEGAL(20, 0x4e2180d7); // vmsbc.vv v1, v2, v3 (VCarryEnable)
  EXPECT_ILLEGAL(21, 0xc62180d7); // vwredsum.vs v1, v2, v3 (VRedSumEnable)
  EXPECT_ILLEGAL(22, 0xc22180d7); // vwredsumu.vs v1, v2, v3 (VRedSumEnable)
  EXPECT_ILLEGAL(23, 0x5220a0d7); // vmsbf.m v1, v2 (VMaskBitsEnable)
  EXPECT_ILLEGAL(24, 0x522120d7); // vmsof.m v1, v2 (VMaskBitsEnable)
  EXPECT_LEGAL(25, 0x6621a0d7); // vmand.mm v1, v2, v3 (no class parameter)
  EXPECT_LEGAL(26, 0x7e21a0d7); // vmxnor.mm v1, v2, v3 (no class parameter)
  EXPECT_ILLEGAL(27, 0x422825d7); // vcpop.m a1, v2 (VMaskBitsEnable)
  EXPECT_ILLEGAL(28, 0x4228a5d7); // vfirst.m a1, v2 (VMaskBitsEnable)
  EXPECT_ILLEGAL(29, 0x522820d7); // viota.m v1, v2 (VMaskBitsEnable)
  EXPECT_ILLEGAL(30, 0x5208a0d7); // vid.v v1 (VMaskBitsEnable)
  EXPECT_ILLEGAL(31, 0x3a25c0d7); // vslideup.vx v1, v2, a1 (VSlideEnable)
  EXPECT_ILLEGAL(32, 0x3a21b0d7); // vslideup.vi v1, v2, 3 (VSlideEnable)
  EXPECT_ILLEGAL(33, 0x3e25c0d7); // vslidedown.vx v1, v2, a1 (VSlideEnable)
  EXPECT_ILLEGAL(34, 0x3e21b0d7); // vslidedown.vi v1, v2, 3 (VSlideEnable)
  EXPECT_ILLEGAL(35, 0x3a25e0d7); // vslide1up.vx v1, v2, a1 (VSlideEnable)
  EXPECT_ILLEGAL(36, 0x3e25e0d7); // vslide1down.vx v1, v2, a1 (VSlideEnable)
  EXPECT_ILLEGAL(37, 0x322180d7); // vrgather.vv v1, v2, v3 (VGatherEnable)
  EXPECT_ILLEGAL(38, 0x3225c0d7); // vrgather.vx v1, v2, a1 (VGatherEnable)
  EXPECT_ILLEGAL(39, 0x3221b0d7); // vrgather.vi v1, v2, 3 (VGatherEnable)
  EXPECT_ILLEGAL(40, 0x3a2180d7); // vrgatherei16.vv v1, v2, v3 (VGatherEnable)
  EXPECT_ILLEGAL(41, 0x5e21a0d7); // vcompress.vm v1, v2, v3 (VGatherEnable)
  EXPECT_ILLEGAL(42, 0x822180d7); // vsaddu.vv v1, v2, v3 (VFixedPointEnable)
  EXPECT_ILLEGAL(43, 0x8221b0d7); // vsaddu.vi v1, v2, 3 (VFixedPointEnable)
  EXPECT_ILLEGAL(44, 0x8625c0d7); // vsadd.vx v1, v2, a1 (VFixedPointEnable)
  EXPECT_ILLEGAL(45, 0x8a2180d7); // vssubu.vv v1, v2, v3 (VFixedPointEnable)
  EXPECT_ILLEGAL(46, 0x8e25c0d7); // vssub.vx v1, v2, a1 (VFixedPointEnable)
  EXPECT_ILLEGAL(47, 0x2221a0d7); // vaaddu.vv v1, v2, v3 (VFixedPointEnable)
  EXPECT_ILLEGAL(48, 0x2625e0d7); // vaadd.vx v1, v2, a1 (VFixedPointEnable)
  EXPECT_ILLEGAL(49, 0x2a21a0d7); // vasubu.vv v1, v2, v3 (VFixedPointEnable)
  EXPECT_ILLEGAL(50, 0x2e25e0d7); // vasub.vx v1, v2, a1 (VFixedPointEnable)
  EXPECT_ILLEGAL(51, 0xaa2180d7); // vssrl.vv v1, v2, v3 (VFixedPointEnable)
  EXPECT_ILLEGAL(52, 0xae25c0d7); // vssra.vx v1, v2, a1 (VFixedPointEnable)
  EXPECT_ILLEGAL(53, 0xba21b0d7); // vnclipu.wi v1, v2, 3 (VFixedPointEnable)
  EXPECT_ILLEGAL(54, 0xbe25c0d7); // vnclip.wx v1, v2, a1 (VFixedPointEnable)
  EXPECT_ILLEGAL(55, 0x9e2180d7); // vsmul.vv v1, v2, v3 (VFixedPointEnable)
  EXPECT_ILLEGAL(56, 0x9e25c0d7); // vsmul.vx v1, v2, a1 (VFixedPointEnable)
  VSET(16, e8, m1);
  EXPECT_ILLEGAL(57, 0x06250087); // vluxei8.v v1, (a0), v2 (VIndexedMemEnable)
  EXPECT_ILLEGAL(58, 0x0e250087); // vloxei8.v v1, (a0), v2 (VIndexedMemEnable)
  EXPECT_ILLEGAL(59, 0x062500a7); // vsuxei8.v v1, (a0), v2 (VIndexedMemEnable)
  EXPECT_ILLEGAL(60, 0x0e2500a7); // vsoxei8.v v1, (a0), v2 (VIndexedMemEnable)
  EXPECT_LEGAL(61, 0x0a050087); // vlse8.v v1, (a0), x0
  EXPECT_ILLEGAL(62, 0x22050107); // vlseg2e8.v v2, (a0) (VSegmentEnable)
  EXPECT_ILLEGAL(63, 0x2a050107); // vlsseg2e8.v v2, (a0), x0 (VSegmentEnable)
  EXPECT_ILLEGAL(64, 0x22050127); // vsseg2e8.v v2, (a0) (VSegmentEnable)
  EXPECT_LEGAL(65, 0x22850107); // vl2re8.v v2, (a0) (whole register, nf = 1)
  EXPECT_ILLEGAL(66, 0x23050107); // vlseg2e8ff.v v2, (a0) (VSegmentEnable)
  EXPECT_LEGAL(67, 0x03050087); // vle8ff.v v1, (a0)
}

int main(void) {
  INIT_CHECK();
  enable_vec();

  TEST_CASE1();

  EXIT_CHECK();
}
