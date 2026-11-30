#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# P8 RVBNA (psm=1, rnd=Round_to_odd) and Zvtm-compatible geometry overrides.
#
# Config override: zvvm_rvbna_v512.json (VLEN=512)
#   Global: G=min(2, lambda), psm=Rvbna, rnd=Round_to_odd
#   Overrides:
#     (SEW=32, W=2, lambda=4): G=2, psm=Rvbna, rnd=Round_to_odd  (FP16/BF16 -> FP32)
#     (SEW=32, W=4, lambda=4): G=1, psm=Rvbna, rnd=Round_to_odd  (OFP8 -> FP32)
#
# All expected values and flags below are derived from the bit-level Python
# RVBNA reference (riscv-isa-manual src/unpriv/rvbna.adoc @ e03ff979 + IME P8).
#
# Test summary:
#   3a. Zvtm-compatible FP16/BF16 -> FP32 (G=2, n=4, g=2) and OFP8 -> FP32 (G=1, n=4, g=2):
#       - FP16->FP32: 1.0*1.0 + 2^-14*2^-12 = 1.0 + 2^-26.
#         maxExp=30, prodRefExps=[30, 4, 0, 0], q=24, g=2, padRight=5.
#         prod1 netShift = (30-4)-5 = 21 < 22 -> shifted=1, jam=0 -> aligned=[2^25, 1, 0, 0].
#         acc=33554433 (2^25 + 1), exp_lsb=-25 -> res_exp=127, drop=2 -> unrounded=2^23, jamSig=1.
#         RVBNA RTO -> 0x3F800001 (1.0 + 2^-23), fflags=0x00 (no NX).
#         (Differs from psm=0 under RNE, which returns 0x3F800000 with NX.)
#       - FP16->FP32 jam cancellation: 1.0*1.0 + 2^-14*2^-12 - 2^-14*2^-13 = 1.0 + 2^-26 - 2^-27.
#         prod1 aligned=+1, prod2 netShift=22 -> shifted=0, jam=1 -> aligned=-1.
#         acc = 2^25 + 1 - 1 = 2^25 -> RVBNA RTO -> 0x3F800000 (1.0), fflags=0x00.
#         (Differs even from psm=0 rnd=Round_to_odd, which yields 0x3F800001 with NX.)
#       - BF16->FP32: 1.0*1.0 + 2^-14*2^-12 -> acc=33554433, exp_lsb=-25 -> 0x3F800001, fflags=0x00.
#       - E4M3->FP32 (G=1, W=4, n=4, g=2): 256.0*1.0 + 2^-9*2^-9 = 256.0 + 2^-18.
#         maxExp=22 (15+7), prod1=subnormal*subnormal (ref=2), q=24, g=2, padRight=19.
#         prod1 alignShift=20, netShift=1 -> aligned=1 (jam=1).
#         acc=33554433, exp_lsb=-17 -> 0x43800001 (256.0 + 2^-15), fflags=0x00 (no NX).
#   3b. Zero result is +0 under RDN (frm=2) even when all products are -0:
#       - 1.0 * (-0.0) across group, C_init = +0.0 -> S = +0.0 -> C = +0.0 (0x00000000), fflags=0x00.
#         (Contrasts with psm=0, which yields -0.0 = 0x80000000 under RDN.)
#       - Exact cancellation 1.0*1.0 + 1.0*(-1.0) under RDN, C_init = +0.0 -> +0.0 (0x00000000), fflags=0x00.
#   3c. Overflow with psm=1 & rto:
#       - FP16 C (vfmmacc.vv, SEW=16, W=1, G=2, n=2): 32768.0*2.0 -> 0x7C00 (+Inf), fflags=0x04 (OF only, no NX).
#       - FP16 C negative: -32768.0*2.0 -> 0xFC00 (-Inf), fflags=0x04 (OF only).
#       - E4M3 C (vfmmacc.vv, SEW=8, W=1, G=2, n=2, Saturate): 256.0*2.0 -> 0x7E (+448), fflags=0x04 (OF only).
#       - E5M2 C (vfmmacc.vv, SEW=8, W=1, G=2, n=2): 32768.0*2.0 -> 0x7C (+Inf), fflags=0x04 (OF only).
#   3d. Subnormal operand (reference exponent 1 changes alignment vs true exponent):
#       - FP16->FP16 (G=2, W=1, n=2, g=1, padRight=-9):
#         prod0 = 2^-24 (0x0001, ref_exp=1, sig=1) * 32768.0 (0x7800, exp=30, sig=2^10) -> ref=31.
#         prod1 = 2^-14 (0x0400, ref_exp=1, sig=2^10) * 1.0 (0x3C00, exp=15, sig=2^10) -> ref=16.
#         prod1 netShift = (31-16)-(-9) = 24 >= 22 -> prod1 shifts out and jams 1.
#         prod0 netShift = 9 -> aligned0 = 2. acc = 3, exp_lsb = 31-30-11 = -10 -> 0x1A00 (1.5*2^-9), fflags=0x00.
#         (Exact psm=0 would give 2^-9 + 2^-14 = 0x1820.)
#       - Subnormal output (denormalize-then-RTO):
#         prod0 = 2^-14*0.5 (2^-15), prod1 = 2^-14*2^-14 (2^-28) -> acc=2049, exp_lsb=-26 -> 0x0201, fflags=0x00 (no UF/NX).
#   3e. NV cases (FP16->FP16 G=2, W=1 and FP16->FP32 G=2, W=2):
#       - sNaN operand (0x7C01*1.0) -> 0x7E00, fflags=0x10 (NV).
#       - inf*0 (0x7C00*0.0) -> 0x7E00, fflags=0x10 (NV).
#       - +inf + -inf in one group -> 0x7E00, fflags=0x10 (NV).
#       - qNaN only (0x7E00*1.0) -> 0x7E00, fflags=0x00 (no NV).
#       - qNaN + (+inf) + (-inf) in 4-element group -> 0x7FC00000, fflags=0x10 (NV).

