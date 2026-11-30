// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Floating-point matrix multiply-accumulate instructions (Zvvfmm family).

mapping encdec_zvvfmm_op : zvvfmm_op <-> bits(6) = {
  ZVVFMM_VFMMACC  <-> 0b010100,
  ZVVFMM_VFWMMACC <-> 0b010101,
  ZVVFMM_VFQMMACC <-> 0b010110,
  ZVVFMM_VF8WMMACC <-> 0b010111,
}

mapping zvvfmm_op_mnemonic : zvvfmm_op <-> string = {
  ZVVFMM_VFMMACC  <-> "vfmmacc.vv",
  ZVVFMM_VFWMMACC <-> "vfwmmacc.vv",
  ZVVFMM_VFQMMACC <-> "vfqmmacc.vv",
  ZVVFMM_VF8WMMACC <-> "vf8wmmacc.vv",
}

mapping maybe_vscale : string <-> bits(1) = {
  ""                 <-> 0b1,
  sep() ^ "v0.scale" <-> 0b0
}

function zvvfmm_w(op : zvvfmm_op) -> int =
  match op {
    ZVVFMM_VFMMACC  => 1,
    ZVVFMM_VFWMMACC => 2,
    ZVVFMM_VFQMMACC => 4,
    ZVVFMM_VF8WMMACC => 8,
  }

