"""Run the files in rtl/ against the test vectors using only Python.

This is a small cycle-based simulator for the Verilog subset used in rtl/:
one clock, unsigned values, assign, always @(*), always @(posedge clk), case and
module instances. It follows Verilog's width rules and stops on undeclared names,
port width mismatches and truncating assignments. It has no X or Z values and no timing, so it
does not replace a real simulator. Registers start with random values so that a
missing reset shows up as a wrong result.

Usage: python scripts/check_rtl.py [number of point vectors]
"""

import random
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOKEN = re.compile(
    r"\s*(\d+'[bdh][0-9a-fA-F_]+|\d+|[A-Za-z_]\w*|<=|>=|==|!=|&&|\|\||<<|>>|[-+*&|^~!<>=?:;,.(){}\[\]@#])")
PRECEDENCE = [["||"], ["&&"], ["|"], ["^"], ["&"], ["==", "!="], ["<", "<=", ">", ">="],
              ["<<", ">>"], ["+", "-"], ["*"]]
LOGICAL = {"||", "&&", "==", "!=", "<", "<=", ">", ">="}


def mask(width):
    return (1 << width) - 1


class Module:
    """Parsed module: declarations, continuous assigns, always blocks, instances."""

    def __init__(self, text):
        text = re.sub(r"//[^\n]*|`[^\n]*", "", text)
        self.t, pos = [], 0
        text = text.rstrip()
        while pos < len(text):
            m = TOKEN.match(text, pos)
            if not m:
                raise SyntaxError(f"cannot read: {text[pos:pos + 40]!r}")
            self.t.append(m[1])
            pos = m.end()
        self.i = 0
        self.width, self.depth, self.const, self.ports = {}, {}, {}, {}
        self.assigns, self.comb, self.seq, self.instances = [], [], [], []
        self.parse()

    def peek(self):
        return self.t[self.i]

    def next(self, expected=None):
        token = self.t[self.i]
        if expected and token != expected:
            raise SyntaxError(f"expected {expected}, got {' '.join(self.t[self.i:self.i + 8])}")
        self.i += 1
        return token

    def accept(self, token):
        if self.peek() == token:
            self.i += 1
            return True
        return False

    def number(self):
        return self.const_value(self.expr())

    def const_value(self, e):
        if e[0] == "num":
            return e[1]
        raise SyntaxError("constant expected")

    def range(self):
        if not self.accept("["):
            return 1
        high = self.number()
        self.next(":")
        assert self.number() == 0
        self.next("]")
        return high + 1

    def parse(self):
        self.next("module")
        self.name = self.next()
        self.next("(")
        while True:
            direction = self.next()
            assert direction in ("input", "output")
            assert self.next() in ("wire", "reg")
            width = self.range()
            name = self.next()
            self.width[name], self.ports[name] = width, direction
            if not self.accept(","):
                break
        self.next(")")
        self.next(";")
        while not self.accept("endmodule"):
            token = self.next()
            if token == "localparam":
                width = self.range()
                while True:
                    name = self.next()
                    self.next("=")
                    self.const[name] = (self.number(), width)
                    if not self.accept(","):
                        break
                self.next(";")
            elif token in ("wire", "reg"):
                width = self.range()
                while True:
                    name = self.next()
                    assert name not in self.width, f"{name} declared twice"
                    self.width[name] = width
                    if token == "wire" and self.accept("="):
                        self.assigns.append((("id", name), self.expr()))
                    elif self.accept("["):
                        assert self.number() == 0
                        self.next(":")
                        self.depth[name] = self.number() + 1
                        self.next("]")
                    if not self.accept(","):
                        break
                self.next(";")
            elif token == "assign":
                target = self.primary()
                self.next("=")
                self.assigns.append((target, self.expr()))
                self.next(";")
            elif token == "always":
                self.next("@")
                self.next("(")
                if self.accept("*"):
                    self.next(")")
                    self.comb.append(self.statement())
                else:
                    self.next("posedge")
                    self.next("clk")
                    self.next(")")
                    self.seq.append(self.statement())
            else:
                name, connections = self.next(), {}
                self.next("(")
                while True:
                    self.next(".")
                    port = self.next()
                    self.next("(")
                    connections[port] = self.expr()
                    self.next(")")
                    if not self.accept(","):
                        break
                self.next(")")
                self.next(";")
                self.instances.append((token, name, connections))

    def statement(self):
        if self.accept("begin"):
            body = []
            while not self.accept("end"):
                body.append(self.statement())
            return ("block", body)
        if self.accept("if"):
            self.next("(")
            condition = self.expr()
            self.next(")")
            yes = self.statement()
            return ("if", condition, yes, self.statement() if self.accept("else") else ("block", []))
        if self.accept("case"):
            self.next("(")
            subject = self.expr()
            self.next(")")
            items, default = [], None
            while not self.accept("endcase"):
                if self.accept("default"):
                    self.next(":")
                    default = self.statement()
                else:
                    label = self.expr()
                    self.next(":")
                    items.append((label, self.statement()))
            assert default, "case without default"
            return ("case", subject, items, default)
        target = self.primary()
        op = self.next()
        assert op in ("=", "<=")
        value = self.expr()
        self.next(";")
        return (op, target, value)

    def expr(self):
        condition = self.binary(0)
        if self.accept("?"):
            yes = self.expr()
            self.next(":")
            return ("?", condition, yes, self.expr())
        return condition

    def binary(self, level):
        if level == len(PRECEDENCE):
            return self.unary()
        left = self.binary(level + 1)
        while self.peek() in PRECEDENCE[level]:
            left = ("op", self.next(), left, self.binary(level + 1))
        return left

    def unary(self):
        if self.peek() in ("~", "!"):
            return (self.next(), self.unary())
        return self.primary()

    def primary(self):
        token = self.next()
        if token == "(":
            e = self.expr()
            self.next(")")
            return e
        if token == "{":
            parts = [self.expr()]
            while self.accept(","):
                parts.append(self.expr())
            self.next("}")
            return ("cat", parts)
        if "'" in token:
            size, rest = token.split("'")
            value = int(rest[1:].replace("_", ""), {"b": 2, "d": 10, "h": 16}[rest[0]])
            assert value <= mask(int(size)), token
            return ("num", value, int(size))
        if token.isdigit():
            return ("num", int(token), 32)
        if token in self.const:
            return ("num", *self.const[token])
        if token not in self.width:
            raise NameError(f"{self.name}: {token} is not declared")
        if self.accept("["):
            first = self.expr()
            if self.accept(":"):
                low = self.number()
                self.next("]")
                high = self.const_value(first)
                assert low <= high < self.width[token], f"{token}[{high}:{low}]"
                return ("slice", token, high, low)
            self.next("]")
            return ("index", token, first)
        return ("id", token)


