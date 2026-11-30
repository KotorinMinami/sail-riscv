// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Memory layout of a matrix tile load/store: order-preserving (Zvvmtls) or
// transposing (Zvvmttls).
enum tile_ls_order = {TILE_ORDERED, TILE_TRANSPOSED}

// Operation type for integer matrix multiply-accumulate instructions (Zvvmm).
enum zvvmm_op = {
  ZVVMM_VMMACC,
  ZVVMM_VWMMACC,
  ZVVMM_VQMMACC,
  ZVVMM_V8WMMACC
}

// Operation type for floating-point matrix multiply-accumulate instructions (Zvvfmm).
enum zvvfmm_op = {
  ZVVFMM_VFMMACC,
  ZVVFMM_VFWMMACC,
  ZVVFMM_VFQMMACC,
  ZVVFMM_VF8WMMACC
}

// Operation type for integer-input microscaled matrix multiply-accumulate instructions.
enum zvvimx_op = {
  ZVVIMX_VFWMMACC,
  ZVVIMX_VFQMMACC,
  ZVVIMX_VF8WMMACC
}

// Model parameter for floating-point MAC partial sum reduction mode (config extensions.Zvvm.fp_partial_sum_mode).
// Config values are "Exact" (psm=0, default) and "Rvbna" (psm=1); validated in validate_config.sail.
enum psm_mode = {
  PSM_EXACT,
  PSM_RVBNA
}

// Model parameter for floating-point MAC partial sum rounding mode (config extensions.Zvvm.fp_partial_sum_rounding).
enum FpPartialSumRounding = {
  Exact,
  Round_to_odd,
  Frm
}

// Per-geometry (SEW, W, lambda) disclosure override entry for config extensions.Zvvm.fp_gemm_overrides.
struct FpGemmOverride = {
  sew : int,
  w : int,
  lambda : int,
  group_size_exp : int,
  partial_sum_mode : string,
  partial_sum_rounding : FpPartialSumRounding
}

// SPEC GAP (IME 5881091): OFP8 C output overflow behavior is not defined by the spec.
// Behavior chosen: "Saturate" (default) clamps finite results exceeding max normal to +/-max normal;
// "Non_saturate" produces canonical NaN for E4M3 and follows IEEE overflow for E5M2.
// Industry basis: OCP OFP8 v1.0 defines saturating and non-saturating conversion modes;
// GEMM hardware commonly defaults to saturating finite results to +/-max normal.
enum Ofp8Overflow = {
  Saturate,
  Non_saturate
}