// Transcription of tbl-fp-encoding-map for FP16, BF16, FP32, FP64 formats.
// Returns Some((fmt_A, fmt_B, fmt_C)) if the encoding is legal and all required
// extensions are currently enabled; returns None() otherwise.
function decode_fp_mac_formats(
  op : zvvfmm_op,
  sew : int,
  alt_A : bits(1),
  alt_B : bits(1),
  alt : bits(1)
) -> option((fp_format, fp_format, fp_format)) = {
  match op {
    ZVVFMM_VFMMACC => { // W = 1
      match sew {
        8 => {
          let fmt_C : fp_format = if alt == 0b0 then FP_E4M3 else FP_E5M2;
          let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
          let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
          if currentlyEnabled(Ext_Zvvofp8mm) then Some((fmt_A, fmt_B, fmt_C)) else None()
        },
        16 => {
          let fmt_C : fp_format = if alt == 0b0 then FP_FP16 else FP_BF16;
          let fmt_A : fp_format = if alt_A == 0b0 then FP_FP16 else FP_BF16;
          let fmt_B : fp_format = if alt_B == 0b0 then FP_FP16 else FP_BF16;
          match (alt_A, alt_B, alt) {
            (0b0, 0b0, 0b0) => if currentlyEnabled(Ext_Zvvfp16mm) then Some((fmt_A, fmt_B, fmt_C)) else None(),
            (0b1, 0b1, 0b1) => if currentlyEnabled(Ext_Zvvbf16mm) then Some((fmt_A, fmt_B, fmt_C)) else None(),
            (0b0, 0b1, 0b0) => if currentlyEnabled(Ext_Zvvfp16mm) & currentlyEnabled(Ext_Zvvbf16mm) then Some((fmt_A, fmt_B, fmt_C)) else None(),
            (0b0, 0b1, 0b1) => if currentlyEnabled(Ext_Zvvfp16mm) & currentlyEnabled(Ext_Zvvbf16mm) then Some((fmt_A, fmt_B, fmt_C)) else None(),
            (0b1, 0b0, 0b0) => if currentlyEnabled(Ext_Zvvfp16mm) & currentlyEnabled(Ext_Zvvbf16mm) then Some((fmt_A, fmt_B, fmt_C)) else None(),
            (0b1, 0b0, 0b1) => if currentlyEnabled(Ext_Zvvfp16mm) & currentlyEnabled(Ext_Zvvbf16mm) then Some((fmt_A, fmt_B, fmt_C)) else None(),
            _ => None() // reserved
          }
        },
        32 => {
          if alt == 0b0 & currentlyEnabled(Ext_Zvvfp32mm)
          then Some((FP_FP32, FP_FP32, FP_FP32))
          else None()
        },
        64 => {
          if alt == 0b0 & currentlyEnabled(Ext_Zvvfp64mm)
          then Some((FP_FP64, FP_FP64, FP_FP64))
          else None()
        },
        _ => None()
      }
    },
    ZVVFMM_VFWMMACC => { // W = 2
      match sew {
        8 => { // EEW = 4 (OFP4 / E2M1)
          if alt_A != 0b0 | alt_B != 0b0 then None() // altfmt_A/B=1 reserved for 4-bit
          else {
            let fmt_C : fp_format = if alt == 0b0 then FP_E4M3 else FP_E5M2;
            if currentlyEnabled(Ext_Zvvofp4ofp8mm) then Some((FP_E2M1, FP_E2M1, fmt_C)) else None()
          }
        },
        16 => { // EEW = 8 (OFP8 / E4M3, E5M2)
          let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
          let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
          if alt == 0b0 then {
            if currentlyEnabled(Ext_Zvvofp8fp16mm) then Some((fmt_A, fmt_B, FP_FP16)) else None()
          } else {
            if currentlyEnabled(Ext_Zvvofp8bf16mm) then Some((fmt_A, fmt_B, FP_BF16)) else None()
          }
        },
        32 => {
          if alt != 0b0 then None()
          else {
            let fmt_A : fp_format = if alt_A == 0b0 then FP_FP16 else FP_BF16;
            let fmt_B : fp_format = if alt_B == 0b0 then FP_FP16 else FP_BF16;
            match (alt_A, alt_B) {
              (0b0, 0b0) => if currentlyEnabled(Ext_Zvvfp16fp32mm) then Some((fmt_A, fmt_B, FP_FP32)) else None(),
              (0b1, 0b1) => if currentlyEnabled(Ext_Zvvbf16fp32mm) then Some((fmt_A, fmt_B, FP_FP32)) else None(),
              (0b0, 0b1) => if currentlyEnabled(Ext_Zvvfp16fp32mm) & currentlyEnabled(Ext_Zvvbf16fp32mm) then Some((fmt_A, fmt_B, FP_FP32)) else None(),
              (0b1, 0b0) => if currentlyEnabled(Ext_Zvvfp16fp32mm) & currentlyEnabled(Ext_Zvvbf16fp32mm) then Some((fmt_A, fmt_B, FP_FP32)) else None()
            }
          }
        },
        64 => {
          if alt == 0b0 & currentlyEnabled(Ext_Zvvfp32fp64mm)
          then Some((FP_FP32, FP_FP32, FP_FP64))
          else None()
        },
        _ => None()
      }
    },
    ZVVFMM_VFQMMACC => { // W = 4
      match sew {
        16 => { // EEW = 4 (OFP4 / E2M1)
          if alt_A != 0b0 | alt_B != 0b0 then None() // altfmt_A/B=1 reserved for 4-bit
          else if alt == 0b0 then {
            if currentlyEnabled(Ext_Zvvofp4fp16mm) then Some((FP_E2M1, FP_E2M1, FP_FP16)) else None()
          } else {
            if currentlyEnabled(Ext_Zvvofp4bf16mm) then Some((FP_E2M1, FP_E2M1, FP_BF16)) else None()
          }
        },
        32 => { // EEW = 8 (OFP8 / E4M3, E5M2)
          if alt != 0b0 then None() // altfmt=1 reserved
          else {
            let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
            let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
            if currentlyEnabled(Ext_Zvvofp8fp32mm) then Some((fmt_A, fmt_B, FP_FP32)) else None()
          }
        },
        64 => {
          if alt != 0b0 then None()
          else {
            let fmt_A : fp_format = if alt_A == 0b0 then FP_FP16 else FP_BF16;
            let fmt_B : fp_format = if alt_B == 0b0 then FP_FP16 else FP_BF16;
            match (alt_A, alt_B) {
              (0b0, 0b0) => if currentlyEnabled(Ext_Zvvfp16fp64mm) then Some((fmt_A, fmt_B, FP_FP64)) else None(),
              (0b1, 0b1) => if currentlyEnabled(Ext_Zvvbf16fp64mm) then Some((fmt_A, fmt_B, FP_FP64)) else None(),
              (0b0, 0b1) => if currentlyEnabled(Ext_Zvvfp16fp64mm) & currentlyEnabled(Ext_Zvvbf16fp64mm) then Some((fmt_A, fmt_B, FP_FP64)) else None(),
              (0b1, 0b0) => if currentlyEnabled(Ext_Zvvfp16fp64mm) & currentlyEnabled(Ext_Zvvbf16fp64mm) then Some((fmt_A, fmt_B, FP_FP64)) else None()
            }
          }
        },
        _ => None()
      }
    },
    ZVVFMM_VF8WMMACC => { // W = 8
      match sew {
        32 => { // EEW = 4 (OFP4 / E2M1)
          if alt_A != 0b0 | alt_B != 0b0 | alt != 0b0 then None() // altfmt_A/B=1 or altfmt=1 reserved
          else {
            if currentlyEnabled(Ext_Zvvofp4fp32mm) then Some((FP_E2M1, FP_E2M1, FP_FP32)) else None()
          }
        },
        64 => { // EEW = 8 (OFP8 / E4M3, E5M2)
          if alt != 0b0 then None() // altfmt=1 reserved
          else {
            let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
            let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
            if currentlyEnabled(Ext_Zvvofp8fp64mm) then Some((fmt_A, fmt_B, FP_FP64)) else None()
          }
        },
        _ => None()
      }
    }
  }
}

