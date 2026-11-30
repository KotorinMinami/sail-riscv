#include "common/encoding.h"

# =============================================================================
# Test for Zvfbfa Extension (v0.9)
# =============================================================================
# This test covers all 8 functional areas required by the Zvfbfa verification plan:
# 1. vsetvl / vsetvli with altfmt: e16alt and e8alt accepted; e32alt sets vill.
# 2. vfadd.vv, vfmul.vv, vfmacc.vv at e16alt: exact & rounding (NX flag).
# 3. vfwadd.vv / vfwcvt.f.f.v (BF16->F32) and vfncvt.f.f.w (F32->BF16).
# 4. vmflt / vfmin with NaNs and +/-0 at e16alt; vfclass.v on BF16 classes.
# 5. vfmv.v.f / vfmerge.vfm with improperly NaN-boxed f reg -> canonical BF16 NaN 0x7FC0.
# 6. e8alt: vfwcvt.f.x.v (int8->BF16) and vfncvt.x.f.w (BF16->int8 with sat + NV).
# 7. Illegal instructions at e16alt (vfdiv.vv, vfsqrt.v, vfredusum.vs, vfcvt.x.f.v)
#    and at e8alt (vfadd.vv), checking mcause == 2.
# 8. Sanity check: altfmt=0 operates as FP16 (e.g. 1.0 + 2.0 = 3.0 in FP16 is 0x4200).
# =============================================================================

