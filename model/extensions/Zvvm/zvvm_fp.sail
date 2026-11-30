// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Internal floating-point arithmetic and rounding for IME (Zvvm).

enum fp_format = {
  FP_FP16,
  FP_BF16,
  FP_FP32,
  FP_FP64,
  FP_E4M3,
  FP_E5M2,
  FP_E2M1
}

function fp_exp_bits(fmt : fp_format) -> int =
  match fmt {
    FP_FP16 => 5,
    FP_BF16 => 8,
    FP_FP32 => 8,
    FP_FP64 => 11,
    FP_E4M3 => 4,
    FP_E5M2 => 5,
    FP_E2M1 => 2
  }

function fp_sig_bits(fmt : fp_format) -> int =
  match fmt {
    FP_FP16 => 10,
    FP_BF16 => 7,
    FP_FP32 => 23,
    FP_FP64 => 52,
    FP_E4M3 => 3,
    FP_E5M2 => 2,
    FP_E2M1 => 1
  }

function fp_bias(fmt : fp_format) -> int =
  match fmt {
    FP_FP16 => 15,
    FP_BF16 => 127,
    FP_FP32 => 127,
    FP_FP64 => 1023,
    FP_E4M3 => 7,
    FP_E5M2 => 15,
    FP_E2M1 => 1
  }

// SPEC GAP (IME 5881091): Canonical default NaN encoding is not specified for OFP8.
// Behavior chosen: E4M3 -> 0x7F (its sole positive NaN encoding); E5M2 -> 0x7E (all-ones exponent, significand MSB set).
// Industry basis: RISC-V zf.adoc notes structural compatibility with IEEE 754, where canonical NaN has quiet bit set and rest zero.
function fp_canonical_nan(fmt : fp_format) -> int =
  match fmt {
    FP_FP16 => unsigned(0x7E00),
    FP_BF16 => unsigned(0x7FC0),
    FP_FP32 => unsigned(0x7FC0_0000),
    FP_FP64 => unsigned(0x7FF8_0000_0000_0000),
    FP_E4M3 => unsigned(0x7F),
    FP_E5M2 => unsigned(0x7E),
    FP_E2M1 => 0
  }

// Exact internal floating-point representation.
// Finite value: (-1)^sign * significand * 2^unbiased_exp, with significand >= 1.
union fp_internal = {
  FP_Zero     : bool,
  FP_Finite   : (bool, int, int),
  FP_Infinity : bool,
  FP_NaN      : unit
}

// Decode raw bits of an FP element into internal form.
// SPEC GAP (IME 5881091): OCP OFP8 does not distinguish quiet vs signaling NaN.
// Behavior chosen: E5M2 with significand MSB = 0 (S.11111.01) is treated as signaling (raises NV);
// E4M3 has only one NaN encoding S.1111.111 (0x7F / 0xFF) which is treated as quiet (no NV).
// E2M1 has no NaN (all encodings finite).
// Industry basis: IEEE 754 sNaN convention as used by RVBNA pseudocode in the RISC-V ISA manual.
// Returns (internal_value, is_snan).
function decode_fp(raw : int, fmt : fp_format) -> (fp_internal, bool) = {
  let ebits = fp_exp_bits(fmt);
  let sbits = fp_sig_bits(fmt);
  let bias  = fp_bias(fmt);
  let max_exp = (ime_pow2(ebits)) - 1;

  let sign_bit = ime_div(raw, ime_pow2(ebits + sbits));
  let exp_bits = ime_mod(ime_div(raw, ime_pow2(sbits)), ime_pow2(ebits));
  let frac_bits = ime_mod(raw, ime_pow2(sbits));
  let sign = (sign_bit != 0);

  match fmt {
    FP_E4M3 => {
      // E4M3: max_exp = 15. Only exp=15, frac=7 is NaN (quiet). No infinities.
      // exp=15 with frac in [0, 6] are normal numbers up to max normal (+/-448).
      if exp_bits == 15 & frac_bits == 7 then {
        (FP_NaN(), false)
      } else if exp_bits == 0 then {
        if frac_bits == 0 then (FP_Zero(sign), false)
        else (FP_Finite(sign, frac_bits, 1 - bias - sbits), false)
      } else {
        (FP_Finite(sign, (ime_pow2(sbits)) + frac_bits, exp_bits - bias - sbits), false)
      }
    },
    FP_E2M1 => {
      // E2M1: No infinities, no NaNs. All 16 encodings are finite (0, 0.5, 1, 1.5, 2, 3, 4, 6 and negatives).
      if exp_bits == 0 then {
        if frac_bits == 0 then (FP_Zero(sign), false)
        else (FP_Finite(sign, frac_bits, 1 - bias - sbits), false)
      } else {
        (FP_Finite(sign, (ime_pow2(sbits)) + frac_bits, exp_bits - bias - sbits), false)
      }
    },
    _ => {
      // IEEE-like formats: FP16, BF16, FP32, FP64, and E5M2
      if exp_bits == max_exp then {
        if frac_bits == 0 then (FP_Infinity(sign), false)
        else {
          // Signaling NaN if MSB of fraction payload is 0
          let is_snan = (ime_div(frac_bits, ime_pow2(sbits - 1)) == 0);
          (FP_NaN(), is_snan)
        }
      } else if exp_bits == 0 then {
        if frac_bits == 0 then (FP_Zero(sign), false)
        else {
          // Subnormal: (-1)^sign * frac_bits * 2^(1 - bias - sbits)
          (FP_Finite(sign, frac_bits, 1 - bias - sbits), false)
        }
      } else {
        // Normal: (-1)^sign * (2^sbits + frac_bits) * 2^(exp_bits - bias - sbits)
        (FP_Finite(sign, (ime_pow2(sbits)) + frac_bits, exp_bits - bias - sbits), false)
      }
    }
  }
}