// Transcription of tbl-fp-encoding-map for microscaled floating-point formats (vm=0).
// Returns Some((fmt_A, fmt_B, fmt_C)) if the encoding is legal and all required
// extensions are currently enabled; returns None() otherwise.
function decode_fp_mx_mac_formats(
  op : zvvfmm_op,
  sew : int,
  alt_A : bits(1),
  alt_B : bits(1),
  alt : bits(1),
  bs : bits(1)
) -> option((fp_format, fp_format, fp_format)) = {
  match op {
    ZVVFMM_VFMMACC => None(),
    ZVVFMM_VFWMMACC => { // W = 2
      match sew {
        8 => { // EEW = 4 (OFP4 / E2M1)
          if alt_A != 0b0 | alt_B != 0b0 then None()
          else {
            let fmt_C : fp_format = if alt == 0b0 then FP_E4M3 else FP_E5M2;
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp4ofp8mm)
              else currentlyEnabled(Ext_Zvvxnofp4ofp8mm);
            if ext_ok then Some((FP_E2M1, FP_E2M1, fmt_C)) else None()
          }
        },
        16 => { // EEW = 8 (OFP8 / E4M3, E5M2)
          let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
          let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
          if alt == 0b0 then {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp8fp16mm)
              else currentlyEnabled(Ext_Zvvxnofp8fp16mm);
            if ext_ok then Some((fmt_A, fmt_B, FP_FP16)) else None()
          } else {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp8bf16mm)
              else currentlyEnabled(Ext_Zvvxnofp8bf16mm);
            if ext_ok then Some((fmt_A, fmt_B, FP_BF16)) else None()
          }
        },
        _ => None()
      }
    },
    ZVVFMM_VFQMMACC => { // W = 4
      match sew {
        16 => { // EEW = 4 (OFP4 / E2M1)
          if alt_A != 0b0 | alt_B != 0b0 then None()
          else if alt == 0b0 then {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp4fp16mm)
              else currentlyEnabled(Ext_Zvvxnofp4fp16mm);
            if ext_ok then Some((FP_E2M1, FP_E2M1, FP_FP16)) else None()
          } else {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp4bf16mm)
              else currentlyEnabled(Ext_Zvvxnofp4bf16mm);
            if ext_ok then Some((FP_E2M1, FP_E2M1, FP_BF16)) else None()
          }
        },
        32 => { // EEW = 8 (OFP8 / E4M3, E5M2)
          if alt != 0b0 then None()
          else {
            let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
            let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp8fp32mm)
              else currentlyEnabled(Ext_Zvvxnofp8fp32mm);
            if ext_ok then Some((fmt_A, fmt_B, FP_FP32)) else None()
          }
        },
        _ => None()
      }
    },
    ZVVFMM_VF8WMMACC => { // W = 8
      match sew {
        32 => { // EEW = 4 (OFP4 / E2M1)
          if alt_A != 0b0 | alt_B != 0b0 | alt != 0b0 then None()
          else {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp4fp32mm)
              else currentlyEnabled(Ext_Zvvxnofp4fp32mm);
            if ext_ok then Some((FP_E2M1, FP_E2M1, FP_FP32)) else None()
          }
        },
        64 => { // EEW = 8 (OFP8 / E4M3, E5M2)
          if alt != 0b0 then None()
          else {
            let fmt_A : fp_format = if alt_A == 0b0 then FP_E4M3 else FP_E5M2;
            let fmt_B : fp_format = if alt_B == 0b0 then FP_E4M3 else FP_E5M2;
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxofp8fp64mm)
              else currentlyEnabled(Ext_Zvvxnofp8fp64mm);
            if ext_ok then Some((fmt_A, fmt_B, FP_FP64)) else None()
          }
        },
        _ => None()
      }
    }
  }
}

private function eval_fp_group(
  i : int, j : int, k_lo : int, k_hi : int,
  K_eff : int, LMUL : int, chunk_A : int, EEW_A : int, epr_A : int,
  A_regs : vector(8, vlenbits), B_regs : vector(8, vlenbits),
  fmt_A : fp_format, fmt_B : fp_format, fmt_C : fp_format,
  psm : psm_mode, rm_is_rdn : bool
) -> (fp_internal, bits(5)) = {
  match psm {
    PSM_EXACT => {
      // SPEC GAP (IME 5881091): sign of an exact-zero group sum (fp_internal_zero / fp_internal_add are not specified for zeros).
      // Behavior chosen: IEEE 754 sum rules over the group's products: all +0 -> +0, all -0 -> -0, otherwise +0 (-0 under RDN).
      // Industry basis: IEEE 754-2019 6.3 (sign of an exact zero sum), as used by fused dot-product units.
      var S : fp_internal = FP_Zero(false);
      var flags : bits(5) = zeros();

      foreach (k from k_lo to k_hi) {
        let a_idx = tile_reg_idx(i * K_eff + k, LMUL, chunk_A, epr_A);
        let a_reg = ime_div(a_idx, epr_A);
        assert(0 <= a_reg & a_reg < 8);
        let a_raw = ime_elem_from_reg(A_regs[a_reg], EEW_A, ime_mod(a_idx, epr_A), false);
        let (a_val, a_snan) = decode_fp(a_raw, fmt_A);
        if a_snan then flags = flags | nvFlag();

        let b_idx = tile_reg_idx(j * K_eff + k, LMUL, chunk_A, epr_A);
        let b_reg = ime_div(b_idx, epr_A);
        assert(0 <= b_reg & b_reg < 8);
        let b_raw = ime_elem_from_reg(B_regs[b_reg], EEW_A, ime_mod(b_idx, epr_A), false);
        let (b_val, b_snan) = decode_fp(b_raw, fmt_B);
        if b_snan then flags = flags | nvFlag();

        let (prod, prod_nv) = fp_mul_exact(a_val, b_val);
        if prod_nv then flags = flags | nvFlag();

        if k == k_lo then {
          S = prod;
        } else {
          let (new_S, add_nv) = fp_internal_add(S, prod, rm_is_rdn);
          if add_nv then flags = flags | nvFlag();
          S = new_S;
        };
      };
      (S, flags)
    },
    PSM_RVBNA => {
      var pairs_rev : list((int, int)) = [||];
      foreach (k from k_lo to k_hi) {
        let a_idx = tile_reg_idx(i * K_eff + k, LMUL, chunk_A, epr_A);
        let a_reg = ime_div(a_idx, epr_A);
        assert(0 <= a_reg & a_reg < 8);
        let a_raw = ime_elem_from_reg(A_regs[a_reg], EEW_A, ime_mod(a_idx, epr_A), false);

        let b_idx = tile_reg_idx(j * K_eff + k, LMUL, chunk_A, epr_A);
        let b_reg = ime_div(b_idx, epr_A);
        assert(0 <= b_reg & b_reg < 8);
        let b_raw = ime_elem_from_reg(B_regs[b_reg], EEW_A, ime_mod(b_idx, epr_A), false);

        pairs_rev = (a_raw, b_raw) :: pairs_rev;
      };
      let pairs = rvbna_reverse_pairs(pairs_rev);
      rvbna_reduce_group(pairs, fmt_A, fmt_B, fmt_C, k_hi - k_lo + 1)
    }
  }
}

