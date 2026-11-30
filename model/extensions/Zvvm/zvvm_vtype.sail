// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Integrated Matrix Extension (Zvvm family): vtype fields shared by all
// Zvvm extensions.

function clause currentlyEnabled(Ext_Zvvi4i8mm)   = hartSupports(Ext_Zvvi4i8mm)   & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi4i16mm)  = hartSupports(Ext_Zvvi4i16mm)  & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi4i32mm)  = hartSupports(Ext_Zvvi4i32mm)  & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi8mm)     = hartSupports(Ext_Zvvi8mm)     & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi8i16mm)  = hartSupports(Ext_Zvvi8i16mm)  & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi8i32mm)  = hartSupports(Ext_Zvvi8i32mm)  & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi8i64mm)  = hartSupports(Ext_Zvvi8i64mm)  & currentlyEnabled(Ext_Zve64x)
function clause currentlyEnabled(Ext_Zvvi16mm)    = hartSupports(Ext_Zvvi16mm)    & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi16i32mm) = hartSupports(Ext_Zvvi16i32mm) & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi16i64mm) = hartSupports(Ext_Zvvi16i64mm) & currentlyEnabled(Ext_Zve64x)
function clause currentlyEnabled(Ext_Zvvi32mm)    = hartSupports(Ext_Zvvi32mm)    & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvi32i64mm) = hartSupports(Ext_Zvvi32i64mm) & currentlyEnabled(Ext_Zve64x)
function clause currentlyEnabled(Ext_Zvvi64mm)    = hartSupports(Ext_Zvvi64mm)    & currentlyEnabled(Ext_Zve64x)

function clause currentlyEnabled(Ext_Zvvfp16mm)     = hartSupports(Ext_Zvvfp16mm)     & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvfp16fp32mm) = hartSupports(Ext_Zvvfp16fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvfp16fp64mm) = hartSupports(Ext_Zvvfp16fp64mm) & currentlyEnabled(Ext_Zve64d)
function clause currentlyEnabled(Ext_Zvvbf16mm)     = hartSupports(Ext_Zvvbf16mm)     & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvbf16fp32mm) = hartSupports(Ext_Zvvbf16fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvbf16fp64mm) = hartSupports(Ext_Zvvbf16fp64mm) & currentlyEnabled(Ext_Zve64d)
function clause currentlyEnabled(Ext_Zvvfp32mm)     = hartSupports(Ext_Zvvfp32mm)     & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvfp32fp64mm) = hartSupports(Ext_Zvvfp32fp64mm) & currentlyEnabled(Ext_Zve64d)
function clause currentlyEnabled(Ext_Zvvfp64mm)     = hartSupports(Ext_Zvvfp64mm)     & currentlyEnabled(Ext_Zve64d)

function clause currentlyEnabled(Ext_Zvvofp4ofp8mm) = hartSupports(Ext_Zvvofp4ofp8mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp4fp16mm) = hartSupports(Ext_Zvvofp4fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp4bf16mm) = hartSupports(Ext_Zvvofp4bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp4fp32mm) = hartSupports(Ext_Zvvofp4fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp8mm)     = hartSupports(Ext_Zvvofp8mm)     & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp8fp16mm) = hartSupports(Ext_Zvvofp8fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp8bf16mm) = hartSupports(Ext_Zvvofp8bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp8fp32mm) = hartSupports(Ext_Zvvofp8fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvofp8fp64mm) = hartSupports(Ext_Zvvofp8fp64mm) & currentlyEnabled(Ext_Zve64d)

function clause currentlyEnabled(Ext_Zvvxofp4ofp8mm) = hartSupports(Ext_Zvvxofp4ofp8mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp4fp16mm) = hartSupports(Ext_Zvvxofp4fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp4bf16mm) = hartSupports(Ext_Zvvxofp4bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp4fp32mm) = hartSupports(Ext_Zvvxofp4fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp8fp16mm) = hartSupports(Ext_Zvvxofp8fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp8bf16mm) = hartSupports(Ext_Zvvxofp8bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp8fp32mm) = hartSupports(Ext_Zvvxofp8fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxofp8fp64mm) = hartSupports(Ext_Zvvxofp8fp64mm) & currentlyEnabled(Ext_Zve64d)

