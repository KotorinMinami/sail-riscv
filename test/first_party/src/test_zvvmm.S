#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# Zvvmm integer matrix multiply-accumulate instructions:
# vmmacc.vv, vwmmacc.vv, vqmmacc.vv, v8wmmacc.vv
#
# Configuration: VLEN=512, all 13 Zvvi*mm extensions enabled.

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
#define V10 10
#define V12 12
#define V16 16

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
# Fields: funct6 @ vm @ vs2 @ vs1 @ 0b000 @ vd @ 0b1010111
.macro vmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x38 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vwmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x39 << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vqmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x3a << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro v8wmmacc_vv vd, vs1, vs2, vm=1
  .4byte ((0x3b << 26) | ((\vm) << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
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
#define VTYPE_T1 0x30000000000000D0
#define VTYPE_T2 0x24000000000000D1
#define VTYPE_T2_ALIGNED 0x20000000000000D0
#define VTYPE_T3 0x30000000000000C0
#define VTYPE_T5 0x10000000000000D0
#else
#define VTYPE_T1 0x300000D0
#define VTYPE_T2 0x240000D1
#define VTYPE_T2_ALIGNED 0x200000D0
#define VTYPE_T3 0x300000C0
#define VTYPE_T5 0x100000D0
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
  # Test 1: vmmacc.vv, SEW=32, lambda=4 (M=4, EMUL_C=1), LMUL=1, signed,
  # nonzero initial C, including overflow wrapping past 32 bits.
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a1
  vmtl_v V2, A0, X0, L_4
  la a0, src_b1
  vmtl_v V4, A0, X0, L_4
  la a0, src_c1_init
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_T1
  li t3, 16
  vsetvl t0, t3, t2
  vmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c1
  check_words a0, a2, 16

  # =========================================================================
  # Test 2: vqmmacc.vv (Zvvi8i32mm), SEW=32, lambda=2 (M=8, EMUL_C=4),
  # LMUL=2 (K_eff=16) -> exercises lambda*W chunk layout;
  # altfmt_A=1 (unsigned, values > 127) and B signed (negative values).
  # =========================================================================
  vsetvli t0, x0, e32, m2, ta, ma
  la a0, src_a2
  vmtl_v V2, A0, X0, L_2
  la a0, src_b2
  vmtl_v V4, A0, X0, L_2
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_c2_zero
  vmtl_v V8, A0, X0, L_2

  li t2, VTYPE_T2
  li t3, 32
  vsetvl t0, t3, t2
  vqmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_2
  la a2, exp_c2
  check_words a0, a2, 64

  # =========================================================================
  # Test 3: vwmmacc.vv Int4->Int8 (Zvvi4i8mm), SEW=8, lambda=4 (M=16, EMUL_C=4),
  # LMUL=1 (K_eff=8), signed nibbles including negative values.
  # =========================================================================
  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a3
  vmtl_v V2, A0, X0, L_4
  la a0, src_b3
  vmtl_v V4, A0, X0, L_4
  vsetvli t0, x0, e8, m4, ta, ma
  la a0, src_c3_zero
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_T3
  li t3, 64
  vsetvl t0, t3, t2
  vwmmacc_vv V8, V2, V4

  vsetvli t0, x0, e8, m4, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c3
  check_words a0, a2, 64

  # =========================================================================
  # Test 4: Partial columns: VL = lambda*LMUL*N with N=2 < M=4.
  # C tail columns (columns 2 and 3) must be unchanged (pre-filled sentinel).
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a4
  vmtl_v V2, A0, X0, L_4
  la a0, src_b4
  vmtl_v V4, A0, X0, L_4
  la a0, src_c4_sentinel
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_T1
  li t3, 8
  vsetvl t0, t3, t2
  vmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, exp_c4
  check_words a0, a2, 16

  # =========================================================================
  # Test 4b: VL = 0: no elements modified
  # =========================================================================
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a4
  vmtl_v V2, A0, X0, L_4
  la a0, src_b4
  vmtl_v V4, A0, X0, L_4
  la a0, src_c4_sentinel
  vmtl_v V8, A0, X0, L_4

  li t2, VTYPE_T1
  li t3, 0
  vsetvl t0, t3, t2
  vmmacc_vv V8, V2, V4

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vmts_v V8, A0, X0, L_4
  la a2, src_c4_sentinel
  check_words a0, a2, 16

  # =========================================================================
  # Test 5: EMUL_C=16: SEW=32, lambda=1 (M=16, EMUL_C=16), vd = v16:
  # C register r holds column r (element i = row i). Check with ordinary vse32.
  # =========================================================================
  # Load A (16 words) and B (16 words)
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_a5
  vle32.v v2, (a0)
  la a0, src_b5
  vle32.v v4, (a0)

  # Zero v16..v31
  vmv.v.i v16, 0
  vmv.v.i v17, 0
  vmv.v.i v18, 0
  vmv.v.i v19, 0
  vmv.v.i v20, 0
  vmv.v.i v21, 0
  vmv.v.i v22, 0
  vmv.v.i v23, 0
  vmv.v.i v24, 0
  vmv.v.i v25, 0
  vmv.v.i v26, 0
  vmv.v.i v27, 0
  vmv.v.i v28, 0
  vmv.v.i v29, 0
  vmv.v.i v30, 0
  vmv.v.i v31, 0

  li t2, VTYPE_T5
  li t3, 16
  vsetvl t0, t3, t2
  vmmacc_vv V16, V2, V4

  # Check columns in registers v16..v31
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, dst_buf
  vse32.v v16, (a0)
  la a2, exp_c5_col0
  check_words a0, a2, 16
  vse32.v v17, (a0)
  la a2, exp_c5_col1
  check_words a0, a2, 16
  vse32.v v18, (a0)
  la a2, exp_c5_col2
  check_words a0, a2, 16
  vse32.v v19, (a0)
  la a2, exp_c5_col3
  check_words a0, a2, 16
  vse32.v v20, (a0)
  la a2, exp_c5_col4
  check_words a0, a2, 16
  vse32.v v21, (a0)
  la a2, exp_c5_col5
  check_words a0, a2, 16
  vse32.v v22, (a0)
  la a2, exp_c5_col6
  check_words a0, a2, 16
  vse32.v v23, (a0)
  la a2, exp_c5_col7
  check_words a0, a2, 16
  vse32.v v24, (a0)
  la a2, exp_c5_col8
  check_words a0, a2, 16
  vse32.v v25, (a0)
  la a2, exp_c5_col9
  check_words a0, a2, 16
  vse32.v v26, (a0)
  la a2, exp_c5_col10
  check_words a0, a2, 16
  vse32.v v27, (a0)
  la a2, exp_c5_col11
  check_words a0, a2, 16
  vse32.v v28, (a0)
  la a2, exp_c5_col12
  check_words a0, a2, 16
  vse32.v v29, (a0)
  la a2, exp_c5_col13
  check_words a0, a2, 16
  vse32.v v30, (a0)
  la a2, exp_c5_col14
  check_words a0, a2, 16
  vse32.v v31, (a0)
  la a2, exp_c5_col15
  check_words a0, a2, 16

  # =========================================================================
  # Test 6: Illegal instruction cases (mcause 2, check mepc)
  # =========================================================================
  # 6a: vm=0 vmmacc (reserved)
  li s3, 0
  la s1, fault_6a
  la s2, resume_6a
fault_6a:
  vmmacc_vv V8, V2, V4, vm=0
  j fail
resume_6a:
  beqz s3, fail

  # 6b: v8wmmacc at SEW=16 (reserved row in encoding map)
  vsetvli t0, x0, e16, m1, ta, ma
  li s3, 0
  la s1, fault_6b
  la s2, resume_6b
fault_6b:
  v8wmmacc_vv V8, V2, V4
  j fail
resume_6b:
  beqz s3, fail

  # 6c: vd not aligned to EMUL_C (vd=v2 when EMUL_C=4, vs1=v8, vs2=v10 so no overlap)
  li t2, VTYPE_T2_ALIGNED
  li t3, 8
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6c
  la s2, resume_6c
fault_6c:
  vmmacc_vv V2, V8, V10
  j fail
resume_6c:
  beqz s3, fail

  # 6d: VL not a multiple of lambda*LMUL (linesize=4, VL=3)
  li t2, VTYPE_T1
  li t3, 3
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6d
  la s2, resume_6d
fault_6d:
  vmmacc_vv V8, V2, V4
  j fail
resume_6d:
  beqz s3, fail

  # 6e: vstart != 0
  li t2, VTYPE_T1
  li t3, 16
  vsetvl t0, t3, t2
  li t0, 1
  csrw vstart, t0
  li s3, 0
  la s1, fault_6e
  la s2, resume_6e
fault_6e:
  vmmacc_vv V8, V2, V4
  j fail
resume_6e:
  beqz s3, fail

  # 6f: misaligned vs1 (vs1=v1 when LMUL=2)
  li t2, VTYPE_T2
  li t3, 16
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6f
  la s2, resume_6f
fault_6f:
  vqmmacc_vv V8, V1, V4
  j fail
resume_6f:
  beqz s3, fail

  # 6g: misaligned vs2 (vs2=v3 when LMUL=2)
  li s3, 0
  la s1, fault_6g
  la s2, resume_6g
fault_6g:
  vqmmacc_vv V8, V2, V3
  j fail
resume_6g:
  beqz s3, fail

  # 6h: vd overlapping vs2 (vd=v4, vs1=v2, vs2=v4, LMUL=1, EMUL_C=1)
  li t2, VTYPE_T1
  li t3, 16
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_6h
  la s2, resume_6h
fault_6h:
  vmmacc_vv V4, V2, V4
  j fail
resume_6h:
  beqz s3, fail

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
src_a1:
  .word 0x0000000a, 0xfffffffb, 0x40000000, 0x00000003
  .word 0xfffffffe, 0x00000007, 0x00000064, 0xffffffce
  .word 0x00000001, 0x00000002, 0x00000003, 0x00000004
  .word 0xfffffff6, 0xffffffec, 0xffffffe2, 0xffffffd8

.balign 4
src_b1:
  .word 0x00000003, 0x00000004, 0x00000002, 0xffffffff
  .word 0xffffffff, 0xfffffffe, 0x00000000, 0x00000005
  .word 0x0000000a, 0x00000000, 0xffffffff, 0x00000002
  .word 0x00000000, 0x00000005, 0xfffffffe, 0x00000001

.balign 4
src_c1_init:
  .word 0x000003e8, 0x000007d0, 0x00000bb8, 0x00000fa0
  .word 0x00001388, 0x00001770, 0x00001b58, 0x00001f40
  .word 0x00002328, 0x00002710, 0x00002af8, 0x00002ee0
  .word 0x000032c8, 0x000036b0, 0x00003a98, 0x00003e80

.balign 4
exp_c1:
  .word 0x800003ef, 0x000007df, 0xc0000c22, 0x80000f8a
  .word 0x00001498, 0x0000166a, 0x00001a7c, 0x00001e69
  .word 0x00002335, 0x0000271f, 0x00002b07, 0x00002ee8
  .word 0x00003246, 0x0000361a, 0x00003a02, 0x00003e30

.balign 4
src_a2:
  .byte 0x82, 0x93, 0xa4, 0xb5, 0xc6, 0xd7, 0xe8, 0xf9, 0x0a, 0x1b, 0x2c, 0x3d, 0x4e, 0x5f, 0x70, 0x81
  .byte 0x9f, 0xb0, 0xc1, 0xd2, 0xe3, 0xf4, 0x05, 0x16, 0x27, 0x38, 0x49, 0x5a, 0x6b, 0x7c, 0x8d, 0x9e
  .byte 0xbc, 0xcd, 0xde, 0xef, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb
  .byte 0xd9, 0xea, 0xfb, 0x0c, 0x1d, 0x2e, 0x3f, 0x50, 0x61, 0x72, 0x83, 0x94, 0xa5, 0xb6, 0xc7, 0xd8
  .byte 0xf6, 0x07, 0x18, 0x29, 0x3a, 0x4b, 0x5c, 0x6d, 0x7e, 0x8f, 0xa0, 0xb1, 0xc2, 0xd3, 0xe4, 0xf5
  .byte 0x13, 0x24, 0x35, 0x46, 0x57, 0x68, 0x79, 0x8a, 0x9b, 0xac, 0xbd, 0xce, 0xdf, 0xf0, 0x01, 0x12
  .byte 0x30, 0x41, 0x52, 0x63, 0x74, 0x85, 0x96, 0xa7, 0xb8, 0xc9, 0xda, 0xeb, 0xfc, 0x0d, 0x1e, 0x2f
  .byte 0x4d, 0x5e, 0x6f, 0x80, 0x91, 0xa2, 0xb3, 0xc4, 0xd5, 0xe6, 0xf7, 0x08, 0x19, 0x2a, 0x3b, 0x4c

.balign 4
src_b2:
  .byte 0x07, 0x1e, 0x35, 0x4c, 0x63, 0x7a, 0x91, 0xa8, 0xbf, 0xd6, 0xed, 0x04, 0x1b, 0x32, 0x49, 0x60
  .byte 0x26, 0x3d, 0x54, 0x6b, 0x82, 0x99, 0xb0, 0xc7, 0xde, 0xf5, 0x0c, 0x23, 0x3a, 0x51, 0x68, 0x7f
  .byte 0x45, 0x5c, 0x73, 0x8a, 0xa1, 0xb8, 0xcf, 0xe6, 0xfd, 0x14, 0x2b, 0x42, 0x59, 0x70, 0x87, 0x9e
  .byte 0x64, 0x7b, 0x92, 0xa9, 0xc0, 0xd7, 0xee, 0x05, 0x1c, 0x33, 0x4a, 0x61, 0x78, 0x8f, 0xa6, 0xbd
  .byte 0x83, 0x9a, 0xb1, 0xc8, 0xdf, 0xf6, 0x0d, 0x24, 0x3b, 0x52, 0x69, 0x80, 0x97, 0xae, 0xc5, 0xdc
  .byte 0xa2, 0xb9, 0xd0, 0xe7, 0xfe, 0x15, 0x2c, 0x43, 0x5a, 0x71, 0x88, 0x9f, 0xb6, 0xcd, 0xe4, 0xfb
  .byte 0xc1, 0xd8, 0xef, 0x06, 0x1d, 0x34, 0x4b, 0x62, 0x79, 0x90, 0xa7, 0xbe, 0xd5, 0xec, 0x03, 0x1a
  .byte 0xe0, 0xf7, 0x0e, 0x25, 0x3c, 0x53, 0x6a, 0x81, 0x98, 0xaf, 0xc6, 0xdd, 0xf4, 0x0b, 0x22, 0x39

.balign 4
src_c2_zero:
  .fill 64, 4, 0

.balign 4
exp_c2:
  .word 0x0000c720, 0x00002508, 0xffff79f0, 0xffff71d8, 0xfffeccc0, 0xffff9ba8, 0x00007b90, 0x00007378
  .word 0x0001b178, 0x0000cf90, 0xffffc7a8, 0xffff7fc0, 0xfffe60d8, 0xffff0cf0, 0xffffca08, 0x00008220
  .word 0x0000f7d0, 0x0001d618, 0x00007160, 0xffffe9a8, 0xfffe50f0, 0xfffeda38, 0xffff7480, 0xffffecc8
  .word 0x0000cf28, 0x00018ca0, 0x0000ea18, 0x00004190, 0xfffe4e08, 0xfffed380, 0xffff69f8, 0xffffc170
  .word 0x00009f80, 0x00011d28, 0x00001dd0, 0x00003578, 0xfffec820, 0xffff2ac8, 0xffff9e70, 0xffffb618
  .word 0x000012d8, 0x000031b0, 0x0000b688, 0x00006f60, 0xffff6938, 0xffff8a10, 0xffffbbe8, 0xffff74c0
  .word 0x00000430, 0x00000238, 0x00004940, 0x0000e148, 0xffff8050, 0xffff9d58, 0xffffcb60, 0xffff6368
  .word 0x00000888, 0xffffc6c0, 0xffffb0f8, 0x00000930, 0x00002e68, 0x000028a0, 0x000033d8, 0xffff8c10

.balign 4
src_a3:
  .byte 0x83
  .byte 0x2d
  .byte 0xc7
  .byte 0x61
  .byte 0xfa
  .byte 0x94
  .byte 0x3e
  .byte 0xd8
  .byte 0x61
  .byte 0x0b
  .byte 0xa5
  .byte 0x4f
  .byte 0xd8
  .byte 0x72
  .byte 0x1c
  .byte 0xb6
  .byte 0x4f
  .byte 0xe9
  .byte 0x83
  .byte 0x2d
  .byte 0xb6
  .byte 0x50
  .byte 0xfa
  .byte 0x94
  .byte 0x2d
  .byte 0xc7
  .byte 0x61
  .byte 0x0b
  .byte 0x94
  .byte 0x3e
  .byte 0xd8
  .byte 0x72
  .byte 0x0b
  .byte 0xa5
  .byte 0x4f
  .byte 0xe9
  .byte 0x72
  .byte 0x1c
  .byte 0xb6
  .byte 0x50
  .byte 0xe9
  .byte 0x83
  .byte 0x2d
  .byte 0xc7
  .byte 0x50
  .byte 0xfa
  .byte 0x94
  .byte 0x3e
  .byte 0xc7
  .byte 0x61
  .byte 0x0b
  .byte 0xa5
  .byte 0x3e
  .byte 0xd8
  .byte 0x72
  .byte 0x1c
  .byte 0xa5
  .byte 0x4f
  .byte 0xe9
  .byte 0x83
  .byte 0x1c
  .byte 0xb6
  .byte 0x50
  .byte 0xfa

.balign 4
src_b3:
  .byte 0xc9
  .byte 0x2f
  .byte 0x85
  .byte 0xeb
  .byte 0x74
  .byte 0xda
  .byte 0x30
  .byte 0x96
  .byte 0x2f
  .byte 0x85
  .byte 0xeb
  .byte 0x41
  .byte 0xda
  .byte 0x30
  .byte 0x96
  .byte 0xfc
  .byte 0x85
  .byte 0xeb
  .byte 0x41
  .byte 0xa7
  .byte 0x30
  .byte 0x96
  .byte 0xfc
  .byte 0x52
  .byte 0xeb
  .byte 0x41
  .byte 0xa7
  .byte 0x0d
  .byte 0x96
  .byte 0xfc
  .byte 0x52
  .byte 0xb8
  .byte 0x41
  .byte 0xa7
  .byte 0x0d
  .byte 0x63
  .byte 0xfc
  .byte 0x52
  .byte 0xb8
  .byte 0x1e
  .byte 0xa7
  .byte 0x0d
  .byte 0x63
  .byte 0xc9
  .byte 0x52
  .byte 0xb8
  .byte 0x1e
  .byte 0x74
  .byte 0x0d
  .byte 0x63
  .byte 0xc9
  .byte 0x2f
  .byte 0xb8
  .byte 0x1e
  .byte 0x74
  .byte 0xda
  .byte 0x63
  .byte 0xc9
  .byte 0x2f
  .byte 0x85
  .byte 0x1e
  .byte 0x74
  .byte 0xda
  .byte 0x30

.balign 4
src_c3_zero:
  .fill 64, 4, 0

.balign 4
exp_c3:
  .word 0x48ccb044
  .word 0x284cd034
  .word 0x082ce0d4
  .word 0xe8ac00e4
  .word 0x1440cc28
  .word 0x34002cc8
  .word 0xc4200c18
  .word 0xe4e06cf8
  .word 0x30f4182c
  .word 0xd034f8bc
  .word 0x50d4e8fc
  .word 0xf014c8ec
  .word 0x1cd8f420
  .word 0xbc18d420
  .word 0xacb854d0
  .word 0x4cf83450
  .word 0x48fc1054
  .word 0xe83cf0c4
  .word 0x48dc00e4
  .word 0xe81ce0f4
  .word 0xd4d02cd8
  .word 0x34d0cc78
  .word 0xc4302cc8
  .word 0x2430cc28
  .word 0xf034d8ec
  .word 0x10f438bc
  .word 0xd014e83c
  .word 0xf0d448ec
  .word 0xdc18b4e0
  .word 0xfcd81420
  .word 0x2cf85410
  .word 0x4cb8b450
  .word 0x083cd014
  .word 0x28fc30c4
  .word 0xc81c0024
  .word 0xe8dc60f4
  .word 0x24f01c18
  .word 0xc430fcb8
  .word 0x54d0dc08
  .word 0xf410bce8
  .word 0xe05428ec
  .word 0xc0d4483c
  .word 0x00b4f83c
  .word 0xe03418ec
  .word 0x3cf81440
  .word 0xdc38f4c0
  .word 0x4cd8f4f0
  .word 0xec18d4f0
  .word 0xc8cc30c4
  .word 0x28ccd074
  .word 0xc82c20d4
  .word 0x282cc024
  .word 0xe4e03ce8
  .word 0x44e0dc08
  .word 0x5440bcd8
  .word 0xb4405cb8
  .word 0xe0d428ec
  .word 0x40d4c87c
  .word 0xc03438bc
  .word 0x2034d82c
  .word 0xfc38d400
  .word 0x1cf834c0
  .word 0xcc18f430
  .word 0xecd854f0

.balign 4
src_a4:
  .fill 16, 4, 1

.balign 4
src_b4:
  .fill 16, 4, 2

.balign 4
src_c4_sentinel:
  .fill 16, 4, 0xDEADBEEF

.balign 4
exp_c4:
  .word 0xdeadbef7, 0xdeadbef7, 0xdeadbeef, 0xdeadbeef
  .word 0xdeadbef7, 0xdeadbef7, 0xdeadbeef, 0xdeadbeef
  .word 0xdeadbef7, 0xdeadbef7, 0xdeadbeef, 0xdeadbeef
  .word 0xdeadbef7, 0xdeadbef7, 0xdeadbeef, 0xdeadbeef

.balign 4
src_a5:
  .word 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16

.balign 4
src_b5:
  .word 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160

.balign 4
exp_c5_col0:
  .word 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160

.balign 4
exp_c5_col1:
  .word 20, 40, 60, 80, 100, 120, 140, 160, 180, 200, 220, 240, 260, 280, 300, 320

.balign 4
exp_c5_col2:
  .word 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330, 360, 390, 420, 450, 480

.balign 4
exp_c5_col3:
  .word 40, 80, 120, 160, 200, 240, 280, 320, 360, 400, 440, 480, 520, 560, 600, 640

.balign 4
exp_c5_col4:
  .word 50, 100, 150, 200, 250, 300, 350, 400, 450, 500, 550, 600, 650, 700, 750, 800

.balign 4
exp_c5_col5:
  .word 60, 120, 180, 240, 300, 360, 420, 480, 540, 600, 660, 720, 780, 840, 900, 960

.balign 4
exp_c5_col6:
  .word 70, 140, 210, 280, 350, 420, 490, 560, 630, 700, 770, 840, 910, 980, 1050, 1120

.balign 4
exp_c5_col7:
  .word 80, 160, 240, 320, 400, 480, 560, 640, 720, 800, 880, 960, 1040, 1120, 1200, 1280

.balign 4
exp_c5_col8:
  .word 90, 180, 270, 360, 450, 540, 630, 720, 810, 900, 990, 1080, 1170, 1260, 1350, 1440

.balign 4
exp_c5_col9:
  .word 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 1100, 1200, 1300, 1400, 1500, 1600

.balign 4
exp_c5_col10:
  .word 110, 220, 330, 440, 550, 660, 770, 880, 990, 1100, 1210, 1320, 1430, 1540, 1650, 1760

.balign 4
exp_c5_col11:
  .word 120, 240, 360, 480, 600, 720, 840, 960, 1080, 1200, 1320, 1440, 1560, 1680, 1800, 1920

.balign 4
exp_c5_col12:
  .word 130, 260, 390, 520, 650, 780, 910, 1040, 1170, 1300, 1430, 1560, 1690, 1820, 1950, 2080

.balign 4
exp_c5_col13:
  .word 140, 280, 420, 560, 700, 840, 980, 1120, 1260, 1400, 1540, 1680, 1820, 1960, 2100, 2240

.balign 4
exp_c5_col14:
  .word 150, 300, 450, 600, 750, 900, 1050, 1200, 1350, 1500, 1650, 1800, 1950, 2100, 2250, 2400

.balign 4
exp_c5_col15:
  .word 160, 320, 480, 640, 800, 960, 1120, 1280, 1440, 1600, 1760, 1920, 2080, 2240, 2400, 2560

.section .bss
.balign 64
dst_buf:
  .space 1024