.global main
main:
    # Save return address
    mv t6, ra

    # Enable vector and floating point in mstatus
    li t0, MSTATUS_VS | MSTATUS_FS
    csrs mstatus, t0

    # Initialize mtvec to our trap handler
    la t0, trap_handler
    csrw mtvec, t0

    # Ensure fcsr / fflags starts at 0 with RNE rounding mode
    csrw fcsr, zero

    # Reserve 64 bytes on stack for vector spill buffers
    addi sp, sp, -64

    # =========================================================================
    # Test 1: vsetvl / vsetvli with altfmt
    # =========================================================================
    # 1a. vsetvl with e16alt, m1, ta, ma
    # vtype layout: altfmt bit 8 = 1, vma bit 7 = 1, vta bit 6 = 1, sew bit 5..3 = 001 (e16), lmul 2..0 = 000 (m1)
    # vtype value = 0x1C8.
    li t1, 0x1C8
    vsetvl t0, x0, t1
    csrr t2, vtype
    bne t2, t1, fail

    # 1b. vsetvli with e16alt: .4byte 0x1C8072D7 (vsetvli t0, x0, 0x1C8)
    .4byte 0x1C8072D7
    csrr t2, vtype
    bne t2, t1, fail

    # 1c. vsetvl with e8alt, m1, ta, ma
    # sew bit 5..3 = 000 (e8) -> vtype value = 0x1C0.
    li t1, 0x1C0
    vsetvl t0, x0, t1
    csrr t2, vtype
    bne t2, t1, fail

    # 1d. vsetvli with e8alt: .4byte 0x1C0072D7 (vsetvli t0, x0, 0x1C0)
    .4byte 0x1C0072D7
    csrr t2, vtype
    bne t2, t1, fail

    # 1e. e32alt: SEW >= 32 with altfmt=1 is reserved and MUST set vill!
    # vtype value for e32alt, m1, ta, ma = 0x1D0 (sew = 010).
    li t1, 0x1D0
    vsetvl t0, x0, t1
    csrr t2, vtype
    # vill is the sign bit (MSB) of vtype, so vtype < 0 indicates vill is set
    bgez t2, fail

    # 1f. vsetvli with e32alt: .4byte 0x1D0072D7 (vsetvli t0, x0, 0x1D0)
    .4byte 0x1D0072D7
    csrr t2, vtype
    bgez t2, fail

    # =========================================================================
    # Test 2: vfadd.vv, vfmul.vv, vfmacc.vv at e16alt
    # =========================================================================
    # Set e16alt, m1, ta, ma
    li t1, 0x1C8
    vsetvl t0, x0, t1

    # Clear fflags
    csrw fflags, zero

    # Load test inputs into v2 and v3
    la a0, data_test2_a
    vle16.v v2, (a0)
    la a1, data_test2_b
    vle16.v v3, (a1)

    # 2a. vfadd.vv v4, v2, v3
    # elem 0: 1.0 (0x3F80) + 2.0 (0x4000) = 3.0 (0x4040) [exact]
    # elem 1: 1.0 (0x3F80) + 0.01171875 (0x3C40) = 1.015625 (0x3F82) [RNE round up, NX=1]
    vfadd.vv v4, v2, v3
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x4040
    bne t2, t3, fail
    lhu t2, 2(sp)
    li t3, 0x3F82
    bne t2, t3, fail

    # Verify NX flag (bit 0 of fflags) is set
    csrr t2, fflags
    andi t2, t2, 0x01
    beqz t2, fail

    # 2b. vfmul.vv v4, v2, v3
    # elem 2: 1.5 (0x3FC0) * 4.0 (0x4080) = 6.0 (0x40C0) [exact]
    vfmul.vv v4, v2, v3
    vse16.v v4, (sp)
    lhu t2, 4(sp)
    li t3, 0x40C0
    bne t2, t3, fail

    # 2c. vfmacc.vv v4, v2, v3: vd = vd + (vs1 * vs2)
    # Load dedicated inputs:
    # v4[0] = 1.0 (0x3F80), v2[0] = 1.5 (0x3FC0), v3[0] = 2.0 (0x4000)
    # Result: 1.0 + (1.5 * 2.0) = 1.0 + 3.0 = 4.0 (0x4080)
    la a0, data_test2_macc_acc
    vle16.v v4, (a0)
    la a0, data_test2_macc_a
    vle16.v v2, (a0)
    la a0, data_test2_macc_b
    vle16.v v3, (a0)
    vfmacc.vv v4, v2, v3
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x4080
    bne t2, t3, fail

    # =========================================================================
    # Test 3: Widening & Narrowing (vfwadd.vv, vfwcvt.f.f.v, vfncvt.f.f.w)
    # =========================================================================
    li t1, 0x1C8
    vsetvl t0, x0, t1

    # 3a. vfwadd.vv v4, v2, v3: BF16 + BF16 -> F32
    # elem 0: 1.5 (0x3FC0) + 2.5 (0x4020) = 4.0 F32 (0x40800000)
    la a0, data_test3_wadd_a
    vle16.v v2, (a0)
    la a1, data_test3_wadd_b
    vle16.v v3, (a1)
    vfwadd.vv v4, v2, v3
    vse32.v v4, (sp)
    lw t2, 0(sp)
    li t3, 0x40800000
    bne t2, t3, fail

    # 3b. vfwcvt.f.f.v v4, v2: BF16 -> F32
    # elem 0: 1.5 BF16 (0x3FC0) -> 1.5 F32 (0x3FC00000)
    # elem 1: -0.5 BF16 (0xBF00) -> -0.5 F32 (0xBF000000)
    la a0, data_test3_wcvt
    vle16.v v2, (a0)
    vfwcvt.f.f.v v4, v2
    vse32.v v4, (sp)
    lw t2, 0(sp)
    li t3, 0x3FC00000
    bne t2, t3, fail
    lw t2, 4(sp)
    # lw sign-extends on RV64, so compare against the sign-extended value.
    li t3, -0x41000000      # 0xBF000000
    bne t2, t3, fail

    # 3c. vfncvt.f.f.w v4, v2: F32 -> BF16
    # elem 0: 3.0 F32 (0x40400000) -> 3.0 BF16 (0x4040) [exact]
    # elem 1: 1.01171875 F32 (0x3F818000) -> 1.015625 BF16 (0x3F82) [RNE, NX=1]
    csrw fflags, zero
    la a0, data_test3_ncvt
    # At SEW=16, narrowing source vs2 has EEW=32, so load with vle32.v into v2
    vle32.v v2, (a0)
    vfncvt.f.f.w v4, v2
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x4040
    bne t2, t3, fail
    lhu t2, 2(sp)
    li t3, 0x3F82
    bne t2, t3, fail
    csrr t2, fflags
    andi t2, t2, 0x01
    beqz t2, fail

    # =========================================================================
    # Test 4: vmflt / vfmin with NaNs and +/-0; vfclass.v
    # =========================================================================
    li t1, 0x1C8
    vsetvl t0, x0, t1

    # Load operands:
    # v2: elem 0 = -0.0 (0x8000), elem 1 = -1.0 (0xBF80), elem 2 = qNaN (0x7FC0)
    # v3: elem 0 = +0.0 (0x0000), elem 1 = +0.0 (0x0000), elem 2 = 1.0 (0x3F80)
    la a0, data_test4_a
    vle16.v v2, (a0)
    la a1, data_test4_b
    vle16.v v3, (a1)

    # 4a. vmflt.vv v0, v2, v3
    # elem 0: -0.0 < +0.0 -> false (0)
    # elem 1: -1.0 < +0.0 -> true (1)
    # elem 2: qNaN < 1.0 -> false (0)
    vmflt.vv v0, v2, v3
    vmv.v.i v4, 0
    vmerge.vim v4, v4, 1, v0
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    bnez t2, fail
    lhu t2, 2(sp)
    li t3, 1
    bne t2, t3, fail
    lhu t2, 4(sp)
    bnez t2, fail

    # 4b. vfmin.vv v4, v2, v3
    # elem 0: min(-0.0, +0.0) = -0.0 (0x8000)
    # elem 1: min(-1.0, +0.0) = -1.0 (0xBF80)
    # elem 2: min(qNaN, 1.0) = 1.0 (0x3F80)
    vfmin.vv v4, v2, v3
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x8000
    bne t2, t3, fail
    lhu t2, 2(sp)
    li t3, 0xBF80
    bne t2, t3, fail
    lhu t2, 4(sp)
    li t3, 0x3F80
    bne t2, t3, fail

    # 4c. vfclass.v on BF16 classes:
    # elem 0: -inf (0xFF80) -> bit 0 (0x0001)
    # elem 1: -0.0 (0x8000) -> bit 3 (0x0008)
    # elem 2: +subnormal (0x0040) -> bit 5 (0x0020)
    # elem 3: +qNaN (0x7FC0) -> bit 9 (0x0200)
    la a0, data_test4_class
    vle16.v v2, (a0)
    vfclass.v v4, v2
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x0001
    bne t2, t3, fail
    lhu t2, 2(sp)
    li t3, 0x0008
    bne t2, t3, fail
    lhu t2, 4(sp)
    li t3, 0x0020
    bne t2, t3, fail
    lhu t2, 6(sp)
    li t3, 0x0200
    bne t2, t3, fail

    # =========================================================================
    # Test 5: vfmv.v.f / vfmerge with improperly NaN-boxed f register
    # =========================================================================
    li t1, 0x1C8
    vsetvl t0, x0, t1

    # Load fa0 with 0x11223344. For 16-bit float, upper bits are NOT all 1s,
    # so NaN unboxing fails and must produce BF16 canonical NaN = 0x7FC0.
    li t2, 0x11223344
    fmv.w.x fa0, t2

    # 5a. vfmv.v.f v2, fa0
    vfmv.v.f v2, fa0
    vse16.v v2, (sp)
    lhu t2, 0(sp)
    li t3, 0x7FC0
    bne t2, t3, fail

    # 5b. vfmerge.vfm v4, v2, fa0, v0 (with mask bit 0 = 1)
    # Use vmfeq.vv to set v0[0] = 1 (since 1.0 == 1.0)
    la a0, data_test2_macc_acc
    vle16.v v6, (a0)
    vmfeq.vv v0, v6, v6
    # Load v2 with background 0x1234
    vmv.v.i v2, 0
    vfmerge.vfm v4, v2, fa0, v0
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x7FC0
    bne t2, t3, fail

    # =========================================================================
    # Test 6: e8alt conversions: vfwcvt.f.x.v and vfncvt.x.f.w
    # =========================================================================
    # 6a. vfwcvt.f.x.v v4, v2 (int8 -> BF16)
    # elem 0: 10 (0x0A) -> 10.0 BF16 (0x4120)
    # elem 1: -3 (0xFD) -> -3.0 BF16 (0xC040)
    # Set e8alt, m1
    li t1, 0x1C0
    vsetvl t0, x0, t1
    la a0, data_test6_int8
    vle8.v v2, (a0)
    vfwcvt.f.x.v v4, v2
    # Switch to SEW=16 to store BF16 results
    vsetvli zero, zero, e16, m2, ta, ma
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    li t3, 0x4120
    bne t2, t3, fail
    lhu t2, 2(sp)
    li t3, 0xC040
    bne t2, t3, fail

    # 6b. vfncvt.x.f.w v4, v2 (BF16 -> int8, with saturation + NV)
    # elem 0: 10.0 BF16 (0x4120) -> 10 (0x0A) [exact]
    # elem 1: 300.0 BF16 (0x4396) -> saturates to 127 (0x7F) and sets NV (fflags bit 4 = 0x10)
    csrw fflags, zero
    # Load 16-bit BF16 elements into v2 with SEW=16, m2
    vsetvli zero, zero, e16, m2, ta, ma
    la a0, data_test6_bf16
    vle16.v v2, (a0)
    # Switch to e8alt, m1 for narrowing conversion
    li t1, 0x1C0
    vsetvl t0, x0, t1
    vfncvt.x.f.w v4, v2
    vse8.v v4, (sp)
    lbu t2, 0(sp)
    li t3, 10
    bne t2, t3, fail
    lbu t2, 1(sp)
    li t3, 127
    bne t2, t3, fail
    # Check NV flag (bit 4 of fflags = 0x10)
    csrr t2, fflags
    andi t2, t2, 0x10
    beqz t2, fail

    # =========================================================================
    # Test 7: Illegal instructions at e16alt & e8alt (mcause 2)
    # =========================================================================
    # Set e16alt
    li t1, 0x1C8
    vsetvl t0, x0, t1

    # 7a. vfdiv.vv is reserved at e16alt
    li s3, 0
    la s1, fault_7a
    la s2, resume_7a