function clause currentlyEnabled(Ext_Zvvxnofp4ofp8mm) = hartSupports(Ext_Zvvxnofp4ofp8mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp4fp16mm) = hartSupports(Ext_Zvvxnofp4fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp4bf16mm) = hartSupports(Ext_Zvvxnofp4bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp4fp32mm) = hartSupports(Ext_Zvvxnofp4fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp8fp16mm) = hartSupports(Ext_Zvvxnofp8fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp8bf16mm) = hartSupports(Ext_Zvvxnofp8bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp8fp32mm) = hartSupports(Ext_Zvvxnofp8fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxnofp8fp64mm) = hartSupports(Ext_Zvvxnofp8fp64mm) & currentlyEnabled(Ext_Zve64d)

function clause currentlyEnabled(Ext_Zvvxi8fp16mm)  = hartSupports(Ext_Zvvxi8fp16mm)  & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxi8bf16mm)  = hartSupports(Ext_Zvvxi8bf16mm)  & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxi8fp32mm)  = hartSupports(Ext_Zvvxi8fp32mm)  & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxi8fp64mm)  = hartSupports(Ext_Zvvxi8fp64mm)  & currentlyEnabled(Ext_Zve64d)
function clause currentlyEnabled(Ext_Zvvxi4fp16mm)  = hartSupports(Ext_Zvvxi4fp16mm)  & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxi4bf16mm)  = hartSupports(Ext_Zvvxi4bf16mm)  & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxi4fp32mm)  = hartSupports(Ext_Zvvxi4fp32mm)  & currentlyEnabled(Ext_Zve32f)

function clause currentlyEnabled(Ext_Zvvxni8fp16mm) = hartSupports(Ext_Zvvxni8fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxni8bf16mm) = hartSupports(Ext_Zvvxni8bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxni8fp32mm) = hartSupports(Ext_Zvvxni8fp32mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxni8fp64mm) = hartSupports(Ext_Zvvxni8fp64mm) & currentlyEnabled(Ext_Zve64d)
function clause currentlyEnabled(Ext_Zvvxni4fp16mm) = hartSupports(Ext_Zvvxni4fp16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxni4bf16mm) = hartSupports(Ext_Zvvxni4bf16mm) & currentlyEnabled(Ext_Zve32f)
function clause currentlyEnabled(Ext_Zvvxni4fp32mm) = hartSupports(Ext_Zvvxni4fp32mm) & currentlyEnabled(Ext_Zve32f)

function clause currentlyEnabled(Ext_Zvvmtls) = hartSupports(Ext_Zvvmtls) & currentlyEnabled(Ext_Zve32x)
function clause currentlyEnabled(Ext_Zvvmttls) = hartSupports(Ext_Zvvmttls) & currentlyEnabled(Ext_Zve32x)

function ime_int_mx_extension_enabled() -> bool =
  currentlyEnabled(Ext_Zvvxi8fp16mm)  |
  currentlyEnabled(Ext_Zvvxi8bf16mm)  |
  currentlyEnabled(Ext_Zvvxi8fp32mm)  |
  currentlyEnabled(Ext_Zvvxi8fp64mm)  |
  currentlyEnabled(Ext_Zvvxi4fp16mm)  |
  currentlyEnabled(Ext_Zvvxi4bf16mm)  |
  currentlyEnabled(Ext_Zvvxi4fp32mm)  |
  currentlyEnabled(Ext_Zvvxni8fp16mm) |
  currentlyEnabled(Ext_Zvvxni8bf16mm) |
  currentlyEnabled(Ext_Zvvxni8fp32mm) |
  currentlyEnabled(Ext_Zvvxni8fp64mm) |
  currentlyEnabled(Ext_Zvvxni4fp16mm) |
  currentlyEnabled(Ext_Zvvxni4bf16mm) |
  currentlyEnabled(Ext_Zvvxni4fp32mm)

