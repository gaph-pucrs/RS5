// Copyright 2026 GAPH - PUCRS
// SPDX-License-Identifier: SHL-0.51
//
// Illegal-instruction tests for the Zve32x conformance baseline (P0).
// Each case executes one raw instruction word and checks that it raised an
// illegal-instruction trap (mcause = 2, mtval = the instruction) or, for the
// legal cases, that it did not trap. The trap handler lives in test.S.

#include <stdint.h>

#include "vector_macros.h"

// Reserved and unsupported encodings, rejected by the decoder
void TEST_CASE1(void) {
  VSET(16, e8, m1);
  EXPECT_ILLEGAL(1, 0x362180d7); // OPIVV funct6 001101 (unassigned)
  EXPECT_ILLEGAL(2, 0x0e2180d7); // vrsub.vv (no .vv form)
  EXPECT_ILLEGAL(3, 0x1221b0d7); // vminu.vi (no .vi form)
  EXPECT_ILLEGAL(4, 0x6a21b0d7); // vmsltu.vi (no .vi form)
  EXPECT_ILLEGAL(5, 0x7a2180d7); // vmsgtu.vv (no .vv form)
  EXPECT_ILLEGAL(6, 0x0225e0d7); // vredsum.vx (no .vx form)
  EXPECT_ILLEGAL(7, 0xfe21b0d7); // OPIVI funct6 111111 (unassigned)
  EXPECT_ILLEGAL(8, 0x3a21a0d7); // vslide1up.vv (no .vv form)
  EXPECT_ILLEGAL(9, 0x4220a5d7); // vmv.x.s with vs1 != 0
  EXPECT_ILLEGAL(10, 0x402025d7); // vmv.x.s with vm = 0
  EXPECT_ILLEGAL(11, 0x4225e0d7); // vmv.s.x with vs2 != 0
  EXPECT_ILLEGAL(12, 0x5e2180d7); // vmv.v.v with vs2 != 0
  EXPECT_ILLEGAL(13, 0x9e413157); // vmv<nr>r.v with nr = 3
  EXPECT_ILLEGAL(14, 0x9e20b0d7); // vmv2r.v v1, v2 (vd not aligned)
  EXPECT_ILLEGAL(15, 0x9e30b157); // vmv2r.v v2, v3 (vs2 not aligned)
  EXPECT_ILLEGAL(16, 0x9c2030d7); // vmv1r.v with vm = 0
  EXPECT_LEGAL(17, 0x9e2000d7); // vsmul.vv v1, v2, v0 (funct6 100111 is vmv<nr>r only as .vi)
  EXPECT_ILLEGAL(18, 0x82d675d7); // vsetvl with funct7 != 1000000
  EXPECT_ILLEGAL(19, 0x00110057); // vadd.vv v0, v1, v2, v0.t (vd = v0)
  EXPECT_ILLEGAL(20, 0x5c110057); // vmerge.vvm v0, v1, v2, v0 (vd = v0)
  EXPECT_ILLEGAL(21, 0x00052087); // flw (LOAD-FP width 010)
  EXPECT_ILLEGAL(22, 0x00152027); // fsw (STORE-FP width 010)
  EXPECT_ILLEGAL(23, 0x00053087); // fld (LOAD-FP width 011)
  EXPECT_ILLEGAL(24, 0x00051087); // LOAD-FP width 001
  EXPECT_ILLEGAL(25, 0x00054087); // LOAD-FP width 100
  EXPECT_ILLEGAL(26, 0x02057087); // vle64.v (EEW = 64)
  EXPECT_ILLEGAL(27, 0x020570a7); // vse64.v (EEW = 64)
  EXPECT_ILLEGAL(28, 0x12050087); // vle8.v with mew = 1
  EXPECT_LEGAL(29, 0x22050107); // vlseg2e8.v v2, (a0)
  EXPECT_LEGAL(30, 0x2a050107); // vlsseg2e8.v v2, (a0), x0
  EXPECT_LEGAL(31, 0x22050127); // vsseg2e8.v v2, (a0)
  // Fault-only-first is legal in Zve32x and runs on Sail; RS5 traps until it is implemented
  SKIP_ON_SAIL(EXPECT_ILLEGAL(32, 0x03050087)); // vle8ff.v
  EXPECT_ILLEGAL(33, 0x02150087); // unit-stride load lumop 00001
  EXPECT_ILLEGAL(34, 0x030500a7); // unit-stride store sumop 10000
  EXPECT_ILLEGAL(35, 0x42850207); // vl3re8.v (nf = 2)
  EXPECT_ILLEGAL(36, 0x22850087); // vl2re8.v v1 (vd not aligned)
  EXPECT_ILLEGAL(37, 0x00850087); // vl1re8.v with vm = 0
  EXPECT_ILLEGAL(38, 0x028550a7); // vs1r.v with width 101
  EXPECT_ILLEGAL(39, 0x228500a7); // vs2r.v v1 (vs3 not aligned)
  EXPECT_ILLEGAL(40, 0x02b55087); // vlm.v with width 101
  EXPECT_ILLEGAL(41, 0x00b50087); // vlm.v with vm = 0
  EXPECT_ILLEGAL(42, 0x22b50107); // vlm.v with nf = 1
  EXPECT_ILLEGAL(43, 0x00050007); // vle8.v v0, (a0), v0.t (vd = v0)
  EXPECT_ILLEGAL(44, 0x04250007); // vluxei8.v v0, (a0), v2, v0.t (vd = v0)
  EXPECT_LEGAL(45, 0x022180d7); // vadd.vv v1, v2, v3
  EXPECT_LEGAL(46, 0x60110057); // vmseq.vv v0, v1, v2, v0.t (mask dest)
  // vredsum.vs v0, v8, v0, v0.t: RVV 1.0 lets a masked reduction write its scalar
  // result to v0; Sail 0.12 traps
  SKIP_ON_SAIL(EXPECT_LEGAL(47, 0x00802057));
  EXPECT_LEGAL(48, 0x422025d7); // vmv.x.s a1, v2
  EXPECT_LEGAL(49, 0x4205e0d7); // vmv.s.x v1, a1
  EXPECT_LEGAL(50, 0x9e40b157); // vmv2r.v v2, v4
  EXPECT_LEGAL(51, 0x02050087); // vle8.v v1, (a0)
  EXPECT_LEGAL(52, 0x00050087); // vle8.v v1, (a0), v0.t
  EXPECT_LEGAL(53, 0x00050027); // vse8.v v0, (a0), v0.t (store data v0)
  EXPECT_LEGAL(54, 0x22850107); // vl2re8.v v2, (a0)
  EXPECT_LEGAL(55, 0x028500a7); // vs1r.v v1, (a0)
  EXPECT_LEGAL(56, 0x02b50087); // vlm.v v1, (a0)
  EXPECT_ILLEGAL(57, 0x422180d7); // vadc.vvm with vm = 1 (reserved)
  EXPECT_ILLEGAL(58, 0x4a2180d7); // vsbc.vvm with vm = 1 (reserved)
  EXPECT_ILLEGAL(59, 0x4822b0d7); // vsbc.vim (no .vi form)
  EXPECT_ILLEGAL(60, 0x40110057); // vadc.vvm v0, v1, v2, v0 (vd = v0)
  EXPECT_ILLEGAL(61, 0x48110057); // vsbc.vvm v0, v1, v2, v0 (vd = v0)
  EXPECT_LEGAL(62, 0x402180d7); // vadc.vvm v1, v2, v3, v0
  EXPECT_LEGAL(63, 0x4025c0d7); // vadc.vxm v1, v2, a1, v0
  EXPECT_LEGAL(64, 0x4022b0d7); // vadc.vim v1, v2, 5, v0
  EXPECT_LEGAL(65, 0x482180d7); // vsbc.vvm v1, v2, v3, v0
  EXPECT_LEGAL(66, 0x4825c0d7); // vsbc.vxm v1, v2, a1, v0
  EXPECT_ILLEGAL(67, 0x4e22b0d7); // vmsbc.vi (no .vi form)
  EXPECT_ILLEGAL(68, 0x4c22b0d7); // vmsbc.vim (no .vi form)
  EXPECT_LEGAL(69, 0x44110057); // vmadc.vvm v0, v1, v2, v0 (mask dest)
  EXPECT_LEGAL(70, 0x462180d7); // vmadc.vv v1, v2, v3
  EXPECT_LEGAL(71, 0x4622b0d7); // vmadc.vi v1, v2, 5
  EXPECT_LEGAL(72, 0x4425c0d7); // vmadc.vxm v1, v2, a1, v0
  EXPECT_LEGAL(73, 0x4c2180d7); // vmsbc.vvm v1, v2, v3, v0
  EXPECT_LEGAL(74, 0x4e25c0d7); // vmsbc.vx v1, v2, a1
  EXPECT_ILLEGAL(75, 0x4a112157); // vzext.vf8 v2, v1 (needs SEW = 64)
  EXPECT_ILLEGAL(76, 0x4a11a157); // vsext.vf8 v2, v1 (needs SEW = 64)
  EXPECT_ILLEGAL(77, 0x4a102157); // VXUNARY0 with vs1 = 00000 (unassigned)
  EXPECT_ILLEGAL(78, 0x4a142157); // VXUNARY0 with vs1 = 01000 (unassigned)
  EXPECT_ILLEGAL(79, 0xc625c0d7); // vwredsum.vx v1, v2, a1 (no .vx form)
  EXPECT_ILLEGAL(80, 0xc221b0d7); // vwredsumu.vi v1, v2, 3 (no .vi form)
  EXPECT_LEGAL(81, 0xc62180d7); // vwredsum.vs v1, v2, v3
  EXPECT_ILLEGAL(82, 0xfa312257); // vwmaccus.vv v4, v2, v3 (no .vv form)
  EXPECT_LEGAL(83, 0xf625e257); // vwmacc.vx v4, a1, v2
}

