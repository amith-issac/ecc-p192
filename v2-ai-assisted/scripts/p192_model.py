"""Reference model for the P-192 accelerator, and test vector generator.

Two independent methods are compared: textbook affine arithmetic, and the
complete projective formula that the hardware runs.

Usage: python scripts/p192_model.py    (writes tb/vectors_mul.hex and tb/vectors_point.hex)
"""

import random
from pathlib import Path

P = 2**192 - 2**64 - 1
B = 0x64210519E59C80E70FA7E9AB72243049FEB8DEECC146B9B1
N = 0xFFFFFFFFFFFFFFFFFFFFFFFF99DEF836146BC9B1B4D22831
G = (
    0x188DA80EB03090F67CBF20EB43A18800F4FF0AFD82FF1012,
    0x07192B95FFC8DA78631011ED6B24CDD573F977A11E794811,
)


def affine_add(p, q):
    """Textbook point addition. None is the point at infinity."""
    if p is None:
        return q
    if q is None:
        return p
    (x1, y1), (x2, y2) = p, q
    if x1 == x2 and (y1 + y2) % P == 0:
        return None
    if p == q:
        slope = (3 * x1 * x1 - 3) * pow(2 * y1, -1, P)
    else:
        slope = (y2 - y1) * pow(x2 - x1, -1, P)
    x3 = (slope * slope - x1 - x2) % P
    return x3, (slope * (x1 - x3) - y1) % P


def affine_mul(k, p):
    result = None
    while k:
        if k & 1:
            result = affine_add(result, p)
        p = affine_add(p, p)
        k >>= 1
    return result


# Renes, Costello, Batina 2015, algorithm 4 (a = -3): (op, destination, source, source).
# 1 = accumulator, 2 = second operand, 3 = result.
COMPLETE_ADD = [
    ("mul", "t0", "X1", "X2"), ("mul", "t1", "Y1", "Y2"), ("mul", "t2", "Z1", "Z2"),
    ("add", "t3", "X1", "Y1"), ("add", "t4", "X2", "Y2"), ("mul", "t3", "t3", "t4"),
    ("add", "t4", "t0", "t1"), ("sub", "t3", "t3", "t4"), ("add", "t4", "Y1", "Z1"),
    ("add", "X3", "Y2", "Z2"), ("mul", "t4", "t4", "X3"), ("add", "X3", "t1", "t2"),
    ("sub", "t4", "t4", "X3"), ("add", "X3", "X1", "Z1"), ("add", "Y3", "X2", "Z2"),
    ("mul", "X3", "X3", "Y3"), ("add", "Y3", "t0", "t2"), ("sub", "Y3", "X3", "Y3"),
    ("mul", "Z3", "b", "t2"), ("sub", "X3", "Y3", "Z3"), ("add", "Z3", "X3", "X3"),
    ("add", "X3", "X3", "Z3"), ("sub", "Z3", "t1", "X3"), ("add", "X3", "t1", "X3"),
    ("mul", "Y3", "b", "Y3"), ("add", "t1", "t2", "t2"), ("add", "t2", "t1", "t2"),
    ("sub", "Y3", "Y3", "t2"), ("sub", "Y3", "Y3", "t0"), ("add", "t1", "Y3", "Y3"),
    ("add", "Y3", "t1", "Y3"), ("add", "t1", "t0", "t0"), ("add", "t0", "t1", "t0"),
    ("sub", "t0", "t0", "t2"), ("mul", "t1", "t4", "Y3"), ("mul", "t2", "t0", "Y3"),
    ("mul", "Y3", "X3", "Z3"), ("add", "Y3", "Y3", "t2"), ("mul", "X3", "t3", "X3"),
    ("sub", "X3", "X3", "t1"), ("mul", "Z3", "t4", "Z3"), ("mul", "t1", "t3", "t0"),
    ("add", "Z3", "Z3", "t1"),
]


def complete_add(p, q):
    r = dict(zip(("X1", "Y1", "Z1"), p)) | dict(zip(("X2", "Y2", "Z2"), q)) | {"b": B}
    for op, dst, s1, s2 in COMPLETE_ADD:
        a, b = r[s1], r[s2]
        r[dst] = (a * b if op == "mul" else a + b if op == "add" else a - b) % P
    return r["X3"], r["Y3"], r["Z3"]


def hardware_mul(k, p):
    """Double-and-add-always, as in rtl/ecc_scalar_mult.v."""
    acc, base = (0, 1, 0), (*p, 1)
    for i in reversed(range(192)):
        acc = complete_add(acc, acc)
        added = complete_add(acc, base)
        if k >> i & 1:
            acc = added
    if acc[2] == 0:
        return None
    z_inv = pow(acc[2], P - 2, P)
    return acc[0] * z_inv % P, acc[1] * z_inv % P


def reduce_p192(c):
    """Fast reduction used by rtl/fp_mul.v, checking its bounds."""
    w = [c >> (64 * i) & (2**64 - 1) for i in range(6)]
    t = (c & (2**192 - 1)) + (w[3] << 64 | w[3]) + (w[4] << 128 | w[4] << 64)
    t += w[5] << 128 | w[5] << 64 | w[5]
    u = (t & (2**192 - 1)) + (t >> 192) * (2**64 + 1)
    assert u < 2 * P
    return u - P if u >= P else u


def main():
    rng = random.Random(192)

    # Published examples: 2G, and "Mathematical routines for the NIST prime elliptic curves" (NSA).
    two_g = (0xDAFEBF5828783F2AD35534631588A3F629A70FB16982A888,
             0xDD6BDA0D993DA0FA46B27BBC141B868F59331AFA5C7E93AB)
    s = (0xD458E7D127AE671B0C330266D246769353A012073E97ACF8,
         0x325930500D851F336BDDC050CF7FB11B5673A1645086DF3B)
    d = 0xA78A236D60BAEC0C5DD41B33A542463A8255391AF64C74EE
    ds = (0x1FAEE4205A4F669D2D0A8F25E3BCEC9A62A6952965BF6D31,
          0x5FF2CDFA508A2581892367087C696F179E7A4D7E8260FB06)
    assert affine_mul(2, G) == two_g
    assert affine_mul(d, s) == ds
    assert affine_mul(N, G) is None

    edge = [0, 1, 2, P - 1, P - 2, 2**64, 2**128 - 1, 2**191, 2**64 + 1]
    pairs = [(a, b) for a in edge for b in edge]
    pairs += [(rng.randrange(P), rng.randrange(P)) for _ in range(919)]
    for a, b in pairs:
        assert reduce_p192(a * b) == a * b % P

    ks = [0, 1, 2, 3, 123456789, N - 1, N, N + 1, 2**192 - 1, 2**191]
    cases = [(k, G) for k in ks] + [(d, s)]
    cases += [(rng.randrange(N), affine_mul(rng.randrange(1, N), G)) for _ in range(9)]
    rows = []
    for k, point in cases:
        expected = affine_mul(k, point)
        assert hardware_mul(k, point) == expected
        x, y = expected or (0, 0)
        rows.append(f"{int(expected is None):x}{k:048x}{point[0]:048x}{point[1]:048x}{x:048x}{y:048x}")

    tb = Path(__file__).resolve().parent.parent / "tb"
    (tb / "vectors_mul.hex").write_bytes(
        "".join(f"{a:048x}{b:048x}{a * b % P:048x}\n" for a, b in pairs).encode())
    (tb / "vectors_point.hex").write_bytes(("\n".join(rows) + "\n").encode())
    print(f"model checks passed; wrote {len(pairs)} field and {len(rows)} point vectors")


if __name__ == "__main__":
    main()
