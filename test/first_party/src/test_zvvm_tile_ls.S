#include "common/encoding.h"

# Test Integrated Matrix Extension (IME / Zvvm family):
# Zvvmtls  (vmtl.v, vmts.v)
# Zvvmttls (vmttl.v, vmtts.v)
#
# Configuration: VLEN=512, SEW=32, Zvvmtls and Zvvmttls enabled.

# Register indices for instruction encoding macros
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

# Lambda encoding constants (3 bits in instr[31:29])
#define L_NONE 0
#define L_1    1
#define L_2    2
#define L_4    3
#define L_8    4
#define L_16   5
#define L_32   6
#define L_64   7

# Macros for emitting tile load and store instructions
# vmtl.v vd, (rs1), rs2 [, LLAMBDA] [, vm]
.macro vmtl_v vd, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vd) << 7) | 0x07)
.endm

# vmts.v vs3, (rs1), rs2 [, LLAMBDA] [, vm]
.macro vmts_v vs3, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (0 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vs3) << 7) | 0x27)
.endm

# vmttl.v vd, (rs1), rs2 [, LLAMBDA] [, vm]
.macro vmttl_v vd, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (1 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vd) << 7) | 0x07)
.endm

# vmtts.v vs3, (rs1), rs2 [, LLAMBDA] [, vm]
.macro vmtts_v vs3, rs1, rs2, lam=0, vm=1
  .4byte (((\lam) << 29) | (1 << 28) | (1 << 26) | ((\vm) << 25) | ((\rs2) << 20) | ((\rs1) << 15) | (7 << 12) | ((\vs3) << 7) | 0x27)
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

  # -------------------------------------------------------------------------
  # Test 1: vmtl.v with LMUL=1, lambda=4 (from vtype), default LD (rs2=x0)
  # Contiguous load into v4.
  # -------------------------------------------------------------------------
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c1
  vmtl_v V4, A0, X0
  la a1, dst_buf
  vse32.v v4, (a1)
  la a2, src_c1
  check_words a1, a2, 16

  # -------------------------------------------------------------------------
  # Test 2: vmtl.v with LMUL=2, lambda=4 (vtype), explicit LD=12 (> linesize=8)
  # Sub-tile of row-major matrix: checks non-trivial tile_reg_idx mapping
  # into both registers v4 and v5 of the LMUL=2 group.
  # -------------------------------------------------------------------------
  vsetvli t0, x0, e32, m2, ta, ma
  la a0, src_c2
  li a2, 12
  vmtl_v V4, A0, A2

  # Check register v4
  vsetvli t0, x0, e32, m1, ta, ma
  la a1, dst_buf
  vse32.v v4, (a1)
  la a2, exp_c2_v4
  check_words a1, a2, 16

  # Check register v5
  la a1, dst_buf
  vse32.v v5, (a1)
  la a2, exp_c2_v5
  check_words a1, a2, 16

  # -------------------------------------------------------------------------
  # Test 3a: vmttl.v (transposing) with default LD (rs2=x0)
  # Transposes 4x4 tile into v4 using natural LD = elems_per_reg / lambda = 4.
  # -------------------------------------------------------------------------
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c3a
  vmttl_v V4, A0, X0
  la a1, dst_buf
  vse32.v v4, (a1)
  la a2, exp_c3a
  check_words a1, a2, 16

  # -------------------------------------------------------------------------
  # Test 3b: vmttl.v (transposing) with explicit LD=7
  # -------------------------------------------------------------------------
  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c3b
  li a2, 7
  vmttl_v V4, A0, A2
  la a1, dst_buf
  vse32.v v4, (a1)
  la a2, exp_c3b
  check_words a1, a2, 16

  # -------------------------------------------------------------------------
  # Test 4a: vmts.v store with LD=6
  # Verifies stored tile data and that bytes outside the tile are untouched.
  # -------------------------------------------------------------------------
  # Initialize buf_c4 with 0xAAAAAAAA (40 words). The sentinel is kept in s4
  # because check_words clobbers t0-t4.
  la a0, buf_c4
  li t0, 40
  lw s4, sentinel_aa
