#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# P7 IME integer-input microscaling (MX) instructions (vm=0, v0.scale).
# Covers:
#   a. vfwimmacc SEW=16 Int8xInt8 -> FP16 (bs=0), signed negative inputs,
#      non-trivial scales (scale_exp = +1 and -2), two blocks with different scales.
#   b. vfqimmacc SEW=16 Int4 -> BF16 (sub-byte nibble packing),
#      and SEW=32 Int8 -> FP32.
#   c. vf8wimmacc SEW=32 Int4 -> FP32 with bs=1 (block size 16, 2 blocks).
#   d. Double rounding is observable:
#      scale_exp = -20, dot = 2049, acc = 0x0020 (2^-19).
#      Two-step rounding: fp_round_to_frm produces 2^-9 (0x1800); acc + fp_sum = 0x1801.
#      Fused rounding: round(acc + exact) would produce 0x1802.
#      Test asserts the spec (two-rounding) result 0x1801.
#   e. Forced NaN early-termination & flags rules (spec 1826-1836, 5295-5301):
#      - e1: scale_A = 0xFF at block 0 with sNaN C -> canonical NaN (0x7E00), fflags == 0.
#      - e2: block 0 has normal dot raising NX (0x01), block 1 scale_A = 0xFF ->
#            canonical NaN (0x7E00), fflags == NX (0x01 kept).
#   f. Overflow to FP16 inf via a large scale (scale_exp = +10, dot = 100 -> 102400 > 65504 -> +inf 0x7C00, OF|NX).
#   g. Illegal instructions (mcause 2):
#      - g1: altfmt_A=1
#      - g2: reserved SEW (vfwimmacc with SEW=32)
#      - g3: extension disabled (vfqimmacc with bs=1 requiring Zvvxni4bf16mm, which is disabled)
#      - g4: vd overlapping v0
#      - g5: vmmacc with vm=0 (funct6=0x38, vm=0)
#      - g6: reserved frm (0b101)

# Register indices
#define X0 0
#define A0 10
#define A1 11
#define A2 12
#define T0 5
#define T1 6
#define T2 7

#define V0 0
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

