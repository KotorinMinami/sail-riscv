#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# Zvvofp8mm overflow with override config: ofp8_overflow = "Non_saturate".
#
# Arithmetic derivation (E4M3):
# Row A has element 16.0 (raw: 0x58; exp=11, bias=7 -> 2^4 = 16.0, frac=0).
# Row B has element 16.0 (raw: 0x58).
# Dot product = 16.0 * 16.0 = 256.0.
# Initial C = 256.0 (raw: 0x78; exp=15, bias=7 -> 2^8 = 256.0, frac=0).
# Sum = 256.0 + 256.0 = 512.0.
# E4M3 max normal is 448.0 (raw: 0x7E; exp=15, frac=6 -> (1 + 6/8)*256 = 448.0).
# Under Non_saturate mode, finite overflow with RNE produces canonical NaN (0x7F),
# and raises OF (bit 2 = 0x04) and NX (bit 0 = 0x01).
# (Under the default Saturate mode, this same calculation saturates to 0x7E).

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
#define VTYPE_E8_E4M3_E4M3_E4M3 0x30000000000000C0
#else
#define VTYPE_E8_E4M3_E4M3_E4M3 0x300000C0
#endif

.global main
main:
  mv t6, ra

  # Enable vector and floating-point extensions in mstatus
  li t0, MSTATUS_VS | MSTATUS_FS
  csrs mstatus, t0

  # Set rounding mode to RNE (frm = 0)
  csrw frm, zero

  # Load A, B, and C
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a
  vmtl_v V2, A0, X0, L_4
  la a0, src_b
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_c
  vmtl_v V8, A0, X0, L_4

  # Run vfmmacc.vv with SEW=8, lambda=4, LMUL=1, altfmt_A=0, altfmt_B=0, altfmt=0
  li t2, VTYPE_E8_E4M3_E4M3_E4M3
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  # Store result and verify C[0, 0] == 0x7F (canonical NaN)
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lbu t0, 0(a0)
  li t1, 0x7F
  bne t0, t1, fail

  # Overflow (OF, bit 2 = 0x04) and Inexact (NX, bit 0 = 0x01) flags must be set (0x05)
  csrr t0, fflags
  andi t0, t0, 0x05
  li t1, 0x05
  bne t0, t1, fail

  # Test passed!
  li a0, 0
  mv ra, t6
  ret

fail:
  li a0, 1
  mv ra, t6
  ret

.section .data
.balign 64
src_a:
  # 16 rows x 4 elements of E4M3: element 0 is 16.0 (0x58), rest 0.0
  .byte 0x58, 0x00, 0x00, 0x00
  .fill 15 * 4, 1, 0x00

src_b:
  # 16 rows x 4 elements of E4M3: element 0 is 16.0 (0x58), rest 0.0
  .byte 0x58, 0x00, 0x00, 0x00
  .fill 15 * 4, 1, 0x00

src_c:
  # 16 rows x 16 elements of E4M3: C[0,0] is 256.0 (0x78), rest 0.0
  .byte 0x78
  .fill 255, 1, 0x00

dst_buf:
  .fill 256, 1, 0x00
