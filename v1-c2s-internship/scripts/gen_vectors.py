#!/usr/bin/env python3
"""Make reference test vectors for the P-192 scalar multiplier.

Computes Q = k*G with plain Python big integers (affine double-and-add),
checks every result against the 'cryptography' library when it is
installed, and writes vectors.hex for the Verilog testbench:
three 192-bit hex words per vector: k, Qx, Qy,
and mod_vectors.hex for the mod_multi / mod_inv unit test.
"""
import random, sys

p  = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFFFFFFFFFFFF
a  = p - 3
b  = 0x64210519E59C80E70FA7E9AB72243049FEB8DEECC146B9B1
n  = 0xFFFFFFFFFFFFFFFFFFFFFFFF99DEF836146BC9B1B4D22831   # order of G
Gx = 0x188DA80EB03090F67CBF20EB43A18800F4FF0AFD82FF1012
Gy = 0x07192B95FFC8DA78631011ED6B24CDD573F977A11E794811

def inv(x):  return pow(x, p - 2, p)
def dbl(P):
    x, y = P
    l = (3 * x * x + a) * inv(2 * y) % p
    x3 = (l * l - 2 * x) % p
    return (x3, (l * (x - x3) - y) % p)
def add(P, Q):
    (x1, y1), (x2, y2) = P, Q
    l = (y2 - y1) * inv(x2 - x1) % p
    x3 = (l * l - x1 - x2) % p
    return (x3, (l * (x1 - x3) - y1) % p)
def mul(k):          # MSB-first double-and-add, same order as the hardware
    bits = bin(k)[2:]
    Q = (Gx, Gy)
    for bit in bits[1:]:
        Q = dbl(Q)
        if bit == '1':
            Q = add(Q, (Gx, Gy))
    return Q
def on_curve(P):
    x, y = P
    return (y * y - (x ** 3 + a * x + b)) % p == 0

random.seed(2025)
ks = [1, 2, 3, 4, 5, 7, 0xC00000000000000000000000000000000000000000000003,
      n - 1, n - 2, (1 << 191) | 1, (1 << 191)]
ks += [random.randrange(1, n) for _ in range(9)]

try:
    from cryptography.hazmat.primitives.asymmetric import ec
    def lib(k):
        pub = ec.derive_private_key(k, ec.SECP192R1()).public_key().public_numbers()
        return (pub.x, pub.y)
except Exception as e:
    print("cryptography library not usable:", e); lib = None

with open(sys.argv[1] if len(sys.argv) > 1 else "vectors.hex", "w") as f:
    for k in ks:
        Q = mul(k)
        assert on_curve(Q)
        if lib:
            assert lib(k) == Q, hex(k)
        f.write("%048x\n%048x\n%048x\n" % (k, Q[0], Q[1]))
# Vectors for the modular multiplier and inverter on their own:
# four words each: a, b, (a*b) mod p, a^-1 mod p
pairs = [(1, 1), (p - 1, p - 1), (p - 1, 2), (2, 0), (Gx, Gy)]
pairs += [(random.randrange(1, p), random.randrange(0, p)) for _ in range(45)]
with open(sys.argv[2] if len(sys.argv) > 2 else "mod_vectors.hex", "w") as f:
    for x, y in pairs:
        f.write("%048x\n%048x\n%048x\n%048x\n" % (x, y, x * y % p, inv(x)))

print("wrote", len(ks), "vectors;", "cross-checked with cryptography" if lib else "not cross-checked")
