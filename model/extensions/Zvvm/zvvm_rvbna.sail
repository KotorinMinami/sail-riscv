// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// RISC-V Bulk Normalization Algorithm (RVBNA) for IME floating-point GEMM (psm=1).
//
// Source: riscv-isa-manual `src/unpriv/rvbna.adoc` @ commit e03ff979 (2026-06-08),
// `BulkNormalizedDotProduct`.
//
// IME parameter binding (for a full or MX-shortened group of g_len sub-dot-products):
//   n       = g_len * W
//   p_l,e_l = fp_sig_bits(fmt_A) + 1, fp_exp_bits(fmt_A)
//   p_r,e_r = fp_sig_bits(fmt_B) + 1, fp_exp_bits(fmt_B)
//   q, f    = fp_sig_bits(fmt_C) + 1, fp_exp_bits(fmt_C)
//   o = g   = ceil(log2(n))  (0 when n = 1)
//
// Note: This file is the model's psm=1 disclosure (`fp_disclosed_reduce_group` +
// RVBNA terminal round-to-odd).

// SPEC GAP (IME 5881091): G8 Interface -- the spec's `fp_disclosed_reduce_group`
// receives only normalized exact `fp_internal` products, from which a subnormal
// operand's RVBNA reference exponent (1) cannot be recovered.
// Behavior chosen: `rvbna_reduce_group` receives the ordered list of raw operand
// pairs `(a_raw, b_raw)` (in increasing logical K order) together with `fmt_A`,
// `fmt_B`, `fmt_C`, and `n = g_len * W`.
// Industry basis: RVBNA spec "Reference Exponent" section defines product reference
// exponents directly from operands' biased exponent fields (subnormal -> 1, zero -> 0).

private function rvbna_ceil_log2(n : int) -> int =
  if n <= 1 then 0 else int_bit_length(n - 1)

private function rvbna_reverse_pairs_acc(
  xs : list((int, int)),
  acc : list((int, int))
) -> list((int, int)) =
  match xs {
    [||]      => acc,
    x :: rest => rvbna_reverse_pairs_acc(rest, x :: acc)
  }

function rvbna_reverse_pairs(xs : list((int, int))) -> list((int, int)) =
  rvbna_reverse_pairs_acc(xs, [||])

private function rvbna_reverse_terms_acc(
  xs : list((bool, int, int)),
  acc : list((bool, int, int))
) -> list((bool, int, int)) =
  match xs {
    [||]      => acc,
    x :: rest => rvbna_reverse_terms_acc(rest, x :: acc)
  }

// SPEC GAP (IME 5881091): G9 OFP operands -- RVBNA pseudocode assumes IEEE 754 binary
// encoding (while noting it generalizes to other encodings such as OCP OFP8).
// Behavior chosen: Reference exponent = biased exponent field (1 if exp field == 0,
// 0 if product is zero); significand = mantissa with implicit bit unless exp field == 0.
// Special values match `decode_fp`: E4M3 has no Inf and only S.1111.111 is NaN (quiet;
// exp=15 with mant<7 is normal with reference exponent 15); E5M2 is IEEE-like (NaN with
// mantissa MSB 0 is signaling); E2M1 has no NaN/Inf.
// Industry basis: RVBNA spec (notes on OFP generalization) and OCP OFP8 / OFP4 specs.
//
// Returns (sign, ref_exp, sig, is_zero, is_inf, is_nan, is_snan).
private function rvbna_decode_operand(
  raw : int,
  fmt : fp_format
) -> (bool, int, int, bool, bool, bool, bool) = {
  let ebits = fp_exp_bits(fmt);
  let sbits = fp_sig_bits(fmt);

  let sign_bit = ime_div(raw, ime_pow2(ebits + sbits));
  let exp_bits = ime_mod(ime_div(raw, ime_pow2(sbits)), ime_pow2(ebits));
  let mant_bits = ime_mod(raw, ime_pow2(sbits));

  let sign = (sign_bit != 0);
  let is_sub = (exp_bits == 0);
  let is_zero = is_sub & (mant_bits == 0);

  let (is_inf, is_nan, is_snan) : (bool, bool, bool) = match fmt {
    FP_E4M3 => (false, (exp_bits == 15 & mant_bits == 7), false),
    FP_E2M1 => (false, false, false),
    _ => {
      let mask_exp = ime_pow2(ebits) - 1;
      let inf = (exp_bits == mask_exp) & (mant_bits == 0);
      let nan = (exp_bits == mask_exp) & (mant_bits != 0);
      let snan = nan & (ime_div(mant_bits, ime_pow2(sbits - 1)) == 0);
      (inf, nan, snan)
    }
  };

  let sig : int = (if is_sub then 0 else ime_pow2(sbits)) + mant_bits;
  let ref_exp : int = if is_sub then 1 else exp_bits;

  (sign, ref_exp, sig, is_zero, is_inf, is_nan, is_snan)
}

