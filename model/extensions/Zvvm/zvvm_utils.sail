// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Integrated Matrix Extension (Zvvm family): helpers shared by the tile
// load/store and matrix multiply-accumulate instructions.

// Division and remainder rounding towards zero, for divisors that the type
// checker cannot prove to be nonzero. A zero divisor gives zero.
function ime_div(n : int, d : int) -> int =
  if d == 0 then 0 else quot_round_zero(n, d)

function ime_mod(n : int, d : int) -> int =
  if d == 0 then 0 else rem_round_zero(n, d)

// 2 ^ n for exponents the type checker cannot prove to be nonnegative. A
// negative exponent gives zero.
function ime_pow2(n : int) -> int =
  if n < 0 then 0 else 2 ^ n

// Zvvm instructions only support integer LMUL (1, 2, 4 or 8).
function decode_ime_lmul_pow() -> option(range(0, 3)) = {
  let LMUL_pow = get_lmul_pow();
  if LMUL_pow < 0 then None() else Some(LMUL_pow)
}

// The effective lambda (as lambda_pow) of a tile load/store. A nonzero
// instruction lambda field must name a supported lambda exactly (it is not
// clamped like vtype.lambda); a zero field selects vtype.lambda.
function decode_tile_lambda_pow(lambda_imm : bits(3), SEW_pow : int) -> option(range(0, 6)) = {
  let enc_bits : bits(3) = if lambda_imm != 0b000 then lambda_imm else vtype[lambda];
  let enc = unsigned(enc_bits);
  if enc == 0 then None()
  else if ime_lambda_supported(SEW_pow, enc - 1) then Some(enc - 1)
  else None()
}

// Map the sequential tile element index i to the element index within the
// register group. A tile line (lambda * LMUL elements) is split into chunks
// of lambda elements, one chunk per register of the group.
function tile_reg_idx(i : int, LMUL : int, lambda : int, elems_per_reg : int) -> int = {
  let linesize = lambda * LMUL;
  let line = ime_div(i, linesize);
  let elem_in_line = ime_mod(i, linesize);
  ime_div(elem_in_line, lambda) * elems_per_reg + line * lambda + ime_mod(elem_in_line, lambda)
}

// Return true when two architectural vector-register groups share at least
// one register. Each group denotes the half-open range [base, base + regs).
// Matches spec helper ime_reg_groups_overlap (spec 4705-4711).
function ime_reg_groups_overlap(base_a : vregidx, regs_a : int,
                                base_b : vregidx, regs_b : int) -> bool = {
  let a0 : int = unsigned(vregidx_bits(base_a));
  let b0 : int = unsigned(vregidx_bits(base_b));

  not (a0 + regs_a <= b0 | b0 + regs_b <= a0)
}

// Check register-group alignment, bounds, and destination/source overlap for
// a multiply-accumulate (spec 4718-4730).
// Destination group (vd, EMUL_C registers) shall not overlap either input group
// (vs1 or vs2, LMUL registers each). vs1 and vs2 may overlap each other.
function check_gemm_reg_groups(
  vs1 : vregidx, vs2 : vregidx, vd : vregidx,
  LMUL_pow : int, LMUL : int,
  EMUL_C_pow : int, EMUL_C : int
) -> bool = {
  if not(valid_reg_group(vs1, LMUL_pow)) |
     not(valid_reg_group(vs2, LMUL_pow)) |
     not(valid_reg_group(vd, EMUL_C_pow))
  then false
  else if ime_reg_groups_overlap(vd, EMUL_C, vs1, LMUL) |
          ime_reg_groups_overlap(vd, EMUL_C, vs2, LMUL)
  then false
  else true
}

// Element access for the matrix multiply-accumulate instructions. Unlike
// read_single_element/write_single_element these support 4-bit elements and
// register groups of up to 16 registers (EMUL_C = 16). EEW must divide VLEN.

// The low EEW bits set.
private function ime_elem_mask(EEW : int) -> vlenbits = ones() >> (vlen - EEW)

// Element idx of a register viewed as EEW-bit elements, as an integer.
function ime_elem_from_reg(reg : vlenbits, EEW : int, idx : int, is_signed : bool) -> int = {
  let mask = ime_elem_mask(EEW);
  let value = unsigned((reg >> (idx * EEW)) & mask);
  let size = unsigned(mask) + 1;
  if is_signed & 2 * value >= size then value - size else value
}

// Replace element idx of a register viewed as EEW-bit elements with value
// modulo 2 ^ EEW.
function ime_elem_into_reg(reg : vlenbits, EEW : int, idx : int, value : int) -> vlenbits = {
  let mask = ime_elem_mask(EEW);
  let offset = idx * EEW;
  let data : vlenbits = to_bits_unsafe(value) & mask;
  (reg & ~(mask << offset)) | (data << offset)
}

function ime_read_group_elem(base : vregidx, EEW : int, flat_idx : int, is_signed : bool) -> int = {
  let elems_per_reg = ime_div(vlen, EEW);
  let vr = vregidx_offset(base, to_bits_unsafe(ime_div(flat_idx, elems_per_reg)));
  ime_elem_from_reg(V(vr), EEW, ime_mod(flat_idx, elems_per_reg), is_signed)
}

function ime_write_group_elem(base : vregidx, EEW : int, flat_idx : int, value : int) -> unit = {
  let elems_per_reg = ime_div(vlen, EEW);
  let vr = vregidx_offset(base, to_bits_unsafe(ime_div(flat_idx, elems_per_reg)));
  V(vr) = ime_elem_into_reg(V(vr), EEW, ime_mod(flat_idx, elems_per_reg), value)
}

// Check microscaling legality constraints (spec 5138-5148 and instruction exception lists):
// - SEW * lambda >= 16
// - bs=1 implies W * LMUL <= SEW
// - destination group vd and source groups vs1, vs2 must not overlap v0.
function check_mx_legality(
  SEW : int,
  lambda : int,
  W : int,
  LMUL : int,
  vd : vregidx,
  EMUL_C : int,
  vs1 : vregidx,
  vs2 : vregidx
) -> bool = {
  if SEW * lambda < 16 then false
  else if vtype[bs] == 0b1 & (W * LMUL > SEW) then false
  else if ime_reg_groups_overlap(vd, EMUL_C, zvreg, 1) |
          ime_reg_groups_overlap(vs1, LMUL, zvreg, 1) |
          ime_reg_groups_overlap(vs2, LMUL, zvreg, 1)
  then false
  else true
}

// Read paired E8M0 scale factors from v0 for element (i, j) and block s.
// Layout: i*R+s low byte = scale_A, j*R+s high byte = scale_B, R = lambda * SEW / 16.
// Returns (scale_exp, is_nan). An encoding of 0xFF (255) indicates a NaN scale.
function ime_read_block_scales(v0_val : vlenbits, i : int, j : int, s : int, R : int) -> (int, bool) = {
  let pair_A = ime_elem_from_reg(v0_val, 16, i * R + s, false);
  let pair_B = ime_elem_from_reg(v0_val, 16, j * R + s, false);
  let scale_A = ime_mod(pair_A, 256);
  let scale_B = ime_div(pair_B, 256);
  if scale_A == 255 | scale_B == 255 then (0, true)
  else (scale_A + scale_B - 254, false)
}
