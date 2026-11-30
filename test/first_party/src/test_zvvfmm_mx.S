#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# P6 floating-point microscaling (vm=0, v0.scale) for widening FP matrix multiply-accumulate instructions.
# Covers:
#   1. vfqmmacc OFP4->FP16 (SEW=16, W=4, bs=0, 1 block) with exact scaling (2^-26 applied to 256.0 = 2^-18 = 0x0040)
#      where pre-rounding scale product to FP16 would have yielded 0.
#   2. Scale_B entries for inactive columns (m >= N) set to 0xFF must have no effect.
#   3. Forced NaN early-termination & flags rules (spec 1826-1836, 5295-5301):
#      - 2a: scale_A = 0xFF in block 1 of a 2-block element -> canonical NaN (0x7E00);
#        flags only from block 0 (NX is accrued from block 0; block 1 contains sNaN which would raise NV,
#        verifying block 1 evaluation terminates early and contributes no flags).
#      - 2b: C element is sNaN of C format, block 0 scale_A = 0xFF -> canonical NaN (0x7E00)
#        and fflags == 0 (no accumulation evaluated, C sNaN is not consumed).
#      - 2c: C element is sNaN of C format, block 0 normal, block 1 scale_A = 0xFF ->
#        canonical NaN (0x7E00) and fflags == NV (0x10) (accumulation in block 0 consumes C sNaN,
#        then block 1 forces NaN).
#   4. vfwmmacc OFP8->FP16 MX case (SEW=16, W=2, bs=0) with non-trivial scales (2^-2 * 2^+2 = 2^0).
#   5. Illegal instructions (mcause 2):
#      - vfmmacc vm=0 (funct6=0x14, vm=0)
#      - FP16-input row with vm=0 (vfwmmacc SEW=32, altfmt=0, vm=0)
#      - MX extension not enabled (Zvvxofp4bf16mm disabled, base Zvvofp4bf16mm enabled)
#      - bs=1 with W*LMUL > SEW (W=4, LMUL=8, SEW=16: 32 > 16)
#      - vd overlaps v0 (vd=v0, vm=0)
#      - vs1 overlaps v0 (vs1=v0, vm=0)
#      - vs2 overlaps v0 (vs2=v0, vm=0)
#   Note on SEW*LAMBDA < 16:
#      At VLEN=512, legal configurations require EMUL_C in {1, 2, 4, 8, 16}.
#      For SEW=8, EMUL_C = 512 / (8 * lambda^2) <= 16 implies lambda^2 >= 4, hence lambda >= 2.
#      Thus SEW*LAMBDA >= 16 is always satisfied for any legal configuration at VLEN=512.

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

