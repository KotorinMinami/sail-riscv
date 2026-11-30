#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family) vtype fields and WARL behavior.
# Configuration: VLEN=512 (vlen_exp=9), Zvvmm enabled.

#if __riscv_xlen == 64
#define EXP_A 0x30000000000000D0
#define RS2_B 0x2C000000000000D0
#define EXP_B 0x2C000000000000D0
#define RS2_C 0x76000000000000D0
#define EXP_C 0x36000000000000D0
#define EXP_D 0x36000000000000D0
#define EXP_E 0x36000000000000C0
#define RS2_F 0x10000000000000D0
#define EXP_F 0x40000000000000C0
#define RS2_G 0x10000000000000C0
#define EXP_G 0x20000000000000C0
#define SHIFT_LAMBDA 60
#define SHIFT_BS     59
#define SHIFT_ALTA   58
#define SHIFT_ALTB   57
#else
#define EXP_A 0x300000D0
#define RS2_B 0x2C0000D0
#define EXP_B 0x2C0000D0
#define RS2_C 0x760000D0
#define EXP_C 0x360000D0
#define EXP_D 0x360000D0
#define EXP_E 0x360000C0
#define RS2_F 0x100000D0
#define EXP_F 0x400000C0
#define RS2_G 0x100000C0
#define EXP_G 0x200000C0
#define SHIFT_LAMBDA 28
#define SHIFT_BS     27
#define SHIFT_ALTA   26
#define SHIFT_ALTB   25
#endif

