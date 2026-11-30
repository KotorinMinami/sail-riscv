#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# P5 floating-point matrix multiply-accumulate extensions with OFP8 and OFP4 formats:
# Zvvofp4ofp8mm, Zvvofp4fp16mm, Zvvofp4bf16mm, Zvvofp4fp32mm,
# Zvvofp8mm, Zvvofp8fp16mm, Zvvofp8bf16mm, Zvvofp8fp32mm.
#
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
#define V12 12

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

.macro check_bytes ptr1, ptr2, count
  li t0, \count
  mv t1, \ptr1
  mv t2, \ptr2
1:
  beqz t0, 2f
  lbu t3, 0(t1)
  lbu t4, 0(t2)
  bne t3, t4, fail
  addi t1, t1, 1
  addi t2, t2, 1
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

.macro check_words ptr1, ptr2, count
  li t0, \count
  mv t1, \ptr1
  mv t2, \ptr2
1:
  beqz t0, 2f
  lw t3, 0(t1)
  lw t4, 0(t2)
  beq t3, t4, 3f
  slli t0, t0, 8
  add gp, gp, t0
  j fail
3:
  addi t1, t1, 4
  addi t2, t2, 4
  addi t0, t0, -1
  j 1b
2:
.endm

#if __riscv_xlen == 64
#define VTYPE_E8_E4M3_E4M3_E4M3  0x30000000000000C0
#define VTYPE_E8_E4M3_E4M3_E5M2  0x30000000000001C0
#define VTYPE_E16_E4M3_E5M2_FP16 0x32000000000000C8
#define VTYPE_E16_E2M1_E2M1_FP16 0x30000000000000C8
#define VTYPE_E32_E4M3_E4M3_FP32 0x20000000000000D0
#define VTYPE_E32_E2M1_E2M1_FP32 0x20000000000000D0
#define VTYPE_E8_ALTA1_RESERVED  0x34000000000000C0
#define VTYPE_E32_ALT1_RESERVED  0x20000000000001D0
#define VTYPE_E64_L2_M1          0x20000000000000D8
#else
#define VTYPE_E8_E4M3_E4M3_E4M3  0x300000C0
#define VTYPE_E8_E4M3_E4M3_E5M2  0x300001C0
#define VTYPE_E16_E4M3_E5M2_FP16 0x320000C8
#define VTYPE_E16_E2M1_E2M1_FP16 0x300000C8
#define VTYPE_E32_E4M3_E4M3_FP32 0x200000D0
#define VTYPE_E32_E2M1_E2M1_FP32 0x200000D0
#define VTYPE_E8_ALTA1_RESERVED  0x340000C0
#define VTYPE_E32_ALT1_RESERVED  0x200001D0
#define VTYPE_E64_L2_M1          0x200000D8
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
  # Test 1a: vfmmacc.vv, SEW=8, lambda=4 (M=16, EMUL_C=4), LMUL=1
  # E4M3 x E4M3 -> E4M3 (altfmt_A=0, altfmt_B=0, altfmt=0)
  # Row A: [1.0, 0.5, 1.5, -0.5] (raw: [0x38, 0x30, 0x3C, 0xB0])
  # Initial C: 1.0 (raw: 0x38)
  # Derived exact results:
  #   j=0: acc=1.0 + dot(4.0) = 5.0 -> raw: 0x4A, flags: 0x00
  #   j=1: acc=1.0 + dot(-0.5) = 0.5 -> raw: 0x30, flags: 0x00
  #   j=2: acc=1.0 + dot(4.0) = 5.0 -> raw: 0x4A, flags: 0x00
  #   j=3: acc=1.0 + dot(1.25) = 2.25 -> raw: 0x43, flags: 0x00
  # =========================================================================
  li gp, 10
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a1
  vmtl_v V2, A0, X0, L_4
  la a0, src_b1
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_c1a_init
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E8_E4M3_E4M3_E4M3
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e8, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c1a
  check_bytes a0, a2, 4

  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 1b: vfmmacc.vv, SEW=8, lambda=4, LMUL=1
  # E4M3 x E4M3 -> E5M2 (altfmt_A=0, altfmt_B=0, altfmt=1)
  # Initial C: 1.0 in E5M2 (raw: 0x3C)
  # =========================================================================
  li gp, 11
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a1
  vmtl_v V2, A0, X0, L_4
  la a0, src_b1
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_c1b_init
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E8_E4M3_E4M3_E5M2
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e8, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c1b
  check_bytes a0, a2, 4

  # j=3 result 2.25 rounds to 2.0 in E5M2, setting inexact (NX, bit 0 = 0x01)
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # Test 2a: vfwmmacc.vv (W=2), SEW=16, lambda=4, LMUL=1 (K_eff=8, M=8, N=4)
  # E4M3 x E5M2 -> FP16 (altfmt_A=0, altfmt_B=1, altfmt=0)
  # Initial C: 1.0 in FP16 (raw: 0x3C00)
  # =========================================================================
  li gp, 20
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a2
  vmtl_v V2, A0, X0, L_4
  la a0, src_b2
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c2a_init
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E16_E4M3_E5M2_FP16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c2a
  check_halfwords a0, a2, 4

  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 2b: vfqmmacc.vv (W=4), SEW=32, lambda=2, LMUL=1 (K_eff=8, M=8, N=4)
  # E4M3 x E4M3 -> FP32 (altfmt_A=0, altfmt_B=0, altfmt=0)
  # Initial C: 1.0 in FP32 (raw: 0x3F800000)
  # =========================================================================
  li gp, 21
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a2
  vmtl_v V2, A0, X0, L_2
  la a0, src_b2_e4m3
  vmtl_v V4, A0, X0, L_2
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_c2b_init
  vmtl_v V8, A0, X0, L_2

  li t2, VTYPE_E32_E4M3_E4M3_FP32
  li t3, 8
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfqmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_2
  la a2, exp_c2b
  check_words a0, a2, 4

  csrr t0, fflags
  beqz t0, 1f
  mv gp, t0
  j fail
