#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# Zvvfmm floating-point matrix multiply-accumulate instructions:
# vfmmacc.vv, vfwmmacc.vv, vfqmmacc.vv, vf8wmmacc.vv
#
# Configuration: VLEN=512, Zvvfp16mm, Zvvfp16fp32mm, Zvvbf16mm, Zvvbf16fp32mm, Zvvfp32mm enabled.

# Register indices
#define X0 0
#define A0 10
#define A1 11
#define A2 12
#define T0 5
#define T1 6
#define T2 7

#define V0 0
#define V2 2
#define V4 4
#define V8 8
#define V10 10

# Lambda encoding constants
#define L_NONE 0
#define L_1    1
#define L_2    2
#define L_4    3
#define L_8    4
#define L_16   5
#define L_32   6
#define L_64   7

# Tile load and store macros
.macro vmtl_v vd, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vd) << 7) | 0x07)
.endm

.macro vmts_v vs3, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vs3) << 7) | 0x27)
.endm

# Zvvfmm instruction macros
# Fields: funct6 @ vm @ vs2 @ vs1 @ 0b001 (OPFVV) @ vd @ 0b1010111
.macro vfmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x14 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vfwmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x15 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vfqmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x16 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vf8wmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x17 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro check_words ptr1, ptr2, count
  li t0, \count
  mv t1, \ptr1
  mv t2, \ptr2
1:
  beqz t0, 2f
  lw t3, 0(t1)
  lw t4, 0(t2)
  bne t3, t4, fail
  addi t1, t1, 4
  addi t2, t2, 4
  addi t0, t0, -1
  j 1b
2:
.endm

.macro check_halfwords ptr1, ptr2, count
  li t0, \count
  mv t1, \ptr1
  mv t2, \ptr2
1:
  beqz t0, 2f
  lhu t3, 0(t1)
  lhu t4, 0(t2)
  bne t3, t4, fail
  addi t1, t1, 2
  addi t2, t2, 2
  addi t0, t0, -1
  j 1b
2:
.endm

#if __riscv_xlen == 64
#define VTYPE_FP32           0x30000000000000D0
#define VTYPE_FP32_FP16_FP16 0x30000000000000D0
#define VTYPE_FP32_BF16_BF16 0x36000000000000D0
#define VTYPE_FP32_FP16_BF16 0x32000000000000D0
#define VTYPE_BF16           0x36000000000001C8
#else
#define VTYPE_FP32           0x300000D0
#define VTYPE_FP32_FP16_FP16 0x300000D0
#define VTYPE_FP32_BF16_BF16 0x360000D0
#define VTYPE_FP32_FP16_BF16 0x320000D0
#define VTYPE_BF16           0x360001C8
#endif

.global main
main:
  mv t6, ra

  # Enable vector and floating-point extensions in mstatus
  li t0, MSTATUS_VS | MSTATUS_FS
  csrs mstatus, t0

  # Install trap handler
  la t0, trap_handler
  csrw mtvec, t0

  li s1, 0
  li s2, 0
  li s3, 0

  # =========================================================================
  # Test 1: vfmmacc.vv, SEW=32, lambda=4 (M=4, EMUL_C=1), LMUL=1, FP32,
  # nonzero initial C, exact small values.
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a1
  vmtl_v V2, A0, X0, L_4
  la a0, src_b1
  vmtl_v V4, A0, X0, L_4
  la a0, src_c1_init
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c1
  check_words a0, a2, 16

  # Verify no unexpected exceptions accrued
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 2: vfwmmacc.vv (W=2), SEW=32, lambda=4, LMUL=1 (K_eff=8, M=4, N=4)
  # =========================================================================
  # 2a: FP16 x FP16 -> FP32 (altfmt_A=0, altfmt_B=0)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a2_fp16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b2_fp16
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32_FP16_FP16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c2
  check_words a0, a2, 16

  # 2b: BF16 x BF16 -> FP32 (altfmt_A=1, altfmt_B=1)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a2_bf16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b2_bf16
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32_BF16_BF16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c2
  check_words a0, a2, 16

  # 2c: Mixed FP16 x BF16 -> FP32 (altfmt_A=0, altfmt_B=1)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a2_fp16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b2_bf16
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32_FP16_BF16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c2
  check_words a0, a2, 16

  # =========================================================================
  # Test 3: vfmmacc.vv BF16 x BF16 -> BF16 (SEW=16, altfmt=1)
  # with rounding (1.0 + 2^-8 rounds to 1.0) and NX flag accrual.
  # =========================================================================
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a3_bf16
  vmtl_v V2, A0, X0, L_4
  la a0, src_b3_bf16
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_128b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_BF16
  li t3, 32
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  # Result at C[0, 0] must be 1.0 (BF16 = 0x3F80)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x3F80
  bne t0, t1, fail

  # Inexact flag (NX, bit 0) must be accrued
  csrr t0, fflags
  andi t0, t0, 1
  beqz t0, fail

  # =========================================================================
  # Test 4: Grouping/rounding difference with default config (G=lambda=4, exact).
  # [2^24, 1.0, -2^24, 1.0] . [1.0, 1.0, 1.0, 1.0] + 0.0 = 2.0 (0x40000000).
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a4_fp32
  vmtl_v V2, A0, X0, L_4
  la a0, src_b4_fp32
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x40000000
  bne t0, t1, fail

  # =========================================================================
  # Test 5: Inactive tail columns of C are untouched (N=2 < M=4).
  # Columns 2 and 3 must retain sentinel 0xDEADBEEF.
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a1
  vmtl_v V2, A0, X0, L_4
  la a0, src_b1
  vmtl_v V4, A0, X0, L_4
  la a0, src_c5_sentinel
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 8               # N = 8 / (lambda * LMUL) = 2 active columns
  vsetvl t0, t3, t2
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c5_tail
  check_words a0, a2, 16

  # =========================================================================
  # Test 6: Illegal instruction when mstatus.FS is Off
  # =========================================================================
  li t0, MSTATUS_FS
  csrc mstatus, t0       # Disable FS

  li s3, 0
  la s1, fault_6
  la s2, resume_6