init_buf4a:
  sw s4, 0(a0)
  addi a0, a0, 4
  addi t0, t0, -1
  bnez t0, init_buf4a

  vsetvli t0, x0, e32, m1, ta, ma
  la a0, src_c4
  vle32.v v4, (a0)
  la a0, buf_c4 + 16      # start tile at word offset 4 (bytes 16)
  li a2, 6                # LD = 6 elements
  vmts_v V4, A0, A2

  # Verify buf_c4: words 0..3 must be untouched sentinel 0xAAAAAAAA
  la a0, buf_c4
  lw s4, sentinel_aa
  lw t0, 0(a0)
  bne t0, s4, fail
  lw t0, 4(a0)
  bne t0, s4, fail
  lw t0, 8(a0)
  bne t0, s4, fail
  lw t0, 12(a0)
  bne t0, s4, fail

  # Line 0: words 4..7 must equal 500..503
  la a1, buf_c4 + 16
  la a2, src_c4
  check_words a1, a2, 4

  # Gap after line 0: words 8..9 must be untouched
  la a0, buf_c4 + 32
  lw t0, 0(a0)
  bne t0, s4, fail
  lw t0, 4(a0)
  bne t0, s4, fail

  # Line 1: words 10..13 must equal 504..507
  la a1, buf_c4 + 40
  la a2, src_c4 + 16
  check_words a1, a2, 4

  # Gap after line 1: words 14..15 must be untouched
  la a0, buf_c4 + 56
  lw t0, 0(a0)
  bne t0, s4, fail
  lw t0, 4(a0)
  bne t0, s4, fail

  # Line 2: words 16..19 must equal 508..511
  la a1, buf_c4 + 64
  la a2, src_c4 + 32
  check_words a1, a2, 4

  # Gap after line 2: words 20..21 must be untouched
  la a0, buf_c4 + 80
  lw t0, 0(a0)
  bne t0, s4, fail
  lw t0, 4(a0)
  bne t0, s4, fail

  # Line 3: words 22..25 must equal 512..515
  la a1, buf_c4 + 88
  la a2, src_c4 + 48
  check_words a1, a2, 4

  # Tail words 26..39 must be untouched
  la a0, buf_c4 + 104
  li t1, 14
check_buf4a_tail:
  lw t0, 0(a0)
  bne t0, s4, fail
  addi a0, a0, 4
  addi t1, t1, -1
  bnez t1, check_buf4a_tail

  # -------------------------------------------------------------------------
  # Test 4b: vmtts.v round trip (transposing store after transposing load)
  # -------------------------------------------------------------------------
  la a0, buf_c4b
  li t0, 24
  lw s4, sentinel_55
init_buf4b:
  sw s4, 0(a0)
  addi a0, a0, 4
  addi t0, t0, -1
  bnez t0, init_buf4b

  # Load transposed with vmttl.v
  la a0, src_c4
  vmttl_v V4, A0, X0
  # Store inverse-transposed with vmtts.v into buf_c4b + 16 (offset 4 words)
  la a0, buf_c4b + 16
  vmtts_v V4, A0, X0

  # Words 0..3 must be untouched sentinel
  la a0, buf_c4b
  lw s4, sentinel_55
  lw t0, 0(a0)
  bne t0, s4, fail
  lw t0, 4(a0)
  bne t0, s4, fail
  lw t0, 8(a0)
  bne t0, s4, fail
  lw t0, 12(a0)
  bne t0, s4, fail

  # Words 4..19 must match original src_c4 verbatim
  la a1, buf_c4b + 16
  la a2, src_c4
  check_words a1, a2, 16

  # Words 20..23 must be untouched sentinel
  la a0, buf_c4b + 80
  li t1, 4
check_buf4b_tail:
  lw t0, 0(a0)
  bne t0, s4, fail
  addi a0, a0, 4
  addi t1, t1, -1
  bnez t1, check_buf4b_tail

  # -------------------------------------------------------------------------
  # Test 5: Immediate lambda overriding vtype.lambda
  # vtype.lambda is 4 (enc 011); immediate L2 requests lambda=2 (enc 010).
  # With LD=3, lambda=2 gives mem_off(i) = (i/2)*3 + i%2, which differs from
  # lambda=4 ((i/4)*3 + i%4). Also verify vtype is NOT modified.
  # -------------------------------------------------------------------------
  vsetvli t0, x0, e32, m1, ta, ma
  csrr s5, vtype
  la a0, src_c5
  li a2, 3
  vmtl_v V4, A0, A2, L_2
  csrr t1, vtype
  bne t1, s5, fail
  la a1, dst_buf
  vse32.v v4, (a1)
  la a2, exp_c5
  check_words a1, a2, 16

  # -------------------------------------------------------------------------
  # Test 6: Masked load (v0.t) and VL < VLMAX
  # Tail and inactive elements remain undisturbed.
  # -------------------------------------------------------------------------
  # Initialize v4 elements with sentinel 0xDEADBEEF
  vsetvli t0, x0, e32, m1, ta, ma
  lw t1, sentinel_deadbeef
  vmv.v.x v4, t1

  # Set mask v0 = 0x55 (elements 0, 2, 4, 6 active; 1, 3, 5, 7 inactive)
  li t2, 0x55
  vmv.s.x v0, t2

  # Set VL = 8 (linesize = 4, so 8 is a multiple)
  li t3, 8
  vsetvli t0, t3, e32, m1, ta, ma

  la a0, src_c6
  vmtl_v V4, A0, X0, L_NONE, 0

  # Read entire v4 register (16 elements)
  vsetvli t0, x0, e32, m1, ta, ma
  la a1, dst_buf
  vse32.v v4, (a1)
  la a2, exp_c6
  check_words a1, a2, 16

  # -------------------------------------------------------------------------
  # Test 7: Illegal instruction cases (must trap with mcause = 2)
  # -------------------------------------------------------------------------
  # 7a: VL not a multiple of lambda * LMUL (linesize=4, set VL=6)
  li t3, 6
  vsetvli t0, t3, e32, m1, ta, ma
  li s3, 0
  la s1, fault_7a
  la s2, resume_7a