#if __riscv_xlen == 64
#define VTYPE_E16_OFP4_FP16_BS0      0x30000000000000C8
#define VTYPE_E16_OFP4_BF16_BS0      0x30000000000001C8
#define VTYPE_E16_OFP4_FP16_BS1      0x38000000000000C8
#define VTYPE_E16_OFP8_FP16_BS1_M4   0x3E000000000000CA
#define VTYPE_E16_OFP8_FP16_BS0      0x30000000000000C8
#define VTYPE_E16_OFP4_FP16_BS1_M8   0x38000000000000CB
#define VTYPE_E32_FP16_FP32_BS0      0x20000000000000D0
#else
#define VTYPE_E16_OFP4_FP16_BS0      0x300000C8
#define VTYPE_E16_OFP4_BF16_BS0      0x300001C8
#define VTYPE_E16_OFP4_FP16_BS1      0x380000C8
#define VTYPE_E16_OFP8_FP16_BS1_M4   0x3E0000CA
#define VTYPE_E16_OFP8_FP16_BS0      0x300000C8
#define VTYPE_E16_OFP4_FP16_BS1_M8   0x380000CB
#define VTYPE_E32_FP16_FP32_BS0      0x200000D0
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
  # Test 1: vfqmmacc.vv (OFP4 -> FP16), SEW=16, lambda=4, LMUL=1, bs=0 (BS=32)
  # W=4, EEW=4, K_eff=16, S_blocks=1, R=4. Active VL=4 (N=1).
  #
  # Scales in v0 (loaded via vle16.v):
  #   Element 0 (i=0, s=0 / j=0, s=0):
  #     scale_A = 114 (0x72), scale_B = 114 (0x72)
  #     combined exponent = 114 + 114 - 254 = -26
  #   Element 4 (i=1, s=0 / j=1, s=0):
  #     scale_A = 132 (0x84), scale_B = 255 (0xFF, inactive col 1!)
  #     For (row 1, col 0): scale_A = 132 (0x84), scale_B = 114 (0x72) from col 0
  #     combined exponent = 132 + 114 - 254 = -8
  #   Elements 8, 12, 16, 20, 24, 28:
  #     scale_B entries for inactive columns 2..7 set to 0xFF (NaN!).
  #
  # Data:
  #   Row 0: 16 elements of 4.0 (0x6). Col 0: 16 elements of 4.0 (0x6).
  #     Sum = 16 * 16.0 = 256.0 = 2^8.
  #     Scaled S = 256.0 * 2^-26 = 2^-18 = 0x0040 in FP16 (exact subnormal).
  #     (Pre-rounding scale product 2^-26 to FP16 would have yielded 0).
  #   Row 1: 16 elements of 1.0 (0x2). Col 0: 16 elements of 1.0 (0x2).
  #     Sum = 16 * 1.0 = 16.0 = 2^4.
  #     Scaled S = 16.0 * 2^-8 = 2^-4 = 0.0625 = 0x2C00 in FP16.
  #
  # Initial C = 0.
  # Expected result:
  #   C[0, 0] = 0x0040
  #   C[1, 0] = 0x2C00
  #   fflags = 0 (exact)
  #   Inactive column 0xFF scales have no effect.
  # =========================================================================
  li gp, 10

  # Load scales into v0 using vle16.v (SEW=16, LMUL=1: 32 elements = 64 bytes)
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test1
  vle16.v v0, (a0)

  # Load A (v8) and B (v12) using vmtl
  la a0, src_a_test1
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_test1
  vmtl_v V12, A0, X0, L_4

  # Clear C (v4, EMUL_C=2)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_64b
  vmtl_v V4, A0, X0, L_4

  # Set vtype: SEW=16, lambda=4, LMUL=1, bs=0
  li t2, VTYPE_E16_OFP4_FP16_BS0
  li t3, 4 # VL=4 (N=1)
  vsetvl t0, t3, t2

  csrw fflags, zero
  # vfqmmacc.vv vd=v4, vs1=v8, vs2=v12, v0.scale (vm=0)
  vfqmmacc_vv V4, V8, V12, vm=0

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] (offset 0 bytes) == 0x0040
  lhu t0, 0(a0)
  li t1, 0x0040
  bne t0, t1, fail

  # C[1, 0] (offset 8 halfwords = 16 bytes for row 1 in physical tile) == 0x3400
  # tile_reg_idx(1 * M + 0, EMUL_C=2, lambda=4, epr_C=32) = 1 * 8 + 0 = 8
  lhu t0, 16(a0)
  li t1, 0x3400
  bne t0, t1, fail

  # Verify fflags == 0
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 2: Forced NaN early-termination & flags rule (spec 1826-1836, 5295-5300)
  # vfwmmacc.vv (OFP8 -> FP16), SEW=16, lambda=4, LMUL=4, bs=1 (BS=16)
  # K_eff = 32 elements -> 2 blocks (s=0, s=1).
  #
  # Scales:
  #   Block 0 (s=0): scale_A = 116 (0x74), scale_B = 127 (0x7F) -> scale_exp = -11
  #   Block 1 (s=1): scale_A = 255 (0xFF, FORCED NAN!), scale_B = 127 (0x7F)
  #
  # Data:
  #   Initial C[0, 0] = 1.0 (0x3C00).
  #   Block 0 (elements 0..15): A and B have 1.0 (0x3C in E5M2) at element 0, 0.0 elsewhere.
  #     Scaled S = 1.0 * 2^-11 = 2^-11.
  #     1.0 + 2^-11 = 2049/2048 under RNE rounds to 1.0 (0x3C00), raising NX (bit 0 = 0x01).
  #   Block 1 (elements 16..31): A has signaling NaN 0x7D (in E5M2) at element 16
  #     (byte offset 128 = byte 0 of vs1+2 = v10 per tile_reg_idx with chunk_A=8).
  #     If evaluated, 0x7D would raise NV (bit 4 = 0x10).
  #
  # Forced-NaN rule:
  #   Evaluation terminates at block 1. Block 1 contributes no products and no flags.
  #   Result in C[0, 0] is canonical NaN of FP16 (0x7E00).
  #   Flags must contain NX (0x01) from block 0, but NOT NV (0x10) from block 1!
  # =========================================================================
  li gp, 20

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test2
  vle16.v v0, (a0)

  # Load A (v8, LMUL=4: 4 registers = 256 bytes) and B (v12, LMUL=4)
  # Using ordinary vector loads for LMUL=4
  vsetvli t0, x0, e16, m4, ta, ma
  la a0, src_a_test2
  vle16.v v8, (a0)
  la a0, src_b_test2
  vle16.v v12, (a0)

  # Load C (v4, EMUL_C=2) with initial 1.0 (0x3C00)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_init_test2
  vmtl_v V4, A0, X0, L_4

  # Set vtype: SEW=16, lambda=4, LMUL=4, bs=1, altfmt_A=1 (E5M2), altfmt_B=1 (E5M2), altfmt=0 (FP16)
  li t2, VTYPE_E16_OFP8_FP16_BS1_M4
  li t3, 16 # VL=16 (N=1 for linesize=16)
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be canonical NaN (0x7E00)
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  # fflags must be exactly NX (0x01); NV (0x10) must NOT be present
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # Test 2b: Forced NaN with signaling-NaN C element in block 0
  # Spec 1826-1836, 5295-5301:
  # When block 0 has scale_A = 0xFF, the element terminates immediately at
  # block 0 without evaluating products or accumulation.
  # C is not consumed by accumulation, so its sNaN does NOT raise NV.
  # Result in C[0, 0] is canonical NaN (0x7E00), and fflags == 0.
  # =========================================================================
  li gp, 21

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test2b
  vle16.v v0, (a0)

  vsetvli t0, x0, e16, m4, ta, ma
  la a0, src_zero_256b
  vle16.v v8, (a0)
  vle16.v v12, (a0)

  # Load C (v4, EMUL_C=2) with initial sNaN (0x7D00 in FP16)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_snan
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS1_M4
  li t3, 16 # VL=16
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be canonical NaN (0x7E00)
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  # fflags must be 0 (no accumulation evaluated, C sNaN is not consumed)
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 2c: Forced NaN contrast case: signaling-NaN C element with block 0 normal, block 1 = 0xFF
  # Spec 1826-1836, 5295-5301:
  # Block 0 evaluates normally and performs accumulation with C, raising NV for sNaN C.
  # Block 1 has scale_A = 0xFF, forcing canonical NaN and terminating evaluation.
  # Result in C[0, 0] is canonical NaN (0x7E00), and fflags == NV (0x10).
  # =========================================================================
  li gp, 22

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test2c
  vle16.v v0, (a0)

  vsetvli t0, x0, e16, m4, ta, ma
  la a0, src_zero_256b
  vle16.v v8, (a0)
  vle16.v v12, (a0)

  # Load C with initial sNaN (0x7D00 in FP16)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_snan
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS1_M4
  li t3, 16 # VL=16
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be canonical NaN (0x7E00)
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  # fflags must have NV (0x10) set from block 0 accumulation
  csrr t0, fflags
  li t1, 0x10
  bne t0, t1, fail

  # =========================================================================
  # Test 3: vfwmmacc.vv (OFP8 -> FP16), SEW=16, lambda=4, LMUL=1, bs=0 (BS=32)
  # W=2, EEW=8, K_eff=8, S_blocks=1.
  #
  # Scales:
  #   scale_A = 125 (0x7D, 2^-2), scale_B = 129 (0x81, 2^+2) -> combined exponent = 0 (2^0 = 1).
  # Data:
  #   Row 0: 8 elements of 1.5 (0x3C in E4M3).
  #   Col 0: 8 elements of 2.0 (0x40 in E4M3).
  #   Sum = 8 * (1.5 * 2.0) = 8 * 3.0 = 24.0.
  #   Scaled S = 24.0 * 2^0 = 24.0 = 0x4E00 in FP16.
  #   Initial C = 0.
  #   Result: C[0, 0] == 0x4E00, fflags == 0.
  # =========================================================================
  li gp, 30

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test3
  vle16.v v0, (a0)

  la a0, src_a_test3
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_test3
  vmtl_v V12, A0, X0, L_4

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_64b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS0
  li t3, 4 # VL=4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  lhu t0, 0(a0)
  li t1, 0x4E00
  bne t0, t1, fail

  csrr t0, fflags
  bnez t0, fail

  # Test 3b: Signed-zero rules in vm=0 FP MX path (vfwmmacc.vv OFP8 -> FP16, BS=32)
  # (i)   frm=RDN (2): C = +0, all +0 inputs -> +0 (0x0000)
  # (ii)  frm=RDN (2): C = -0, all +0 inputs -> -0 (0x8000)
  # (iii) C = +0, exact cancellation (1.0*1.0 + (-1.0)*1.0):
  #       -> -0 (0x8000) under RDN, +0 (0x0000) under RNE
  # =========================================================================
  li t0, 2
  csrw frm, t0           # frm = RDN

  # (i) C = +0, all +0 inputs -> +0 (0x0000)
  li gp, 31
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test3
  vle16.v v0, (a0)
  la a0, src_zero_64b
  vmtl_v V8, A0, X0, L_4
  vmtl_v V12, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_128b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  bnez t0, fail
  csrr t0, fflags
  bnez t0, fail

  # (ii) C = -0, all +0 inputs -> -0 (0x8000)
  li gp, 32
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_negzero_fp16
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x8000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # (iii-RDN) C = +0, exact cancellation -> -0 (0x8000)
  li gp, 33
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_a_cancel_e4m3
  vmtl_v V8, A0, X0, L_4
  la a0, src_b_cancel_e4m3
  vmtl_v V12, A0, X0, L_4
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_128b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x8000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # (iii-RNE) C = +0, exact cancellation -> +0 (0x0000)
  li gp, 34
  csrw frm, zero         # frm = RNE
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_128b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_OFP8_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwmmacc_vv V4, V8, V12, vm=0

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  bnez t0, fail
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test 4: Illegal instruction traps (mcause = 2)
  # =========================================================================

  # 4a: vfmmacc.vv vm=0 (reserved)
  li gp, 41
  li t2, VTYPE_E16_OFP4_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4a
  la s2, resume_4a