class Simulator:
    """Flattens the design into one Python function per phase."""

    def __init__(self, modules, top):
        self.modules, self.top = modules, top
        self.nodes, self.seq, self.state, self.drivers = [], [], {}, {}
        self.flatten(modules[top], "")
        self.build()

    # -- expressions: self-determined width, then code at a context width --
    def width(self, m, e):
        kind = e[0]
        if kind == "num":
            return e[2]
        if kind == "id":
            assert e[1] not in m.depth
            return m.width[e[1]]
        if kind == "slice":
            return e[2] - e[3] + 1
        if kind == "index":
            return m.width[e[1]] if e[1] in m.depth else 1
        if kind == "cat":
            return sum(self.width(m, p) for p in e[1])
        if kind == "~":
            return self.width(m, e[1])
        if kind == "!":
            return 1
        if kind == "?":
            return max(self.width(m, e[2]), self.width(m, e[3]))
        if e[1] in LOGICAL:
            return 1
        if e[1] in ("<<", ">>"):
            return self.width(m, e[2])
        return max(self.width(m, e[2]), self.width(m, e[3]))

    def code(self, m, p, e, w, reads):
        kind = e[0]
        if kind == "num":
            return str(e[1])
        if kind in ("id", "slice", "index"):
            name = p + e[1]
            reads.add(name)
            if kind == "id":
                return name
            if kind == "slice":
                return f"({name} >> {e[3]} & {mask(e[2] - e[3] + 1)})"
            index = self.code(m, p, e[2], self.width(m, e[2]), reads)
            return f"{name}[{index}]" if e[1] in m.depth else f"({name} >> {index} & 1)"
        if kind == "cat":
            out, shift = [], 0
            for part in reversed(e[1]):
                pw = self.width(m, part)
                out.append(f"({self.code(m, p, part, pw, reads)} << {shift})")
                shift += pw
            return "(" + " | ".join(out) + ")"
        if kind == "~":
            return f"({self.code(m, p, e[1], w, reads)} ^ {mask(w)})"
        if kind == "!":
            return f"int(not {self.code(m, p, e[1], self.width(m, e[1]), reads)})"
        if kind == "?":
            condition = self.code(m, p, e[1], self.width(m, e[1]), reads)
            return (f"({self.code(m, p, e[2], w, reads)} if {condition} "
                    f"else {self.code(m, p, e[3], w, reads)})")
        op = e[1]
        if op in ("&&", "||"):
            a, b = (self.code(m, p, x, self.width(m, x), reads) for x in e[2:])
            return f"int(bool({a}) {'and' if op == '&&' else 'or'} bool({b}))"
        if op in LOGICAL:
            inner = max(self.width(m, e[2]), self.width(m, e[3]))
            a, b = (self.code(m, p, x, inner, reads) for x in e[2:])
            return f"int({a} {op} {b})"
        a = self.code(m, p, e[2], w, reads)
        b = self.code(m, p, e[3], self.width(m, e[3]) if op in ("<<", ">>") else w, reads)
        return f"({a} {op} {b} & {mask(w)})" if op in ("+", "-", "*", "<<") else f"({a} {op} {b})"

    def value(self, m, p, e, target_width, reads, where):
        own = self.width(m, e)
        assert own <= target_width, f"{where}: {own}-bit value assigned to {target_width} bits"
        return self.code(m, p, e, target_width, reads)

    def statements(self, m, p, s, depth, reads, writes, clocked):
        pad = "    " * depth
        kind = s[0]
        if kind == "block":
            lines = [x for item in s[1]
                     for x in self.statements(m, p, item, depth, reads, writes, clocked)]
            return lines or [pad + "pass"]
        if kind == "if":
            condition = self.code(m, p, s[1], self.width(m, s[1]), reads)
            return ([f"{pad}if {condition}:"]
                    + self.statements(m, p, s[2], depth + 1, reads, writes, clocked)
                    + [f"{pad}else:"]
                    + self.statements(m, p, s[3], depth + 1, reads, writes, clocked))
        if kind == "case":
            w = max(self.width(m, e) for e in [s[1]] + [label for label, _ in s[2]])
            lines = [f"{pad}_s = {self.code(m, p, s[1], w, reads)}"]
            for n, (label, body) in enumerate(s[2]):
                lines.append(f"{pad}{'el' if n else ''}if _s == {self.code(m, p, label, w, reads)}:")
                lines += self.statements(m, p, body, depth + 1, reads, writes, clocked)
            return lines + [f"{pad}else:"] + self.statements(
                m, p, s[3], depth + 1, reads, writes, clocked)
        op, target, e = s
        assert (op == "<=") == clocked, "wrong kind of assignment"
        name = p + target[1]
        writes.add(name)
        if target[0] == "index":
            assert target[1] in m.depth and clocked
            index = self.code(m, p, target[2], self.width(m, target[2]), reads)
            value = self.value(m, p, e, m.width[target[1]], reads, name)
            return [f"{pad}_mem.append(({name}, {index}, {value}))"]
        assert target[0] == "id"
        value = self.value(m, p, e, m.width[target[1]], reads, name)
        return [f"{pad}{'n_' if clocked else ''}{name} = {value}"]

    def drive(self, names, where):
        for name in names:
            assert name not in self.drivers, f"{name} driven by {self.drivers[name]} and {where}"
            self.drivers[name] = where

    def flatten(self, m, p):
        for name, width in m.width.items():
            self.state[p + name] = (width, m.depth.get(name))
        for target, e in m.assigns:
            reads, name = set(), p + target[1]
            assert target[0] == "id"
            line = f"    {name} = {self.value(m, p, e, m.width[target[1]], reads, name)}"
            self.drive([name], "assign")
            self.nodes.append(([line], reads, {name}))
        for body in m.comb:
            reads, writes = set(), set()
            lines = self.statements(m, p, body, 1, reads, writes, False)
            self.drive(writes, "always @(*)")
            self.nodes.append((lines, reads - writes, writes))
        for body in m.seq:
            reads, writes = set(), set()
            lines = self.statements(m, p, body, 1, reads, writes, True)
            self.drive(writes, "always @(posedge clk)")
            self.seq.append((lines, writes))
        for kind, instance, connections in m.instances:
            child, cp = self.modules[kind], f"{p}{instance}__"
            assert set(connections) == set(child.ports), f"{instance}: ports do not match"
            for port, e in connections.items():
                assert self.width(m, e) == child.width[port], f"{instance}.{port}: width mismatch"
                reads = set()
                if child.ports[port] == "input":
                    line = f"    {cp}{port} = {self.code(m, p, e, child.width[port], reads)}"
                    self.drive([cp + port], "port")
                    self.nodes.append(([line], reads, {cp + port}))
                else:
                    assert e[0] == "id"
                    self.drive([p + e[1]], f"{instance}.{port}")
                    self.nodes.append(([f"    {p}{e[1]} = {cp}{port}"], {cp + port}, {p + e[1]}))
            self.flatten(child, cp)

    def build(self):
        inputs = {n for n, d in self.modules[self.top].ports.items() if d == "input"}
        for name in self.state:
            assert name in self.drivers or name in inputs, f"{name} is never driven"
        registers = set().union(*(w for _, w in self.seq))
        ready, order, left = registers | inputs, [], list(self.nodes)
        while left:
            now = [n for n in left if n[1] <= ready]
            assert now, "combinational loop"
            order += now
            ready = ready.union(*(n[2] for n in now))
            left = [n for n in left if n not in now]
        scalars = sorted(n for n, (_, depth) in self.state.items() if depth is None)
        flops = sorted(n for n in registers if self.state[n][1] is None)
        source = ["def settle():", "    global " + ", ".join(scalars)]
        source += [line for lines, _, _ in order for line in lines]
        source += ["def clock():", "    global " + ", ".join(scalars), "    _mem = []"]
        source += [f"    n_{n} = {n}" for n in flops]
        source += [line for lines, _ in self.seq for line in lines]
        source += [f"    {n} = n_{n}" for n in flops]
        source += ["    for _m, _i, _v in _mem:", "        _m[_i] = _v", "    settle()"]
        rng = random.Random(1)
        self.v = {n: rng.getrandbits(w) if d is None else [rng.getrandbits(w) for _ in range(d)]
                  for n, (w, d) in self.state.items()}
        exec(compile("\n".join(source), self.top, "exec"), self.v)

    def run(self, inputs, done, limit):
        """Pulse start with the given inputs and count cycles until done is high."""
        v = self.v
        v.update(inputs, start=1)
        v["settle"]()
        v["clock"]()
        v["start"] = 0
        # Inputs only need to be held for the start cycle.
        v.update({name: 0 for name in inputs})
        v["settle"]()
        for cycles in range(1, limit):
            if v[done]:
                return cycles
            v["clock"]()
        raise AssertionError(f"{self.top}: no result after {limit} cycles")

    def reset(self):
        self.v.update(rst_n=0, start=0)
        self.v["settle"]()
        for _ in range(3):
            self.v["clock"]()
        self.v["rst_n"] = 1
        self.v["settle"]()