private function apply_fp_partial_sum_rounding(
  S : fp_internal,
  psm : psm_mode,
  psm_rnd : FpPartialSumRounding,
  fmt_C : fp_format,
  rm : rounding_mode
) -> (fp_internal, bits(5)) =
  match psm_rnd {
    Exact => (S, zeros()),
    Frm => {
      let (s_bits, s_flags) = fp_round_to_format(S, fmt_C, map_rm_to_fp_rnd_mode(rm));
      let (s_dec, _) = decode_fp(s_bits, fmt_C);
      (s_dec, s_flags)
    },
    Round_to_odd => {
      let (s_bits, s_flags) : (int, bits(5)) = match psm {
        PSM_EXACT => fp_round_to_format(S, fmt_C, RND_MODE_ODD),
        PSM_RVBNA => rvbna_round_to_odd(S, fmt_C)
      };
      let (s_dec, _) = decode_fp(s_bits, fmt_C);
      (s_dec, s_flags)
    }
  }

private function execute_zvvfmm(
  op  : zvvfmm_op,
  vm  : bits(1),
  vs2 : vregidx,
  vs1 : vregidx,
  vd  : vregidx
) -> ExecutionResult = {
  if not(valid_vtype()) then return Illegal_Instruction();
  if unsigned(vstart) != 0 then return Illegal_Instruction();

  // mstatus.FS (and vsstatus.FS) being Off is covered by the extension check
  // in decode (currentlyEnabled of the Zvvf*mm extensions requires F).
  let rm_3b = fcsr[FRM];
  if rm_3b == 0b101 | rm_3b == 0b110 | rm_3b == 0b111 then return Illegal_Instruction();
  let rm : rounding_mode = encdec_rounding_mode(rm_3b);

  let SEW_pow : range(3, 6) = get_sew_pow();
  let SEW : int = get_sew();

  let formats_opt : option((fp_format, fp_format, fp_format)) =
    if vm == 0b1
    then decode_fp_mac_formats(op, SEW, vtype[altfmt_A], vtype[altfmt_B], vtype[altfmt])
    else decode_fp_mx_mac_formats(op, SEW, vtype[altfmt_A], vtype[altfmt_B], vtype[altfmt], vtype[bs]);

  let (fmt_A, fmt_B, fmt_C) : (fp_format, fp_format, fp_format) =
    match formats_opt {
      Some((fa, fb, fc)) => (fa, fb, fc),
      None()             => return Illegal_Instruction()
    };

  let LMUL_pow : range(0, 3) = match decode_ime_lmul_pow() {
    Some(p) => p,
    None()  => return Illegal_Instruction(),
  };
  let lambda_pow : range(0, 6) = match decode_tile_lambda_pow(0b000, SEW_pow) {
    Some(p) => p,
    None()  => return Illegal_Instruction(),
  };

  let LMUL : int = 2 ^ LMUL_pow;
  let lambda : int = 2 ^ lambda_pow;
  let W : int = zvvfmm_w(op);
  let EEW_A : int = ime_div(SEW, W);
  let linesize : int = lambda * LMUL;
  let vl_val : int = unsigned(vl);

  if ime_mod(vl_val, linesize) != 0 then return Illegal_Instruction();

  let EMUL_C_pow : int = vlen_exp - SEW_pow - 2 * lambda_pow;
  if EMUL_C_pow < 0 | EMUL_C_pow > 4 then return Illegal_Instruction();
  let EMUL_C : int = 2 ^ EMUL_C_pow;

  let M : int = ime_div(vlen, SEW * lambda);
  let N : int = ime_div(vl_val, linesize);
  if N > M then return Illegal_Instruction();

  if not(check_gemm_reg_groups(vs1, vs2, vd, LMUL_pow, LMUL, EMUL_C_pow, EMUL_C))
  then return Illegal_Instruction();

  if vm == 0b0 then {
    if not(check_mx_legality(SEW, lambda, W, LMUL, vd, EMUL_C, vs1, vs2))
    then return Illegal_Instruction();
  };

  let K_eff : int = lambda * W * LMUL;
  let epr_A : int = ime_div(vlen, EEW_A);
  let epr_C : int = ime_div(vlen, SEW);

  let chunk_A : int = lambda * W;
  let (G, psm, psm_rnd) : (int, psm_mode, FpPartialSumRounding) =
    ime_resolve_fp_gemm_params(SEW, W, lambda);

  // Destination group vd must not overlap vs1 or vs2 (checked by check_gemm_reg_groups).
  // We buffer A and B register groups into local vectors before writing C.
  var A_regs : vector(8, vlenbits) = vector_init(zeros());
  var B_regs : vector(8, vlenbits) = vector_init(zeros());
  foreach (r from 0 to (LMUL - 1)) {
    assert(r < 8);
    A_regs[r] = V(vregidx_offset(vs1, to_bits_unsafe(r)));
    B_regs[r] = V(vregidx_offset(vs2, to_bits_unsafe(r)));
  };

  var accrued_flags : bits(5) = zeros();

  if vm == 0b1 then {
    let num_groups : int = ime_div(lambda, G);

    // Accumulate per active C element (tail columns neither read nor written)
    foreach (j from 0 to (N - 1)) {
      foreach (i from 0 to (M - 1)) {
        let c_idx = tile_reg_idx(i * M + j, EMUL_C, lambda, epr_C);
        let c_raw = ime_read_group_elem(vd, SEW, c_idx, false);
        let (c_val, c_snan) = decode_fp(c_raw, fmt_C);
        if c_snan then accrued_flags = accrued_flags | nvFlag();
        var acc : fp_internal = c_val;
        var last_rounded_c_bits : int = c_raw;

        // LMUL=1 steps in increasing register order
        foreach (step from 0 to (LMUL - 1)) {
          foreach (g_idx from 0 to (num_groups - 1)) {
            let g0 = g_idx * G;
            let k_lo = step * chunk_A + g0 * W;
            let k_hi = k_lo + G * W - 1;

            let (S, grp_flags) = eval_fp_group(
              i, j, k_lo, k_hi, K_eff, LMUL, chunk_A, EEW_A, epr_A,
              A_regs, B_regs, fmt_A, fmt_B, fmt_C, psm, (rm == RM_RDN)
            );
            accrued_flags = accrued_flags | grp_flags;

            // Treatment of partial sum S according to psm_rnd
            let (S_term, s_flags) = apply_fp_partial_sum_rounding(S, psm, psm_rnd, fmt_C, rm);
            accrued_flags = accrued_flags | s_flags;

            // Accumulate into running C (acc)
            let (sum_acc, acc_nv) = fp_internal_add(acc, S_term, (rm == RM_RDN));
            if acc_nv then accrued_flags = accrued_flags | nvFlag();

            // Round to C accumulator format using frm
            let (acc_bits, acc_flags) = fp_round_to_format(sum_acc, fmt_C, map_rm_to_fp_rnd_mode(rm));
            accrued_flags = accrued_flags | acc_flags;
            last_rounded_c_bits = acc_bits;
            let (acc_dec, _) = decode_fp(acc_bits, fmt_C);
            acc = acc_dec;
          }
        };

        ime_write_group_elem(vd, SEW, c_idx, last_rounded_c_bits);
      }
    }
  } else {
    let block_size : int = if vtype[bs] == 0b1 then 16 else 32;
    let S_blocks : int = ime_div(K_eff + block_size - 1, block_size);
    let R : int = ime_div(lambda * SEW, 16);
    let v0_val : vlenbits = V(zvreg);

    // Accumulate per active C element (tail columns neither read nor written)
    foreach (j from 0 to (N - 1)) {
      foreach (i from 0 to (M - 1)) {
        let c_idx = tile_reg_idx(i * M + j, EMUL_C, lambda, epr_C);
        let c_raw = ime_read_group_elem(vd, SEW, c_idx, false);
        let (c_val, c_snan) = decode_fp(c_raw, fmt_C);
        var c_snan_pending : bool = c_snan;
        var acc : fp_internal = c_val;
        var last_rounded_c_bits : int = c_raw;
        var nan_out : bool = false;

        foreach (s from 0 to (S_blocks - 1)) {
          if not(nan_out) then {
            let (scale_exp, is_nan) = ime_read_block_scales(v0_val, i, j, s, R);
            if is_nan then {
              nan_out = true;
            } else {

              // Scalar k-range covered by this scale block.
              let blk_k_lo : int = s * block_size;
              let blk_k_hi : int = min(blk_k_lo + block_size, K_eff) - 1;

              // Process the block as repeated LMUL=1 steps, in order.
              foreach (step from 0 to (LMUL - 1)) {
                let step_k_lo : int = step * chunk_A;
                let step_k_hi : int = step_k_lo + chunk_A - 1;

                // Intersect this LMUL=1 step with the current scale block.
                let int_k_lo : int = max(step_k_lo, blk_k_lo);
                let int_k_hi : int = min(step_k_hi, blk_k_hi);

                if int_k_lo <= int_k_hi then {
                  // Convert the intersected scalar-k interval back into a
                  // sub-dot-product interval relative to this LMUL=1 step.
                  let subdot_lo : int = ime_div(int_k_lo - step_k_lo, W);
                  let subdot_hi : int = ime_div(int_k_hi - step_k_lo, W);
                  let num_subdots : int = subdot_hi - subdot_lo + 1;
                  let num_grps : int = ime_div(num_subdots + G - 1, G);

                  foreach (grp from 0 to (num_grps - 1)) {
                    let g0 : int = subdot_lo + grp * G;
                    let g_len : int = min(G, subdot_hi - g0 + 1);

                    let k_lo : int = step * chunk_A + g0 * W;
                    let k_hi : int = k_lo + g_len * W - 1;

                    let (S, grp_flags) = eval_fp_group(
                      i, j, k_lo, k_hi, K_eff, LMUL, chunk_A, EEW_A, epr_A,
                      A_regs, B_regs, fmt_A, fmt_B, fmt_C, psm, (rm == RM_RDN)
                    );
                    accrued_flags = accrued_flags | grp_flags;

                    // Apply combined E8M0 scale exponent exactly before rnd
                    let scaled_S : fp_internal = fp_internal_scale(scale_exp, S);

                    // Treatment of partial sum S according to psm_rnd
                    let (S_term, s_flags) = apply_fp_partial_sum_rounding(scaled_S, psm, psm_rnd, fmt_C, rm);
                    accrued_flags = accrued_flags | s_flags;

                    // Accumulate into running C (acc)
                    if c_snan_pending then {
                      accrued_flags = accrued_flags | nvFlag();
                      c_snan_pending = false;
                    };
                    let (sum_acc, acc_nv) = fp_internal_add(acc, S_term, (rm == RM_RDN));
                    if acc_nv then accrued_flags = accrued_flags | nvFlag();

                    // Round to C accumulator format using frm
                    let (acc_bits, acc_flags) = fp_round_to_format(sum_acc, fmt_C, map_rm_to_fp_rnd_mode(rm));
                    accrued_flags = accrued_flags | acc_flags;
                    last_rounded_c_bits = acc_bits;
                    let (acc_dec, _) = decode_fp(acc_bits, fmt_C);
                    acc = acc_dec;
                  }
                }
              }
            }
          }
        };

        if nan_out then {
          ime_write_group_elem(vd, SEW, c_idx, fp_canonical_nan(fmt_C));
        } else {
          ime_write_group_elem(vd, SEW, c_idx, last_rounded_c_bits);
        }
      }
    }
  };

  accrue_fflags(accrued_flags);
  RETIRE_SUCCESS
}