fault_4a:
  vfmmacc_vv V4, V8, V12, vm=0
  j fail
resume_4a:
  beqz s3, fail

  # 4b: FP16-input row with vm=0 (vfwmmacc.vv SEW=32, altfmt=0, vm=0 is '-')
  li gp, 42
  li t2, VTYPE_E32_FP16_FP32_BS0
  li t3, 2
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4b
  la s2, resume_4b
fault_4b:
  vfwmmacc_vv V4, V8, V12, vm=0
  j fail
resume_4b:
  beqz s3, fail

  # 4c: MX extension not enabled: vfqmmacc.vv with altfmt=1 (BF16 output),
  #     requiring Zvvxofp4bf16mm (disabled in config, base Zvvofp4bf16mm enabled)
  li gp, 43
  li t2, VTYPE_E16_OFP4_BF16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4c
  la s2, resume_4c
fault_4c:
  vfqmmacc_vv V4, V8, V12, vm=0
  j fail
resume_4c:
  beqz s3, fail

  # 4d: bs=1 with W*LMUL > SEW: vfqmmacc (W=4), LMUL=8, SEW=16 (4*8 = 32 > 16)
  #     vs1=V8 and vs2=V16 are LMUL=8-aligned; vd=V4 is EMUL_C=2-aligned and overlaps neither nor v0.
  li gp, 44
  li t2, VTYPE_E16_OFP4_FP16_BS1_M8
  li t3, 32
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4d
  la s2, resume_4d