// Pass 1 of BulkNormalizedDotProduct: special-case detection, product
// significands, product reference exponents, and maxExp, scanning in
// increasing logical K order.
private function rvbna_scan_products(
  pairs : list((int, int)),
  fmt_A : fp_format,
  fmt_B : fp_format,
  max_exp : int,
  nan_result : bool,
  inf_result : bool,
  invalid_flag : bool,
  inf_sign : bool,
  terms_rev : list((bool, int, int))
) -> (int, bool, bool, bool, bool, list((bool, int, int))) =
  match pairs {
    [||] => (max_exp, nan_result, inf_result, invalid_flag, inf_sign, terms_rev),
    (a_raw, b_raw) :: rest => {
      let (a_sign, a_ref_exp, a_sig, a_zero, a_inf, a_nan, a_snan) = rvbna_decode_operand(a_raw, fmt_A);
      let (b_sign, b_ref_exp, b_sig, b_zero, b_inf, b_nan, b_snan) = rvbna_decode_operand(b_raw, fmt_B);

      let prod_sign : bool = (a_sign != b_sign);
      let prod_is_zero : bool = a_zero | b_zero;

      let invalid_prod : bool = (a_inf & b_zero) | (b_inf & a_zero);
      let inf_prod_lhs : bool = a_inf & not(b_nan) & not(b_zero);
      let inf_prod_rhs : bool = b_inf & not(a_nan) & not(a_zero);
      let inf_prod : bool = inf_prod_lhs | inf_prod_rhs;
      let invalid_sum : bool = inf_result & inf_prod & (inf_sign != prod_sign);

      let next_inf_result : bool = inf_result | inf_prod;
      let next_invalid_flag : bool = invalid_flag | invalid_prod | invalid_sum | a_snan | b_snan;
      let next_inf_sign : bool = if inf_prod then prod_sign else inf_sign;
      let next_nan_result : bool = nan_result | a_nan | b_nan | invalid_prod | invalid_sum;

      let prod_sig : int = a_sig * b_sig;
      let prod_ref_exp : int = if prod_is_zero then 0 else a_ref_exp + b_ref_exp;
      let next_max_exp : int = if prod_ref_exp > max_exp then prod_ref_exp else max_exp;

      rvbna_scan_products(
        rest, fmt_A, fmt_B,
        next_max_exp, next_nan_result, next_inf_result, next_invalid_flag, next_inf_sign,
        (prod_sign, prod_sig, prod_ref_exp) :: terms_rev
      )
    }
  }

// Passes 2 & 3 of BulkNormalizedDotProduct: align each product onto the
// common maxExp grid with RTO jamming, then accumulate signed magnitudes.
// Note on rvbna.adoc `padRight = q + 1 + g - (p_l + p_r)`: for symmetric W=1
// formats (e.g. FP16/FP32/FP64, E4M3*E4M3->E5M2 with G=1), `padRight < 0`.
// Using `net_shift = alignShift - padRight` handles both `net_shift <= 0`
// (left shift, no discarded bits) and `net_shift > 0` (right shift with RTO jam)
// uniformly without negative shifts.
private function rvbna_align_and_sum(
  terms : list((bool, int, int)),
  max_exp : int,
  pad_right : int,
  prod_sig_bits : int,
  acc : int
) -> int =
  match terms {
    [||] => acc,
    (prod_sign, prod_sig, prod_ref_exp) :: rest => {
      let align_shift : int = max_exp - prod_ref_exp;
      let net_shift : int = align_shift - pad_right;
      let aligned : int =
        if net_shift <= 0 then {
          prod_sig * ime_pow2(0 - net_shift)
        } else if net_shift >= prod_sig_bits then {
          if prod_sig != 0 then 1 else 0
        } else {
          let pow_shift = ime_pow2(net_shift);
          let shifted = ime_div(prod_sig, pow_shift);
          let jam = (ime_mod(prod_sig, pow_shift) != 0);
          if jam & (ime_mod(shifted, 2) == 0) then shifted + 1 else shifted
        };
      let next_acc : int = if prod_sign then acc - aligned else acc + aligned;
      rvbna_align_and_sum(rest, max_exp, pad_right, prod_sig_bits, next_acc)
    }
  }

