#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# P6 microscaling multi-block cases with bs=1 and shortened groups:
# Uses config override: G=4 (fp_group_size_exp = 2) and fp_partial_sum_rounding = Frm.
#
# Covers:
#   2a. Multi-block case with bs=1 (block_size=16) and different scales:
#       vf8wmmacc.vv (OFP4 -> FP32), SEW=32, W=8, lambda=4, LMUL=1, bs=1.
#       K_eff = 32 elements -> 2 blocks (s=0: k=0..15, s=1: k=16..31).
#       Block 0 scale: scale_A=128 (2^+1), scale_B=127 (2^0) -> scale_exp = +1.
#       Block 1 scale: scale_A=125 (2^-2), scale_B=127 (2^0) -> scale_exp = -2.
#       Block 0: 16 elements of 1.5 (0x3) -> dot = 16 * (1.5 * 1.5) = 36.0.
#                scaled_S0 = 36.0 * 2^1 = 72.0.
#       Block 1: 16 elements of 2.0 (0x4) -> dot = 16 * (2.0 * 2.0) = 64.0.
#                scaled_S1 = 64.0 * 2^-2 = 16.0.
#       C = round_frm(round_frm(0.0 + 72.0) + 16.0) = 88.0 (0x42B00000).
#
#   2b. Block boundary splitting an LMUL=1 step causing shortened groups:
#       vf8wmmacc.vv, step 0 has 32 scalar elements = 4 subdots.
#       Unscaled step would form a single group of G=4 subdots.
#       With bs=1 (block_size=16), block 0 has 2 subdots, block 1 has 2 subdots.
#       Each block is restricted to g_len = min(4, 2) = 2 (shortened group!).
#       With rnd=frm and frm=RNE:
#         Initial C = 2^24 = 16777216.0 (0x4B800000).
#         In FP32, 2^24 has LSB=2.0, so 16777218.0 is 0x4B800001 and 16777217.0
#         (2^24 + 1.0) is halfway between 16777216.0 (even) and 16777218.0 (odd).
#         Block 0 scaled sum = 1.0 (scale_exp = 0, single 1.0 x 1.0 product).
#           round_RNE(16777216.0 + 1.0) rounds to even -> 16777216.0 (NX raised).
#         Block 1 scaled sum = 1.0 (scale_exp = 0, single 1.0 x 1.0 product).
#           round_RNE(16777216.0 + 1.0) rounds to even -> 16777216.0 (NX raised).
#         Result = 16777216.0 (0x4B800000) with NX set.
#         If unshortened as one group of G=4:
#           Group sum = 1.0 + 1.0 = 2.0.
#           round_RNE(16777216.0 + 2.0) = 16777218.0 (0x4B800001) exact, without NX.

# Register indices
#define X0 0
#define A0 10
#define A2 12
#define T0 5
#define T1 6
#define T2 7

#define V0 0
#define V2 2
#define V4 4
#define V8 8
#define V12 12

# Lambda encoding constants
#define L_4 3

# Tile load and store macros
.macro vmtl_v vd, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vd) << 7) | 0x07)
.endm

.macro vmts_v vs3, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vs3) << 7) | 0x27)
.endm

# vf8wmmacc.vv macro
.macro vf8wmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x17 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (1 << 12) | ((\vd) << 7) | 0x57)
.endm

#if __riscv_xlen == 64
#define VTYPE_E32_OFP4_FP32_BS1 0x38000000000000D0
#else
#define VTYPE_E32_OFP4_FP32_BS1 0x380000D0
#endif

.global main
main:
  mv t6, ra

  # Enable vector and floating-point extensions in mstatus
  li t0, MSTATUS_VS | MSTATUS_FS
  csrs mstatus, t0

  # Set rounding mode to RNE (frm = 0)
  csrw frm, zero

  # =========================================================================
  # Test 2a: Multi-block case with bs=1 and different scales
  # =========================================================================
  li gp, 21

  # Load scales into v0 (vle16.v)
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_2a
  vle16.v v0, (a0)

  # Load A (v8) and B (v12) using vmtl
  la a0, src_a_2a
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_2a
  vmtl_v V12, A0, X0, L_4

  # Clear C (v4, EMUL_C=1)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_zero_64b
  vmtl_v V4, A0, X0, L_4

  # Set vtype: SEW=32, lambda=4, LMUL=1, bs=1
  li t2, VTYPE_E32_OFP4_FP32_BS1
  li t3, 4 # VL=4 (N=1)
  vsetvl t0, t3, t2

  csrw fflags, zero
  vf8wmmacc_vv V4, V8, V12, vm=0

  # Store C and verify C[0, 0] == 88.0 (0x42B00000)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x42B00000
  bne t0, t1, fail

  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 2b: Shortened group observable test
  # =========================================================================
  li gp, 22

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_2b
  vle16.v v0, (a0)

  la a0, src_a_2b
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_2b
  vmtl_v V12, A0, X0, L_4

  # Load C with initial 2^24 (0x4B800000)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c_init_2b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E32_OFP4_FP32_BS1
  li t3, 4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vf8wmmacc_vv V4, V8, V12, vm=0

  # Store C and verify C[0, 0] == 0x4B800000 (tie-to-even preserved)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lw t0, 0(a0)
  li t1, 0x4B800000
  bne t0, t1, fail

  # Verify inexact flag (NX, bit 0) is set
  csrr t0, fflags
  andi t0, t0, 1
  beqz t0, fail

  # All tests passed!
  li a0, 0
  mv ra, t6
  ret

fail:
  mv a0, gp
  mv ra, t6
  ret

.section .rodata
.balign 4

# Test 2a scales:
# Element 0 (block 0): pair = (0x7F << 8) | 0x80 = 0x7F80 (scale_A=128, scale_B=127)
# Element 1 (block 1): pair = (0x7F << 8) | 0x7D = 0x7F7D (scale_A=125, scale_B=127)
src_scales_2a:
  .half 0x7F80, 0x7F7D
  .fill 30, 2, 0

# Test 2a A data:
# Block 0 (k=0..15): 16 nibbles of 0x3 (1.5) -> 8 bytes of 0x33
# Block 1 (k=16..31): 16 nibbles of 0x4 (2.0) -> 8 bytes of 0x44
src_a_2a:
  .fill 8, 1, 0x33
  .fill 8, 1, 0x44
  .fill 48, 1, 0x00

src_b_2a:
  .fill 8, 1, 0x33
  .fill 8, 1, 0x44
  .fill 48, 1, 0x00

# Test 2b scales:
# Element 0 (block 0): pair = (0x7F << 8) | 0x7F = 0x7F7F (scale_A=127, scale_B=127 -> scale_exp=0)
# Element 1 (block 1): pair = (0x7F << 8) | 0x7F = 0x7F7F (scale_A=127, scale_B=127 -> scale_exp=0)
src_scales_2b:
  .half 0x7F7F, 0x7F7F
  .fill 30, 2, 0

# Test 2b A & B data:
# Element 0 (byte 0, low nibble): 1.0 (0x2).
# Element 16 (byte 8, low nibble): 1.0 (0x2).
# Rest 0.
src_a_2b:
  .byte 0x02
  .fill 7, 1, 0x00
  .byte 0x02
  .fill 55, 1, 0x00

src_b_2b:
  .byte 0x02
  .fill 7, 1, 0x00
  .byte 0x02
  .fill 55, 1, 0x00

src_c_init_2b:
  .word 0x4B800000 # 2^24 in FP32
  .fill 63, 4, 0

src_zero_64b:
  .fill 64, 1, 0

.section .bss
.balign 64
dst_buf:
  .fill 256, 1, 0