fault_6:
  vfmmacc_vv V8, V2, V4
  j fail
resume_6:
  beqz s3, fail

  # Re-enable FS
  li t0, MSTATUS_FS
  csrs mstatus, t0

  # =========================================================================
  # Test 7: Signaling NaN input raises NV and yields canonical NaN
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a7_snan
  vmtl_v V2, A0, X0, L_4
  la a0, src_b4_fp32
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x7FC00000      # Canonical FP32 NaN
  bne t0, t1, fail

  # NV flag (bit 4 = 0x10) must be accrued
  csrr t0, fflags
  andi t0, t0, 0x10
  beqz t0, fail

  # =========================================================================
  # Test 8: Additional illegal instruction cases
  # =========================================================================
  # 8a: vm=0 vfmmacc (microscaling reserved in P4b)
  li s3, 0
  la s1, fault_8a
  la s2, resume_8a
fault_8a:
  vfmmacc_vv V8, V2, V4, vm=0
  j fail
resume_8a:
  beqz s3, fail

  # 8b: vf8wmmacc (all OFP4/OFP8 rows reserved in P4b)
  li s3, 0
  la s1, fault_8b
  la s2, resume_8b
fault_8b:
  vf8wmmacc_vv V8, V2, V4
  j fail
resume_8b:
  beqz s3, fail

  # 8c: Reserved rounding mode in frm (0b101 = 5)
  li t0, 5
  csrw frm, t0
  li s3, 0
  la s1, fault_8c
  la s2, resume_8c
fault_8c:
  vfmmacc_vv V8, V2, V4
  j fail
resume_8c:
  beqz s3, fail
  csrw frm, zero

  # 8d: altfmt without Zvfbfa. This config enables IME FP extensions (so
  # vtype.altfmt is writable) and Zvfh, but not Zvfbfa. vsetvl with
  # e16, altfmt=1 (vtype 0x1C8 = altfmt | ma | ta | e16 | m1) must be
  # accepted, but an ordinary vector FP instruction must then be illegal
  # because the BF16 forms only exist with Zvfbfa.
  li t1, 0x1C8
  vsetvl t0, x0, t1
  csrr t0, vtype
  bltz t0, fail              # vill must be clear
  andi t0, t0, 0x1FF
  li t1, 0x1C8
  bne t0, t1, fail           # altfmt (bit 8), ma, ta, e16, m1
  li s3, 0
  la s1, fault_8d
  la s2, resume_8d
fault_8d:
  vfadd.vv v8, v4, v2
  j fail