function ime_integer_extension_enabled() -> bool =
  currentlyEnabled(Ext_Zvvi4i8mm)   |
  currentlyEnabled(Ext_Zvvi4i16mm)  |
  currentlyEnabled(Ext_Zvvi4i32mm)  |
  currentlyEnabled(Ext_Zvvi8mm)     |
  currentlyEnabled(Ext_Zvvi8i16mm)  |
  currentlyEnabled(Ext_Zvvi8i32mm)  |
  currentlyEnabled(Ext_Zvvi8i64mm)  |
  currentlyEnabled(Ext_Zvvi16mm)    |
  currentlyEnabled(Ext_Zvvi16i32mm) |
  currentlyEnabled(Ext_Zvvi16i64mm) |
  currentlyEnabled(Ext_Zvvi32mm)    |
  currentlyEnabled(Ext_Zvvi32i64mm) |
  currentlyEnabled(Ext_Zvvi64mm)

function ime_fp_extension_enabled() -> bool = {
  let fp_std : bool =
    currentlyEnabled(Ext_Zvvfp16mm)     |
    currentlyEnabled(Ext_Zvvfp16fp32mm) |
    currentlyEnabled(Ext_Zvvfp16fp64mm) |
    currentlyEnabled(Ext_Zvvbf16mm)     |
    currentlyEnabled(Ext_Zvvbf16fp32mm) |
    currentlyEnabled(Ext_Zvvbf16fp64mm) |
    currentlyEnabled(Ext_Zvvfp32mm)     |
    currentlyEnabled(Ext_Zvvfp32fp64mm) |
    currentlyEnabled(Ext_Zvvfp64mm);
  let fp_ofp : bool =
    currentlyEnabled(Ext_Zvvofp4ofp8mm) |
    currentlyEnabled(Ext_Zvvofp4fp16mm) |
    currentlyEnabled(Ext_Zvvofp4bf16mm) |
    currentlyEnabled(Ext_Zvvofp4fp32mm) |
    currentlyEnabled(Ext_Zvvofp8mm)     |
    currentlyEnabled(Ext_Zvvofp8fp16mm) |
    currentlyEnabled(Ext_Zvvofp8bf16mm) |
    currentlyEnabled(Ext_Zvvofp8fp32mm) |
    currentlyEnabled(Ext_Zvvofp8fp64mm);
  let fp_mx : bool =
    currentlyEnabled(Ext_Zvvxofp4ofp8mm)  |
    currentlyEnabled(Ext_Zvvxofp4fp16mm)  |
    currentlyEnabled(Ext_Zvvxofp4bf16mm)  |
    currentlyEnabled(Ext_Zvvxofp4fp32mm)  |
    currentlyEnabled(Ext_Zvvxofp8fp16mm)  |
    currentlyEnabled(Ext_Zvvxofp8bf16mm)  |
    currentlyEnabled(Ext_Zvvxofp8fp32mm)  |
    currentlyEnabled(Ext_Zvvxofp8fp64mm)  |
    currentlyEnabled(Ext_Zvvxnofp4ofp8mm) |
    currentlyEnabled(Ext_Zvvxnofp4fp16mm) |
    currentlyEnabled(Ext_Zvvxnofp4bf16mm) |
    currentlyEnabled(Ext_Zvvxnofp4fp32mm) |
    currentlyEnabled(Ext_Zvvxnofp8fp16mm) |
    currentlyEnabled(Ext_Zvvxnofp8bf16mm) |
    currentlyEnabled(Ext_Zvvxnofp8fp32mm) |
    currentlyEnabled(Ext_Zvvxnofp8fp64mm);
  fp_std | fp_ofp | fp_mx
}

// The vtype fields lambda, bs, altfmt_A and altfmt_B exist if any Zvvm
// extension is enabled; otherwise those bits are reserved.
function ime_vtype_enabled() -> bool =
  ime_integer_extension_enabled() |
  ime_int_mx_extension_enabled()  |
  ime_fp_extension_enabled()      |
  currentlyEnabled(Ext_Zvvmtls)   |
  currentlyEnabled(Ext_Zvvmttls)