fault_4d:
  vfqmmacc_vv V4, V8, V16, vm=0
  j fail
resume_4d:
  beqz s3, fail

  # 4e: vd overlaps v0 with vm=0
  li gp, 45
  li t2, VTYPE_E16_OFP4_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4e
  la s2, resume_4e
fault_4e:
  vfqmmacc_vv V0, V8, V12, vm=0
  j fail
resume_4e:
  beqz s3, fail

  # 4f: vs1 overlaps v0 with vm=0
  li gp, 46
  li t2, VTYPE_E16_OFP4_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4f
  la s2, resume_4f
fault_4f:
  vfqmmacc_vv V4, V0, V12, vm=0
  j fail
resume_4f:
  beqz s3, fail

  # 4g: vs2 overlaps v0 with vm=0
  li gp, 47
  li t2, VTYPE_E16_OFP4_FP16_BS0
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_4g
  la s2, resume_4g
fault_4g:
  vfqmmacc_vv V4, V8, V0, vm=0
  j fail
resume_4g:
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

# Test 1 scales:
# Element 0: pair = (0x72 << 8) | 0x72 = 0x7272 (scale_A=114, scale_B=114)
# Elements 1..3: 0xFFFF
# Element 4: pair = (0xFF << 8) | 0x84 = 0xFF84 (scale_A=132, scale_B=0xFF inactive)
# Remaining elements: pairs with high byte 0xFF
src_scales_test1:
  .half 0x7272, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF84, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF00, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF00, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF00, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF00, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF00, 0xFFFF, 0xFFFF, 0xFFFF
  .half 0xFF00, 0xFFFF, 0xFFFF, 0xFFFF

