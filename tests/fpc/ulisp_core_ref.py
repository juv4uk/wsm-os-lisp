#!/usr/bin/env python3
"""Independent, dependency-free semantic oracle for the Step 1 Lisp core."""

from __future__ import annotations

from dataclasses import dataclass
import re
from typing import Any


class LispError(Exception):
    pass


@dataclass(frozen=True)
class Symbol:
    name: str


class Pair:
    __slots__ = ("car", "cdr")

    def __init__(self, car: Any, cdr: Any):
        self.car = car
        self.cdr = cdr


@dataclass
class Closure:
    params: list[Symbol]
    body: list[Any]
    env: "Env"


class Env:
    def __init__(self, outer: "Env | None" = None):
        self.values: dict[Symbol, Any] = {}
        self.outer = outer

    def get(self, name: Symbol) -> Any:
        current: Env | None = self
        while current is not None:
            if name in current.values:
                return current.values[name]
            current = current.outer
        raise LispError(f"unbound symbol: {name.name}")

    def set(self, name: Symbol, value: Any) -> None:
        current: Env | None = self
        while current is not None:
            if name in current.values:
                current.values[name] = value
                return
            current = current.outer
        raise LispError(f"set!: unbound symbol: {name.name}")


_SYMBOLS: dict[str, Symbol] = {}


def sym(name: str) -> Symbol:
    if name not in _SYMBOLS:
        _SYMBOLS[name] = Symbol(name)
    return _SYMBOLS[name]


def pair_list(items: list[Any], tail: Any = None) -> Any:
    result = tail
    for item in reversed(items):
        result = Pair(item, result)
    return result


def as_list(value: Any) -> list[Any]:
    result: list[Any] = []
    seen: set[int] = set()
    current = value
    while isinstance(current, Pair):
        ident = id(current)
        if ident in seen:
            raise LispError("cyclic list")
        seen.add(ident)
        result.append(current.car)
        current = current.cdr
    if current is not None:
        raise LispError("improper list")
    return result


def tokenize(source: str) -> list[str]:
    tokens: list[str] = []
    index = 0
    while index < len(source):
        ch = source[index]
        if ch.isspace():
            index += 1
        elif ch == ";":
            end = source.find("\n", index)
            index = len(source) if end < 0 else end + 1
        elif ch in "()'":
            tokens.append(ch)
            index += 1
        else:
            start = index
            while index < len(source) and not source[index].isspace() and source[index] not in "()';":
                index += 1
            tokens.append(source[start:index])
    return tokens


def read(source: str) -> Any:
    tokens = tokenize(source)
    position = 0

    def form() -> Any:
        nonlocal position
        if position >= len(tokens):
            raise LispError("unexpected EOF")
        token = tokens[position]
        position += 1

        if token == ")":
            raise LispError("extra close paren")
        if token == "'":
            return pair_list([sym("quote"), form()])
        if token == "(":
            items: list[Any] = []
            tail: Any = None
            while True:
                if position >= len(tokens):
                    raise LispError("unclosed list")
                if tokens[position] == ")":
                    position += 1
                    return pair_list(items, tail)
                if tokens[position] == ".":
                    if not items or tail is not None:
                        raise LispError("misplaced dot")
                    position += 1
                    tail = form()
                    if position >= len(tokens) or tokens[position] != ")":
                        raise LispError("dotted tail must end list")
                    position += 1
                    return pair_list(items, tail)
                items.append(form())

        if token == "nil":
            return None
        if re.fullmatch(r"[+-]?\d+", token):
            number = int(token)
            if not -(1 << 63) <= number < (1 << 63):
                raise LispError("integer outside Int64")
            return number
        return sym(token)

    result = form()
    if position != len(tokens):
        raise LispError("trailing expression")
    return result


def format_value(value: Any) -> str:
    if value is None:
        return "nil"
    if isinstance(value, bool):
        return "t" if value else "nil"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, Symbol):
        return value.name
    if isinstance(value, Pair):
        pieces: list[str] = []
        seen: set[int] = set()
        current = value
        while isinstance(current, Pair):
            if id(current) in seen:
                pieces.append(". #<cycle>")
                break
            seen.add(id(current))
            pieces.append(format_value(current.car))
            current = current.cdr
        if current is not None:
            return "(" + " ".join(pieces) + " . " + format_value(current) + ")"
        return "(" + " ".join(pieces) + ")"
    return "#<object>"


def checked_i64(value: int) -> int:
    if not -(1 << 63) <= value < (1 << 63):
        raise LispError("Int64 overflow")
    return value