fault_7a:
    vfdiv.vv v8, v2, v4
    j fail
resume_7a:
    beqz s3, fail

    # 7b. vfsqrt.v is reserved at e16alt
    li s3, 0
    la s1, fault_7b
    la s2, resume_7b
fault_7b:
    vfsqrt.v v8, v2
    j fail
resume_7b:
    beqz s3, fail

    # 7c. vfredusum.vs is reserved at e16alt
    li s3, 0
    la s1, fault_7c
    la s2, resume_7c
fault_7c:
    vfredusum.vs v8, v2, v4
    j fail
resume_7c:
    beqz s3, fail

    # 7d. vfcvt.x.f.v is reserved at e16alt
    li s3, 0
    la s1, fault_7d
    la s2, resume_7d
fault_7d:
    vfcvt.x.f.v v8, v2
    j fail
resume_7d:
    beqz s3, fail

    # 7e. vfadd.vv is reserved at e8alt
    li t1, 0x1C0
    vsetvl t0, x0, t1
    li s3, 0
    la s1, fault_7e
    la s2, resume_7e
fault_7e:
    vfadd.vv v8, v2, v4
    j fail
resume_7e:
    beqz s3, fail

    # =========================================================================
    # Test 8: altfmt=0 still behaves as standard FP16
    # =========================================================================
    # Set SEW=16, altfmt=0 (standard FP16)
    vsetvli t0, x0, e16, m1, ta, ma

    # Load FP16 inputs: 1.0 (0x3C00) and 2.0 (0x4000)
    la a0, data_test8_a
    vle16.v v2, (a0)
    la a1, data_test8_b
    vle16.v v3, (a1)
    vfadd.vv v4, v2, v3
    vse16.v v4, (sp)
    lhu t2, 0(sp)
    # FP16 1.0 (0x3C00) + 2.0 (0x4000) = 3.0 FP16 (0x4200)
    # (Note: In BF16, 3.0 is 0x4040. Getting 0x4200 verifies altfmt=0 operates in FP16)
    li t3, 0x4200
    bne t2, t3, fail