# Test 1 A data:
# Row 0: 16 nibbles of 0x6 (4.0) -> 8 bytes of 0x66
# Row 1: 16 nibbles of 0x2 (1.0) -> 8 bytes of 0x22
# Remaining 6 rows: 0
src_a_test1:
  .fill 8, 1, 0x66
  .fill 8, 1, 0x22
  .fill 48, 1, 0x00

# Test 1 B data:
# Col 0: 16 nibbles of 0x6 (4.0) for row 0 dot product, 16 nibbles of 0x2 (1.0) for row 1
# Since B is col-major, col 0 has elements k=0..15.
# For row 0 dot product (k=0..15), col 0 has 4.0 (0x6): 8 bytes of 0x66.
# Wait, for row 1, col 0 is the SAME column 0!
# In row 1: A has 1.0 (0x2), and B has 4.0 (0x6)!
# Then 1.0 * 4.0 = 4.0!
# Sum over 16 elements = 16 * 4.0 = 64.0 = 2^6!
# With scale_exp = -8: 64.0 * 2^-8 = 2^-2 = 0.25!
# 0.25 in FP16 is 0x3400!
# Let's adjust Row 1 check in main to check 0x3400.
src_b_test1:
  .fill 8, 1, 0x66
  .fill 56, 1, 0x00

# Test 2 scales:
# Row 0:
#   Element 0 (block 0): pair = (0x7F << 8) | 0x74 = 0x7F74 (scale_A=116, scale_B=127)
#   Element 1 (block 1): pair = (0x7F << 8) | 0xFF = 0x7FFF (scale_A=255, scale_B=127)
#   Elements 2..3: 0xFFFF
# Rows 1..7:
#   scale_A = 0xFF (NaN), so rows 1..7 terminate immediately at block 0 and contribute no flags
src_scales_test2:
  .half 0x7F74, 0x7FFF, 0xFFFF, 0xFFFF
  .fill 28, 2, 0xFFFF

# Test 2b scales:
# Block 0 has scale_A = 0xFF (forced NaN immediately)
src_scales_test2b:
  .half 0x7FFF, 0xFFFF, 0xFFFF, 0xFFFF
  .fill 28, 2, 0xFFFF

# Test 2c scales:
# Block 0 has scale_A = 127, scale_B = 127 (scale_exp = 0)
# Block 1 has scale_A = 255, scale_B = 127 (forced NaN at block 1)
src_scales_test2c:
  .half 0x7F7F, 0x7FFF, 0xFFFF, 0xFFFF
  .fill 28, 2, 0xFFFF

# Test 2 data:
# Block 0 (elements 0..15): element 0 (byte 0 of v8) has 1.0 in E5M2 (0x3C), rest 0.
# Block 1 (elements 16..31): element 16 (byte 0 of v10, byte offset 128) has sNaN in E5M2 (0x7D), rest 0.
src_a_test2:
  .byte 0x3C
  .fill 127, 1, 0x00
  .byte 0x7D
  .fill 127, 1, 0x00

src_b_test2:
  .byte 0x3C
  .fill 255, 1, 0x00

src_c_init_test2:
  .half 0x3C00 # 1.0 in FP16
  .fill 63, 2, 0

# Test 2b / 2c initial C: sNaN in FP16 (0x7D00: exp=0x1F, frac=0x100)
src_c_snan:
  .half 0x7D00
  .fill 63, 2, 0

src_zero_256b:
  .fill 256, 1, 0

# Test 3 scales:
# Element 0: pair = (0x81 << 8) | 0x7D = 0x817D (scale_A=125, scale_B=129)
src_scales_test3:
  .half 0x817D
  .fill 31, 2, 0

# Test 3 data:
# 8 elements of 1.5 (0x3C in E4M3)
src_a_test3:
  .fill 8, 1, 0x3C
  .fill 56, 1, 0x00

# 8 elements of 2.0 (0x40 in E4M3)
src_b_test3:
  .fill 8, 1, 0x40
  .fill 56, 1, 0x00

src_zero_64b:
  .fill 64, 1, 0

src_zero_128b:
  .fill 128, 1, 0

src_c_negzero_fp16:
  .half 0x8000
  .fill 63, 2, 0

# Exact cancellation in E4M3: A row 0 = [1.0 (0x38), -1.0 (0xB8), 0..], B col 0 = [1.0 (0x38), 1.0 (0x38), 0..]
src_a_cancel_e4m3:
  .byte 0x38, 0xB8
  .fill 62, 1, 0

src_b_cancel_e4m3:
  .byte 0x38, 0x38
  .fill 62, 1, 0

.section .bss
.balign 64
dst_buf:
  .fill 256, 1, 0