function fp_is_zero(x : fp_internal) -> bool =
  match x { FP_Zero(_) => true, _ => false }

function fp_is_neg_zero(x : fp_internal) -> bool =
  match x { FP_Zero(sign) => sign, _ => false }

// Microscaling helper: apply combined E8M0 scale exponent to internal FP representation.
// Scales by 2^scale_exp exactly without rounding or fflags. Preserves zeros, infinities, and NaNs.
function fp_internal_scale(scale_exp : int, x : fp_internal) -> fp_internal =
  match x {
    FP_Zero(sign) => FP_Zero(sign),
    FP_Infinity(sign) => FP_Infinity(sign),
    FP_NaN() => FP_NaN(),
    FP_Finite(sign, significand, exp) => FP_Finite(sign, significand, exp + scale_exp)
  }

// SPEC GAP (IME 5881091): Sign of zero for fp_internal_from_int(0).
// Behavior chosen: +0 (an exact integer zero converts to +0); the subsequent IEEE addition then yields -0 only when acc is -0 or under RDN, per IEEE 754 addition rules.
// Industry basis: IEEE 754 convertFromInt(0) = +0, RISC-V fcvt.s.w of 0 = +0.
function fp_internal_from_int(n : int) -> fp_internal =
  if n == 0 then FP_Zero(false)
  else if n > 0 then FP_Finite(false, n, 0)
  else FP_Finite(true, 0 - n, 0)

// Exact internal product of two operands.
// Returns (product, nv_flag).
function fp_mul_exact(a : fp_internal, b : fp_internal) -> (fp_internal, bool) = {
  match (a, b) {
    (FP_NaN(), _) => (FP_NaN(), false),
    (_, FP_NaN()) => (FP_NaN(), false),
    (FP_Zero(_), FP_Infinity(_)) => (FP_NaN(), true),
    (FP_Infinity(_), FP_Zero(_)) => (FP_NaN(), true),
    (FP_Zero(s1), FP_Zero(s2)) => (FP_Zero(s1 != s2), false),
    (FP_Zero(s1), FP_Finite(s2, _, _)) => (FP_Zero(s1 != s2), false),
    (FP_Finite(s1, _, _), FP_Zero(s2)) => (FP_Zero(s1 != s2), false),
    (FP_Infinity(s1), FP_Infinity(s2)) => (FP_Infinity(s1 != s2), false),
    (FP_Infinity(s1), FP_Finite(s2, _, _)) => (FP_Infinity(s1 != s2), false),
    (FP_Finite(s1, _, _), FP_Infinity(s2)) => (FP_Infinity(s1 != s2), false),
    (FP_Finite(s1, m1, e1), FP_Finite(s2, m2, e2)) =>
      (FP_Finite(s1 != s2, m1 * m2, e1 + e2), false)
  }
}