1:

  # =========================================================================
  # Test 3a: Sub-byte EEW=4 nibbles: vfqmmacc.vv (W=4), SEW=16, lambda=4, LMUL=1
  # E2M1 x E2M1 -> FP16 (altfmt_A=0, altfmt_B=0, altfmt=0)
  # Initial C: 1.0 in FP16 (raw: 0x3C00)
  # =========================================================================
  li gp, 30
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a3
  vmtl_v V2, A0, X0, L_4
  la a0, src_b3
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c3a_init
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E16_E2M1_E2M1_FP16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfqmmacc_vv V8, V2, V4

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c3a
  check_halfwords a0, a2, 4

  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 3b: Sub-byte EEW=4 nibbles: vf8wmmacc.vv (W=8), SEW=32, lambda=2, LMUL=1
  # E2M1 x E2M1 -> FP32 (altfmt_A=0, altfmt_B=0, altfmt=0)
  # Initial C: 1.0 in FP32 (raw: 0x3F800000)
  # =========================================================================
  li gp, 31
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a3
  vmtl_v V2, A0, X0, L_2
  la a0, src_b3
  vmtl_v V4, A0, X0, L_2
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_c3b_init
  vmtl_v V8, A0, X0, L_2

  li t2, VTYPE_E32_E2M1_E2M1_FP32
  li t3, 8
  vsetvl t0, t3, t2
  csrw fflags, zero
  vf8wmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_2
  la a2, exp_c3b
  check_words a0, a2, 4

  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 4: OFP8 output overflow under default Saturate mode:
  # vfmmacc.vv, SEW=8, lambda=4, LMUL=1.
  # A: 16.0 (0x58), B: 16.0 (0x58), C_init: 256.0 (0x78)
  # Exact sum = 512.0. Max normal is 448.0 (0x7E).
  # Saturate mode clamp to 0x7E + OF|NX flags (0x05).
  # =========================================================================
  li gp, 40
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a4_sat
  vmtl_v V2, A0, X0, L_4
  la a0, src_b4_sat
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_c4_sat
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E8_E4M3_E4M3_E4M3
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfmmacc_vv V8, V2, V4

  vsetvli t0, x0, e8, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lbu t0, 0(a0)
  li t1, 0x7E
  bne t0, t1, fail

  csrr t0, fflags
  andi t0, t0, 0x05
  li t1, 0x05
  bne t0, t1, fail

  # =========================================================================
  # Test 5: Special values:
  # 5a: E4M3 NaN (0x7F) input -> quiet canonical NaN of FP32 (0x7FC00000), no NV
  # =========================================================================
  li gp, 51
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a5_e4m3_nan
  vmtl_v V2, A0, X0, L_2
  la a0, src_b5_one
  vmtl_v V4, A0, X0, L_2
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_c5_zero
  vmtl_v V8, A0, X0, L_2

  li t2, VTYPE_E32_E4M3_E4M3_FP32
  li t3, 8
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfqmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_2
  lw t0, 0(a0)
  li t1, 0x7FC00000
  bne t0, t1, fail

  csrr t0, fflags
  bnez t0, fail

  # 5b: E5M2 signaling NaN (0x7D) input -> canonical NaN of FP16 (0x7E00) + NV
  li gp, 52
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a5_e4m3_one
  vmtl_v V2, A0, X0, L_4
  la a0, src_b5_e5m2_snan
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c5_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E16_E4M3_E5M2_FP16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  # NV flag is bit 4 = 0x10
  csrr t0, fflags
  andi t0, t0, 0x10
  beqz t0, fail

  # 5c: E5M2 Inf (0x7C) * 0.0 (0x00) -> canonical NaN of FP16 (0x7E00) + NV
  li gp, 53
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_c5_zero
  vmtl_v V2, A0, X0, L_4
  la a0, src_b5_e5m2_inf
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c5_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_E16_E4M3_E5M2_FP16
  li t3, 16
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  csrr t0, fflags
  andi t0, t0, 0x10
  beqz t0, fail

  # =========================================================================
  # Test 6: Illegal instructions:
  # 6a: OFP4 row with altfmt_A=1 (reserved in tbl-fp-encoding-map)
  # =========================================================================
  li gp, 61
  li t2, VTYPE_E8_ALTA1_RESERVED
  li t3, 16
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6a
  la s2, resume_6a