// *********************************** vfmmacc.vv, vfwmmacc.vv, vfqmmacc.vv, vf8wmmacc.vv ***********************************
union clause instruction = ZVVFMM_VV : (zvvfmm_op, bits(1), vregidx, vregidx, vregidx)

mapping clause encdec = ZVVFMM_VV(op, vm, vs2, vs1, vd)
  <-> encdec_zvvfmm_op(op) @ vm @ encdec_vreg(vs2) @ encdec_vreg(vs1) @ 0b001 @ encdec_vreg(vd) @ 0b1010111
  when ime_fp_extension_enabled()

function clause execute ZVVFMM_VV(op, vm, vs2, vs1, vd) =
  execute_zvvfmm(op, vm, vs2, vs1, vd)

mapping clause assembly = ZVVFMM_VV(op, vm, vs2, vs1, vd)
  <-> zvvfmm_op_mnemonic(op) ^ spc() ^ vreg_name(vd) ^ sep() ^ vreg_name(vs1) ^ sep() ^ vreg_name(vs2) ^ maybe_vscale(vm)

// =======================================================================================
// Integer-input microscaling (MX) instructions (vm=0 of vwmmacc, vqmmacc, v8wmmacc opcodes)
// =======================================================================================

mapping encdec_zvvimx_op : zvvimx_op <-> bits(6) = {
  ZVVIMX_VFWMMACC  <-> 0b111001,
  ZVVIMX_VFQMMACC  <-> 0b111010,
  ZVVIMX_VF8WMMACC <-> 0b111011
}

