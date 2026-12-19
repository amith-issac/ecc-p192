# Version 1: C2S internship design, bugs fixed

This is Amith Issac's ECC design from the C2S (Chips to Startup) internship
at DOE CUSAT, with its bugs fixed. It computes **Q = k · G** on the NIST
P-192 curve, where G is the standard base point and k is a 192-bit scalar.
The original architecture and module names are kept:
`top_module`, `ecc_params`, `ecc_fsm`, `point_add`, `point_double`,
`mod_multi`, `mod_sub`, `mod_inv`, `mod_add`.

The original code is kept untouched in `original/original_design.v`
(text taken from the internship's Word file, with all modules in one file).

## Result

| Check | Result |
|---|---|
| Full k·G, 20 test values of k + k = 0 (Icarus Verilog) | **21 / 21 pass** |
| `mod_multi` and `mod_inv` alone, 50 random values each | **50 / 50 pass** |
| Yosys generic synthesis (`synth/synth.ys`) | Completes with no errors or warnings, no latches, `check -assert` clean |
| Gate-level simulation of the Yosys netlist | Correct for k = 1, 2, 3, 4 (stopped there because gate-level simulation is slow) |
| Vivado | **Not run** |

The expected answers come from `scripts/gen_vectors.py`, which computes k·G
with Python big integers and checks every one against the `cryptography`
library's P-192 (`SECP192R1`) implementation. The test values include
k = 1, 2, 3, 4, 5, 7, the k from the original testbench
(`0xC000…0003`), n−1 and n−2 (n is the order of G), 2^191, 2^191+1,
and 9 random values. Full log: `tb/top_sim_result.txt`. Yosys log: `synth/yosys_log.txt`.

A run takes about 310,000 to 370,000 clock cycles for a full-size k
(about 2,400 for k = 3). Timing (maximum clock frequency) and FPGA/ASIC area
have **not** been measured. Yosys's generic synthesis reports about 77,000
generic gates and flip-flops, but that is not a real FPGA or chip area figure.

## How it works

`ecc_fsm` runs left-to-right double-and-add:

```
find the highest 1 bit of k;  Q = G
for every lower bit i, down to bit 0:
    Q = 2Q                (point_double)
    if k[i] == 1:  Q = Q + G   (point_add)
```

Points are in affine coordinates (x, y). Every point operation needs one
modular inverse and three or four modular multiplications:

* **mod_multi**: interleaved shift-and-add multiplication, one bit of b per
  clock: `r = 2r mod p; if b[i]: r = r + a mod p`. 192 clocks per multiply.
* **mod_inv**: binary extended Euclidean algorithm (Hankerson, Menezes and
  Vanstone, *Guide to Elliptic Curve Cryptography*, Algorithm 2.22). One
  shift or subtract per clock, at most about 415 clocks in the tests.
* **mod_add / mod_sub**: combinational, one add/subtract and one correction.

`point_add` and `point_double` are small state machines that run their
formula one step at a time on one shared multiplier and one inverter, with a
`start` pulse in and a `done` pulse out.

### Interface (`top_module`)

| Port | Meaning |
|---|---|
| `clk`, `reset` | Clock, active-high asynchronous reset |
| `start` | Pulse high for one clock with `k` valid to begin |
| `k[191:0]` | Scalar, must be 1 … n−1 |
| `done` | High when the result is ready; stays high until the next `start` |
| `Px_out`, `Py_out` | Result k·G. For k = 0 the output is (0, 0), standing for the point at infinity |

## How to run

Needs Icarus Verilog (`iverilog`, `vvp`).

```
./run_sim.sh
```

or by hand:

```
cd tb
iverilog -g2005 -o top.vvp top_module_tb.v ../rtl/*.v
vvp top.vvp
```

To make new test values: `python3 scripts/gen_vectors.py tb/vectors.hex tb/mod_vectors.hex`
(the cross-check needs `pip install cryptography`).

In Vivado: add `rtl/*.v` as design sources, `tb/top_module_tb.v` as the
simulation source, and put `vectors.hex` where the simulator runs (or give
`$readmemh` the full path). Simulation takes a while because a full k needs
over 300,000 clocks per test value.

Synthesis check with Yosys: `cd synth && yosys synth.ys`.

## Changes from the original

**top_module**
1. `done_add` and `done_double` were used in the FSM port list before they
   were declared, then declared later as `reg`. They are now declared as
   wires at the top.
2. The input `k` was never used: there was no register for it and `load_k`
   went nowhere. `k` is now stored in `k_reg` on `load_k`, and the current
   bit `k_reg[bit_index]` goes to the FSM.
3. The point added was wrong: on bit 191 it added G to G, and on every other
   bit it added Q to Q. Adding a point to itself makes x2 − x1 = 0, so the
   addition formula divides by zero. Double-and-add must always add the base
   point G, so `point_add` now gets (Px, Py) and (Gx, Gy).
4. `done_add` / `done_double` were faked one clock after start, and Q was
   overwritten on every clock that `start_add` / `start_double` was high.
   Q is now updated once, on the real `done` pulse of each unit.

**ecc_fsm**
5. The FSM never looked at k; it doubled and added on every bit. It now adds
   only when the current bit is 1.
6. It started with Q = G at bit 191, which is only right if bit 191 of k is
   1. A new `FIND_MSB` state skips leading zeros first.
7. Bit 0 was never processed: the FSM checked `bit_index == 0` and stopped
   before working on that bit, and the index only moved down in
   `POINT_ADD`. The index now moves down once per bit, and `NEXT_BIT` checks
   for 0 after the bit is done.
8. `start_add` / `start_double` are now one-clock pulses, with
   `WAIT_ADD` / `WAIT_DOUBLE` states that wait for the units' `done`.
9. k = 0 is detected and finishes straight away. `DONE` now goes back to
   `LOAD` on a new `start` (before, only a reset left it).

**point_add**
10. One wire, `temp`, was driven by three instances (λ² − x1, x1 − x3 and
    λ·(x1 − x3)), and one of them used `temp` as its own input. That is
    three drivers on one net plus a combinational loop. In simulation the
    output went to `x`; Yosys reported conflicting drivers and 384 logic
    loops. Each value now has its own wire.
11. Made sequential (start/done) to work with the new multiplier and
    inverter.

**point_double**
12. λ was set to inv(2y) only. The numerator 3x² + a was computed but never
    used. λ is now (3x² + a) · inv(2y).
13. 3x², 2y and 2x are now built with `mod_add` (x + x + x) instead of full
    multipliers by the constants 3 and 2.
14. Made sequential (start/done), like `point_add`.

**mod_multi**
15. `(a*b) % p` needs a 192×192 multiplier and a 384-bit divider in one
    clock, which is not practical to synthesize. Replaced by the 192-clock
    shift-and-add version above.

**mod_inv**
16. The inverse was a simulation-only function (a `while` loop with `/` and
    `*`) and was replaced by `0` under `SYNTHESIS`, so a synthesized chip
    could never give the right answer. Replaced by the binary extended
    Euclidean algorithm, which uses only shifts, subtracts and compares.

**ecc_params**
17. The constants were set in an `initial` block on output regs. They are now
    constant `assign`s, which every synthesis tool handles the same way. The
    Montgomery comments are kept as they were (they are not used). The line
    `p_inv = -pow(p, -1, R) % rcmos` looks like a typo for `% R`.

**Testbench**
18. The old testbench forced `uut.FSM.bit_index` to 0 to make the run stop
    and never compared the result with an expected value. The new
    `top_module_tb.v` runs 20 values of k plus k = 0 and compares each result
    with the Python reference. `tb_mod_ops.v` tests the multiplier and
    inverter on their own.

**Checked and left unchanged:** `mod_add` and `mod_sub`. Both are correct as
long as their inputs are already below p, which is true everywhere in the
design. (In `mod_sub` the 193-bit difference puts the borrow in bit 192, so
`diff[192] == 1` means a < b.)

## Known limits

* k must be between 1 and n − 1. In that range the addition never meets
  Q = ±G and doubling never meets y = 0, so the affine formulas never divide
  by zero. For k ≥ n this is not guaranteed.
* The run time depends on the bits of k (an add only happens on 1 bits), so
  it is not constant-time. A real crypto chip would need a constant-time
  method (for example the Montgomery ladder) to avoid timing side channels.
* Each point unit has its own multiplier and inverter (two of each). Sharing
  one of each would save area at the cost of more control logic.
* Projective coordinates would avoid the inverse in every step and run
  faster; affine was kept because the original design used it.