fault_6a:
  vfwmmacc_vv V8, V2, V4
  j fail
resume_6a:
  beqz s3, fail

  # 6b: vfqmmacc with SEW=32 and altfmt=1 (reserved row in tbl-fp-encoding-map)
  li gp, 62
  li t2, VTYPE_E32_ALT1_RESERVED
  li t3, 8
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6b
  la s2, resume_6b
fault_6b:
  vfqmmacc_vv V8, V2, V4
  j fail
resume_6b:
  beqz s3, fail

  # 6c: Unenabled extension in config (vf8wmmacc SEW=64 requiring Zvvofp8fp64mm)
  li gp, 63
  li t2, VTYPE_E64_L2_M1
  li t3, 8
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6c
  la s2, resume_6c
fault_6c:
  vf8wmmacc_vv V8, V2, V4
  j fail
resume_6c:
  beqz s3, fail

  # 6d: Register-group overlap rule: vd overlaps vs1 (EMUL_C=4: V8..V11 overlaps V8; all aligned)
  li gp, 64
  li t2, VTYPE_E8_E4M3_E4M3_E4M3
  li t3, 16
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6d
  la s2, resume_6d
fault_6d:
  vfmmacc_vv V8, V8, V2
  j fail
resume_6d:
  beqz s3, fail

  # All tests passed!
  li a0, 0
  mv ra, t6
  ret

fail:
  mv a0, gp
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

# Test 1 data:
# Row A has [1.0, 0.5, 1.5, -0.5] in E4M3: [0x38, 0x30, 0x3C, 0xB0]
# Replicated across 16 rows (64 bytes)
src_a1:
  .fill 16, 4, 0xB03C3038