# Zvvimx instruction macros
# Fields: funct6 @ 0b0 @ vs2 @ vs1 @ 0b000 (OPIVV) @ vd @ 0b1010111
.macro vfwimmacc_vv vd, vs1, vs2
  .4byte ((0x39 << 26) | (0 << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vfqimmacc_vv vd, vs1, vs2
  .4byte ((0x3a << 26) | (0 << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

.macro vf8wimmacc_vv vd, vs1, vs2
  .4byte ((0x3b << 26) | (0 << 25) | ((\vs2) << 20) | ((\vs1) << 15) | (0 << 12) | ((\vd) << 7) | 0x57)
.endm

#if __riscv_xlen == 64
#define VTYPE_E16_M1_L4_BS0_FP16     0x30000000000000C8
#define VTYPE_E16_M8_L4_BS0_FP16     0x30000000000000CB
#define VTYPE_E16_M1_L4_BS0_BF16     0x30000000000001C8
#define VTYPE_E16_M1_L4_BS1_BF16     0x38000000000001C8
#define VTYPE_E32_M1_L2_BS0_FP32     0x20000000000000D0
#define VTYPE_E32_M2_L2_BS1_FP32     0x28000000000000D1
#define VTYPE_E16_M1_L4_BS0_ALTA1    0x34000000000000C8
#else
#define VTYPE_E16_M1_L4_BS0_FP16     0x300000C8
#define VTYPE_E16_M8_L4_BS0_FP16     0x300000CB
#define VTYPE_E16_M1_L4_BS0_BF16     0x300001C8
#define VTYPE_E16_M1_L4_BS1_BF16     0x380001C8
#define VTYPE_E32_M1_L2_BS0_FP32     0x200000D0
#define VTYPE_E32_M2_L2_BS1_FP32     0x280000D1
#define VTYPE_E16_M1_L4_BS0_ALTA1    0x340000C8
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
  # Test a: vfwimmacc SEW=16 Int8xInt8 -> FP16 (bs=0)
  # W=2, LMUL=8, lambda=4, K_eff=64 -> 2 blocks (s=0, s=1) of block size 32.
  # linesize = lambda * LMUL = 32. Active VL = 32 (N = 1).
  # R = lambda * SEW / 16 = 4.
  #
  # Scales:
  #   Block 0 (s=0): scale_A = 128 (0x80), scale_B = 127 (0x7F) -> scale_exp = +1
  #   Block 1 (s=1): scale_A = 126 (0x7E), scale_B = 126 (0x7E) -> scale_exp = -2
  #
  # Derivation with exact fractions:
  #   Block 0 (k=0..31):
  #     a[0, 0] = -10 (0xF6), b[0, 0] = 5 (0x05)   -> product = -50
  #     a[0, 1] = 6 (0x06),   b[0, 1] = -7 (0xF9)  -> product = -42
  #     dot_0 = -50 + -42 = -92
  #     scaled_0 = -92 * 2^1 = -184.0
  #     FP16(-184.0) = 0xD9C0 (exact, fflags=0)
  #   Block 1 (k=32..63):
  #     k=32 is byte 0 of register vs1+4:
  #     a[0, 32] = -8 (0xF8), b[0, 32] = -12 (0xF4) -> product = +96
  #     dot_1 = +96
  #     scaled_1 = 96 * 2^-2 = 24.0
  #     FP16(24.0) = 0x4E00 (exact, fflags=0)
  #   Acc: 0.0 + (-184.0) + 24.0 = -160.0
  #   FP16(-160.0) = 0xD900 (exact, fflags=0)
  # =========================================================================
  li gp, 10

  # Load scales into v0 (32 elements = 64 bytes)
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_a
  vle16.v v0, (a0)

  # Load A (v8, LMUL=8: 512 bytes) and B (v16, LMUL=8)
  vsetvli t0, x0, e8, m8, ta, ma
  la a0, src_a_test_a
  vle8.v v8, (a0)
  la a0, src_b_test_a
  vle8.v v16, (a0)

  # Clear C (v4, EMUL_C=2)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_4

  # Set vtype: SEW=16, LMUL=8, lambda=4, bs=0, altfmt=0 (FP16)
  li t2, VTYPE_E16_M8_L4_BS0_FP16
  li t3, 32 # VL=32
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwimmacc_vv V4, V8, V16

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be -160.0 (0xD900)
  lhu t0, 0(a0)
  li t1, 0xD900
  bne t0, t1, fail

  # fflags must be 0
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test b1: vfqimmacc SEW=16 Int4 -> BF16 (sub-byte nibble packing)
  # W=4, EEW=4 (Int4), LMUL=1, lambda=4, K_eff=16, bs=0 (1 block).
  # linesize = 4. Active VL = 4 (N = 1). R = 4.
  #
  # Scales:
  #   scale_A = 127 (0x7F), scale_B = 127 (0x7F) -> scale_exp = 0
  #
  # Derivation with exact fractions:
  #   a[0, 0] = -3 (0xD), a[0, 1] = 5 (0x5) -> byte 0 of A is 0x5D
  #   b[0, 0] = 7 (0x7),  b[0, 1] = -4 (0xC) -> byte 0 of B is 0xC7
  #   a[0, 2] = -7 (0x9), a[0, 3] = 6 (0x6) -> byte 1 of A is 0x69
  #   b[0, 2] = -2 (0xE), b[0, 3] = -1 (0xF) -> byte 1 of B is 0xFE
  #   dot = (-3 * 7) + (5 * -4) + (-7 * -2) + (6 * -1)
  #       = -21 + -20 + 14 - 6 = -33
  #   scaled = -33 * 2^0 = -33.0
  #   BF16(-33.0) = 0xC204 (exact, fflags=0)
  # =========================================================================
  li gp, 20

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_b1
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a_test_b1
  vle8.v v8, (a0)
  la a0, src_b_test_b1
  vle8.v v12, (a0)

  # Clear C (v4, EMUL_C=2)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_4

  # Set vtype: SEW=16, LMUL=1, lambda=4, bs=0, altfmt=1 (BF16)
  li t2, VTYPE_E16_M1_L4_BS0_BF16
  li t3, 4 # VL=4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfqimmacc_vv V4, V8, V12

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be -33.0 BF16 (0xC204)
  lhu t0, 0(a0)
  li t1, 0xC204
  bne t0, t1, fail

  # fflags must be 0
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test b2: vfqimmacc SEW=32 Int8 -> FP32
  # W=4, EEW=8 (Int8), LMUL=1, lambda=2, K_eff=8, bs=0 (1 block).
  # linesize = 2. Active VL = 2 (N = 1). R = 4.
  #
  # Scales:
  #   scale_A = 128 (0x80), scale_B = 127 (0x7F) -> scale_exp = +1
  #
  # Derivation with exact fractions:
  #   a[0, 0] = -50 (0xCE), b[0, 0] = 3 (0x03)  -> product = -150
  #   a[0, 1] = 25 (0x19),  b[0, 1] = -4 (0xFC) -> product = -100
  #   dot = -150 + -100 = -250
  #   scaled = -250 * 2^1 = -500.0
  #   FP32(-500.0) = 0xC3FA0000 (exact, fflags=0)
  # =========================================================================
  li gp, 25

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_b2
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a_test_b2
  vle8.v v8, (a0)
  la a0, src_b_test_b2
  vle8.v v12, (a0)

  # Clear C (v4, EMUL_C=4)
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_2

  # Set vtype: SEW=32, LMUL=1, lambda=2, bs=0, altfmt=0 (FP32)
  li t2, VTYPE_E32_M1_L2_BS0_FP32
  li t3, 2 # VL=2
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfqimmacc_vv V4, V8, V12

  # Store C and verify
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_2

  # C[0, 0] must be -500.0 FP32 (0xC3FA0000)
  lw t0, 0(a0)
  li t1, 0xC3FA0000
#if __riscv_xlen == 64
  slli t0, t0, 32
  srli t0, t0, 32
#endif
  bne t0, t1, fail

  li gp, 26
  # fflags must be 0
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test c: vf8wimmacc SEW=32 Int4 -> FP32 with bs=1 (block size 16)
  # W=8, EEW=4 (Int4), LMUL=2, lambda=2, K_eff=32 -> 2 blocks (s=0, s=1).
  # linesize = 4. Active VL = 4 (N = 1). R = 4.
  #
  # Scales:
  #   Block 0 (s=0): scale_A = 129 (0x81), scale_B = 127 (0x7F) -> scale_exp = +2
  #   Block 1 (s=1): scale_A = 127 (0x7F), scale_B = 126 (0x7E) -> scale_exp = -1
  #
  # Derivation with exact fractions:
  #   Block 0 (k=0..15, in register vs1):
  #     a[0, 0] = 5 (0x5),  b[0, 0] = 3 (0x3)  -> product = 15
  #     a[0, 1] = -2 (0xE), b[0, 1] = 7 (0x7)  -> product = -14
  #     Byte 0 of A is 0xE5, Byte 0 of B is 0x73
  #     dot_0 = 15 - 14 = 1
  #     scaled_0 = 1 * 2^2 = 4.0
  #   Block 1 (k=16..31, in register vs1+1):
  #     k=16 is byte 64:
  #     a[0, 16] = -7 (0x9), b[0, 16] = -4 (0xC) -> product = 28
  #     a[0, 17] = 6 (0x6),  b[0, 17] = 2 (0x2)  -> product = 12
  #     Byte 64 of A is 0x69, Byte 64 of B is 0x2C
  #     dot_1 = 28 + 12 = 40
  #     scaled_1 = 40 * 2^-1 = 20.0
  #   Acc: 0.0 + 4.0 + 20.0 = 24.0
  #   FP32(24.0) = 0x41C00000 (exact, fflags=0)
  # =========================================================================
  li gp, 30

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_c
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m2, ta, ma
  la a0, src_a_test_c
  vle8.v v8, (a0)
  la a0, src_b_test_c
  vle8.v v12, (a0)

  # Clear C (v4, EMUL_C=4)
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_2

  # Set vtype: SEW=32, LMUL=2, lambda=2, bs=1, altfmt=0 (FP32)
  li t2, VTYPE_E32_M2_L2_BS1_FP32
  li t3, 4 # VL=4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vf8wimmacc_vv V4, V8, V12

  # Store C and verify
  vsetvli t0, x0, e32, m4, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_2

  # C[0, 0] must be 24.0 FP32 (0x41C00000)
  lw t0, 0(a0)
  li t1, 0x41C00000
  bne t0, t1, fail

  # fflags must be 0
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test d: Double rounding is observable
  # vfwimmacc SEW=16 Int8xInt8 -> FP16, bs=0, lambda=4, LMUL=1, K_eff=8.
  #
  # Scales:
  #   scale_A = 117 (0x75), scale_B = 117 (0x75) -> scale_exp = 117 + 117 - 254 = -20
  #
  # Derivation with exact fractions:
  #   a[0, 0] = 127 (0x7F), b[0, 0] = 16 (0x10) -> product = 2032
  #   a[0, 1] = 17 (0x11),  b[0, 1] = 1 (0x01)  -> product = 17
  #   dot = 2032 + 17 = 2049
  #   Exact scaled X = 2049 * 2^-20 = 2^-9 + 2^-20
  #   In FP16, 2^-9 has mantissa bits 0 (even). 2^-20 is exactly half ULP.
  #   Round-to-nearest-even (RNE) of X rounds DOWN to 2^-9 (0x1800), raising NX.
  #   Initial C[0, 0] = 0x0020 (subnormal 2^-19).
  #   Two-step rounding:
  #     fp_sum = 2^-9 (0x1800)
  #     acc = round_frm(acc + fp_sum) = 2^-19 + 2^-9 = 0x1801 (exact IEEE add)
  #   Fused rounding would have evaluated:
  #     round(acc + X) = round(2^-19 + 2^-9 + 2^-20)
  #     Here bit 10 is 1 (odd) and the remaining bit is 1 (half ULP).
  #     Odd + half rounds UP to 0x1802 under RNE!
  #   The spec prescribes two separate roundings. Result must be 0x1801.
  # =========================================================================
  li gp, 40

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_d
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a_test_d
  vle8.v v8, (a0)
  la a0, src_b_test_d
  vle8.v v12, (a0)

  # Initial C[0, 0] = 0x0020
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_test_d
  vmtl_v V4, A0, X0, L_4

  # Set vtype: SEW=16, LMUL=1, lambda=4, bs=0, altfmt=0 (FP16)
  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4 # VL=4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwimmacc_vv V4, V8, V12

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be 0x1801 (NOT 0x1802)
  lhu t0, 0(a0)
  li t1, 0x1801
  bne t0, t1, fail

  # fflags must have NX (0x01) set
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # Test e1: Forced NaN at block 0 with signaling-NaN C element
  # scale_A = 0xFF at block 0 -> element terminates immediately without
  # evaluating accumulation, so sNaN C is not consumed and raises no NV flag.
  # Result must be canonical NaN (0x7E00), and fflags == 0.
  # =========================================================================
  li gp, 50

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_e1
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_zero_256b
  vle8.v v8, (a0)
  vle8.v v12, (a0)

  # Load C with initial sNaN (0x7D00 in FP16)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_snan
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4 # VL=4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwimmacc_vv V4, V8, V12

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be canonical NaN (0x7E00)
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  # fflags must be 0
  csrr t0, fflags
  bnez t0, fail

  # =========================================================================
  # Test e2: Forced NaN at block 1 after an inexact block 0
  # Block 0 has scale_exp = -11, dot = 1, acc = 1.0 (0x3C00).
  # 1.0 + 2^-11 rounds to 1.0 under RNE, raising NX (0x01).
  # Block 1 has scale_A = 0xFF, forcing canonical NaN.
  # Flags must keep NX (0x01) from block 0, and C[0, 0] = 0x7E00.
  # =========================================================================
  li gp, 55

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_e2
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m8, ta, ma
  la a0, src_a_test_e2
  vle8.v v8, (a0)
  la a0, src_b_test_e2
  vle8.v v16, (a0)

  # Initial C[0, 0] = 1.0 (0x3C00)
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_one
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M8_L4_BS0_FP16
  li t3, 32 # VL=32
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwimmacc_vv V4, V8, V16

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be canonical NaN (0x7E00)
  lhu t0, 0(a0)
  li t1, 0x7E00
  bne t0, t1, fail

  # fflags must be exactly NX (0x01)
  csrr t0, fflags
  li t1, 0x01
  bne t0, t1, fail

  # =========================================================================
  # Test f: Overflow to FP16 inf via a large scale (OF|NX)
  # scale_exp = +10, dot = 100 -> scaled = 102400 > 65504 -> +inf (0x7C00).
  # Raises OF (0x04) and NX (0x01) -> fflags == 0x05.
  # =========================================================================
  li gp, 60

  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_f
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_a_test_f
  vle8.v v8, (a0)
  la a0, src_b_test_f
  vle8.v v12, (a0)

  # Clear C
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4 # VL=4
  vsetvl t0, t3, t2

  csrw fflags, zero
  vfwimmacc_vv V4, V8, V12

  # Store C and verify
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4

  # C[0, 0] must be +inf (0x7C00)
  lhu t0, 0(a0)
  li t1, 0x7C00
  bne t0, t1, fail

  li gp, 61
  # fflags must be OF|NX = 0x05 (OF=0x04, NX=0x01)
  csrr t0, fflags
  li t1, 0x05
  bne t0, t1, fail

  # =========================================================================
  # Test g: Illegal instructions
  # =========================================================================

  # g1: altfmt_A=1 (reserved; MXINT inputs are signed)
  li gp, 71
  li t2, VTYPE_E16_M1_L4_BS0_ALTA1
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_g1
  la s2, resume_g1
fault_g1:
  vfwimmacc_vv V4, V8, V12
  j fail
resume_g1:
  beqz s3, fail

  # g2: reserved SEW (vfwimmacc with SEW=32)
  li gp, 72
  li t2, VTYPE_E32_M1_L2_BS0_FP32
  li t3, 2
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_g2
  la s2, resume_g2
fault_g2:
  vfwimmacc_vv V4, V8, V12
  j fail
resume_g2:
  beqz s3, fail

  # g3: extension disabled (vfqimmacc with bs=1 requiring Zvvxni4bf16mm, which is disabled)
  li gp, 73
  li t2, VTYPE_E16_M1_L4_BS1_BF16
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_g3
  la s2, resume_g3
fault_g3:
  vfqimmacc_vv V4, V8, V12
  j fail
resume_g3:
  beqz s3, fail

  # g4: vd overlapping v0 (vd=v0, scale register)
  li gp, 74
  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4
  vsetvl t0, t3, t2
  li s3, 0
  la s1, fault_g4
  la s2, resume_g4
fault_g4:
  vfwimmacc_vv V0, V8, V12
  j fail
resume_g4:
  beqz s3, fail

  # g5: vmmacc with vm=0 (funct6=0x38, vm=0 is reserved)
  li gp, 75
  li s3, 0
  la s1, fault_g5
  la s2, resume_g5
fault_g5:
  .4byte ((0x38 << 26) | (0 << 25) | (12 << 20) | (8 << 15) | (0 << 12) | (4 << 7) | 0x57)
  j fail
resume_g5:
  beqz s3, fail

  # g6: reserved frm (0b101)
  li gp, 76
  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4
  vsetvl t0, t3, t2
  li t0, 0b101 << 5
  csrw fcsr, t0
  li s3, 0
  la s1, fault_g6
  la s2, resume_g6
fault_g6:
  vfwimmacc_vv V4, V8, V12
  j fail
resume_g6:
  beqz s3, fail

  # Restore standard rounding mode (RNE = 0)
  csrw fcsr, zero

  # =========================================================================
  # Test h: Signed-zero rules for integer-input MX (vfwimmacc Int8 -> FP16)
  # (i)   frm=RDN (2): C = +0, all 0 inputs -> C stays +0 (0x0000)
  # (ii)  frm=RDN (2): C = -0, all 0 inputs -> C stays -0 (0x8000)
  # (iii) C = +0, two-block exact cancellation (+2.0 + -2.0):
  #       -> -0 (0x8000) under RDN, +0 (0x0000) under RNE
  # =========================================================================
  li t0, 2
  csrw frm, t0           # frm = RDN

  # (i) C = +0, all 0 inputs -> +0 (0x0000)
  li gp, 80
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_h
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m1, ta, ma
  la a0, src_zero_256b
  vle8.v v8, (a0)
  vle8.v v12, (a0)

  vsetvli t0, x0, e16, m2, ta, ma
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwimmacc_vv V4, V8, V12

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  bnez t0, fail
  csrr t0, fflags
  bnez t0, fail

  # (ii) C = -0, all 0 inputs -> -0 (0x8000)
  li gp, 81
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_c_negzero_fp16
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M1_L4_BS0_FP16
  li t3, 4
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwimmacc_vv V4, V8, V12

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x8000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # (iii-RDN) C = +0, two-block cancellation (+2.0 + -2.0) -> -0 (0x8000)
  li gp, 82
  vsetvli t0, x0, e16, m1, ta, ma
  la a0, src_scales_test_h
  vle16.v v0, (a0)

  vsetvli t0, x0, e8, m8, ta, ma
  la a0, src_a_test_h_cancel
  vle8.v v8, (a0)
  la a0, src_b_test_h_cancel
  vle8.v v16, (a0)

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M8_L4_BS0_FP16
  li t3, 32
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwimmacc_vv V4, V8, V16

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  li t1, 0x8000
  bne t0, t1, fail
  csrr t0, fflags
  bnez t0, fail

  # (iii-RNE) C = +0, two-block cancellation (+2.0 + -2.0) -> +0 (0x0000)
  li gp, 83
  csrw frm, zero         # frm = RNE
  vsetvli t0, x0, e16, m2, ta, ma
  la a0, src_zero_256b
  vmtl_v V4, A0, X0, L_4

  li t2, VTYPE_E16_M8_L4_BS0_FP16
  li t3, 32
  vsetvl t0, t3, t2
  csrw fflags, zero
  vfwimmacc_vv V4, V8, V16

  vsetvli t0, x0, e16, m2, ta, ma
  la a0, dst_buf
  vmts_v V4, A0, X0, L_4
  lhu t0, 0(a0)
  bnez t0, fail
  csrr t0, fflags
  bnez t0, fail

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

# Test a:
# Block 0: pair = (0x7F << 8) | 0x80 = 0x7F80 (scale_exp = +1)
# Block 1: pair = (0x7E << 8) | 0x7E = 0x7E7E (scale_exp = -2)
src_scales_test_a:
  .half 0x7F80, 0x7E7E, 0x0000, 0x0000
  .fill 28, 2, 0x0000

src_a_test_a:
  .byte 0xF6, 0x06 # k=0 (-10), k=1 (6)
  .fill 254, 1, 0x00
  .byte 0xF8       # k=32 (-8)
  .fill 255, 1, 0x00

src_b_test_a:
  .byte 0x05, 0xF9 # k=0 (5), k=1 (-7)
  .fill 254, 1, 0x00
  .byte 0xF4       # k=32 (-12)
  .fill 255, 1, 0x00

# Test b1:
# Scale: scale_A=127, scale_B=127 -> pair = 0x7F7F (scale_exp = 0)
src_scales_test_b1:
  .half 0x7F7F
  .fill 31, 2, 0x0000

src_a_test_b1:
  .byte 0x5D, 0x69
  .fill 62, 1, 0x00

src_b_test_b1:
  .byte 0xC7, 0xFE
  .fill 62, 1, 0x00

# Test b2:
# Scale: scale_A=128, scale_B=127 -> pair = 0x7F80 (scale_exp = +1)
src_scales_test_b2:
  .half 0x7F80
  .fill 31, 2, 0x0000

src_a_test_b2:
  .byte 0xCE, 0x19
  .fill 62, 1, 0x00

src_b_test_b2:
  .byte 0x03, 0xFC
  .fill 62, 1, 0x00

# Test c:
# Block 0: scale_A=129, scale_B=127 -> pair = 0x7F81 (scale_exp = +2)
# Block 1: scale_A=127, scale_B=126 -> pair = 0x7E7F (scale_exp = -1)
src_scales_test_c:
  .half 0x7F81, 0x7E7F
  .fill 30, 2, 0x0000

src_a_test_c:
  .byte 0xE5
  .fill 63, 1, 0x00
  .byte 0x69
  .fill 63, 1, 0x00

src_b_test_c:
  .byte 0x73
  .fill 63, 1, 0x00
  .byte 0x2C
  .fill 63, 1, 0x00

# Test d:
# Scale: scale_A=117, scale_B=117 -> pair = 0x7575 (scale_exp = -20)
src_scales_test_d:
  .half 0x7575
  .fill 31, 2, 0x0000

src_a_test_d:
  .byte 0x7F, 0x11 # 127, 17
  .fill 62, 1, 0x00

src_b_test_d:
  .byte 0x10, 0x01 # 16, 1
  .fill 62, 1, 0x00

src_c_test_d:
  .half 0x0020
  .fill 63, 2, 0x0000

# Test e1:
# Forced NaN at block 0: scale_A = 0xFF (255)
src_scales_test_e1:
  .half 0x7FFF
  .fill 31, 2, 0x0000

src_c_snan:
  .half 0x7D00 # signaling NaN in FP16 (fraction MSB = 0)
  .fill 63, 2, 0x0000

# Test e2:
# Block 0: scale_A=116 (0x74), scale_B=127 (0x7F) -> scale_exp = -11
# Block 1: scale_A=255 (0xFF), scale_B=127 (0x7F) -> Forced NaN!
src_scales_test_e2:
  .half 0x7F74, 0x7FFF
  .fill 30, 2, 0x0000

src_a_test_e2:
  .byte 0x01 # k=0 is 1
  .fill 511, 1, 0x00

src_b_test_e2:
  .byte 0x01 # k=0 is 1
  .fill 511, 1, 0x00

src_c_one:
  .half 0x3C00 # 1.0 in FP16
  .fill 63, 2, 0x0000

# Test f:
# Scale: scale_A=132 (0x84), scale_B=132 (0x84) -> pair = 0x8484 (scale_exp = +10)
src_scales_test_f:
  .half 0x8484
  .fill 31, 2, 0x0000

src_a_test_f:
  .byte 100 # 100
  .fill 63, 1, 0x00

src_b_test_f:
  .byte 1 # 1
  .fill 63, 1, 0x00

src_zero_256b:
  .fill 256, 1, 0x00

# Test h: signed-zero checks
# Block 0 & Block 1: scale_A=127, scale_B=127 -> pair = 0x7F7F (scale_exp = 0)
src_scales_test_h:
  .half 0x7F7F, 0x7F7F
  .fill 30, 2, 0x0000

src_c_negzero_fp16:
  .half 0x8000
  .fill 63, 2, 0x0000

# Block 0 (k=0): a=2, b=1 -> dot_0 = +2. Block 1 (k=32, byte 256): a=-2, b=1 -> dot_1 = -2.
src_a_test_h_cancel:
  .byte 0x02
  .fill 255, 1, 0x00
  .byte 0xFE
  .fill 255, 1, 0x00

src_b_test_h_cancel:
  .byte 0x01
  .fill 255, 1, 0x00
  .byte 0x01
  .fill 255, 1, 0x00

.section .bss
.balign 64
dst_buf:
  .fill 256, 1, 0x00