// Disclosed psm=1 group reduction (RVBNA).
// Returns (internal_partial_sum, nv_flags).
// Note: when accumulator == 0, returns +0 (FP_Zero(false)).
function rvbna_reduce_group(
  pairs : list((int, int)),
  fmt_A : fp_format,
  fmt_B : fp_format,
  fmt_C : fp_format,
  n : int
) -> (fp_internal, bits(5)) = {
  let e_l = fp_exp_bits(fmt_A);
  let p_l = fp_sig_bits(fmt_A) + 1;
  let e_r = fp_exp_bits(fmt_B);
  let p_r = fp_sig_bits(fmt_B) + 1;
  let q   = fp_sig_bits(fmt_C) + 1;
  let g   = rvbna_ceil_log2(n);

  let lhs_bias     = ime_pow2(e_l - 1) - 1;
  let rhs_bias     = ime_pow2(e_r - 1) - 1;
  let prod_op_bias = lhs_bias + rhs_bias;

  let (max_exp, nan_result, inf_result, invalid_flag, inf_sign, terms_rev) =
    rvbna_scan_products(pairs, fmt_A, fmt_B, 0, false, false, false, false, [||]);

  // Early exit for special cases
  if nan_result then {
    let flags : bits(5) = if invalid_flag then nvFlag() else zeros();
    return (FP_NaN(), flags)
  } else if inf_result then {
    return (FP_Infinity(inf_sign), zeros())
  };

  let pad_right = q + 1 + g - (p_l + p_r);
  let terms = rvbna_reverse_terms_acc(terms_rev, [||]);
  let accumulator = rvbna_align_and_sum(terms, max_exp, pad_right, p_l + p_r, 0);

  if accumulator == 0 then {
    (FP_Zero(false), zeros())
  } else {
    let acc_sign : bool = accumulator < 0;
    let acc_abs  : int  = if acc_sign then 0 - accumulator else accumulator;
    // Each unit of `accumulator` has weight 2^(max_exp - prod_op_bias - (q - 1 + g)).
    let exp_lsb  : int  = max_exp - prod_op_bias - (q - 1 + g);
    (FP_Finite(acc_sign, acc_abs, exp_lsb), zeros())
  }
}