.global main
main:
    # Save return address in temporary register.
    mv t6, ra

    # Enable vector in mstatus.
    li t0, MSTATUS_VS
    csrs mstatus, t0

    # Set trap handler.
    la t0, trap_handler
    csrw mtvec, t0

    # -------------------------------------------------------------------------
    # (a) after vsetvli e32,m1 from reset state:
    # VLEN=512, SEW=32 -> permissible lambdas are {1, 2, 4}.
    # With request 000 and current 000, pick largest supported: lambda = 4 (enc 011).
    # bs = 0, altfmt_A = 0, altfmt_B = 0.
    # -------------------------------------------------------------------------
    vsetvli t0, x0, e32, m1, ta, ma
    csrr t1, vtype
    li t2, EXP_A
    bne t1, t2, fail

    # Verify extracted lambda field is 0b011 (lambda = 4).
    srli t3, t1, SHIFT_LAMBDA
    andi t3, t3, 0x7
    li t4, 0b011
    bne t3, t4, fail

    # -------------------------------------------------------------------------
    # (b) vsetvl requesting lambda=2 (enc 010):
    # Pass rs2 with lambda=0b010 (2), bs=1, altfmt_A=1, altfmt_B=0.
    # lambda=2 is supported for SEW=32, so it is kept.
    # bs, altfmt_A, altfmt_B are written verbatim from rs2.
    # -------------------------------------------------------------------------
    li t2, RS2_B
    vsetvl t0, x0, t2
    csrr t1, vtype
    li t2, EXP_B
    bne t1, t2, fail

    # Verify extracted fields.
    srli t3, t1, SHIFT_LAMBDA
    andi t3, t3, 0x7
    li t4, 0b010
    bne t3, t4, fail

    srli t3, t1, SHIFT_BS
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    srli t3, t1, SHIFT_ALTA
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    srli t3, t1, SHIFT_ALTB
    andi t3, t3, 0x1
    bne t3, zero, fail

    # -------------------------------------------------------------------------
    # (c) requesting lambda=64 (enc 111) clamps to 4 (enc 011):
    # Pass rs2 with lambda=0b111 (64), bs=0, altfmt_A=1, altfmt_B=1.
    # lambda=64 is unsupported for SEW=32. Largest supported <= 64 is 4 (enc 011).
    # bs, altfmt_A, altfmt_B are written verbatim from rs2.
    # -------------------------------------------------------------------------
    li t2, RS2_C
    vsetvl t0, x0, t2
    csrr t1, vtype
    li t2, EXP_C
    bne t1, t2, fail

    # Verify extracted fields.
    srli t3, t1, SHIFT_LAMBDA
    andi t3, t3, 0x7
    li t4, 0b011
    bne t3, t4, fail

    srli t3, t1, SHIFT_BS
    andi t3, t3, 0x1
    bne t3, zero, fail

    srli t3, t1, SHIFT_ALTA
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    srli t3, t1, SHIFT_ALTB
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    # -------------------------------------------------------------------------
    # (d) following vsetvli keeps bs/altfmt_A/altfmt_B:
    # vsetvli e32, m1: request is 000.
    # Current lambda (4) is supported for SEW=32, so it stays 4 (enc 011).
    # bs, altfmt_A, altfmt_B retain previous values (0, 1, 1).
    # -------------------------------------------------------------------------
    vsetvli t0, x0, e32, m1, ta, ma
    csrr t1, vtype
    li t2, EXP_D
    bne t1, t2, fail

    # Verify extracted fields retained.
    srli t3, t1, SHIFT_LAMBDA
    andi t3, t3, 0x7
    li t4, 0b011
    bne t3, t4, fail

    srli t3, t1, SHIFT_BS
    andi t3, t3, 0x1
    bne t3, zero, fail

    srli t3, t1, SHIFT_ALTA
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    srli t3, t1, SHIFT_ALTB
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    # -------------------------------------------------------------------------
    # (e) switching SEW via vsetvli to e8 keeps lambda=4:
    # For VLEN=512, SEW=8: permissible lambdas are {2, 4, 8}.
    # Current lambda is 4, which is supported for SEW=8, so it stays 4 (enc 011).
    # bs, altfmt_A, altfmt_B retain previous values (0, 1, 1).
    # -------------------------------------------------------------------------
    vsetvli t0, x0, e8, m1, ta, ma
    csrr t1, vtype
    li t2, EXP_E
    bne t1, t2, fail

    # Verify extracted fields.
    srli t3, t1, SHIFT_LAMBDA
    andi t3, t3, 0x7
    li t4, 0b011
    bne t3, t4, fail

    srli t3, t1, SHIFT_BS
    andi t3, t3, 0x1
    bne t3, zero, fail

    srli t3, t1, SHIFT_ALTA
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    srli t3, t1, SHIFT_ALTB
    andi t3, t3, 0x1
    li t4, 1
    bne t3, t4, fail

    # -------------------------------------------------------------------------
    # (f) switching SEW re-selects an unsupported lambda:
    # vsetvl e32, m1 with lambda=1 (enc 001), which is supported for SEW=32.
    # Then vsetvli e8, m1: lambda=1 gives EMUL_C=64 for SEW=8, so it is no
    # longer supported and the largest supported lambda, 8 (enc 100), is chosen.
    # -------------------------------------------------------------------------
    li t2, RS2_F
    vsetvl t0, x0, t2
    csrr t1, vtype
    li t2, RS2_F
    bne t1, t2, fail

    vsetvli t0, x0, e8, m1, ta, ma
    csrr t1, vtype
    li t2, EXP_F
    bne t1, t2, fail

    # -------------------------------------------------------------------------
    # (g) a request below the smallest supported lambda selects the smallest:
    # vsetvl e8, m1 requesting lambda=1 (enc 001). For SEW=8 the supported
    # lambdas are {2, 4, 8}, none <= 1, so lambda=2 (enc 010) is chosen.
    # -------------------------------------------------------------------------
    li t2, RS2_G
    vsetvl t0, x0, t2
    csrr t1, vtype
    li t2, EXP_G
    bne t1, t2, fail

pass:
    li a0, 0
    mv ra, t6
    ret

fail:
    li a0, 1
    mv ra, t6
    ret

.balign 4
trap_handler:
    la t2, fail
    csrw mepc, t2
    mret