pass:
    addi sp, sp, 64
    li a0, 0
    mv ra, t6
    ret

fail:
    addi sp, sp, 64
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

# Test 2 data:
# elem 0: 1.0 (0x3F80)
# elem 1: 1.0 (0x3F80)
# elem 2: 1.5 (0x3FC0)
# elem 3: 0.0 (0x0000)
data_test2_a:
    .half 0x3F80, 0x3F80, 0x3FC0, 0x0000

# elem 0: 2.0 (0x4000)
# elem 1: 0.01171875 = 1.5 * 2^-7 (0x3C40)
# elem 2: 4.0 (0x4080)
# elem 3: 0.0 (0x0000)
data_test2_b:
    .half 0x4000, 0x3C40, 0x4080, 0x0000

# Inputs for vfmacc.vv: 1.0 + (1.5 * 2.0) = 4.0 (0x4080)
data_test2_macc_acc:
    .half 0x3F80, 0x0000, 0x0000, 0x0000
data_test2_macc_a:
    .half 0x3FC0, 0x0000, 0x0000, 0x0000
data_test2_macc_b:
    .half 0x4000, 0x0000, 0x0000, 0x0000

# Test 3 data:
data_test3_wadd_a:
    .half 0x3FC0, 0x0000   # 1.5 BF16
data_test3_wadd_b:
    .half 0x4020, 0x0000   # 2.5 BF16

data_test3_wcvt:
    .half 0x3FC0, 0xBF00   # 1.5 BF16, -0.5 BF16

data_test3_ncvt:
    .word 0x40400000       # 3.0 F32
    .word 0x3F818000       # 1.01171875 F32

# Test 4 data:
data_test4_a:
    .half 0x8000, 0xBF80, 0x7FC0, 0x0000  # -0.0, -1.0, qNaN
data_test4_b:
    .half 0x0000, 0x0000, 0x3F80, 0x0000  # +0.0, +0.0, 1.0

data_test4_class:
    .half 0xFF80, 0x8000, 0x0040, 0x7FC0  # -inf, -0.0, +subnormal, +qNaN

# Test 6 data:
data_test6_int8:
    .byte 10, -3, 0, 0                    # 10, -3
data_test6_bf16:
    .half 0x4120, 0x4396                  # 10.0 BF16, 300.0 BF16

# Test 8 data:
data_test8_a:
    .half 0x3C00, 0x0000                  # 1.0 FP16
data_test8_b:
    .half 0x4000, 0x0000                  # 2.0 FP16