def is_true(value: Any) -> bool:
    return value is not None


def equal(a: Any, b: Any) -> bool:
    if isinstance(a, Pair) or isinstance(b, Pair):
        return a is b
    return type(a) is type(b) and a == b


def primitive(name: str, args: list[Any], true_value: Symbol) -> Any:
    arities = {
        "cons": (2, 2), "car": (1, 1), "cdr": (1, 1), "eq": (2, 2),
        "atom": (1, 1), "+": (0, -1), "-": (1, -1), "*": (0, -1),
        "<": (2, 2), ">": (2, 2), "null": (1, 1),
        "set-car!": (2, 2), "set-cdr!": (2, 2), "list": (0, -1),
        "/": (2, 2), "=": (2, 2),
    }
    low, high = arities[name]
    if len(args) < low or (high >= 0 and len(args) > high):
        raise LispError(f"{name}: wrong arity")

    if name == "cons":
        return Pair(args[0], args[1])
    if name == "car":
        if not isinstance(args[0], Pair):
            raise LispError("car: expected pair")
        return args[0].car
    if name == "cdr":
        if not isinstance(args[0], Pair):
            raise LispError("cdr: expected pair")
        return args[0].cdr
    if name == "eq":
        return true_value if equal(args[0], args[1]) else None
    if name == "atom":
        return true_value if not isinstance(args[0], Pair) else None
    if name == "null":
        return true_value if args[0] is None else None
    if name == "+":
        result = 0
        for arg in args:
            if not isinstance(arg, int) or isinstance(arg, bool):
                raise LispError("expected integer")
            result = checked_i64(result + arg)
        return result
    if name == "-":
        values = [checked_i64_arg(x) for x in args]
        result = -values[0] if len(values) == 1 else values[0]
        if len(values) > 1:
            for value in values[1:]:
                result = checked_i64(result - value)
        return checked_i64(result)
    if name == "*":
        result = 1
        for arg in args:
            result = checked_i64(result * checked_i64_arg(arg))
        return result
    if name == "/":
        left, right = (checked_i64_arg(x) for x in args)
        if right == 0:
            raise LispError("division by zero")
        if left == -(1 << 63) and right == -1:
            raise LispError("Int64 overflow")
        quotient = abs(left) // abs(right)
        return -quotient if (left < 0) != (right < 0) else quotient
    if name == "<":
        return true_value if checked_i64_arg(args[0]) < checked_i64_arg(args[1]) else None
    if name == ">":
        return true_value if checked_i64_arg(args[0]) > checked_i64_arg(args[1]) else None
    if name == "=":
        return true_value if checked_i64_arg(args[0]) == checked_i64_arg(args[1]) else None
    if name == "set-car!":
        if not isinstance(args[0], Pair):
            raise LispError("set-car!: expected pair")
        args[0].car = args[1]
        return args[1]
    if name == "set-cdr!":
        if not isinstance(args[0], Pair):
            raise LispError("set-cdr!: expected pair")
        args[0].cdr = args[1]
        return args[1]
    if name == "list":
        return pair_list(args)
    raise LispError(f"unknown primitive: {name}")


def checked_i64_arg(value: Any) -> int:
    if not isinstance(value, int) or isinstance(value, bool):
        raise LispError("expected integer")
    return checked_i64(value)