// Lambda values are handled as exponents: lambda = 2 ^ lambda_pow with
// lambda_pow in [0, 6]. The vtype.lambda encoding of a nonzero lambda is
// lambda_pow + 1; the encoding 0b000 means no lambda is selected.

// A lambda is architecturally permissible for the given SEW if
// EMUL_C = VLEN / (SEW * lambda ^ 2) is one of 1, 2, 4, 8 or 16.
function ime_lambda_permissible(SEW_pow : int, lambda_pow : int) -> bool = {
  let EMUL_C_pow = vlen_exp - SEW_pow - 2 * lambda_pow;
  0 <= lambda_pow & lambda_pow <= 6 & 0 <= EMUL_C_pow & EMUL_C_pow <= 4
}

// Implementation-defined mask of supported lambdas for the given SEW: bit
// lambda_pow is set if lambda = 2 ^ lambda_pow is supported.
function ime_lambda_config_mask(SEW_pow : int) -> int =
  match SEW_pow {
    3 => config extensions.Zvvm.supported_lambda.sew8 : int,
    4 => config extensions.Zvvm.supported_lambda.sew16 : int,
    5 => config extensions.Zvvm.supported_lambda.sew32 : int,
    6 => config extensions.Zvvm.supported_lambda.sew64 : int,
    _ => 0,
  }

function ime_lambda_supported(SEW_pow : int, lambda_pow : int) -> bool =
  if ime_lambda_permissible(SEW_pow, lambda_pow)
  then get_slice_int(1, ime_lambda_config_mask(SEW_pow), lambda_pow) == 0b1
  else false

// Whether at least one lambda is architecturally permissible for the given
// SEW, i.e. whether (VLEN, SEW) is in the IME-legal configuration domain.
function ime_legal_sew(SEW_pow : int) -> bool = {
  foreach (lambda_pow from 0 to 6) {
    if ime_lambda_permissible(SEW_pow, lambda_pow) then return true
  };
  false
}

// The largest supported lambda_pow not exceeding max_pow, if any.
function ime_largest_supported_lambda_pow(SEW_pow : int, max_pow : int) -> option(int) = {
  foreach (lambda_pow from 6 downto 0) {
    if lambda_pow <= max_pow & ime_lambda_supported(SEW_pow, lambda_pow) then return Some(lambda_pow)
  };
  None()
}

function ime_smallest_supported_lambda_pow(SEW_pow : int) -> option(int) = {
  foreach (lambda_pow from 0 to 6) {
    if ime_lambda_supported(SEW_pow, lambda_pow) then return Some(lambda_pow)
  };
  None()
}

function ime_any_lambda_supported(SEW_pow : int) -> bool =
  match ime_smallest_supported_lambda_pow(SEW_pow) {
    Some(_) => true,
    None() => false,
  }

// Select the new vtype.lambda for a vset{i}vl{i} that results in the given
// SEW. `req` is the requested encoding and `cur` is vtype.lambda before the
// instruction.
//
// A request of 0b000 keeps the current lambda if it is still supported and
// otherwise selects the largest supported lambda. A nonzero request selects
// that lambda if supported, otherwise the largest supported lambda below it,
// otherwise the smallest supported lambda. Outside the IME-legal domain no
// lambda is supported and the result is 0b000.
function ime_select_lambda(req : bits(3), cur : bits(3), SEW_pow : int) -> bits(3) = {
  let (want, max_pow) : (bits(3), int) =
    if req == 0b000 then (cur, 6) else (req, unsigned(req) - 1);
  if want != 0b000 & ime_lambda_supported(SEW_pow, unsigned(want) - 1) then want
  else match ime_largest_supported_lambda_pow(SEW_pow, max_pow) {
    Some(lambda_pow) => get_slice_int(3, lambda_pow + 1, 0),
    None() => match ime_smallest_supported_lambda_pow(SEW_pow) {
      Some(lambda_pow) => get_slice_int(3, lambda_pow + 1, 0),
      None() => 0b000,
    },
  }
}