# Register indices
#define X0 0
#define A0 10
#define T0 5
#define T1 6
#define T2 7

#define V2 2
#define V4 4
#define V8 8

# Lambda encoding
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

.macro vfqmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x16 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

#if __riscv_xlen == 64
#define VTYPE_E8_L4_E4M3  0x30000000000000C0
#define VTYPE_E8_L4_E5M2  0x36000000000001C0
#define VTYPE_E16_L4_FP16 0x30000000000000C8
#define VTYPE_E32_L4_FP16 0x30000000000000D0
#define VTYPE_E32_L4_BF16 0x36000000000000D0
#define VTYPE_E32_L4_E4M3 0x30000000000000D0
#else
#define VTYPE_E8_L4_E4M3  0x300000C0
#define VTYPE_E8_L4_E5M2  0x360001C0
#define VTYPE_E16_L4_FP16 0x300000C8
#define VTYPE_E32_L4_FP16 0x300000D0
#define VTYPE_E32_L4_BF16 0x360000D0
#define VTYPE_E32_L4_E4M3 0x300000D0
#endif

.global main
main:
  mv t6, ra

  li t0, MSTATUS_VS | MSTATUS_FS
  csrs mstatus, t0

  # =========================================================================
  # 3a-1: FP16 -> FP32 (G=2, W=2, n=4): 1.0 + 2^-26 -> 0x3F800001, fflags=0
  # =========================================================================
  li gp, 1
  csrw frm, zero
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3a_fp16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3a_fp16
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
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
  li t1, 0x3F800001
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3a-2: FP16 -> FP32 jam cancellation: 1.0 + 2^-26 - 2^-27 -> 0x3F800000
  # =========================================================================
  li gp, 2
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3a_cancel
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3a_cancel
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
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
  li t1, 0x3F800000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3a-3: BF16 -> FP32 (G=2, W=2, n=4): 1.0 + 2^-26 -> 0x3F800001, fflags=0
  # =========================================================================
  li gp, 3
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3a_bf16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3a_bf16
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E32_L4_BF16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x3F800001
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3a-4: E4M3 -> FP32 (G=1, W=4, n=4): 256.0 + 2^-18 -> 0x43800001, fflags=0
  # =========================================================================
  li gp, 4
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3a_e4m3
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3a_e4m3
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E32_L4_E4M3
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfqmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x43800001
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3b-1: All -0 products under RDN -> +0 (0x00000000)
  # =========================================================================
  li gp, 5
  li t0, 2 # RDN
  csrw frm, t0
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3b_neg0
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3b_neg0
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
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
  bnez t0, fail

  # =========================================================================
  # 3b-2: Exact cancellation (+1.0*1.0 + 1.0*(-1.0)) under RDN -> +0
  # =========================================================================
  li gp, 6
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3b_cancel
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3b_cancel
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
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
  bnez t0, fail

  # =========================================================================
  # 3c-1: Overflow FP16 C (+Inf, OF=0x04 only, no NX)
  # =========================================================================
  li gp, 7
  csrw frm, zero
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3c_fp16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3c_fp16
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
  li t1, 0x7C00
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x04
  bne t0, t1, fail

  # =========================================================================
  # 3c-2: Overflow FP16 C negative (-Inf, OF=0x04 only)
  # =========================================================================
  li gp, 8
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3c_fp16_neg
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3c_fp16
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
  li t1, 0xFC00
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x04
  bne t0, t1, fail

  # =========================================================================
  # 3c-3: Overflow E4M3 C (Saturate -> 0x7E, OF=0x04 only)
  # =========================================================================
  li gp, 9
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a_3c_e4m3
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3c_e4m3
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E8_L4_E4M3
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lbu t0, 0(a0)
  li t1, 0x7E
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x04
  bne t0, t1, fail

  # =========================================================================
  # 3c-4: Overflow E5M2 C (+Inf = 0x7C, OF=0x04 only, per G11)
  # =========================================================================
  li gp, 10
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a_3c_e5m2
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3c_e5m2
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E8_L4_E5M2
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lbu t0, 0(a0)
  li t1, 0x7C
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x04
  bne t0, t1, fail

  # =========================================================================
  # 3d-1: Subnormal operand (ref_exp=1 alignment -> 0x1A00, vs psm=0 0x1820)
  # =========================================================================
  li gp, 11
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3d_sub
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3d_sub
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
  li t1, 0x1A00
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3d-2: Subnormal output (denormalize-then-RTO -> 0x0201, no UF/NX)
  # =========================================================================
  li gp, 12
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3d_subout
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3d_subout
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
  li t1, 0x0201
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3e-1: sNaN operand -> canonical qNaN, NV (0x10)
  # =========================================================================
  li gp, 13
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3e_snan
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3e_one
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
  li t1, 0x7E00
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x10
  bne t0, t1, fail

  # =========================================================================
  # 3e-2: inf * 0 -> canonical qNaN, NV (0x10)
  # =========================================================================
  li gp, 14
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3e_inf0
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3e_inf0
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
  li t1, 0x7E00
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x10
  bne t0, t1, fail

  # =========================================================================
  # 3e-3: +inf and -inf products in one group -> canonical qNaN, NV (0x10)
  # =========================================================================
  li gp, 15
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3e_inf_opp
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3e_one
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
  li t1, 0x7E00
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x10
  bne t0, t1, fail

  # =========================================================================
  # 3e-4: qNaN only -> canonical qNaN, NO NV (fflags=0x00)
  # =========================================================================
  li gp, 16
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_3e_qnan
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3e_one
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
  li t1, 0x7E00
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # 3e-5: qNaN + (+inf) + (-inf) in 4-element group -> 0x7FC00000, NV (0x10)
  # =========================================================================
  li gp, 17
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_3e_qnan_infs
  vmtl_v V2, A0, X0, L_4
  la a0, src_b_3e_qnan_infs
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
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
  li t1, 0x7FC00000
  bne t0, t1, fail
  csrr t0, fflags
  li t1, 0x10
  bne t0, t1, fail

  li a0, 0
  mv ra, t6
  ret