class Machine:
    def __init__(self) -> None:
        self.globals = Env()
        self.true = sym("t")
        self.globals.values[self.true] = self.true
        for name in (
            "cons", "car", "cdr", "eq", "atom", "+", "-", "*", "<", ">",
            "null", "set-car!", "set-cdr!", "list", "/", "=",
        ):
            self.globals.values[sym(name)] = ("primitive", name)

    def eval_body(self, body: list[Any], env: Env) -> Any:
        result = None
        for expr in body:
            result = self.evaluate(expr, env)
        return result

    def evaluate(self, expression: Any, env: Env | None = None) -> Any:
        if env is None:
            env = self.globals
        if isinstance(expression, Symbol):
            return env.get(expression)
        if not isinstance(expression, Pair):
            return expression

        parts = as_list(expression)
        if not parts:
            return None
        operator, args = parts[0], parts[1:]

        if operator == sym("quote"):
            if len(args) != 1:
                raise LispError("quote: wrong arity")
            return args[0]
        if operator == sym("if"):
            if len(args) not in (2, 3):
                raise LispError("if: wrong arity")
            if is_true(self.evaluate(args[0], env)):
                return self.evaluate(args[1], env)
            return self.evaluate(args[2], env) if len(args) == 3 else None
        if operator == sym("begin"):
            return self.eval_body(args, env)
        if operator == sym("cond"):
            for index, clause in enumerate(args):
                fields = as_list(clause)
                if not fields:
                    raise LispError("cond: empty clause")
                test = fields[0]
                if test == sym("else"):
                    if index != len(args) - 1:
                        raise LispError("cond: else must be last")
                    test_value = self.true
                else:
                    test_value = self.evaluate(test, env)
                if is_true(test_value):
                    return self.eval_body(fields[1:], env) if len(fields) > 1 else test_value
            return None
        if operator == sym("lambda"):
            if len(args) < 2:
                raise LispError("lambda: body is empty")
            params = as_list(args[0])
            if any(not isinstance(p, Symbol) for p in params) or len(set(params)) != len(params):
                raise LispError("lambda: invalid parameters")
            return Closure(params, args[1:], env)
        if operator == sym("define"):
            if len(args) < 2:
                raise LispError("define: wrong arity")
            target = args[0]
            if isinstance(target, Symbol):
                if len(args) != 2:
                    raise LispError("define: variable form arity")
                result = self.evaluate(args[1], env)
                self.globals.values[target] = result
                return result
            if isinstance(target, Pair):
                signature = as_list(target)
                if not signature or not isinstance(signature[0], Symbol):
                    raise LispError("define: invalid function header")
                params = signature[1:]
                if any(not isinstance(p, Symbol) for p in params):
                    raise LispError("define: invalid parameter")
                closure = Closure(params, args[1:], self.globals)
                self.globals.values[signature[0]] = closure
                return closure
            raise LispError("define: invalid name")
        if operator == sym("set!"):
            if len(args) != 2 or not isinstance(args[0], Symbol):
                raise LispError("set!: invalid form")
            result = self.evaluate(args[1], env)
            env.set(args[0], result)
            return result

        function = self.evaluate(operator, env)
        values = [self.evaluate(arg, env) for arg in args]
        if isinstance(function, tuple) and function[0] == "primitive":
            return primitive(function[1], values, self.true)
        if isinstance(function, Closure):
            if len(values) != len(function.params):
                raise LispError("lambda: wrong arity")
            frame = Env(function.env)
            frame.values.update(zip(function.params, values))
            return self.eval_body(function.body, frame)
        raise LispError("value is not callable")

    def run(self, source: str) -> Any:
        return self.evaluate(read(source))


class BufferTable:
    """Independent opaque slot/generation model for HandleBuf."""

    def __init__(self) -> None:
        self.entries: list[dict[str, Any] | None] = [None]

    def allocate(self, size: int) -> int:
        if size <= 0:
            raise LispError("invalid buffer size")
        for slot in range(1, len(self.entries)):
            entry = self.entries[slot]
            if entry is not None and not entry["active"] and not entry["retired"]:
                entry["data"] = bytearray(size)
                entry["active"] = True
                return (entry["generation"] << 32) | slot
        slot = len(self.entries)
        self.entries.append({"generation": 1, "active": True, "retired": False, "data": bytearray(size)})
        return (1 << 32) | slot

    def resolve(self, token: int) -> dict[str, Any]:
        slot = token & 0xFFFFFFFF
        generation = token >> 32
        if slot == 0 or slot >= len(self.entries):
            raise LispError("invalid buffer token")
        entry = self.entries[slot]
        if entry is None or not entry["active"] or entry["generation"] != generation:
            raise LispError("stale buffer token")
        return entry

    def write(self, token: int, offset: int, data: bytes) -> None:
        entry = self.resolve(token)
        if offset < 0 or offset > len(entry["data"]) or len(data) > len(entry["data"]) - offset:
            raise LispError("buffer write out of bounds")
        entry["data"][offset:offset + len(data)] = data

    def read(self, token: int, offset: int, count: int) -> bytes:
        entry = self.resolve(token)
        if offset < 0 or count < 0 or offset > len(entry["data"]) or count > len(entry["data"]) - offset:
            raise LispError("buffer read out of bounds")
        return bytes(entry["data"][offset:offset + count])

    def release(self, token: int) -> None:
        entry = self.resolve(token)
        entry["active"] = False
        if entry["generation"] == (1 << 31) - 1:
            entry["retired"] = True
        else:
            entry["generation"] += 1