// Exact internal addition of two values.
// consuming_rm_is_rdn: true if the consuming rounding mode is RDN (affects sign of exact zero sum).
// Returns (sum, nv_flag).
function fp_internal_add(a : fp_internal, b : fp_internal, consuming_rm_is_rdn : bool) -> (fp_internal, bool) = {
  match (a, b) {
    (FP_NaN(), _) => (FP_NaN(), false),
    (_, FP_NaN()) => (FP_NaN(), false),
    (FP_Infinity(s1), FP_Infinity(s2)) =>
      if s1 != s2 then (FP_NaN(), true)
      else (FP_Infinity(s1), false),
    (FP_Infinity(s1), _) => (FP_Infinity(s1), false),
    (_, FP_Infinity(s2)) => (FP_Infinity(s2), false),
    (FP_Zero(s1), FP_Zero(s2)) => {
      let z_sign : bool = if s1 & s2 then true
                   else if not(s1) & not(s2) then false
                   else consuming_rm_is_rdn;
      (FP_Zero(z_sign), false)
    },
    (FP_Zero(_), FP_Finite(s2, m2, e2)) => (FP_Finite(s2, m2, e2), false),
    (FP_Finite(s1, m1, e1), FP_Zero(_)) => (FP_Finite(s1, m1, e1), false),
    (FP_Finite(s1, m1, e1), FP_Finite(s2, m2, e2)) => {
      let (common_exp, ma, mb) : (int, int, int) =
        if e1 == e2 then (e1, m1, m2)
        else if e1 > e2 then {
          let shift = e1 - e2;
          (e2, m1 * (ime_pow2(shift)), m2)
        } else {
          let shift = e2 - e1;
          (e1, m1, m2 * (ime_pow2(shift)))
        };
      if s1 == s2 then {
        (FP_Finite(s1, ma + mb, common_exp), false)
      } else {
        if ma == mb then (FP_Zero(consuming_rm_is_rdn), false)
        else if ma > mb then (FP_Finite(s1, ma - mb, common_exp), false)
        else (FP_Finite(s2, mb - ma, common_exp), false)
      }
    }
  }
}

// Compute the bit length of a positive integer (number of bits needed to represent n).
// Uses bounded iteration over 64-bit blocks, up to 8192 bits. Exact sums of
// FP64 products span at most about 4400 bits (product exponents range from
// about -2150 to 1950 plus 106 significand bits and carries).
function int_bit_length(n : int) -> int = {
  if n <= 0 then 0
  else {
    var cur : int = n;
    var len : int = 0;
    foreach (step from 0 to 127) {
      if cur > 0 then {
        let cur_bits : bits(64) = to_bits_unsafe(64, cur);
        let clz : int = count_leading_zeros(cur_bits);
        let bits_in_block : int = 64 - clz;
        cur = ime_div(cur, ime_pow2(64));
        if cur > 0 then {
          len = len + 64;
        } else {
          len = len + bits_in_block;
        }
      }
    };
    len
  }
}

enum fp_rnd_mode = {
  RND_MODE_RNE,
  RND_MODE_RTZ,
  RND_MODE_RDN,
  RND_MODE_RUP,
  RND_MODE_RMM,
  RND_MODE_ODD
}

function map_rm_to_fp_rnd_mode(rm : rounding_mode) -> fp_rnd_mode =
  match rm {
    RM_RNE => RND_MODE_RNE,
    RM_RTZ => RND_MODE_RTZ,
    RM_RDN => RND_MODE_RDN,
    RM_RUP => RND_MODE_RUP,
    RM_RMM => RND_MODE_RMM,
    RM_DYN => RND_MODE_RNE
  }

// Round (-1)^sign * sig * 2^exp (sig >= 1) to an integer multiple of
// 2^lsb_exp. Returns the multiple (as a magnitude) and whether it is inexact.
private function round_significand(sign : bool, sig : int, exp : int, lsb_exp : int, rnd_mode : fp_rnd_mode) -> (int, bool) = {
  let d = exp - lsb_exp;
  if d >= 0 then (sig * ime_pow2(d), false)
  else {
    let shift = 0 - d;
    let q = ime_div(sig, ime_pow2(shift));
    let rem = ime_mod(sig, ime_pow2(shift));
    let half = ime_pow2(shift - 1);
    let inexact = rem != 0;
    let up : bool = match rnd_mode {
      RND_MODE_RTZ => false,
      RND_MODE_RDN => sign & inexact,
      RND_MODE_RUP => not(sign) & inexact,
      RND_MODE_RNE => rem > half | (rem == half & ime_mod(q, 2) == 1),
      RND_MODE_RMM => rem >= half,
      // Round to odd: truncate, then set the lsb if inexact.
      RND_MODE_ODD => inexact & ime_mod(q, 2) == 0,
    };
    (if up then q + 1 else q, inexact)
  }
}

