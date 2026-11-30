// =======================================================================================
// This Sail RISC-V architecture model, comprising all files and
// directories except where otherwise noted is subject the BSD
// two-clause license in the LICENSE file.
//
// SPDX-License-Identifier: BSD-2-Clause
// =======================================================================================

// Matrix tile loads and stores: order-preserving (Zvvmtls) and transposing
// (Zvvmttls).

mapping encdec_tile_ls_order : tile_ls_order <-> bits(2) = {
  TILE_ORDERED    <-> 0b00,
  TILE_TRANSPOSED <-> 0b01,
}

function tile_ls_order_enabled(order : tile_ls_order) -> bool =
  match order {
    TILE_ORDERED    => currentlyEnabled(Ext_Zvvmtls),
    TILE_TRANSPOSED => currentlyEnabled(Ext_Zvvmttls),
  }

// The optional immediate lambda operand, e.g. "L4".
mapping maybe_tile_lambda : string <-> bits(3) = {
  ""            <-> 0b000,
  sep() ^ "L1"  <-> 0b001,
  sep() ^ "L2"  <-> 0b010,
  sep() ^ "L4"  <-> 0b011,
  sep() ^ "L8"  <-> 0b100,
  sep() ^ "L16" <-> 0b101,
  sep() ^ "L32" <-> 0b110,
  sep() ^ "L64" <-> 0b111,
}

private function execute_tile_ls(
  is_load : bool,
  order : tile_ls_order,
  lambda_imm : bits(3),
  vm : bits(1),
  rs2 : regidx,
  rs1 : regidx,
  vreg : vregidx,
) -> ExecutionResult = {
  if not(valid_vtype()) then return Illegal_Instruction();

  let SEW_pow = get_sew_pow();
  let SEW = get_sew();
  let SEW_bytes = get_sew_bytes();
  let LMUL_pow : range(0, 3) = match decode_ime_lmul_pow() {
    Some(p) => p,
    None()  => return Illegal_Instruction(),
  };
  let lambda_pow : range(0, 6) = match decode_tile_lambda_pow(lambda_imm, SEW_pow) {
    Some(p) => p,
    None()  => return Illegal_Instruction(),
  };
  let LMUL = 2 ^ LMUL_pow;
  let lambda = 2 ^ lambda_pow;
  let linesize = lambda * LMUL;
  let elems_per_reg = 2 ^ max(0, vlen_exp - SEW_pow);
  let num_elem = get_num_elem(LMUL_pow, SEW);
  let vl_val = unsigned(vl);

  if ime_mod(vl_val, linesize) != 0 |
     not(valid_reg_group(vreg, LMUL_pow)) |
     (is_load & not(valid_rd_mask(vreg, vm))) |
     illegal_vstart(VSTART_LOAD_STORE, num_elem, LMUL_pow)
  then return Illegal_Instruction();

  // A zero leading dimension selects the natural one for the transfer.
  let LD : int = match (unsigned(X(rs2)), order) {
    (0, TILE_ORDERED)    => linesize,
    (0, TILE_TRANSPOSED) => ime_div(elems_per_reg, lambda),
    (ld, _)              => ld,
  };

  let 'n = num_elem;
  let vm_val : bits('n) = read_vmask(num_elem, vm, zvreg);
  let start = unsigned(vstart);

  foreach (i from 0 to (num_elem - 1)) {
    // Prestart, tail and masked-off elements are not accessed. Tile loads
    // leave them undisturbed regardless of vta and vma.
    if start <= i & i < vl_val & vm_val[i] == 0b1 then {
      set_vstart(to_bits_unsafe(i));
      let mem_off : int = match order {
        TILE_ORDERED    => ime_div(i, linesize) * LD + ime_mod(i, linesize),
        TILE_TRANSPOSED => ime_mod(i, linesize) * LD + ime_div(i, linesize),
      };
      let offset : xlenbits = to_bits_unsafe(mem_off * SEW_bytes);
      let reg_idx = tile_reg_idx(i, LMUL, lambda, elems_per_reg);
      let reg_idx : nat = if reg_idx >= 0 then reg_idx else internal_error(__FILE__, __LINE__, "negative tile element index");
      if is_load then {
        match vmem_read(rs1, offset, SEW_bytes, Load(Vector), false, false, false) {
          Ok(elem) => write_single_element(SEW_bytes * 8, reg_idx, vreg, elem),
          Err(e)   => return e,
        }
      } else {
        let data = read_single_element(SEW_bytes * 8, reg_idx, vreg);
        match vmem_write(rs1, offset, SEW_bytes, data, Store(Vector), false, false, false) {
          Ok(true)  => (),
          Ok(false) => internal_error(__FILE__, __LINE__, "store got false from vmem_write"),
          Err(e)    => return e,
        }
      }
    }
  };

  set_vstart(zeros());
  RETIRE_SUCCESS
}

// *********************************** vmtl.v, vmttl.v ***********************************
union clause instruction = VMTLTYPE : (tile_ls_order, bits(3), bits(1), regidx, regidx, vregidx)

mapping clause encdec = VMTLTYPE(order, lambda, vm, rs2, rs1, vd)
  <-> lambda @ 0b1 @ encdec_tile_ls_order(order) @ vm @ encdec_reg(rs2) @ encdec_reg(rs1) @ 0b111 @ encdec_vreg(vd) @ 0b0000111
  when tile_ls_order_enabled(order)

function clause execute VMTLTYPE(order, lambda, vm, rs2, rs1, vd) =
  execute_tile_ls(true, order, lambda, vm, rs2, rs1, vd)

mapping tile_load_mnemonic : tile_ls_order <-> string = {
  TILE_ORDERED    <-> "vmtl.v",
  TILE_TRANSPOSED <-> "vmttl.v",
}

mapping clause assembly = VMTLTYPE(order, lambda, vm, rs2, rs1, vd)
  <-> tile_load_mnemonic(order) ^ spc() ^ vreg_name(vd) ^ sep() ^ "(" ^ reg_name(rs1) ^ ")" ^ sep() ^ reg_name(rs2) ^ maybe_tile_lambda(lambda) ^ maybe_vmask(vm)

// *********************************** vmts.v, vmtts.v ***********************************
union clause instruction = VMTSTYPE : (tile_ls_order, bits(3), bits(1), regidx, regidx, vregidx)

mapping clause encdec = VMTSTYPE(order, lambda, vm, rs2, rs1, vs3)
  <-> lambda @ 0b1 @ encdec_tile_ls_order(order) @ vm @ encdec_reg(rs2) @ encdec_reg(rs1) @ 0b111 @ encdec_vreg(vs3) @ 0b0100111
  when tile_ls_order_enabled(order)

function clause execute VMTSTYPE(order, lambda, vm, rs2, rs1, vs3) =
  execute_tile_ls(false, order, lambda, vm, rs2, rs1, vs3)

mapping tile_store_mnemonic : tile_ls_order <-> string = {
  TILE_ORDERED    <-> "vmts.v",
  TILE_TRANSPOSED <-> "vmtts.v",
}

mapping clause assembly = VMTSTYPE(order, lambda, vm, rs2, rs1, vs3)
  <-> tile_store_mnemonic(order) ^ spc() ^ vreg_name(vs3) ^ sep() ^ "(" ^ reg_name(rs1) ^ ")" ^ sep() ^ reg_name(rs2) ^ maybe_tile_lambda(lambda) ^ maybe_vmask(vm)
