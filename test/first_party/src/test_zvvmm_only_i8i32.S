#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# Override config enabling ONLY Zvvi8i32mm and Zvvmtls.
#
# Configuration: VLEN=512, Zvvi8i32mm=true, Zvvmtls=true, others=false.

# Register indices
#define X0 0
#define A0 10
#define A1 11
#define A2 12
#define T0 5
#define T1 6
#define T2 7

#define V0 0
#define V1 1
#define V2 2
#define V3 3
#define V4 4
#define V5 5
#define V6 6
#define V8 8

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

# Zvvmm MAC instruction macros
.macro vmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x38 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vwmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x39 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vqmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x3a << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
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

#if __riscv_xlen == 64
#define VTYPE_LAMBDA2 0x20000000000000D0
#define VTYPE_VQMMACC 0x24000000000000D0
#define SHIFT_LAMBDA  60
#else
#define VTYPE_LAMBDA2 0x200000D0
#define VTYPE_VQMMACC 0x240000D0
#define SHIFT_LAMBDA  28
#endif

.global main
main:
  mv t6, ra

  # Enable vector extension in mstatus
  li t0, MSTATUS_VS
  csrs mstatus, t0

  # Install trap handler
  la t0, trap_handler
  csrw mtvec, t0

  li s1, 0
  li s2, 0
  li s3, 0

  # =========================================================================
  # Part A: Verify lambda fields exist in vtype even though only Zvvi8i32mm
  # is enabled.
  # =========================================================================
  li t2, VTYPE_LAMBDA2
  li t3, 16
  vsetvl t0, t3, t2
  csrr t1, vtype
  bltz t1, fail
  srli t3, t1, SHIFT_LAMBDA
  andi t3, t3, 0x7
  li t4, 0b010
  bne t3, t4, fail

  # =========================================================================
  # Part B: Verify vqmmacc.vv at SEW=32 (Zvvi8i32mm) works correctly.
  # SEW=32, LMUL=1, lambda=2 (linesize=2, M=8, N=8, K_eff=8).
  # A is 8x8 uint8 of all 1s (loaded with vmtl.v at SEW=32, LMUL=1, lambda=2).
  # B is 8x8 int8 of all 2s (loaded with vmtl.v at SEW=32, LMUL=1, lambda=2).
  # C is 8x8 int32, initialized to 0 (loaded with vmtl.v at SEW=32, LMUL=4, lambda=2).
  # Result: C[i, j] = 8 * (1 * 2) = 16.
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a_ones
  vmtl_v V2, A0, X0, L_2
  la a0, src_b_twos
  vmtl_v V4, A0, X0, L_2
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_c_zero
  vmtl_v V8, A0, X0, L_2

  li t2, VTYPE_VQMMACC
  li t3, 16
  vsetvl t0, t3, t2
  vqmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_2
  la a2, exp_c_sixteen
  check_words a0, a2, 64

  # =========================================================================
  # Part C: Verify vwmmacc.vv at SEW=16 (Zvvi8i16mm) is ILLEGAL because
  # Zvvi8i16mm is NOT enabled in this configuration.
  # =========================================================================
  vsetvli t0, x0, e16, m1, ta, ma
  li s3, 0
  la s1, fault_c
  la s2, resume_c
fault_c:
  vwmmacc_vv V8, V2, V4
  j fail
resume_c:
  beqz s3, fail

  # =========================================================================
  # Part D: Verify vmmacc.vv at SEW=32 (Zvvi32mm) is ILLEGAL because
  # Zvvi32mm is NOT enabled in this configuration (only Zvvi8i32mm is).
  # =========================================================================
  li t2, VTYPE_VQMMACC
  li t3, 16
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_d
  la s2, resume_d
fault_d:
  vmmacc_vv V8, V2, V4
  j fail
resume_d:
  beqz s3, fail

  # All checks passed!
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
src_a_ones:
  .fill 64, 1, 1

.balign 4
src_b_twos:
  .fill 64, 1, 2

.balign 4
src_c_zero:
  .fill 64, 4, 0

.balign 4
exp_c_sixteen:
  .fill 64, 4, 16

.section .bss
.balign 64
dst_buf:
  .space 512
