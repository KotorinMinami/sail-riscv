#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# P8 RVBNA with rnd=Frm/Exact, microscaling (MX) shortened groups, and
# per-geometry override precedence.
#
# Config override: zvvm_rvbna_mx_rnd_v512.json (VLEN=512)
#   Global: fp_group_size_exp=2 (G=min(4,lambda)), fp_partial_sum_mode="Rvbna", fp_partial_sum_rounding="Exact"
#   Overrides:
#     (SEW=32, W=2, lambda=4): G=2, Rvbna, Frm
#     (SEW=32, W=2, lambda=2): G=2, Rvbna, Exact
#     (SEW=32, W=8, lambda=4): G=4, Rvbna, Round_to_odd
#     (SEW=16, W=1, lambda=4): G=1, Exact, Frm
#
# Expected values derived from the bit-level Python RVBNA reference:
#
#   3f. psm=1 with rnd=Frm and rnd=Exact (xct):
#       Group input: 1.0*1.0 + 2^-14*2^-12 -> RVBNA exact acc = 1.0 + 2^-25 (33554433 * 2^-25).
#       - rnd=Frm (SEW=32, W=2, lambda=4), C_init=-1.0 (0xBF800000):
#         * frm=RNE (0): round_RNE(1.0 + 2^-25) = 1.0 (NX), then -1.0 + 1.0 = +0.0 (0x00000000), fflags=0x01 (NX).
#         * frm=RUP (3): round_RUP(1.0 + 2^-25) = 1.0 + 2^-23 (NX), then -1.0 + (1.0 + 2^-23) = 2^-23 (0x34000000), fflags=0x01 (NX).
#       - rnd=Exact (SEW=32, W=2, lambda=2), C_init=-1.0 (0xBF800000):
#         * S = 1.0 + 2^-25 is NOT rounded before C+S!
#         * -1.0 + (1.0 + 2^-25) = +2^-25 (0x33000000) exact, fflags=0x00 (no NX!).
#
#   3g. MX with psm=1, rnd=Round_to_odd (SEW=32, W=8, lambda=4, LMUL=1, bs=1, G=4):
#       Step has 32 elements = 4 subdots; bs=1 (block_size=16) splits into 2 blocks of 2 subdots -> g_len=2, n=16, g=4.
#       - 3g-1 Scale before RTO (overflow): Block 0 has 16 x (6.0 * 6.0) -> S = 576.0 (4831838208 * 2^-23).
#         scale_A=248 (2^121), scale_B=127 (2^0) -> scale_exp=+121 -> scaled_S = 576 * 2^121 = 9 * 2^127 > 2^128.
#         RVBNA RTO overflows to +Inf (0x7F800000), fflags=0x04 (OF only, no NX!).
#       - 3g-2 Scale before RTO (subnormal): Block 0 has 0.5*0.5 = 0.25 (33554432 * 2^-27),
#         scale_A=1 (2^-126), scale_B=127 (2^0) -> scale_exp=-126 -> scaled_S = 2^-128.
#         RVBNA RTO denormalizes to 0x00200000 (FP32 subnormal), fflags=0x00 (no UF, no NX!).
#       - 3g-3 Shortened group observable: Block 0 sums 1.0, Block 1 sums 1.0 (scale_exp=0), C_init = 2^24 (0x4B800000), frm=RNE.
#         With g_len=2 (two groups of 1.0): round_RNE(2^24 + 1.0) = 2^24 twice -> 0x4B800000, fflags=0x01 (NX).
#         (Unshortened G=4 would sum 2.0 -> 0x4B800001 without NX.)
#
#   3h. Per-geometry override precedence:
#       - Geometry 1 (SEW=32, W=2, lambda=4) -> override (G=2, Rvbna, Frm) [covered in 3f].
#       - Geometry 2 (SEW=16, W=1, lambda=4) -> override (G=1, Exact, Frm):
#         Subnormal test (2^-24*2^15 + 2^-14*1.0) produces exact 0x1820 (NOT RVBNA 0x1A00),
#         and [2^10, 1.0, -2^10, 1.0] under RNE with G=1 produces 1.0 (0x3C00) with NX (NOT 2.0 from G=4).
#       - Geometry 3 (SEW=32, W=1, lambda=4) -> NO override, falls back to globals (G=4, Rvbna, Exact):
#         [2^24, 1.0, -2^24, 1.0] gives 2.0 (0x40000000, fflags=0) proving G=4;
#         1.0*1.0 + 2^-14*2^-14 (1.0 + 2^-28 -> RVBNA jams to 1.0 + 2^-25) with C_init=-1.0
#         gives +2^-25 (0x33000000, fflags=0) proving BOTH psm=Rvbna and rnd=Exact!

