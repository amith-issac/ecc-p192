# Version 2: AI-assisted redesign (work in progress)

Verilog hardware that multiplies a point on the NIST P-192 curve by a 192-bit number: `(rx, ry) = k * (px, py)`. This is the core operation of ECDH and ECDSA.

> **Status:** working, and still being developed. All test vectors pass in the included Python checker and in Icarus Verilog (1,000 field operations and 20 point multiplications, run on 19 December 2026). The design has **not yet been run in Vivado, synthesized, or tested on an FPGA**, so there are no area or clock speed figures.

This version was written with an AI coding assistant at Amith's request, as a cleaner and faster take on the same problem as [version 1](../v1-c2s-internship). Amith is reviewing it and developing it further.

This is a learning project. P-192 offers only about 96 bits of security and is no longer recommended for new systems.

## Design

| File | What it does |
|---|---|
| [`rtl/fp_addsub.v`](rtl/fp_addsub.v) | Modular add and subtract, combinational |
| [`rtl/fp_mul.v`](rtl/fp_mul.v) | Modular multiply in 16 cycles: nine 64x64 products, then the NIST fast reduction |
| [`rtl/ecc_scalar_mult.v`](rtl/ecc_scalar_mult.v) | Top level: register file, microcode and control |

- **No Montgomery form.** The P-192 prime is `2^192 - 2^64 - 1`, so a product can be reduced with a few additions.
- **One formula for everything.** Doubling and adding both use the complete addition formula of Renes, Costello and Batina. It has no special cases, so `k = 0`, `k` at or above the group order and the point at infinity all work.
- **Same steps for every `k`.** Each bit does a doubling and an addition, and the sum is kept or dropped. One multiplication takes 125,924 cycles (about 1.26 ms if it ran at 100 MHz). Power and electromagnetic leakage have not been studied.
- **One inversion**, at the end, using Fermat's little theorem on the same multiplier.

### Interface

Pulse `start` for one clock while `busy` is low. `valid` pulses when `rx`, `ry` and `infinity` are ready. Reset (`rst_n`) is synchronous and active low.

The input point must be on the curve with coordinates below the prime. **The hardware does not check this**; a real system must, because invalid points can leak the key.

## Checking it

With Python 3.9 or newer and nothing else installed:

```bash
python scripts/p192_model.py   # checks the maths and regenerates the vectors
python scripts/check_rtl.py    # runs rtl/ against the vectors, about a minute
```

The vectors are 1,000 field operations and 20 point multiplications, including `k = 0`, values around the group order and published P-192 examples. The expected results come from separate textbook arithmetic.

`check_rtl.py` is a small simulator for the Verilog subset used here. It has no unknown (`X`) values or timing, so it does not replace a real simulator.

The testbenches in `tb/` are for a standard simulator. With Icarus Verilog (both pass):

```bash
cd tb
iverilog -g2005 -o mul.vvp tb_fp_mul.v ../rtl/*.v && vvp mul.vvp
iverilog -g2005 -o ecc.vvp tb_ecc_scalar_mult.v ../rtl/*.v && vvp ecc.vvp
```

In Vivado, add `rtl/` as design sources and `tb/` (including the `.hex` files) as simulation sources.

## Background

This is a redesign of the 2025 C2S internship project in [`../v1-c2s-internship`](../v1-c2s-internship). It shares no code with version 1.

## References

- J. Renes, C. Costello, L. Batina. [Complete addition formulas for prime order elliptic curves](https://eprint.iacr.org/2015/1060), 2015. Algorithm 4.
- NIST FIPS 186-4, Digital Signature Standard: curve parameters and fast reduction.
- NSA, Mathematical routines for the NIST prime elliptic curves: example values.
