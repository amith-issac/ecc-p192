# ECC on NIST P-192 in Verilog: from internship design to AI-assisted hardware

This repository holds two hardware designs for elliptic curve scalar
multiplication, Q = k · P on the NIST P-192 curve, the core operation of
ECDH and ECDSA. Together they show how my approach to the same problem has
changed, and where I am heading next.

— Amith Issac

## The journey

### Version 1: hand-written, C2S internship (2025) → [`v1-c2s-internship/`](v1-c2s-internship)

My first design, written by hand during the Chips to Startup (C2S) internship
at DOE CUSAT in May and June 2025. It uses affine coordinates with separate
point addition and point doubling units and a double-and-add control FSM.
At the end of the internship the datapath partly worked, but the full
192-bit run never finished and synthesis failed.

I later went back and fixed it, keeping the original architecture and module
names. The folder has the fixed design, a list of every change from the
original, and the untouched original code.

### Version 2: AI-assisted redesign (in progress) → [`v2-ai-assisted/`](v2-ai-assisted)

A redesign of the same accelerator, written with an AI coding assistant at my
request. It uses the P-192 fast reduction instead of a general modular
multiplier, one complete formula for both adding and doubling, and the same
steps for every k. It works and passes its tests, and I am still reviewing
and developing it.

### Next: AI for Verilog development (coming soon)

Building version 2 with an AI assistant, and then checking its output, is
what led to my next project: AI tools for Verilog development. More on that
soon.

## Test status

| | Version 1 | Version 2 |
|---|---|---|
| Tests | 20 values of k plus k = 0, all pass; 50 modular multiply and inverse tests pass | 1,000 field operations and 20 point multiplications, all pass |
| Simulator | Icarus Verilog 12 | Icarus Verilog 12 and its own Python checker |
| Clock cycles for one k · P | about 310,000 to 370,000 for a full-size k (depends on k) | 125,923 for every k |
| Synthesis | Yosys generic synthesis runs with no errors | Not synthesized yet |
| Vivado / FPGA | Not run | Not run |

Expected results come from Python reference code, checked against the
`cryptography` library (version 1) or separate textbook arithmetic and
published P-192 examples (version 2). There are no area or clock speed
figures for either design yet.

## Running the tests

Version 1 (needs Icarus Verilog):

```bash
cd v1-c2s-internship
./run_sim.sh
```

Version 2 (Python 3.9 or newer, or Icarus Verilog):

```bash
cd v2-ai-assisted
python scripts/p192_model.py
python scripts/check_rtl.py
cd tb
iverilog -g2005 -o ecc.vvp tb_ecc_scalar_mult.v ../rtl/*.v && vvp ecc.vvp
```

Each folder's README explains its design in more detail.

## Note

P-192 offers only about 96 bits of security and is no longer recommended for
new systems. These are learning projects, not production cryptography.

## Licence

MIT, see [LICENSE](LICENSE).