# Register indices
#define X0 0
#define A0 10
#define T0 5
#define T1 6
#define T2 7

#define V2 2
#define V4 4
#define V8 8
#define V12 12
#define V16 16

# Lambda encoding
#define L_2 2
#define L_4 3

.macro vmtl_v vd, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vd) << 7) | 0x07)
.endm

.macro vmts_v vs3, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vs3) << 7) | 0x27)
.endm

.macro vfmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x14 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vfwmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x15 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vf8wmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x17 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

#if __riscv_xlen == 64
#define VTYPE_E16_L4_FP16        0x30000000000000C8
#define VTYPE_E32_L4_FP16        0x30000000000000D0
#define VTYPE_E32_L2_FP16        0x20000000000000D0
#define VTYPE_E32_L4_FP32        0x30000000000000D0
#define VTYPE_E32_L4_OFP4_BS1    0x38000000000000D0
#else
#define VTYPE_E16_L4_FP16        0x300000C8
#define VTYPE_E32_L4_FP16        0x300000D0
#define VTYPE_E32_L2_FP16        0x200000D0
#define VTYPE_E32_L4_FP32        0x300000D0
#define VTYPE_E32_L4_OFP4_BS1    0x380000D0
#endif

.global main
main:
  mv t6, ra

  li t0, MSTATUS_VS | MSTATUS_FS
  csrs mstatus, t0

  # =========================================================================
  # 3f-1: psm=Rvbna, rnd=Frm, frm=RNE: C_init=-1.0, S=1.0+2^-25 -> 0.0, NX
  # =========================================================================
  li gp, 1
  csrw frm, zero
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3f_fp16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3f_fp16
  vmtl_v V4, A0, X0, L_4
  la a0, src_c_neg1
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E32_L4_FP16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  bnez t0, fail
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # 3f-2: psm=Rvbna, rnd=Frm, frm=RUP: C_init=-1.0, S=1.0+2^-25 -> 2^-23, NX
  # =========================================================================
  li gp, 2
  li t0, 3 # RUP
  csrw frm, t0
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c_neg1
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E32_L4_FP16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x34000000
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # 3f-3: psm=Rvbna, rnd=Exact (SEW=32, W=2, lambda=2): C_init=-1.0 -> +2^-25, no NX
  # =========================================================================
  li gp, 3
  csrw frm, zero
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3f_fp16_l2
  vmtl_v V2, A0, X0, L_2
  la a0, src_b_3f_fp16_l2
  vmtl_v V4, A0, X0, L_2
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_c_neg1
  vmtl_v V16, A0, X0, L_2

  li t2, VTYPE_E32_L2_FP16
  li t3, 2
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V16, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V16, A0, X0, L_2
  lw t0, 0(a0)
  li t1, 0x33000000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3g-1: MX psm=Rvbna, rnd=Round_to_odd: scale overflow -> +Inf, OF only
  # =========================================================================
  li gp, 4
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_3g_ovf
  vle16.v v0, (a0)
  la a0, src_a_3g_ovf
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_3g_ovf
  vmtl_v V12, A0, X0, L_4
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_zero
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E32_L4_OFP4_BS1
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vf8wmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x7F800000
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x04
  bne t0, t1, fail

  # =========================================================================
  # 3g-2: MX psm=Rvbna, rnd=Round_to_odd: scale subnormal -> 0x00200000, no UF/NX
  # =========================================================================
  li gp, 5
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_3g_sub
  vle16.v v0, (a0)
  la a0, src_a_3g_sub
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_3g_sub
  vmtl_v V12, A0, X0, L_4
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_zero
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E32_L4_OFP4_BS1
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vf8wmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x00200000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3g-3: MX psm=Rvbna, shortened group g_len=2 observable (tie-to-even 2^24)
  # =========================================================================
  li gp, 6
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_3g_short
  vle16.v v0, (a0)
  la a0, src_a_3g_short
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_3g_short
  vmtl_v V12, A0, X0, L_4
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c_2p24
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E32_L4_OFP4_BS1
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vf8wmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x4B800000
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # 3h-1: Override (SEW=16, W=1, lambda=4) -> (G=1, Exact, Frm)
  #   Subnormal test gives exact 0x1820 (NOT RVBNA 0x1A00)
  # =========================================================================
  li gp, 7
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3h_sub
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3h_sub
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E16_L4_FP16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x1820
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3h-2: Override (SEW=16, W=1, lambda=4) G=1, Frm observable:
  #   [2^11, 1.0, -2^11, 1.0] * [1,1,1,1] under RNE -> 1.0 (0x3C00), NX=0x01
  # =========================================================================
  li gp, 8
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3h_g1
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3h_g1
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E16_L4_FP16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x3C00
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # 3h-3: Fallback to globals (SEW=32, W=1, lambda=4) -> (G=4, Rvbna, Exact):
  #   a) [2^24, 1.0, -2^24, 1.0] -> 2.0 (0x40000000), fflags=0 (proves G=4)
  # =========================================================================
  li gp, 9
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3h_g4
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3h_g4
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E32_L4_FP32
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x40000000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  #   b) 1.0*1.0 + 2^-14*2^-14 with C_init=-1.0 -> +2^-25 (0x33000000), fflags=0
  #      (proves psm=Rvbna + rnd=Exact from globals)
  li gp, 10
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3h_rvbna
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3h_rvbna
  vmtl_v V4, A0, X0, L_4
  la a0, src_c_neg1
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E32_L4_FP32
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x33000000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  li a0, 0
  mv ra, t6
  ret

