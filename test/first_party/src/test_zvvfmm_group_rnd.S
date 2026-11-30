#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# Zvvfmm grouping and partial sum rounding:
# Test with override config: G = 1 (fp_group_size_exp = 0) and fp_partial_sum_rounding = Frm.
#
# With G=1 and Frm (with frm=RNE):
# Row A = [2^24, 1.0, -2^24, 1.0] . Row B = [1.0, 1.0, 1.0, 1.0] with C_init = 0:
# Group 0: S = 2^24, C = 2^24
# Group 1: S = 1.0, C = round_RNE(2^24 + 1.0) = 2^24 (inexact tie rounds to even)
# Group 2: S = -2^24, C = round_RNE(2^24 - 2^24) = 0.0
# Group 3: S = 1.0, C = round_RNE(0.0 + 1.0) = 1.0
#
# Result must be 1.0 (0x3F800000).
# Under the default config (G=4, Exact), this exact same computation yields 2.0 (0x40000000).

# Register indices
#define X0 0
#define A0 10
#define A2 12
#define T0 5
#define T1 6
#define T2 7

#define V2 2
#define V4 4
#define V8 8

# Lambda encoding constants
#define L_4 3

# Tile load and store macros
.macro vmtl_v vd, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vd) << 7) | 0x07)
.endm

.macro vmts_v vs3, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vs3) << 7) | 0x27)
.endm

# vfmmacc.vv macro
.macro vfmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x14 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

#if __riscv_xlen == 64
#define VTYPE_FP32 0x30000000000000D0
#else
#define VTYPE_FP32 0x300000D0
#endif

.global main
main:
  mv t6, ra

  # Enable vector and floating-point extensions in mstatus
  li t0, MSTATUS_VS | MSTATUS_FS
  csrs mstatus, t0

  # Set rounding mode to RNE (frm = 0)
  csrw frm, zero

  # Load A, B, and C=0
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a
  vmtl_v V2, A0, X0, L_4
  la a0, src_b
  vmtl_v V4, A0, X0, L_4
  la a0, src_zero
  vmtl_v V8, A0, X0, L_4

  # Run vfmmacc.vv with SEW=32, lambda=4, LMUL=1
  li t2, VTYPE_FP32
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  # Store result and verify C[0, 0] == 1.0 (0x3F800000)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x3F800000
  bne t0, t1, fail

  # Inexact flag (NX, bit 0) should be set due to intermediate rounding
  csrr t0, fflags
  andi t0, t0, 1
  beqz t0, fail

  # Test passed!
  li a0, 0
  mv ra, t6
  ret

fail:
  li a0, 1
  mv ra, t6
  ret

.section .rodata
.balign 4

# [2^24, 1.0, -2^24, 1.0]
src_a:
  .word 0x4B800000, 0x3F800000, 0xCB800000, 0x3F800000
  .fill 12, 4, 0

# [1.0, 1.0, 1.0, 1.0]
src_b:
  .word 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
  .fill 12, 4, 0

src_zero:
  .fill 16, 4, 0

.section .bss
.balign 16
dst_buf:
  .fill 16, 4, 0