mapping zvvimx_op_mnemonic : zvvimx_op <-> string = {
  ZVVIMX_VFWMMACC  <-> "vfwimmacc.vv",
  ZVVIMX_VFQMMACC  <-> "vfqimmacc.vv",
  ZVVIMX_VF8WMMACC <-> "vf8wimmacc.vv"
}

function zvvimx_w(op : zvvimx_op) -> int =
  match op {
    ZVVIMX_VFWMMACC  => 2,
    ZVVIMX_VFQMMACC  => 4,
    ZVVIMX_VF8WMMACC => 8
  }

// Transcription of tbl-intmx-encoding-map for microscaled integer-input instructions (vm=0).
// Returns Some(fmt_C) if the encoding is legal and all required extensions are currently enabled;
// returns None() otherwise.
function decode_int_mx_mac_formats(
  op : zvvimx_op,
  sew : int,
  alt_A : bits(1),
  alt_B : bits(1),
  alt : bits(1),
  bs : bits(1)
) -> option(fp_format) = {
  // tbl-intmx-encoding-map: MXINT inputs are always signed; altfmt_A and altfmt_B must be 0.
  if alt_A != 0b0 | alt_B != 0b0 then None()
  else match op {
    ZVVIMX_VFWMMACC => { // W = 2
      match sew {
        16 => { // EEW = 8 (Int8)
          if alt == 0b0 then { // FP16
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi8fp16mm)
              else currentlyEnabled(Ext_Zvvxni8fp16mm);
            if ext_ok then Some(FP_FP16) else None()
          } else { // alt = 0b1: BF16
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi8bf16mm)
              else currentlyEnabled(Ext_Zvvxni8bf16mm);
            if ext_ok then Some(FP_BF16) else None()
          }
        },
        _ => None() // SEW=8, SEW=32, SEW=64 reserved
      }
    },
    ZVVIMX_VFQMMACC => { // W = 4
      match sew {
        16 => { // EEW = 4 (Int4)
          if alt == 0b0 then { // FP16
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi4fp16mm)
              else currentlyEnabled(Ext_Zvvxni4fp16mm);
            if ext_ok then Some(FP_FP16) else None()
          } else { // alt = 0b1: BF16
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi4bf16mm)
              else currentlyEnabled(Ext_Zvvxni4bf16mm);
            if ext_ok then Some(FP_BF16) else None()
          }
        },
        32 => { // EEW = 8 (Int8)
          if alt != 0b0 then None() // altfmt=1 reserved for SEW=32
          else {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi8fp32mm)
              else currentlyEnabled(Ext_Zvvxni8fp32mm);
            if ext_ok then Some(FP_FP32) else None()
          }
        },
        _ => None() // SEW=8, SEW=64 reserved
      }
    },
    ZVVIMX_VF8WMMACC => { // W = 8
      match sew {
        32 => { // EEW = 4 (Int4)
          if alt != 0b0 then None() // altfmt=1 reserved
          else {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi4fp32mm)
              else currentlyEnabled(Ext_Zvvxni4fp32mm);
            if ext_ok then Some(FP_FP32) else None()
          }
        },
        64 => { // EEW = 8 (Int8)
          if alt != 0b0 then None() // altfmt=1 reserved
          else {
            let ext_ok : bool =
              if bs == 0b0 then currentlyEnabled(Ext_Zvvxi8fp64mm)
              else currentlyEnabled(Ext_Zvvxni8fp64mm);
            if ext_ok then Some(FP_FP64) else None()
          }
        },
        _ => None() // SEW=8, SEW=16 reserved
      }
    }
  }
}

