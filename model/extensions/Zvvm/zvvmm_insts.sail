// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Integer matrix multiply-accumulate instructions (Zvvmm family).

mapping encdec_zvvmm_op : zvvmm_op <-> bits(6) = {
  ZVVMM_VMMACC   <-> 0b111000,
  ZVVMM_VWMMACC  <-> 0b111001,
  ZVVMM_VQMMACC  <-> 0b111010,
  ZVVMM_V8WMMACC <-> 0b111011,
}

mapping zvvmm_op_mnemonic : zvvmm_op <-> string = {
  ZVVMM_VMMACC   <-> "vmmacc.vv",
  ZVVMM_VWMMACC  <-> "vwmmacc.vv",
  ZVVMM_VQMMACC  <-> "vqmmacc.vv",
  ZVVMM_V8WMMACC <-> "v8wmmacc.vv",
}

function zvvmm_w(op : zvvmm_op) -> int =
  match op {
    ZVVMM_VMMACC   => 1,
    ZVVMM_VWMMACC  => 2,
    ZVVMM_VQMMACC  => 4,
    ZVVMM_V8WMMACC => 8,
  }

// Map the operation and SEW to the required individual integer extension.
// Rows not listed correspond to reserved encodings in tbl-int-encoding-map.
function zvvmm_required_ext(op : zvvmm_op, SEW : int) -> option(extension) =
  match (op, SEW) {
    (ZVVMM_VMMACC, 8)   => Some(Ext_Zvvi8mm),
    (ZVVMM_VMMACC, 16)  => Some(Ext_Zvvi16mm),
    (ZVVMM_VMMACC, 32)  => Some(Ext_Zvvi32mm),
    (ZVVMM_VMMACC, 64)  => Some(Ext_Zvvi64mm),

    (ZVVMM_VWMMACC, 8)  => Some(Ext_Zvvi4i8mm),
    (ZVVMM_VWMMACC, 16) => Some(Ext_Zvvi8i16mm),
    (ZVVMM_VWMMACC, 32) => Some(Ext_Zvvi16i32mm),
    (ZVVMM_VWMMACC, 64) => Some(Ext_Zvvi32i64mm),

    (ZVVMM_VQMMACC, 16) => Some(Ext_Zvvi4i16mm),
    (ZVVMM_VQMMACC, 32) => Some(Ext_Zvvi8i32mm),
    (ZVVMM_VQMMACC, 64) => Some(Ext_Zvvi16i64mm),

    (ZVVMM_V8WMMACC, 32) => Some(Ext_Zvvi4i32mm),
    (ZVVMM_V8WMMACC, 64) => Some(Ext_Zvvi8i64mm),

    _ => None()
  }

private function execute_zvvmm(
  op  : zvvmm_op,
  vs2 : vregidx,
  vs1 : vregidx,
  vd  : vregidx
) -> ExecutionResult = {
  if not(valid_vtype()) then return Illegal_Instruction();
  if unsigned(vstart) != 0 then return Illegal_Instruction();

  let SEW_pow : range(3, 6) = get_sew_pow();
  let SEW : int = get_sew();

  let req_ext : extension = match zvvmm_required_ext(op, SEW) {
    Some(ext) => ext,
    None()    => return Illegal_Instruction(),
  };
  if not(currentlyEnabled(req_ext)) then return Illegal_Instruction();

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
  let W : int = zvvmm_w(op);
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

  let K_eff : int = lambda * W * LMUL;
  let epr_A : int = ime_div(vlen, EEW_A);
  let epr_C : int = ime_div(vlen, SEW);

  let signed_A : bool = vtype[altfmt_A] == 0b0;
  let signed_B : bool = vtype[altfmt_B] == 0b0;

  // Destination group vd must not overlap vs1 or vs2 (checked by check_gemm_reg_groups).
  // We buffer A and B register groups into local vectors before writing C.
  var A_regs : vector(8, vlenbits) = vector_init(zeros());
  var B_regs : vector(8, vlenbits) = vector_init(zeros());
  foreach (r from 0 to (LMUL - 1)) {
    assert(r < 8);
    A_regs[r] = V(vregidx_offset(vs1, to_bits_unsafe(r)));
    B_regs[r] = V(vregidx_offset(vs2, to_bits_unsafe(r)));
  };

  // C[i, j] += sum_k A[i, k] * B[j, k] for the active columns j < N, modulo
  // 2 ^ SEW. The C tail columns are neither read nor written.
  //
  // Element k of an A or B row is in register k / (lambda * W) of the group.
  // This follows the storage format (tile loads at SEW, with W narrow
  // elements packed per SEW element); matching spec pseudocode mat_A_idx
  // and mat_B_idx (spec 4794-4811).
  let chunk_A = lambda * W;
  foreach (j from 0 to (N - 1)) {
    foreach (i from 0 to (M - 1)) {
      var dot : int = 0;
      foreach (k from 0 to (K_eff - 1)) {
        let a_idx = tile_reg_idx(i * K_eff + k, LMUL, chunk_A, epr_A);
        let b_idx = tile_reg_idx(j * K_eff + k, LMUL, chunk_A, epr_A);
        let a_reg = ime_div(a_idx, epr_A);
        let b_reg = ime_div(b_idx, epr_A);
        assert(0 <= a_reg & a_reg < 8 & 0 <= b_reg & b_reg < 8);
        let a = ime_elem_from_reg(A_regs[a_reg], EEW_A, ime_mod(a_idx, epr_A), signed_A);
        let b = ime_elem_from_reg(B_regs[b_reg], EEW_A, ime_mod(b_idx, epr_A), signed_B);
        dot = dot + a * b;
      };
      let c_idx = tile_reg_idx(i * M + j, EMUL_C, lambda, epr_C);
      ime_write_group_elem(vd, SEW, c_idx, ime_read_group_elem(vd, SEW, c_idx, true) + dot);
    }
  };

  RETIRE_SUCCESS
}

// *********************************** vmmacc.vv, vwmmacc.vv, vqmmacc.vv, v8wmmacc.vv ***********************************
union clause instruction = ZVVMM_VV : (zvvmm_op, vregidx, vregidx, vregidx)

mapping clause encdec = ZVVMM_VV(op, vs2, vs1, vd)
  <-> encdec_zvvmm_op(op) @ 0b1 @ encdec_vreg(vs2) @ encdec_vreg(vs1) @ 0b000 @ encdec_vreg(vd) @ 0b1010111
  when ime_integer_extension_enabled()

function clause execute ZVVMM_VV(op, vs2, vs1, vd) =
  execute_zvvmm(op, vs2, vs1, vd)

mapping clause assembly = ZVVMM_VV(op, vs2, vs1, vd)
  <-> zvvmm_op_mnemonic(op) ^ spc() ^ vreg_name(vd) ^ sep() ^ vreg_name(vs1) ^ sep() ^ vreg_name(vs2)