fail:
  mv a0, gp
  mv ra, t6
  ret

.section .rodata
.balign 16

# 3f: FP16 -> FP32: 1.0*1.0 + 2^-14*2^-12
src_a_3f_fp16:
  .half 0x3C00, 0x0400
  .fill 30, 2, 0
src_b_3f_fp16:
  .half 0x3C00, 0x0C00
  .fill 30, 2, 0

# For lambda=2, W=2: K_eff=4, so row 0 is at indices 0..3 (same first 4 halfwords)
src_a_3f_fp16_l2:
  .half 0x3C00, 0x0400
  .fill 30, 2, 0
src_b_3f_fp16_l2:
  .half 0x3C00, 0x0C00
  .fill 30, 2, 0

src_c_neg1:
  .word 0xBF800000
  .fill 63, 4, 0

# 3g-1: MX scale overflow (scale_exp = +121: scale_A=248=0xF8, scale_B=127=0x7F)
src_scales_3g_ovf:
  .half 0x7FF8, 0x7F7F
  .fill 30, 2, 0
src_a_3g_ovf:
  .fill 8, 1, 0x77 # 16 nibbles of 6.0 (0x7)
  .fill 56, 1, 0x00
src_b_3g_ovf:
  .fill 8, 1, 0x77
  .fill 56, 1, 0x00

# 3g-2: MX scale subnormal (scale_exp = -126: scale_A=1=0x01, scale_B=127=0x7F)
src_scales_3g_sub:
  .half 0x7F01, 0x7F7F
  .fill 30, 2, 0
src_a_3g_sub:
  .byte 0x01 # 0.5 in nibble 0
  .fill 63, 1, 0x00
src_b_3g_sub:
  .byte 0x01
  .fill 63, 1, 0x00

# 3g-3: MX shortened group g_len=2 observable
src_scales_3g_short:
  .half 0x7F7F, 0x7F7F
  .fill 30, 2, 0
src_a_3g_short:
  .byte 0x02 # 1.0 in elem 0
  .fill 7, 1, 0x00
  .byte 0x02 # 1.0 in elem 16
  .fill 55, 1, 0x00
src_b_3g_short:
  .byte 0x02
  .fill 7, 1, 0x00
  .byte 0x02
  .fill 55, 1, 0x00
src_c_2p24:
  .word 0x4B800000
  .fill 15, 4, 0

# 3h-1: Subnormal test in FP16->FP16 (Exact, Frm)
src_a_3h_sub:
  .half 0x0001, 0x0400
  .fill 30, 2, 0
src_b_3h_sub:
  .half 0x7800, 0x3C00
  .fill 30, 2, 0

# 3h-2: G=1, Frm in FP16->FP16: [2^11 (0x6800), 1.0 (0x3C00), -2^11 (0xE800), 1.0 (0x3C00)]
src_a_3h_g1:
  .half 0x6800, 0x3C00, 0xE800, 0x3C00
  .fill 28, 2, 0
src_b_3h_g1:
  .half 0x3C00, 0x3C00, 0x3C00, 0x3C00
  .fill 28, 2, 0

# 3h-3a: Fallback G=4 in FP32->FP32: [2^24, 1.0, -2^24, 1.0]
src_a_3h_g4:
  .word 0x4B800000, 0x3F800000, 0xCB800000, 0x3F800000
  .fill 12, 4, 0
src_b_3h_g4:
  .word 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
  .fill 12, 4, 0

# 3h-3b: Fallback psm=Rvbna + rnd=Exact in FP32->FP32: 1.0*1.0 + 2^-14*2^-14
src_a_3h_rvbna:
  .word 0x3F800000, 0x38800000, 0x00000000, 0x00000000
  .fill 12, 4, 0
src_b_3h_rvbna:
  .word 0x3F800000, 0x38800000, 0x00000000, 0x00000000
  .fill 12, 4, 0

src_zero:
  .fill 256, 1, 0

.section .bss
.balign 16
dst_buf:
  .fill 256, 1, 0