def fields(line, *widths):
    out = []
    for width in widths:
        out.append(int(line[:width], 16))
        line = line[width:]
    return out


def main():
    limit = int(sys.argv[1]) if len(sys.argv) > 1 else None
    modules = {m.name: m for m in (Module(f.read_text(encoding="utf-8"))
                                   for f in sorted((ROOT / "rtl").glob("*.v")))}
    p192 = 2**192 - 2**64 - 1

    mul, addsub = Simulator(modules, "fp_mul"), Simulator(modules, "fp_addsub")
    mul.reset()
    latencies = set()
    lines = (ROOT / "tb/vectors_mul.hex").read_text().split()
    for line in lines:
        a, b, expected = fields(line, 48, 48, 48)
        latencies.add(mul.run({"a": a, "b": b}, "done", 100))
        assert mul.v["r"] == expected, f"fp_mul: {a:x} * {b:x}"
        for sub, value in ((0, a + b), (1, a - b)):
            addsub.v.update(sub=sub, a=a, b=b)
            addsub.v["settle"]()
            assert addsub.v["r"] == value % p192, f"fp_addsub: {a:x} {b:x} sub={sub}"
    print(f"PASS fp_mul, fp_addsub: {len(lines)} vectors, latency {sorted(latencies)} cycles")

    ecc = Simulator(modules, "ecc_scalar_mult")
    ecc.reset()
    cycles = set()
    lines = (ROOT / "tb/vectors_point.hex").read_text().split()[:limit]
    for line in lines:
        infinity, k, px, py, x, y = fields(line, 1, 48, 48, 48, 48, 48)
        cycles.add(ecc.run({"k": k, "px": px, "py": py}, "valid", 500000))
        got = ecc.v["infinity"], ecc.v["rx"], ecc.v["ry"]
        assert got == (infinity, x, y), f"ecc_scalar_mult: k={k:x}"
        print(f"  ok k={k:048x}", flush=True)
    print(f"PASS ecc_scalar_mult: {len(lines)} vectors, {sorted(cycles)} cycles each")


if __name__ == "__main__":
    main()