function fp_encode(sign : bool, biased_exp : int, frac : int, fmt : fp_format) -> int = {
  let sign_bit : int = if sign then 1 else 0;
  sign_bit * ime_pow2(fp_exp_bits(fmt) + fp_sig_bits(fmt)) + biased_exp * ime_pow2(fp_sig_bits(fmt)) + frac
}

function ime_ofp8_overflow() -> Ofp8Overflow =
  config extensions.Zvvm.ofp8_overflow

// General IEEE 754 / RISC-V rounding of an internal value to target format.
// Tininess is detected after rounding (RISC-V convention): a nonzero result is
// tiny if, rounded with an unbounded exponent range, its magnitude is below
// 2^emin. Underflow is signaled only if the result is also inexact.
// Returns (encoding_as_int, exception_flags).
function fp_round_to_format(x : fp_internal, fmt : fp_format, rnd_mode : fp_rnd_mode) -> (int, bits(5)) = {
  let ebits = fp_exp_bits(fmt);
  let sbits = fp_sig_bits(fmt);
  let bias = fp_bias(fmt);
  let max_biased_exp = ime_pow2(ebits) - 2;
  let emin = 1 - bias;

  match x {
    FP_NaN() => (fp_canonical_nan(fmt), zeros()),
    // SPEC GAP (IME 5881091): Infinity reaching an E4M3 C output is not defined by the spec (E4M3 cannot encode Inf).
    // Behavior chosen: In Saturate mode, produces +/-448 (same as OCP saturating conversion).
    // In Non_saturate mode, produces canonical NaN (0x7F).
    // No additional exception flags beyond those already raised by the operation that produced the infinity.
    // E5M2 preserves +/-Inf in both modes (exact infinity is not an overflow).
    // Industry basis: OCP OFP8 v1.0 saturating conversion mode maps out-of-range / infinite values to +/-max normal.
    FP_Infinity(sign) => {
      match fmt {
        FP_E4M3 => {
          let bits_val : int = match ime_ofp8_overflow() {
            Saturate => fp_encode(sign, 15, 6, FP_E4M3),
            Non_saturate => fp_canonical_nan(FP_E4M3),
          };
          (bits_val, zeros())
        },
        _ => (fp_encode(sign, max_biased_exp + 1, 0, fmt), zeros())
      }
    },
    FP_Zero(sign) => (fp_encode(sign, 0, 0, fmt), zeros()),
    FP_Finite(sign, significand, exp) => {
      // Exponent of the leading bit.
      let E = exp + int_bit_length(significand) - 1;
      // Below emin the result is subnormal and has fewer significand bits.
      let target_exp = max(E, emin);
      let (q, inexact) = round_significand(sign, significand, exp, target_exp - sbits, rnd_mode);
      // Rounding up may carry into the next binade.
      let (q, target_exp) : (int, int) =
        if q == ime_pow2(sbits + 1) then (ime_pow2(sbits), target_exp + 1) else (q, target_exp);

      // SPEC GAP (IME 5881091): OFP8 C output overflow behavior is not defined by the spec.
      // Behavior chosen: Under "Saturate" mode (default), rounded finite results exceeding max normal
      // saturate to +/-max normal (E4M3 +/-448, E5M2 +/-57344). Under "Non_saturate", E5M2 follows IEEE 754
      // overflow (+/-Inf or +/-max normal depending on rounding mode), and E4M3 (having no Inf) produces
      // canonical NaN (0x7F) when directed rounding would have chosen Inf, or +/-448 when directed rounding
      // chooses max normal. In both modes, OF and NX exception flags are raised on overflow.
      // Industry basis: OCP OFP8 v1.0 specification defines saturating conversion mode; GEMM accelerators
      // (e.g. NVIDIA PTX cvt.rn.satfinite) default to saturating FP8 outputs.
      let is_overflow : bool =
        if fmt == FP_E4M3 then {
          (target_exp + bias > 15) | (target_exp + bias == 15 & q > (ime_pow2(sbits) + 6))
        } else {
          target_exp + bias > max_biased_exp
        };

      if is_overflow then {
        // Overflow: infinity or the largest finite value depending on the mode.
        let to_inf : bool = match rnd_mode {
          RND_MODE_RNE => true,
          RND_MODE_RMM => true,
          RND_MODE_RUP => not(sign),
          RND_MODE_RDN => sign,
          RND_MODE_RTZ => false,
          RND_MODE_ODD => false,
        };
        let bits_val : int = match fmt {
          FP_E4M3 => {
            let val_e4m3 : int = match ime_ofp8_overflow() {
              Saturate => fp_encode(sign, 15, 6, FP_E4M3),
              Non_saturate => if to_inf then fp_canonical_nan(FP_E4M3) else fp_encode(sign, 15, 6, FP_E4M3),
            };
            val_e4m3
          },
          FP_E5M2 => {
            let val_e5m2 : int = match ime_ofp8_overflow() {
              Saturate => fp_encode(sign, 30, 3, FP_E5M2),
              Non_saturate => if to_inf then fp_encode(sign, 31, 0, FP_E5M2) else fp_encode(sign, 30, 3, FP_E5M2),
            };
            val_e5m2
          },
          _ => {
            if to_inf then fp_encode(sign, max_biased_exp + 1, 0, fmt)
            else fp_encode(sign, max_biased_exp, ime_pow2(sbits) - 1, fmt)
          }
        };
        (bits_val, ofFlag() | nxFlag())
      } else {
        let tiny : bool =
          if E >= emin then false
          else if E < emin - 1 then true
          else {
            // E = emin - 1: tiny unless rounding with sbits + 1 significand
            // bits carries the value up to 2^emin.
            let (q_unbounded, _) = round_significand(sign, significand, exp, E - sbits, rnd_mode);
            q_unbounded < ime_pow2(sbits + 1)
          };
        let flags : bits(5) =
          if not(inexact) then zeros()
          else if tiny then ufFlag() | nxFlag()
          else nxFlag();
        let bits_val =
          if q < ime_pow2(sbits) then fp_encode(sign, 0, q, fmt) // zero or subnormal (target_exp = emin)
          else fp_encode(sign, target_exp + bias, q - ime_pow2(sbits), fmt);
        (bits_val, flags)
      }
    }
  }
}