resume_8d:
  beqz s3, fail

  # =========================================================================
  # Test 9: Signed-zero rules (IEEE 754-2019 6.3) for vfmmacc.vv (FP32)
  # (i)   frm=RDN (2): C = +0, all +0 inputs -> C stays +0 (0x00000000)
  # (ii)  frm=RDN (2): C = -0, all +0 inputs -> C stays -0 (0x80000000)
  # (iii) C = +0, exact cancellation (1.0*1.0 + (-1.0)*1.0):
  #       -> -0 (0x80000000) under RDN, +0 (0x00000000) under RNE
  # =========================================================================
  li t0, 2
  csrw frm, t0           # frm = RDN

  # (i) C = +0, all +0 inputs -> +0 (0x00000000)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_zero_64b
  vmtl_v V2, A0, X0, L_4
  vmtl_v V4, A0, X0, L_4
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, src_zero_64b
  check_words a0, a2, 16
  csrr t0, fflags
  bnez t0, fail

  # (ii) C = -0, all +0 inputs -> -0 (0x80000000)
  la a0, src_c9_negzero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, src_c9_negzero
  check_words a0, a2, 1
  csrr t0, fflags
  bnez t0, fail

  # (iii-RDN) C = +0, exact cancellation -> -0 (0x80000000)
  la a0, src_a9_cancel
  vmtl_v V2, A0, X0, L_4
  la a0, src_b9_cancel
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, src_c9_negzero
  check_words a0, a2, 1
  csrr t0, fflags
  bnez t0, fail

  # (iii-RNE) C = +0, exact cancellation -> +0 (0x00000000)
  csrw frm, zero         # frm = RNE
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, src_zero_64b
  check_words a0, a2, 1
  csrr t0, fflags
  bnez t0, fail

  # All tests passed!
  li a0, 0
  mv ra, t6
  ret

fail:
  li a0, 1
  mv ra, t6
  ret

.balign 4
trap_handler:
  csrr t0, mepc
  csrr t1, mcause
  li t2, CAUSE_ILLEGAL_INSTRUCTION
  bne t1, t2, fail
  bne t0, s1, fail
  csrw mepc, s2
  li s3, 1
  mret

.section .rodata
.balign 4

# Test 1 data: FP32 4x4 GEMM with nonzero initial C
# Row 0: [ 1.0,  2.0, -1.0,  0.5]
# Row 1: [ 0.0, -3.0,  4.0,  1.0]
# Row 2: [ 2.0,  1.0,  0.0, -2.0]
# Row 3: [-1.5,  0.0,  2.0,  3.0]
src_a1:
  .word 0x3F800000, 0x40000000, 0xBF800000, 0x3F000000
  .word 0x00000000, 0xC0400000, 0x40800000, 0x3F800000
  .word 0x40000000, 0x3F800000, 0x00000000, 0xC0000000
  .word 0xBFC00000, 0x00000000, 0x40000000, 0x40400000

# Row 0 of B_tile: [ 2.0,  1.0,  0.0, -2.0]
# Row 1 of B_tile: [ 0.0,  3.0, -1.0,  1.0]
# Row 2 of B_tile: [ 1.0, -2.0,  2.0,  0.0]
# Row 3 of B_tile: [-1.0,  0.0,  4.0,  1.0]
src_b1:
  .word 0x40000000, 0x3F800000, 0x00000000, 0xC0000000
  .word 0x00000000, 0x40400000, 0xBF800000, 0x3F800000
  .word 0x3F800000, 0xC0000000, 0x40000000, 0x00000000
  .word 0xBF800000, 0x00000000, 0x40800000, 0x3F800000

# Initial C
# Row 0: [ 1.0, -0.5,  2.0,  0.5]
# Row 1: [ 2.0,  1.0, -1.0,  3.0]
# Row 2: [-1.0,  4.0,  0.5, -2.0]
# Row 3: [ 0.5, -1.0,  1.5, -0.5]
src_c1_init:
  .word 0x3F800000, 0xBF000000, 0x40000000, 0x3F000000
  .word 0x40000000, 0x3F800000, 0xBF800000, 0x40400000
  .word 0xBF800000, 0x40800000, 0x3F000000, 0xC0000000
  .word 0x3F000000, 0xBF800000, 0x3FC00000, 0xBF000000

# Expected C = C_init + A x B
# Row 0: [ 4.0,   7.0, -3.0, -4.0]
# Row 1: [-3.0, -11.0, 13.0, 20.0]
# Row 2: [ 8.0,   5.0,  0.5, -6.0]
# Row 3: [-8.5,   0.0,  4.0, 12.0]
exp_c1:
  .word 0x40800000, 0x40E00000, 0xC0400000, 0xC0800000
  .word 0xC0400000, 0xC1300000, 0x41500000, 0x41A00000
  .word 0x41000000, 0x40A00000, 0x3F000000, 0xC0C00000
  .word 0xC1080000, 0x00000000, 0x40800000, 0x41400000

# Test 2 data: vfwmmacc.vv (W=2, K_eff=8, M=4, N=4)
# FP16 inputs: 16 words (32 halfwords)
src_a2_fp16:
  .word 0x40003C00, 0xBC004200, 0x40003800, 0x3C00C000
  .word 0xBC004000, 0x3C003800, 0x0000C000, 0x42003C00
  .word 0x3C003800, 0x4000BC00, 0xC2000000, 0x3C004000
  .word 0x0000BC00, 0x3C004000, 0x40003C00, 0x3800BC00