# Cols B (4 cols of 4 bytes each = 16 bytes):
# col 0: [2.0, 2.0, 1.0, 1.0] -> 0x38, 0x38, 0x40, 0x40 -> word: 0x38384040
# col 1: [1.0, 2.0, -1.0, 2.0] -> 0x40, 0xB8, 0x40, 0x38 -> word: 0x40B84038
# col 2: [0.5, 1.0, 2.0, 0.0] -> 0x00, 0x40, 0x38, 0x30 -> word: 0x00403830
# col 3: [2.0, -1.0, 0.5, 1.0] -> 0x38, 0x30, 0xB8, 0x40 -> word: 0x3830B840
src_b1:
  .byte 0x40, 0x40, 0x38, 0x38
  .byte 0x38, 0x40, 0xB8, 0x40
  .byte 0x30, 0x38, 0x40, 0x00
  .byte 0x40, 0xB8, 0x30, 0x38
  .fill 12, 4, 0

src_c1a_init:
  .fill 64, 4, 0x38383838

src_c1b_init:
  .fill 64, 4, 0x3C3C3C3C

exp_c1a:
  .byte 0x4A, 0x30, 0x4A, 0x43

exp_c1b:
  .byte 0x45, 0x38, 0x45, 0x42

# Test 2 data:
# Row A has 8 elements in E4M3: [1.0, 0.5, 2.0, -1.0, 1.5, -0.5, 0.25, 4.0]
# Raw bytes: [0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48]
# Replicated across 8 rows
src_a2:
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48
  .byte 0x38, 0x30, 0x40, 0xB8, 0x3C, 0xB0, 0x28, 0x48

# Cols B in E5M2 (4 cols of 8 bytes = 32 bytes):
src_b2:
  .fill 8, 1, 0x3C
  .byte 0x40, 0xBC, 0x40, 0xBC, 0x40, 0xBC, 0x40, 0xBC
  .fill 8, 1, 0x38
  .fill 8, 1, 0x40
  .fill 32, 1, 0

# Cols B in E4M3:
src_b2_e4m3:
  .fill 8, 1, 0x38
  .byte 0x40, 0xB8, 0x40, 0xB8, 0x40, 0xB8, 0x40, 0xB8
  .fill 8, 1, 0x30
  .fill 8, 1, 0x40
  .fill 32, 1, 0

src_c2a_init:
  .fill 128, 2, 0x3C00

exp_c2a:
  .half 0x4860, 0x4780, 0x44E0, 0x4C20

src_c2b_init:
  .fill 64, 4, 0x3F800000

exp_c2b:
  .word 0x410C0000, 0x40F00000, 0x409C0000, 0x41840000

# Test 3 data: EEW=4 nibbles
src_a3:
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34
  .byte 0x42, 0x65, 0x31, 0xca, 0x12, 0x54, 0x29, 0x34

# Cols B in E2M1 nibbles:
src_b3:
  .fill 8, 1, 0x42
  .fill 8, 1, 0x21
  .fill 8, 1, 0x22
  .fill 8, 1, 0xA4
  .fill 32, 1, 0

src_c3a_init:
  .fill 128, 2, 0x3C00

exp_c3a:
  .half 0x5000, 0x4C20, 0x4D20, 0x4580

src_c3b_init:
  .fill 64, 4, 0x3F800000

exp_c3b:
  .word 0x42000000, 0x41840000, 0x41A40000, 0x40B00000

# Test 4 data:
src_a4_sat:
  .fill 64, 1, 0x58

src_b4_sat:
  .fill 64, 1, 0x58

src_c4_sat:
  .fill 64, 4, 0x78787878

# Test 5 data:
src_a5_e4m3_nan:
  .byte 0x7F
  .fill 63, 1, 0

src_b5_one:
  .byte 0x38
  .fill 63, 1, 0

src_a5_e4m3_one:
  .fill 64, 1, 0x38

src_b5_e5m2_snan:
  .byte 0x7D
  .fill 63, 1, 0

src_b5_e5m2_inf:
  .byte 0x7C
  .fill 63, 1, 0

src_c5_zero:
  .fill 64, 4, 0

.section .bss
.balign 16
dst_buf:
  .fill 64, 4, 0