// Read configuration parameters for IME floating-point grouping, mode, and rounding.
function ime_fp_group_size_exp() -> int =
  config extensions.Zvvm.fp_group_size_exp

function ime_fp_partial_sum_mode_str() -> string =
  config extensions.Zvvm.fp_partial_sum_mode

function ime_fp_partial_sum_rounding() -> FpPartialSumRounding =
  config extensions.Zvvm.fp_partial_sum_rounding

let ime_fp_gemm_overrides_list : list(FpGemmOverride) =
  config extensions.Zvvm.fp_gemm_overrides

function ime_parse_psm_mode(s : string) -> option(psm_mode) =
  if s == "Exact" then Some(PSM_EXACT)
  else if s == "Rvbna" then Some(PSM_RVBNA)
  else None()

private function find_fp_gemm_override(
  entries : list(FpGemmOverride),
  sew : int,
  w : int,
  lambda : int
) -> option(FpGemmOverride) =
  match entries {
    [||] => None(),
    e :: rest =>
      if e.sew == sew & e.w == w & e.lambda == lambda
      then Some(e)
      else find_fp_gemm_override(rest, sew, w, lambda)
  }

// Resolve disclosed (G, psm, rnd) for (SEW, W, lambda).
// The first matching entry in fp_gemm_overrides replaces the three global values.
function ime_resolve_fp_gemm_params(sew : int, w : int, lambda : int) -> (int, psm_mode, FpPartialSumRounding) =
  match find_fp_gemm_override(ime_fp_gemm_overrides_list, sew, w, lambda) {
    Some(e) => {
      let g_val : int = ime_pow2(e.group_size_exp);
      let psm_val : psm_mode = match ime_parse_psm_mode(e.partial_sum_mode) {
        Some(m) => m,
        None()  => PSM_EXACT
      };
      (g_val, psm_val, e.partial_sum_rounding)
    },
    None() => {
      let g_val : int = min(ime_pow2(ime_fp_group_size_exp()), lambda);
      let psm_val : psm_mode = match ime_parse_psm_mode(ime_fp_partial_sum_mode_str()) {
        Some(m) => m,
        None()  => PSM_EXACT
      };
      (g_val, psm_val, ime_fp_partial_sum_rounding())
    }
  }