src_b2_fp16:
  .word 0x3C004000, 0x4000BC00, 0xBC004400, 0x42003800
  .word 0xC0003C00, 0x00004000, 0x42003C00, 0x4000BC00
  .word 0x3C000000, 0xBC003C00, 0x38004000, 0xBC004000
  .word 0x4000BC00, 0x3C000000, 0x3C00B800, 0x40004200

# BF16 inputs for Test 2: exact same numeric values as FP16
src_a2_bf16:
  .word 0x40003F80, 0xBF804040, 0x40003F00, 0x3F80C000
  .word 0xBF804000, 0x3F803F00, 0x0000C000, 0x40403F80
  .word 0x3F803F00, 0x4000BF80, 0xC0400000, 0x3F804000
  .word 0x0000BF80, 0x3F804000, 0x40003F80, 0x3F00BF80

src_b2_bf16:
  .word 0x3F804000, 0x4000BF80, 0xBF804080, 0x40403F00
  .word 0xC0003F80, 0x00004000, 0x40403F80, 0x4000BF80
  .word 0x3F800000, 0xBF803F80, 0x3F004000, 0xBF804000
  .word 0x4000BF80, 0x3F800000, 0x3F80BF00, 0x40004040

# Expected C for Test 2 (FP32)
# Row 0: [ 1.0,  13.5,  3.0, -0.25]
# Row 1: [ 6.0,   8.0, -6.5,   7.0]
# Row 2: [14.0, -12.5, -0.5,   8.5]
# Row 3: [ 1.0,  12.0,  1.5,   1.5]
exp_c2:
  .word 0x3F800000, 0x41580000, 0x40400000, 0xBE800000
  .word 0x40C00000, 0x41000000, 0xC0D00000, 0x40E00000
  .word 0x41600000, 0xC1480000, 0xBF000000, 0x41080000
  .word 0x3F800000, 0x41400000, 0x3FC00000, 0x3FC00000

# Test 3 data: BF16 x BF16 -> BF16
# Row 0 has 1.0 (0x3F80) and 1.0 (0x3F80)
src_a3_bf16:
  .word 0x3F803F80
  .fill 31, 2, 0

# Row 0 has 1.0 (0x3F80) and 2^-8 (0x3B80)
src_b3_bf16:
  .word 0x3B803F80
  .fill 31, 2, 0

# Test 4 data: FP32 grouping/rounding test
# [2^24, 1.0, -2^24, 1.0]
src_a4_fp32:
  .word 0x4B800000, 0x3F800000, 0xCB800000, 0x3F800000
  .fill 12, 4, 0

# [1.0, 1.0, 1.0, 1.0]
src_b4_fp32:
  .word 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
  .fill 12, 4, 0

# Test 5 data: initial C. The active columns 0 and 1 hold the test 1
# initial C values (so the expected results are those of test 1); the tail
# columns 2 and 3 hold a sentinel that must be left untouched.
src_c5_sentinel:
  .word 0x3F800000, 0xBF000000, 0xDEADBEEF, 0xDEADBEEF   # 1.0, -0.5
  .word 0x40000000, 0x3F800000, 0xDEADBEEF, 0xDEADBEEF   # 2.0, 1.0
  .word 0xBF800000, 0x40800000, 0xDEADBEEF, 0xDEADBEEF   # -1.0, 4.0
  .word 0x3F000000, 0xBF800000, 0xDEADBEEF, 0xDEADBEEF   # 0.5, -1.0

exp_c5_tail:
  .word 0x40800000, 0x40E00000, 0xDEADBEEF, 0xDEADBEEF
  .word 0xC0400000, 0xC1300000, 0xDEADBEEF, 0xDEADBEEF
  .word 0x41000000, 0x40A00000, 0xDEADBEEF, 0xDEADBEEF
  .word 0xC1080000, 0x00000000, 0xDEADBEEF, 0xDEADBEEF

# Test 7 data: Signaling NaN input in A
src_a7_snan:
  .word 0x7F800001, 0x00000000, 0x00000000, 0x00000000
  .fill 12, 4, 0

# Zero buffers
src_zero_64b:
  .fill 16, 4, 0

src_zero_128b:
  .fill 32, 4, 0

# Test 9 data: signed-zero checks
src_c9_negzero:
  .word 0x80000000
  .fill 15, 4, 0

src_a9_cancel:
  .word 0x3F800000, 0xBF800000, 0x00000000, 0x00000000
  .fill 12, 4, 0

src_b9_cancel:
  .word 0x3F800000, 0x3F800000, 0x00000000, 0x00000000
  .fill 12, 4, 0

.section .bss
.balign 16
dst_buf:
  .fill 64, 4, 0