fault_7a:
  vmtl_v V4, A0, X0
  j fail
resume_7a:
  beqz s3, fail

  # 7b: unsupported immediate lambda (L64 at SEW=32)
  vsetvli t0, x0, e32, m1, ta, ma
  li s3, 0
  la s1, fault_7b
  la s2, resume_7b
fault_7b:
  vmtl_v V4, A0, X0, L_64
  j fail
resume_7b:
  beqz s3, fail

  # 7c: fractional LMUL (mf2)
  vsetvli t0, x0, e32, mf2, ta, ma
  li s3, 0
  la s1, fault_7c
  la s2, resume_7c
fault_7c:
  vmtl_v V4, A0, X0
  j fail
resume_7c:
  beqz s3, fail

  # 7d: masked load with vd = v0
  vsetvli t0, x0, e32, m1, ta, ma
  li s3, 0
  la s1, fault_7d
  la s2, resume_7d
fault_7d:
  vmtl_v V0, A0, X0, L_NONE, 0
  j fail
resume_7d:
  beqz s3, fail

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
sentinel_aa:
  .word 0xAAAAAAAA

.balign 4
sentinel_55:
  .word 0x55555555

.balign 4
sentinel_deadbeef:
  .word 0xDEADBEEF

.balign 4
src_c1:
  .word 100, 101, 102, 103, 104, 105, 106, 107
  .word 108, 109, 110, 111, 112, 113, 114, 115

.balign 4
src_c2:
  .word 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211
  .word 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223
  .word 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235
  .word 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247

.balign 4
exp_c2_v4:
  .word 200, 201, 202, 203, 212, 213, 214, 215
  .word 224, 225, 226, 227, 236, 237, 238, 239

.balign 4
exp_c2_v5:
  .word 204, 205, 206, 207, 216, 217, 218, 219
  .word 228, 229, 230, 231, 240, 241, 242, 243

.balign 4
src_c3a:
  .word 300, 301, 302, 303, 304, 305, 306, 307
  .word 308, 309, 310, 311, 312, 313, 314, 315

.balign 4
exp_c3a:
  .word 300, 304, 308, 312, 301, 305, 309, 313
  .word 302, 306, 310, 314, 303, 307, 311, 315

.balign 4
src_c3b:
  .word 400, 401, 402, 403, 404, 405, 406, 407
  .word 408, 409, 410, 411, 412, 413, 414, 415
  .word 416, 417, 418, 419, 420, 421, 422, 423
  .word 424, 425, 426, 427, 428, 429, 430, 431

.balign 4
exp_c3b:
  .word 400, 407, 414, 421, 401, 408, 415, 422
  .word 402, 409, 416, 423, 403, 410, 417, 424

.balign 4
src_c4:
  .word 500, 501, 502, 503, 504, 505, 506, 507
  .word 508, 509, 510, 511, 512, 513, 514, 515

.balign 4
src_c5:
  .word 550, 551, 552, 553, 554, 555, 556, 557
  .word 558, 559, 560, 561, 562, 563, 564, 565
  .word 566, 567, 568, 569, 570, 571, 572, 573

.balign 4
exp_c5:
  .word 550, 551, 553, 554, 556, 557, 559, 560
  .word 562, 563, 565, 566, 568, 569, 571, 572

.balign 4
src_c6:
  .word 600, 601, 602, 603, 604, 605, 606, 607
  .word 608, 609, 610, 611, 612, 613, 614, 615

.balign 4
exp_c6:
  .word 600, 0xDEADBEEF, 602, 0xDEADBEEF, 604, 0xDEADBEEF, 606, 0xDEADBEEF
  .word 0xDEADBEEF, 0xDEADBEEF, 0xDEADBEEF, 0xDEADBEEF, 0xDEADBEEF, 0xDEADBEEF, 0xDEADBEEF, 0xDEADBEEF

.section .bss
.balign 64
dst_buf:
  .space 256

.balign 64
buf_c4:
  .space 256

.balign 64
buf_c4b:
  .space 256