fail:
  mv a0, gp
  mv ra, t6
  ret

.section .rodata
.balign 16

# 3a-1: FP16 -> FP32: A=[1.0, 2^-14, 0, 0..], B=[1.0, 2^-12, 0, 0..]
src_a_3a_fp16:
  .half 0x3C00, 0x0400
  .fill 30, 2, 0
src_b_3a_fp16:
  .half 0x3C00, 0x0C00
  .fill 30, 2, 0

# 3a-2: FP16 -> FP32: A=[1.0, 2^-14, -2^-14, 0..], B=[1.0, 2^-12, 2^-13, 0..]
src_a_3a_cancel:
  .half 0x3C00, 0x0400, 0x8400
  .fill 29, 2, 0
src_b_3a_cancel:
  .half 0x3C00, 0x0C00, 0x0800
  .fill 29, 2, 0

# 3a-3: BF16 -> FP32: A=[1.0, 2^-14, 0..], B=[1.0, 2^-12, 0..]
src_a_3a_bf16:
  .half 0x3F80, 0x3880
  .fill 30, 2, 0
src_b_3a_bf16:
  .half 0x3F80, 0x3980
  .fill 30, 2, 0

# 3a-4: E4M3 -> FP32: A=[256.0 (0x78), 2^-9 (0x01), 0..], B=[1.0 (0x38), 2^-9 (0x01), 0..]
src_a_3a_e4m3:
  .byte 0x78, 0x01
  .fill 62, 1, 0