private function execute_zvvimx(
  op  : zvvimx_op,
  vs2 : vregidx,
  vs1 : vregidx,
  vd  : vregidx
) -> ExecutionResult = {
  if not(valid_vtype()) then return Illegal_Instruction();
  if unsigned(vstart) != 0 then return Illegal_Instruction();

  // SPEC GAP (IME 5881091): The spec does not say how integer-input MX instructions interact with mstatus.FS / frm.
  // Behavior chosen: treat them as vector floating-point instructions (they read frm and write fflags): FS=Off makes them illegal through the extension check (Zve32f/Zve64d dependency, same as the existing Zvvf*mm precedent), a reserved frm is illegal, fflags are accrued (marking FS dirty as the FP path does).
  // Industry basis: RVV 1.0 treats every instruction that reads frm or writes fflags as a vector FP instruction (e.g. vfcvt.f.x.v).
  let rm_3b = fcsr[FRM];
  if rm_3b == 0b101 | rm_3b == 0b110 | rm_3b == 0b111 then return Illegal_Instruction();
  let rm : rounding_mode = encdec_rounding_mode(rm_3b);

  let SEW_pow : range(3, 6) = get_sew_pow();
  let SEW : int = get_sew();

  let fmt_C : fp_format =
    match decode_int_mx_mac_formats(op, SEW, vtype[altfmt_A], vtype[altfmt_B], vtype[altfmt], vtype[bs]) {
      Some(fc) => fc,
      None()   => return Illegal_Instruction()
    };

  let LMUL_pow : range(0, 3) = match decode_ime_lmul_pow() {
    Some(p) => p,
    None()  => return Illegal_Instruction(),
  };
  let lambda_pow : range(0, 6) = match decode_tile_lambda_pow(0b000, SEW_pow) {
    Some(p) => p,
    None()  => return Illegal_Instruction(),
  };

  let LMUL : int = 2 ^ LMUL_pow;
  let lambda : int = 2 ^ lambda_pow;
  let W : int = zvvimx_w(op);
  let EEW_A : int = ime_div(SEW, W);
  let linesize : int = lambda * LMUL;
  let vl_val : int = unsigned(vl);

  if ime_mod(vl_val, linesize) != 0 then return Illegal_Instruction();

  let EMUL_C_pow : int = vlen_exp - SEW_pow - 2 * lambda_pow;
  if EMUL_C_pow < 0 | EMUL_C_pow > 4 then return Illegal_Instruction();
  let EMUL_C : int = 2 ^ EMUL_C_pow;

  let M : int = ime_div(vlen, SEW * lambda);
  let N : int = ime_div(vl_val, linesize);
  if N > M then return Illegal_Instruction();

  if not(check_gemm_reg_groups(vs1, vs2, vd, LMUL_pow, LMUL, EMUL_C_pow, EMUL_C))
  then return Illegal_Instruction();

  if not(check_mx_legality(SEW, lambda, W, LMUL, vd, EMUL_C, vs1, vs2))
  then return Illegal_Instruction();

  let K_eff : int = lambda * W * LMUL;
  let epr_A : int = ime_div(vlen, EEW_A);
  let epr_C : int = ime_div(vlen, SEW);
  let chunk_A : int = lambda * W;

  // Destination group vd must not overlap vs1 or vs2 (checked by check_gemm_reg_groups).
  // Buffer A and B register groups into local vectors before writing C.
  var A_regs : vector(8, vlenbits) = vector_init(zeros());
  var B_regs : vector(8, vlenbits) = vector_init(zeros());
  foreach (r from 0 to (LMUL - 1)) {
    assert(r < 8);
    A_regs[r] = V(vregidx_offset(vs1, to_bits_unsafe(r)));
    B_regs[r] = V(vregidx_offset(vs2, to_bits_unsafe(r)));
  };

  let block_size : int = if vtype[bs] == 0b1 then 16 else 32;
  let S_blocks : int = ime_div(K_eff + block_size - 1, block_size);
  let R : int = ime_div(lambda * SEW, 16);
  let v0_val : vlenbits = V(zvreg);

  var accrued_flags : bits(5) = zeros();

  // Accumulate per active C element (tail columns neither read nor written)
  foreach (j from 0 to (N - 1)) {
    foreach (i from 0 to (M - 1)) {
      let c_idx = tile_reg_idx(i * M + j, EMUL_C, lambda, epr_C);
      let c_raw = ime_read_group_elem(vd, SEW, c_idx, false);
      let (c_val, c_snan) = decode_fp(c_raw, fmt_C);
      var c_snan_pending : bool = c_snan;
      var acc : fp_internal = c_val;
      var last_rounded_c_bits : int = c_raw;
      var nan_out : bool = false;

      foreach (s from 0 to (S_blocks - 1)) {
        if not(nan_out) then {
          let (scale_exp, is_nan) = ime_read_block_scales(v0_val, i, j, s, R);
          if is_nan then {
            nan_out = true;
          } else {
            let blk_k_lo : int = s * block_size;
            let blk_k_hi : int = min(blk_k_lo + block_size, K_eff) - 1;

            var dot : int = 0;
            foreach (k from blk_k_lo to blk_k_hi) {
              let a_idx = tile_reg_idx(i * K_eff + k, LMUL, chunk_A, epr_A);
              let b_idx = tile_reg_idx(j * K_eff + k, LMUL, chunk_A, epr_A);
              let a_reg = ime_div(a_idx, epr_A);
              let b_reg = ime_div(b_idx, epr_A);
              assert(0 <= a_reg & a_reg < 8 & 0 <= b_reg & b_reg < 8);
              let a = ime_elem_from_reg(A_regs[a_reg], EEW_A, ime_mod(a_idx, epr_A), true);
              let b = ime_elem_from_reg(B_regs[b_reg], EEW_A, ime_mod(b_idx, epr_A), true);
              dot = dot + a * b;
            };

            let scaled_sum : fp_internal =
              fp_internal_scale(scale_exp, fp_internal_from_int(dot));

            let (fp_sum_bits, fp_sum_flags) =
              fp_round_to_format(scaled_sum, fmt_C, map_rm_to_fp_rnd_mode(rm));
            accrued_flags = accrued_flags | fp_sum_flags;
            let (fp_sum_val, _) = decode_fp(fp_sum_bits, fmt_C);

            if c_snan_pending then {
              accrued_flags = accrued_flags | nvFlag();
              c_snan_pending = false;
            };

            let (sum_acc, acc_nv) = fp_internal_add(acc, fp_sum_val, (rm == RM_RDN));
            if acc_nv then accrued_flags = accrued_flags | nvFlag();

            let (acc_bits, acc_flags) = fp_round_to_format(sum_acc, fmt_C, map_rm_to_fp_rnd_mode(rm));
            accrued_flags = accrued_flags | acc_flags;
            last_rounded_c_bits = acc_bits;
            let (acc_dec, _) = decode_fp(acc_bits, fmt_C);
            acc = acc_dec;
          }
        }
      };

      if nan_out then {
        ime_write_group_elem(vd, SEW, c_idx, fp_canonical_nan(fmt_C));
      } else {
        ime_write_group_elem(vd, SEW, c_idx, last_rounded_c_bits);
      }
    }
  };

  accrue_fflags(accrued_flags);
  RETIRE_SUCCESS
}

// *********************************** vfwimmacc.vv, vfqimmacc.vv, vf8wimmacc.vv ***********************************
union clause instruction = ZVVIMX_VV : (zvvimx_op, vregidx, vregidx, vregidx)

mapping clause encdec = ZVVIMX_VV(op, vs2, vs1, vd)
  <-> encdec_zvvimx_op(op) @ 0b0 @ encdec_vreg(vs2) @ encdec_vreg(vs1) @ 0b000 @ encdec_vreg(vd) @ 0b1010111
  when ime_int_mx_extension_enabled()

function clause execute ZVVIMX_VV(op, vs2, vs1, vd) =
  execute_zvvimx(op, vs2, vs1, vd)

mapping clause assembly = ZVVIMX_VV(op, vs2, vs1, vd)
  <-> zvvimx_op_mnemonic(op) ^ spc() ^ vreg_name(vd) ^ sep() ^ vreg_name(vs1) ^ sep() ^ vreg_name(vs2) ^ sep() ^ "v0.scale"