def checked_run(name: str, expected: Any, actual: Any) -> None:
    if actual != expected:
        raise AssertionError(f"{name}: expected {expected!r}, got {actual!r}")


def expect_error(name: str, fn) -> None:
    try:
        fn()
    except LispError:
        print(f"PASS {name}")
        return
    raise AssertionError(f"{name}: expected LispError")


def main() -> int:
    machine = Machine()
    checks = [
        ("reader_nil", None, machine.run("nil")),
        ("reader_empty_list", None, machine.run("()")),
        ("quote_list", "(1 2 3)", format_value(machine.run("'(1 2 3)"))),
        ("quote_dotted_pair", "(1 2 . 3)", format_value(machine.run("'(1 2 . 3)"))),
        ("reader_comment", 5, machine.run("; comment\n(+ 2 3)")),
        ("cons_car", 7, machine.run("(car (cons 7 8))")),
        ("cons_cdr", 8, machine.run("(cdr (cons 7 8))")),
        ("eq_true", sym("t"), machine.run("(eq 9 9)")),
        ("eq_false", None, machine.run("(eq 9 10)")),
        ("atom_pair_false", None, machine.run("(atom (cons 1 2))")),
        ("atom_nil_true", sym("t"), machine.run("(atom nil)")),
        ("add", 3, machine.run("(+ 1 2)")),
        ("subtract", 6, machine.run("(- 10 4)")),
        ("unary_subtract", -7, machine.run("(- 7)")),
        ("multiply", 42, machine.run("(* 6 7)")),
        ("divide", 4, machine.run("(/ 20 5)")),
        ("divide_truncates_toward_zero", -3, machine.run("(/ -7 2)")),
        ("empty_sum", 0, machine.run("(+)")),
        ("empty_product", 1, machine.run("(*)")),
        ("cond", 21, machine.run("(cond ((eq 1 2) 10) ((eq 3 3) 21) (t 30))")),
        ("if_true", 111, machine.run("(if (< 1 2) 111 222)")),
        ("if_false", 222, machine.run("(if (> 1 2) 111 222)")),
        ("define", 42, machine.run("(define answer 42)")),
        ("global_lookup", 42, machine.run("answer")),
        ("set", 99, machine.run("(set! answer 99)")),
        ("set_lookup", 99, machine.run("answer")),
        ("lambda", 42, machine.run("((lambda (x) (+ x 1)) 41)")),
        ("lexical_set", 17, machine.run("((lambda (x) (begin (set! x 17) x)) 3)")),
        ("closure_capture", 12, machine.run("(begin (define make-adder (lambda (x) (lambda (y) (+ x y)))) (define add-seven (make-adder 7)) (add-seven 5))")),
        ("recursive_global", 720, machine.run("(begin (define fact (lambda (n) (if (< n 2) 1 (* n (fact (- n 1)))))) (fact 6))")),
        ("function_define", 9, machine.run("(begin (define (increment n) (+ n 1)) (increment 8))")),
    ]
    for name, expected, actual in checks:
        checked_run(name, expected, actual)
        print(f"PASS {name}")

    expect_error("unbound_symbol", lambda: machine.run("unknown-symbol"))
    expect_error("wrong_primitive_arity", lambda: machine.run("(cons 1)"))
    expect_error("wrong_primitive_type", lambda: machine.run("(car 1)"))
    expect_error("wrong_closure_arity", lambda: machine.run("((lambda (x y) (+ x y)) 1)"))
    expect_error("division_by_zero", lambda: machine.run("(/ 5 0)"))
    expect_error("integer_overflow", lambda: machine.run("(+ 9223372036854775807 1)"))
    expect_error("trailing_expression", lambda: read("1 2"))
    expect_error("unclosed_list", lambda: read("(1 2"))

    buffers = BufferTable()
    first = buffers.allocate(16)
    buffers.write(first, 3, bytes((0x11, 0x22, 0x33, 0x44)))
    checked_run("buffer_roundtrip", bytes((0x11, 0x22, 0x33, 0x44)), buffers.read(first, 3, 4))
    print("PASS buffer_roundtrip")
    expect_error("buffer_bounds", lambda: buffers.read(first, 15, 2))
    buffers.release(first)
    expect_error("released_buffer_stale", lambda: buffers.read(first, 0, 1))
    second = buffers.allocate(16)
    if second == first:
        raise AssertionError("buffer generation did not change")
    print("PASS buffer_generation")

    print(f"ULISP_REFERENCE_TESTS={len(checks) + 12} passed, 0 failed")
    print("ULISP_REFERENCE=PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