src_b_3a_e4m3:
  .byte 0x38, 0x01
  .fill 62, 1, 0

# 3b-1: all -0 products (1.0 * -0.0)
src_a_3b_neg0:
  .half 0x3C00, 0x3C00, 0x3C00, 0x3C00
  .fill 28, 2, 0
src_b_3b_neg0:
  .half 0x8000, 0x8000, 0x8000, 0x8000
  .fill 28, 2, 0

# 3b-2: cancellation to 0 (1.0*1.0 + 1.0*(-1.0))
src_a_3b_cancel:
  .half 0x3C00, 0x3C00
  .fill 30, 2, 0
src_b_3b_cancel:
  .half 0x3C00, 0xBC00
  .fill 30, 2, 0

# 3c-1, 3c-2: FP16 overflow (32768.0 * 2.0)
src_a_3c_fp16:
  .half 0x7800
  .fill 31, 2, 0
src_a_3c_fp16_neg:
  .half 0xF800
  .fill 31, 2, 0
src_b_3c_fp16:
  .half 0x4000
  .fill 31, 2, 0

# 3c-3: E4M3 overflow (256.0 * 2.0)
src_a_3c_e4m3:
  .byte 0x78
  .fill 63, 1, 0
src_b_3c_e4m3:
  .byte 0x40
  .fill 63, 1, 0

# 3c-4: E5M2 overflow (32768.0 * 2.0)
src_a_3c_e5m2:
  .byte 0x78
  .fill 63, 1, 0
src_b_3c_e5m2:
  .byte 0x40
  .fill 63, 1, 0

# 3d-1: Subnormal operand ref_exp=1 alignment
src_a_3d_sub:
  .half 0x0001, 0x0400
  .fill 30, 2, 0
src_b_3d_sub:
  .half 0x7800, 0x3C00
  .fill 30, 2, 0

# 3d-2: Subnormal output denormalize-then-RTO
src_a_3d_subout:
  .half 0x0400, 0x0400
  .fill 30, 2, 0
src_b_3d_subout:
  .half 0x3800, 0x0400
  .fill 30, 2, 0

# 3e: NV tests
src_a_3e_snan:
  .half 0x7C01
  .fill 31, 2, 0
src_a_3e_inf0:
  .half 0x7C00, 0x3C00
  .fill 30, 2, 0
src_b_3e_inf0:
  .half 0x0000, 0x3C00
  .fill 30, 2, 0
src_a_3e_inf_opp:
  .half 0x7C00, 0xFC00
  .fill 30, 2, 0
src_a_3e_qnan:
  .half 0x7E00, 0x3C00
  .fill 30, 2, 0
src_b_3e_one:
  .half 0x3C00, 0x3C00
  .fill 30, 2, 0
src_a_3e_qnan_infs:
  .half 0x7E00, 0x7C00, 0xFC00
  .fill 29, 2, 0
src_b_3e_qnan_infs:
  .half 0x3C00, 0x3C00, 0x3C00
  .fill 29, 2, 0

src_zero:
  .fill 256, 1, 0

.section .bss
.balign 16
dst_buf:
  .fill 256, 1, 0