// SPEC GAP (IME 5881091): G10 Terminal rounding -- RVBNA includes a terminal
// round-to-odd (RTO) step, whereas IME separates reduction (`psm`) from terminal
// rounding (`rnd`).
// Behavior chosen: RVBNA's terminal RTO is used iff `psm=1` and `rnd=Round_to_odd`
// (applied after exact E8M0 scale adjustment for MX). With `rnd=Frm` or `Exact`,
// `rvbna_reduce_group` returns the exact accumulator value (+0 when zero) and the
// standard `frm`/`xct` paths round it with normal flags.
// Under RVBNA terminal RTO (`rvbna_round_to_odd`): zero returns +0; overflow returns
// +-Inf and raises OF; small results denormalize then RTO; only NV and OF can be
// raised by reduction + terminal RTO (no NX, no UF).
// Industry basis: IME spec psm=1 RVBNA NOTE and RVBNA spec Rounding/Exceptions sections.
//
// SPEC GAP (IME 5881091): G11 OFP8 C with psm=1 and rnd=Round_to_odd -- RVBNA
// overflow returns +-Inf, which E4M3 cannot encode.
// Behavior chosen: E5M2 overflow returns +-Inf with OF raised; E4M3 overflow
// (res_exp > 15 or res_exp == 15 with rounded_sig > 14) follows `ofp8_overflow`
// (`Saturate` -> +-448, `Non_saturate` -> canonical NaN 0x7F) with OF raised.
// Industry basis: OCP OFP8 v1.0 conversion semantics paired with RVBNA OF signaling.
//
// Note on rvbna.adoc terminal RTO pseudocode:
// 1. In `rvbna.adoc` line 211, `jamMask = rawJamMask >> (g + o + 1 - lzc)` masks
//    only the shifted-in zero bits of `(accAbs << lzc)`; we instead check all
//    discarded bits below the top `q` bits of `accAbs` (matching RVBNA prose).
// 2. In `rvbna.adoc` lines 233-234, `accAbs >> (q - 1 + resExp)` shifts in the
//    wrong direction; we right-shift `accAbs` by `bit_len - (q - 1 + res_exp)`
//    (or left-shift when negative after cancellation) to align to the subnormal
//    LSB `2^(1 - res_bias - sbits)`, then apply RTO.
function rvbna_round_to_odd(x : fp_internal, fmt_C : fp_format) -> (int, bits(5)) = {
  let f = fp_exp_bits(fmt_C);
  let sbits = fp_sig_bits(fmt_C);
  let q = sbits + 1;
  let res_bias = ime_pow2(f - 1) - 1;
  let overflow_exp = ime_pow2(f) - 1;

  match x {
    FP_NaN() => (fp_canonical_nan(fmt_C), zeros()),
    FP_Infinity(sign) => {
      let bits_val : int = match fmt_C {
        FP_E4M3 => match ime_ofp8_overflow() {
          Saturate     => fp_encode(sign, 15, 6, FP_E4M3),
          Non_saturate => fp_canonical_nan(FP_E4M3)
        },
        _ => fp_encode(sign, overflow_exp, 0, fmt_C)
      };
      (bits_val, zeros())
    },
    FP_Zero(_) => (fp_encode(false, 0, 0, fmt_C), zeros()),
    FP_Finite(acc_sign, acc_abs, exp_lsb) => {
      let bit_len : int = int_bit_length(acc_abs);
      let res_exp : int = exp_lsb + bit_len - 1 + res_bias;

      if res_exp >= 1 then {
        let drop : int = bit_len - q;
        let rounded_sig : int =
          if drop <= 0 then {
            acc_abs * ime_pow2(0 - drop)
          } else {
            let pow_drop = ime_pow2(drop);
            let unrounded_sig = ime_div(acc_abs, pow_drop);
            let jam_sig = (ime_mod(acc_abs, pow_drop) != 0);
            if jam_sig & (ime_mod(unrounded_sig, 2) == 0) then unrounded_sig + 1 else unrounded_sig
          };

        let is_ovf : bool =
          if fmt_C == FP_E4M3 then {
            res_exp > 15 | (res_exp == 15 & rounded_sig > ime_pow2(sbits) + 6)
          } else {
            res_exp >= overflow_exp
          };

        if is_ovf then {
          let bits_val : int = match fmt_C {
            FP_E4M3 => match ime_ofp8_overflow() {
              Saturate     => fp_encode(acc_sign, 15, 6, FP_E4M3),
              Non_saturate => fp_canonical_nan(FP_E4M3)
            },
            _ => fp_encode(acc_sign, overflow_exp, 0, fmt_C)
          };
          (bits_val, ofFlag())
        } else {
          let rounded_mant = rounded_sig - ime_pow2(sbits);
          (fp_encode(acc_sign, res_exp, rounded_mant, fmt_C), zeros())
        }
      } else if res_exp <= 0 - (q - 1) then {
        (fp_encode(acc_sign, 0, 1, fmt_C), zeros())
      } else {
        let drop : int = bit_len - (q - 1 + res_exp);
        let denorm_sig : int =
          if drop <= 0 then {
            acc_abs * ime_pow2(0 - drop)
          } else {
            let pow_drop = ime_pow2(drop);
            let shifted = ime_div(acc_abs, pow_drop);
            let force_lsb = (ime_mod(acc_abs, pow_drop) != 0);
            if force_lsb & (ime_mod(shifted, 2) == 0) then shifted + 1 else shifted
          };
        (fp_encode(acc_sign, 0, denorm_sig, fmt_C), zeros())
      }
    }
  }
}