// Reserved register groups and SEW/LMUL, rejected by the vector unit with
// the current vtype
void TEST_CASE2(void) {
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(101, 0xee432157); // vwmul.vv v2, v4, v6 (widening with SEW = 32)
  VSET(16, e8, m8);
  EXPECT_ILLEGAL(102, 0xee042857); // vwmul.vv v16, v0, v8 (widening with LMUL = 8)
  VSET(16, e8, m2);
  EXPECT_ILLEGAL(103, 0x022200d7); // vadd.vv v1, v2, v4 (vd not aligned)
  EXPECT_ILLEGAL(104, 0x02320157); // vadd.vv v2, v3, v4 (vs2 not aligned)
  EXPECT_ILLEGAL(105, 0x02428157); // vadd.vv v2, v4, v5 (vs1 not aligned)
  EXPECT_ILLEGAL(106, 0x0245c1d7); // vadd.vx v3, v4, a1 (vd not aligned)
  EXPECT_LEGAL(107, 0x0245c157); // vadd.vx v2, v4, a1
  EXPECT_ILLEGAL(108, 0xee852157); // vwmul.vv v2, v8, v10 (vd not aligned to 4)
  EXPECT_ILLEGAL(109, 0xee442257); // vwmul.vv v4, v4, v8 (vs2 in low half of vd)
  EXPECT_ILLEGAL(110, 0xee822257); // vwmul.vv v4, v8, v4 (vs1 in low half of vd)
  EXPECT_LEGAL(111, 0xee642257); // vwmul.vv v4, v6, v8 (vs2 in high half of vd)
  EXPECT_LEGAL(112, 0xee852257); // vwmul.vv v4, v8, v10
  // Reserved overlaps: RS5 traps, Sail does not check them, and RVV 1.0 allows both
  SKIP_ON_SAIL(EXPECT_ILLEGAL(113, 0x622201d7)); // vmseq.vv v3, v2, v4 (vd inside vs2 group)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(114, 0x622202d7)); // vmseq.vv v5, v2, v4 (vd inside vs1 group)
  EXPECT_LEGAL(115, 0x62220157); // vmseq.vv v2, v2, v4 (vd = lowest of vs2)
  EXPECT_LEGAL(116, 0x622200d7); // vmseq.vv v1, v2, v4
  EXPECT_ILLEGAL(117, 0x0230a0d7); // vredsum.vs v1, v3, v1 (vs2 not aligned)
  EXPECT_LEGAL(118, 0x0221a0d7); // vredsum.vs v1, v2, v3
  EXPECT_ILLEGAL(119, 0x5e018157); // vmv.v.v v2, v3 (vs1 not aligned)
  EXPECT_ILLEGAL(120, 0x5e05c1d7); // vmv.v.x v3, a1 (vd not aligned)
  EXPECT_LEGAL(121, 0x423025d7); // vmv.x.s a1, v3 (ignores LMUL)
  EXPECT_LEGAL(122, 0x4205e1d7); // vmv.s.x v3, a1 (ignores LMUL)
  EXPECT_ILLEGAL(123, 0x3a25e157); // vslide1up.vx v2, v2, a1 (vd overlaps vs2)
  EXPECT_ILLEGAL(124, 0x3a45e257); // vslide1up.vx v4, v4, a1 (vd overlaps vs2)
  EXPECT_LEGAL(125, 0x3a45e157); // vslide1up.vx v2, v4, a1
  EXPECT_LEGAL(126, 0x3e25e157); // vslide1down.vx v2, v2, a1
  EXPECT_ILLEGAL(127, 0x02050087); // vle8.v v1, (a0) (vd not aligned)
  EXPECT_LEGAL(128, 0x02050107); // vle8.v v2, (a0)
  EXPECT_ILLEGAL(129, 0x020501a7); // vse8.v v3, (a0) (vs3 not aligned)
  EXPECT_ILLEGAL(130, 0x0ab50187); // vlse8.v v3, (a0), a1 (vd not aligned)
  EXPECT_ILLEGAL(131, 0x06350107); // vluxei8.v v2, (a0), v3 (index not aligned)
  EXPECT_ILLEGAL(132, 0x06250187); // vluxei8.v v3, (a0), v2 (vd not aligned)
  EXPECT_LEGAL(133, 0x02b50087); // vlm.v v1, (a0) (mask load)
  EXPECT_LEGAL(134, 0x028500a7); // vs1r.v v1, (a0) (whole register)
  EXPECT_LEGAL(135, 0x9e3030d7); // vmv1r.v v1, v3 (whole register)
  VSET(16, e8, mf2);
  EXPECT_ILLEGAL(136, 0xee42a257); // vwmul.vv v4, v4, v5 (overlap, source EMUL < 1)
  EXPECT_LEGAL(137, 0xee532257); // vwmul.vv v4, v5, v6
  VSET(16, e8, m2);
  EXPECT_ILLEGAL(138, 0x402200d7); // vadc.vvm v1, v2, v4, v0 (vd not aligned)
  EXPECT_ILLEGAL(139, 0x40320157); // vadc.vvm v2, v3, v4, v0 (vs2 not aligned)
  EXPECT_ILLEGAL(140, 0x48428157); // vsbc.vvm v2, v4, v5, v0 (vs1 not aligned)
  EXPECT_LEGAL(141, 0x40430157); // vadc.vvm v2, v4, v6, v0
  EXPECT_LEGAL(142, 0x48430157); // vsbc.vvm v2, v4, v6, v0
  EXPECT_ILLEGAL(143, 0x463200d7); // vmadc.vv v1, v3, v4 (vs2 not aligned)
  EXPECT_ILLEGAL(144, 0x4c2280d7); // vmsbc.vvm v1, v2, v5, v0 (vs1 not aligned)
  // Reserved overlaps, as in cases 113 and 114: RS5 traps, Sail does not check them
  SKIP_ON_SAIL(EXPECT_ILLEGAL(145, 0x462201d7)); // vmadc.vv v3, v2, v4 (vd inside vs2 group)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(146, 0x4c2202d7)); // vmsbc.vvm v5, v2, v4, v0 (vd inside vs1 group)
  EXPECT_LEGAL(147, 0x46220157); // vmadc.vv v2, v2, v4 (vd = lowest of vs2)
  EXPECT_LEGAL(148, 0x4e220157); // vmsbc.vv v2, v2, v4 (vd = lowest of vs2)
  VSET(16, e8, m1);
  EXPECT_ILLEGAL(149, 0x4a132157); // vzext.vf2 v2, v1 (SEW = 8)
  EXPECT_ILLEGAL(150, 0x4a13a157); // vsext.vf2 v2, v1 (SEW = 8)
  VSET(16, e16, m1);
  EXPECT_ILLEGAL(151, 0x4a122157); // vzext.vf4 v2, v1 (SEW = 16)
  EXPECT_ILLEGAL(152, 0x4a12a157); // vsext.vf4 v2, v1 (SEW = 16)
  EXPECT_LEGAL(153, 0x4a132157); // vzext.vf2 v2, v1
  EXPECT_ILLEGAL(154, 0x48132057); // vzext.vf2 v0, v1, v0.t (vd = v0)
  EXPECT_LEGAL(155, 0x48132157); // vzext.vf2 v2, v1, v0.t
  EXPECT_ILLEGAL(156, 0x4a232157); // vzext.vf2 v2, v2 (overlap, source EMUL < 1)
  VSET(16, e16, m2);
  EXPECT_ILLEGAL(157, 0x4a1321d7); // vzext.vf2 v3, v1 (vd not aligned)
  EXPECT_ILLEGAL(158, 0x4a232157); // vzext.vf2 v2, v2 (vs2 in low half of vd)
  EXPECT_LEGAL(159, 0x4a332157); // vzext.vf2 v2, v3 (vs2 in high half of vd)
  EXPECT_LEGAL(160, 0x4a13a157); // vsext.vf2 v2, v1 (vs2 EMUL = 1, vs1 field is not a register)
  VSET(16, e32, m4);
  EXPECT_ILLEGAL(161, 0x4a332257); // vzext.vf2 v4, v3 (vs2 not aligned to EMUL = 2)
  EXPECT_ILLEGAL(162, 0x4a432257); // vzext.vf2 v4, v4 (vs2 in low half of vd)
  EXPECT_LEGAL(163, 0x4a632257); // vzext.vf2 v4, v6 (vs2 in high half of vd)
  EXPECT_LEGAL(164, 0x4a83a257); // vsext.vf2 v4, v8
  EXPECT_ILLEGAL(165, 0x4a622257); // vzext.vf4 v4, v6 (vs2 not in highest quarter of vd)
  EXPECT_LEGAL(166, 0x4a722257); // vzext.vf4 v4, v7 (vs2 in highest quarter of vd)
  EXPECT_LEGAL(167, 0x4a12a257); // vsext.vf4 v4, v1
  VSET(16, e32, m2);
  EXPECT_ILLEGAL(168, 0x4a322157); // vzext.vf4 v2, v3 (overlap, source EMUL < 1)
  EXPECT_LEGAL(169, 0x4a122157); // vzext.vf4 v2, v1
  VSET(16, e8, m1);
  EXPECT_LEGAL(170, 0xc621a257); // vwadd.vv v4, v2, v3
  EXPECT_LEGAL(171, 0xce25e257); // vwsub.vx v4, v2, a1
  EXPECT_ILLEGAL(172, 0xc4222057); // vwadd.vv v0, v2, v4, v0.t (vd = v0)
  EXPECT_ILLEGAL(173, 0xc6442257); // vwadd.vv v4, v4, v8 (vs2 in low half of vd)
  EXPECT_LEGAL(174, 0xc6532257); // vwadd.vv v4, v5, v6 (vs2 in high half of vd)
  EXPECT_ILLEGAL(175, 0xce822257); // vwsub.vv v4, v8, v4 (vs1 in low half of vd)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(176, 0xc221a257); // vwaddu.vv v4, v2, v3 (widening with SEW = 32)
  EXPECT_ILLEGAL(177, 0xca25e257); // vwsubu.vx v4, v2, a1 (widening with SEW = 32)
  VSET(16, e8, m8);
  EXPECT_ILLEGAL(178, 0xc6042857); // vwadd.vv v16, v0, v8 (widening with LMUL = 8)
  VSET(16, e16, m2);
  EXPECT_ILLEGAL(179, 0xc6852157); // vwadd.vv v2, v8, v10 (vd not aligned to 4)
  EXPECT_LEGAL(180, 0xc6852257); // vwadd.vv v4, v8, v10
  EXPECT_LEGAL(181, 0xc6642257); // vwadd.vv v4, v6, v8 (vs2 in high half of vd)
  EXPECT_ILLEGAL(182, 0xc645e257); // vwadd.vx v4, v4, a1 (vs2 in low half of vd)
  EXPECT_ILLEGAL(183, 0xc2332257); // vwaddu.vv v4, v3, v6 (vs2 not aligned)
  EXPECT_LEGAL(184, 0xca832257); // vwsubu.vv v4, v8, v6 (vs1 in high half of vd)
  VSET(16, e8, mf2);
  EXPECT_ILLEGAL(185, 0xc6432257); // vwadd.vv v4, v4, v6 (overlap, source EMUL < 1)
  EXPECT_LEGAL(186, 0xc6532257); // vwadd.vv v4, v5, v6
  VSET(16, e8, m1);
  EXPECT_LEGAL(187, 0xd6232257); // vwadd.wv v4, v2, v6
  EXPECT_LEGAL(188, 0xd6432257); // vwadd.wv v4, v4, v6 (vd = vs2, same EEW)
  EXPECT_ILLEGAL(189, 0xd6332257); // vwadd.wv v4, v3, v6 (vs2 not aligned to 2*LMUL)
  EXPECT_ILLEGAL(190, 0xd6222257); // vwadd.wv v4, v2, v4 (vs1 in low half of vd)
  EXPECT_LEGAL(191, 0xd622a257); // vwadd.wv v4, v2, v5 (vs1 in high half of vd)
  EXPECT_LEGAL(192, 0xda25e257); // vwsubu.wx v4, v2, a1
  EXPECT_ILLEGAL(193, 0xd4222057); // vwadd.wv v0, v2, v4, v0.t (vd = v0)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(194, 0xd225e257); // vwaddu.wx v4, v2, a1 (widening with SEW = 32)
  VSET(16, e8, m8);
  EXPECT_ILLEGAL(195, 0xde042857); // vwsub.wv v16, v0, v8 (widening with LMUL = 8)
  VSET(16, e16, m2);
  EXPECT_LEGAL(196, 0xde812257); // vwsub.wv v4, v8, v2
  EXPECT_ILLEGAL(197, 0xde612257); // vwsub.wv v4, v6, v2 (vs2 not aligned to 2*LMUL)
  EXPECT_LEGAL(198, 0xde412257); // vwsub.wv v4, v4, v2 (vd = vs2, same EEW)
  EXPECT_LEGAL(199, 0xda45e457); // vwsubu.wx v8, v4, a1
  EXPECT_ILLEGAL(200, 0xde822257); // vwsub.wv v4, v8, v4 (vs1 in low half of vd)
  VSET(16, e8, mf2);
  EXPECT_ILLEGAL(201, 0xd6422257); // vwadd.wv v4, v4, v4 (vs1 overlap, source EMUL < 1)
  EXPECT_LEGAL(202, 0xd642a257); // vwadd.wv v4, v4, v5 (vd = vs2, same EEW)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(203, 0xc62180d7); // vwredsum.vs v1, v2, v3 (widening with SEW = 32)
  VSET(16, e8, m8);
  EXPECT_LEGAL(204, 0xc68100d7); // vwredsum.vs v1, v8, v2 (LMUL = 8: vd is one element)
  // vs2 not aligned: RVV 1.0 reserves it (RS5 traps), but Sail 0.12 stops on an
  // internal assertion for the widening reductions instead of trapping
  SKIP_ON_SAIL(EXPECT_ILLEGAL(205, 0xc24100d7)); // vwredsumu.vs v1, v4, v2
  VSET(16, e16, m2);
  EXPECT_LEGAL(206, 0xc62281d7); // vwredsum.vs v3, v2, v5 (vd and vs1 are not groups)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(207, 0xc23080d7)); // vwredsumu.vs v1, v3, v1 (vs2 not aligned, as in 205)
  VSET(16, e8, m1);
  EXPECT_LEGAL(208, 0xf6312257); // vwmacc.vv v4, v2, v3
  EXPECT_LEGAL(209, 0xf225e257); // vwmaccu.vx v4, a1, v2
  EXPECT_ILLEGAL(210, 0xf4312057); // vwmacc.vv v0, v2, v3, v0.t (vd = v0)
  EXPECT_ILLEGAL(211, 0xfe412257); // vwmaccsu.vv v4, v2, v4 (vs2 in low half of vd)
  EXPECT_ILLEGAL(212, 0xf6222257); // vwmacc.vv v4, v4, v2 (vs1 in low half of vd)
  EXPECT_LEGAL(213, 0xfe512257); // vwmaccsu.vv v4, v2, v5 (vs2 in high half of vd)
  EXPECT_LEGAL(214, 0xfa55e257); // vwmaccus.vx v4, a1, v5 (vs2 in high half of vd)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(215, 0xf6312257); // vwmacc.vv v4, v2, v3 (widening with SEW = 32)
  EXPECT_ILLEGAL(216, 0xfa25e257); // vwmaccus.vx v4, a1, v2 (widening with SEW = 32)
  VSET(16, e8, m8);
  EXPECT_ILLEGAL(217, 0xf2802857); // vwmaccu.vv v16, v0, v8 (widening with LMUL = 8)
  VSET(16, e16, m2);
  EXPECT_ILLEGAL(218, 0xf6a42157); // vwmacc.vv v2, v8, v10 (vd not aligned to 4)
  EXPECT_LEGAL(219, 0xf6a42257); // vwmacc.vv v4, v8, v10
  EXPECT_ILLEGAL(220, 0xf2342257); // vwmaccu.vv v4, v8, v3 (vs2 not aligned)
  VSET(16, e8, mf2);
  EXPECT_ILLEGAL(221, 0xf6432257); // vwmacc.vv v4, v6, v4 (overlap, source EMUL < 1)
  EXPECT_LEGAL(222, 0xf6532257); // vwmacc.vv v4, v6, v5

  // Narrowing shifts: vs2 has EEW = 2*SEW and EMUL = 2*LMUL
  VSET(16, e8, m1);
  EXPECT_LEGAL(223, 0xb2818257); // vnsrl.wv v4, v8, v3
  EXPECT_LEGAL(224, 0xb685c257); // vnsra.wx v4, v8, a1
  EXPECT_LEGAL(225, 0xb28fb257); // vnsrl.wi v4, v8, 31
  EXPECT_LEGAL(226, 0xb280b457); // vnsrl.wi v8, v8, 1 (vd = lowest-numbered part of vs2)
  EXPECT_ILLEGAL(227, 0xb280b4d7); // vnsrl.wi v9, v8, 1 (vd over the highest-numbered part of vs2)
  EXPECT_ILLEGAL(228, 0xb6918257); // vnsra.wv v4, v9, v3 (vs2 not aligned to 2*LMUL)
  EXPECT_LEGAL(229, 0xb2820257); // vnsrl.wv v4, v8, v4 (vd = vs1, same EEW)
  EXPECT_ILLEGAL(230, 0xb0818057); // vnsrl.wv v0, v8, v3, v0.t (vd = v0)
  EXPECT_LEGAL(231, 0xb0818257); // vnsrl.wv v4, v8, v3, v0.t
  VSET(16, e8, m2);
  EXPECT_ILLEGAL(232, 0xb28201d7); // vnsrl.wv v3, v8, v4 (vd not aligned to LMUL)
  EXPECT_LEGAL(233, 0xb2820457); // vnsrl.wv v8, v8, v4 (vd = lowest-numbered part of vs2)
  EXPECT_ILLEGAL(234, 0xb2820557); // vnsrl.wv v10, v8, v4 (vd over the highest-numbered part of vs2)
  EXPECT_ILLEGAL(235, 0xb665c257); // vnsra.wx v4, v6, a1 (vs2 not aligned to 2*LMUL)
  EXPECT_ILLEGAL(236, 0xb2818257); // vnsrl.wv v4, v8, v3 (vs1 not aligned to LMUL)
  VSET(16, e8, m8);
  EXPECT_ILLEGAL(237, 0xb300b457); // vnsrl.wi v8, v16, 1 (narrowing with LMUL = 8)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(238, 0xb6818257); // vnsra.wv v4, v8, v3 (narrowing with SEW = 32)
  EXPECT_ILLEGAL(239, 0xb281b257); // vnsrl.wi v4, v8, 3 (narrowing with SEW = 32)
  VSET(16, e8, mf2);
  EXPECT_LEGAL(240, 0xb240b257); // vnsrl.wi v4, v4, 1 (source EMUL = 1, vd = vs2)
  EXPECT_LEGAL(241, 0xb250b257); // vnsrl.wi v4, v5, 1 (source EMUL = 1: any vs2)
  VSET(16, e32, m8);
  EXPECT_LEGAL(242, 0x6632a0d7); // vmand.mm v1, v3, v5 (LMUL ignored: any source)
  EXPECT_LEGAL(243, 0x7e31a1d7); // vmxnor.mm v3, v3, v3 (vd = vs2 = vs1)
  EXPECT_LEGAL(244, 0x6221a057); // vmandn.mm v0, v2, v3 (vd = v0, unmasked)
  EXPECT_ILLEGAL(245, 0x6421a0d7); // vmand.mm with vm = 0 (reserved)
  EXPECT_ILLEGAL(246, 0x7021a0d7); // vmorn.mm with vm = 0 (reserved)
  EXPECT_ILLEGAL(247, 0x7c21a0d7); // vmxnor.mm with vm = 0 (reserved)
  VSET(16, e8, m1);
  EXPECT_LEGAL(248, 0x5220a0d7); // vmsbf.m v1, v2
  EXPECT_LEGAL(249, 0x5021a0d7); // vmsif.m v1, v2, v0.t
  EXPECT_LEGAL(250, 0x52212057); // vmsof.m v0, v2 (vd = v0, unmasked)
  EXPECT_ILLEGAL(251, 0x5220a157); // vmsbf.m v2, v2 (vd = vs2)
  EXPECT_ILLEGAL(252, 0x5031a1d7); // vmsif.m v3, v3, v0.t (vd = vs2)
  EXPECT_ILLEGAL(253, 0x52012057); // vmsof.m v0, v0 (vd = vs2)
  EXPECT_ILLEGAL(254, 0x50212057); // vmsof.m v0, v2, v0.t (vd = v0, masked)
  EXPECT_ILLEGAL(255, 0x522220d7); // VMUNARY0 with vs1 = 00100 (reserved)
  VSET(16, e32, m8);
  EXPECT_LEGAL(256, 0x5230a0d7); // vmsbf.m v1, v3 (LMUL ignored: any source)
  VSET(16, e8, m4);
  EXPECT_LEGAL(257, 0x52882257); // viota.m v4, v8
  EXPECT_LEGAL(258, 0x50982257); // viota.m v4, v9, v0.t (vs2 is one register)
  EXPECT_ILLEGAL(259, 0x52482257); // viota.m v4, v4 (vd over vs2)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(260, 0x52782257)); // viota.m v4, v7 (vd group over vs2; Sail allows the highest-numbered part)
  EXPECT_ILLEGAL(261, 0x528821d7); // viota.m v3, v8 (vd not aligned to LMUL)
  EXPECT_ILLEGAL(262, 0x50882057); // viota.m v0, v8, v0.t (vd = v0, masked)
  EXPECT_LEGAL(263, 0x5208a257); // vid.v v4
  EXPECT_LEGAL(264, 0x5008a257); // vid.v v4, v0.t
  EXPECT_ILLEGAL(265, 0x5218a257); // vid.v with vs2 = 1 (reserved)
  EXPECT_ILLEGAL(266, 0x5208a2d7); // vid.v v5 (vd not aligned to LMUL)
  EXPECT_ILLEGAL(267, 0x5008a057); // vid.v v0, v0.t (vd = v0, masked)
  EXPECT_ILLEGAL(268, 0x52892257); // VMUNARY0 with vs1 = 10010 (reserved)
  VSET(16, e32, m8);
  EXPECT_LEGAL(269, 0x423825d7); // vcpop.m a1, v3 (LMUL ignored: any source)
  EXPECT_LEGAL(270, 0x40282057); // vcpop.m x0, v2, v0.t (rd = x0, masked)
  EXPECT_LEGAL(271, 0x4058a5d7); // vfirst.m a1, v5, v0.t
  EXPECT_ILLEGAL(272, 0x422925d7); // VWXUNARY0 with vs1 = 10010 (reserved)
  EXPECT_ILLEGAL(273, 0x402025d7); // vmv.x.s a1, v2 with vm = 0 (reserved)
  VSET(16, e8, m2);
  EXPECT_LEGAL(274, 0x3a65c257); // vslideup.vx v4, v6, a1
  EXPECT_LEGAL(275, 0x3a61b257); // vslideup.vi v4, v6, 3
  EXPECT_ILLEGAL(276, 0x3a45c257); // vslideup.vx v4, v4, a1 (vd over vs2)
  EXPECT_ILLEGAL(277, 0x3a41b257); // vslideup.vi v4, v4, 3 (vd over vs2)
  EXPECT_LEGAL(278, 0x3e45c257); // vslidedown.vx v4, v4, a1 (vd = vs2 allowed)
  EXPECT_LEGAL(279, 0x3c6fb257); // vslidedown.vi v4, v6, 31, v0.t
  EXPECT_ILLEGAL(280, 0x3e60b2d7); // vslidedown.vi v5, v6, 1 (vd not aligned to LMUL)
  EXPECT_ILLEGAL(281, 0x3e70b257); // vslidedown.vi v4, v7, 1 (vs2 not aligned to LMUL)
  EXPECT_ILLEGAL(282, 0x3825c057); // vslideup.vx v0, v2, a1, v0.t (vd = v0, masked)
  EXPECT_ILLEGAL(283, 0x3e2180d7); // OPIVV funct6 001111 (vslidedown has no .vv form)

  // Gathers, at SEW = 8 and LMUL = 2: vd cannot overlap vs2 or vs1, and the
  // index group of vrgatherei16 has EEW = 16 and EMUL = 2*LMUL
  EXPECT_LEGAL(284, 0x32640257); // vrgather.vv v4, v6, v8
  EXPECT_ILLEGAL(285, 0x32440257); // vrgather.vv v4, v4, v8 (vd over vs2)
  EXPECT_ILLEGAL(286, 0x32620257); // vrgather.vv v4, v6, v4 (vd over vs1)
  EXPECT_ILLEGAL(287, 0x32628257); // vrgather.vv v4, v6, v5 (vs1 not aligned to LMUL)
  EXPECT_LEGAL(288, 0x3265c257); // vrgather.vx v4, v6, a1
  EXPECT_ILLEGAL(289, 0x3265c357); // vrgather.vx v6, v6, a1 (vd over vs2)
  EXPECT_LEGAL(290, 0x306fb257); // vrgather.vi v4, v6, 31, v0.t
  EXPECT_ILLEGAL(291, 0x3261b357); // vrgather.vi v6, v6, 3 (vd over vs2)
  EXPECT_ILLEGAL(292, 0x30220057); // vrgather.vv v0, v2, v4, v0.t (vd = v0, masked)
  EXPECT_LEGAL(293, 0x3a860257); // vrgatherei16.vv v4, v8, v12
  EXPECT_ILLEGAL(294, 0x3a220357); // vrgatherei16.vv v6, v2, v4 (vd over the index group v4-v7)
  EXPECT_ILLEGAL(295, 0x3a830257); // vrgatherei16.vv v4, v8, v6 (vs1 not aligned to EMUL = 4)
  VSET(16, e8, m8);
  EXPECT_ILLEGAL(296, 0x3b0c0457); // vrgatherei16.vv v8, v16, v24 (EMUL = 16)

  // vcompress, at SEW = 8 and LMUL = 2: unmasked only, vd cannot overlap vs2
  // or the mask register vs1
  VSET(16, e8, m2);
  EXPECT_LEGAL(297, 0x5e642257); // vcompress.vm v4, v6, v8
  EXPECT_ILLEGAL(298, 0x5e442257); // vcompress.vm v4, v4, v8 (vd over vs2)
  EXPECT_ILLEGAL(299, 0x5e62a257); // vcompress.vm v4, v6, v5 (vd over vs1)
  EXPECT_ILLEGAL(300, 0x5e542257); // vcompress.vm v4, v5, v8 (vs2 not aligned to LMUL)
  EXPECT_ILLEGAL(301, 0x5c642257); // vcompress.vm v4, v6, v8 with vm = 0
  EXPECT_LEGAL(302, 0x5e222057); // vcompress.vm v0, v2, v4
  EXPECT_ILLEGAL(303, 0x8a61b257); // vssubu.vi v4, v6, 3 (no .vi form)
  EXPECT_ILLEGAL(304, 0x8e61b257); // vssub.vi v4, v6, 3 (no .vi form)
  EXPECT_ILLEGAL(305, 0x84220057); // vsadd.vv v0, v2, v4, v0.t (masked, vd = v0)
  EXPECT_LEGAL(306, 0x86220057); // vsadd.vv v0, v2, v4
  EXPECT_ILLEGAL(307, 0x24222057); // vaadd.vv v0, v2, v4, v0.t (masked, vd = v0)
  EXPECT_LEGAL(308, 0x8e640257); // vssub.vv v4, v6, v8
  EXPECT_LEGAL(309, 0xba830257); // vnclipu.wv v4, v8, v6
  EXPECT_LEGAL(310, 0xbe80b457); // vnclip.wi v8, v8, 1 (vd = lowest-numbered part of vs2)
  EXPECT_ILLEGAL(311, 0xbe80b557); // vnclip.wi v10, v8, 1 (vd over the highest-numbered part of vs2)
  EXPECT_ILLEGAL(312, 0xba65c257); // vnclipu.wx v4, v6, a1 (vs2 not aligned to 2*LMUL)
  EXPECT_ILLEGAL(313, 0xbc830057); // vnclip.wv v0, v8, v6, v0.t (vd = v0)
  EXPECT_LEGAL(314, 0xaa61b257); // vssrl.vi v4, v6, 3
  EXPECT_ILLEGAL(315, 0xae530257); // vssra.vv v4, v5, v6 (vs2 not aligned to LMUL)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(316, 0xbe80b257); // vnclip.wi v4, v8, 1 (narrowing with SEW = 32)
  EXPECT_LEGAL(317, 0xae8fb257); // vssra.vi v4, v8, 31
  EXPECT_ILLEGAL(318, 0x9c220057); // vsmul.vv v0, v2, v4, v0.t (vd = v0)
  EXPECT_LEGAL(319, 0x9e25c0d7); // vsmul.vx v1, v2, a1

  // Unit-stride and strided loads and stores with EEW != SEW: EMUL =
  // (EEW/SEW)*LMUL must be at most 8 (at least 1/8 always holds with
  // ELEN = 32), and the data group is aligned to EMUL. Sail 0.12 stops at
  // an assertion on EMUL = 16 instead of trapping.
  VSET(16, e8, m4);
  SKIP_ON_SAIL(EXPECT_ILLEGAL(320, 0x02056407)); // vle32.v v8, (a0) (EMUL = 16)
  EXPECT_LEGAL(321, 0x02055407); // vle16.v v8, (a0) (EMUL = 8)
  EXPECT_ILLEGAL(322, 0x02055207); // vle16.v v4, (a0) (vd not aligned to EMUL = 8)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(323, 0x02056427)); // vse32.v v8, (a0) (EMUL = 16)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(324, 0x0ab56407)); // vlse32.v v8, (a0), a1 (EMUL = 16)
  VSET(16, e8, m1);
  EXPECT_ILLEGAL(325, 0x02056107); // vle32.v v2, (a0) (vd not aligned to EMUL = 4)
  EXPECT_LEGAL(326, 0x02056207); // vle32.v v4, (a0)
  EXPECT_ILLEGAL(327, 0x020550a7); // vse16.v v1, (a0) (vs3 not aligned to EMUL = 2)
  EXPECT_ILLEGAL(328, 0x0a055187); // vlse16.v v3, (a0), x0 (vd not aligned to EMUL = 2)
  EXPECT_LEGAL(329, 0x0a055107); // vlse16.v v2, (a0), x0
  VSET(16, e32, m1);
  EXPECT_LEGAL(330, 0x02050087); // vle8.v v1, (a0) (EMUL = 1/4)
  EXPECT_LEGAL(331, 0x020551a7); // vse16.v v3, (a0) (EMUL = 1/2)
  VSET(16, e16, m4);
  EXPECT_LEGAL(332, 0x02050107); // vle8.v v2, (a0) (EMUL = 2)
  EXPECT_ILLEGAL(333, 0x02050087); // vle8.v v1, (a0) (vd not aligned to EMUL = 2)
  EXPECT_LEGAL(334, 0x02056407); // vle32.v v8, (a0) (EMUL = 8)
  EXPECT_LEGAL(335, 0x0a050127); // vsse8.v v2, (a0), x0 (EMUL = 2)
  EXPECT_ILLEGAL(336, 0x0a0500a7); // vsse8.v v1, (a0), x0 (vs3 not aligned to EMUL = 2)
  VSET(16, e16, m8);
  SKIP_ON_SAIL(EXPECT_ILLEGAL(337, 0x02056407)); // vle32.v v8, (a0) (EMUL = 16)
  EXPECT_LEGAL(338, 0x02050207); // vle8.v v4, (a0) (EMUL = 4)
  EXPECT_ILLEGAL(339, 0x02050107); // vle8.v v2, (a0) (vd not aligned to EMUL = 4)

  // Indexed with an index EEW != SEW: the offsets have EMUL = (EEW/SEW)*LMUL,
  // at most 8 and aligned. A load writes over its offsets only as a narrower
  // vd at their lowest-numbered part or a wider vd with them at its
  // highest-numbered part and an offset EMUL of at least 1; the data and the
  // offsets of a store cannot overlap with different EEWs
  VSET(16, e8, m1);
  EXPECT_ILLEGAL(340, 0x06256087); // vluxei32.v v1, (a0), v2 (offsets not aligned to EMUL = 4)
  EXPECT_ILLEGAL(341, 0x06255187); // vluxei16.v v3, (a0), v2 (vd over the highest part of the offsets)
  EXPECT_ILLEGAL(342, 0x06355087); // vluxei16.v v1, (a0), v3 (offsets not aligned to EMUL = 2)
  VSET(16, e8, m4);
  EXPECT_ILLEGAL(343, 0x07056407); // vluxei32.v v8, (a0), v16 (offsets EMUL = 16)
  VSET(16, e16, m2);
  EXPECT_ILLEGAL(344, 0x06250107); // vluxei8.v v2, (a0), v2 (offsets at the lowest part of vd)
  VSET(16, e32, m1);
  EXPECT_ILLEGAL(345, 0x06150087); // vluxei8.v v1, (a0), v1 (offsets EMUL = 1/4 under vd)
  VSET(16, e16, m1);
  EXPECT_ILLEGAL(346, 0x061500a7); // vsuxei8.v v1, (a0), v1 (data and offsets with different EEWs)

  // Segments: EMUL*NFIELDS at most 8, the last field below v32, each field
  // aligned to EMUL, and no field of an indexed segment load over the offsets
  VSET(16, e8, m4);
  EXPECT_LEGAL(347, 0x22050407); // vlseg2e8.v v8, (a0) (EMUL*NFIELDS = 8)
  EXPECT_ILLEGAL(348, 0x42050407); // vlseg3e8.v v8, (a0) (EMUL*NFIELDS = 12)
  VSET(16, e8, m1);
  EXPECT_LEGAL(349, 0xe2050c07); // vlseg8e8.v v24, (a0)
  // Sail 0.12 traps neither on a segment past v31 nor on the fields of an
  // indexed segment load over its offsets
  SKIP_ON_SAIL(EXPECT_ILLEGAL(350, 0xe2050c87)); // vlseg8e8.v v25, (a0) (past v31)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(351, 0x26350107)); // vluxseg2ei8.v v2, (a0), v3 (field 1 over the offsets)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(352, 0x26250107)); // vluxseg2ei8.v v2, (a0), v2 (field 0 over the offsets)
  SKIP_ON_SAIL(EXPECT_ILLEGAL(353, 0x42050f27)); // vsseg3e8.v v30, (a0) (past v31)
  EXPECT_LEGAL(354, 0x62055107); // vlseg4e16.v v2, (a0) (EMUL = 2, EMUL*NFIELDS = 8)
  EXPECT_ILLEGAL(355, 0xe2055107); // vlseg8e16.v v2, (a0) (EMUL*NFIELDS = 16)
  VSET(16, e8, m2);
  EXPECT_ILLEGAL(356, 0x22050087); // vlseg2e8.v v1, (a0) (fields not aligned to EMUL = 2)
}

int main(void) {
  INIT_CHECK();
  enable_vec();

  TEST_CASE1();
  TEST_CASE2();

  EXIT_CHECK();
}
