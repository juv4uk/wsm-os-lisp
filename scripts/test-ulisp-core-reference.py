#!/usr/bin/env python3
"""Independent behavioral oracle for the bounded ULisp Step 1 slice.

The model intentionally uses Python objects and dictionaries rather than
calling or translating the Pascal implementation. CI runs this oracle before
compiling/running tests/fpc/test_ulisp_core.pas.
"""
from dataclasses import dataclass
from typing import Any

INT_MIN = -(1 << 28)
INT_MAX = (1 << 28) - 1


class LispFailure(Exception):
    pass


class Symbol:
    __slots__ = ("name",)

    def __init__(self, name: str) -> None:
        self.name = name


class Pair:
    __slots__ = ("car", "cdr")

    def __init__(self, car: Any, cdr: Any) -> None:
        self.car = car
        self.cdr = cdr


@dataclass
class Closure:
    params: tuple[Symbol, ...]
    body: tuple[Any, ...]
    environment: "Environment"


@dataclass
class Primitive:
    name: str


class Environment:
    def __init__(self, parent: "Environment | None" = None) -> None:
        self.parent = parent
        self.bindings: dict[Symbol, Any] = {}

    def bind(self, name: Symbol, value: Any) -> None:
        self.bindings[name] = value

    def lookup(self, name: Symbol) -> Any:
        frame: Environment | None = self
        while frame is not None:
            if name in frame.bindings:
                return frame.bindings[name]
            frame = frame.parent
        raise LispFailure(f"unbound: {name.name}")

    def assign(self, name: Symbol, value: Any) -> None:
        frame: Environment | None = self
        while frame is not None:
            if name in frame.bindings:
                frame.bindings[name] = value
                return
            frame = frame.parent
        raise LispFailure(f"set!: unbound: {name.name}")


def list_of(items: tuple[Any, ...] | list[Any]) -> Any:
    result: Any = None
    for item in reversed(items):
        result = Pair(item, result)
    return result


def to_list(value: Any) -> list[Any]:
    result: list[Any] = []
    current = value
    seen: set[int] = set()
    while current is not None:
        if not isinstance(current, Pair):
            raise LispFailure("improper list")
        marker = id(current)
        if marker in seen:
            raise LispFailure("cyclic list")
        seen.add(marker)
        result.append(current.car)
        current = current.cdr
    return result


class Lisp:
    def __init__(self) -> None:
        self.symbols: dict[str, Symbol] = {}
        self.global_env = Environment()
        self.install_primitives()

    def sym(self, name: str) -> Symbol:
        if name not in self.symbols:
            self.symbols[name] = Symbol(name)
        return self.symbols[name]

    def checked(self, value: int) -> int:
        if not INT_MIN <= value <= INT_MAX:
            raise LispFailure("29-bit integer overflow")
        return value

    def install_primitives(self) -> None:
        for name in (
            "cons", "car", "cdr", "eq", "atom", "null",
            "+", "-", "*", "/", "<", "=",
        ):
            self.global_env.bind(self.sym(name), Primitive(name))
        self.global_env.bind(self.sym("nil"), None)
        self.global_env.bind(self.sym("t"), self.sym("t"))

    def eval_body(self, body: tuple[Any, ...], env: Environment) -> Any:
        value: Any = None
        for expression in body:
            value = self.eval(expression, env)
        return value

    def eval(self, expression: Any, env: Environment | None = None) -> Any:
        if env is None:
            env = self.global_env
        if isinstance(expression, Symbol):
            return env.lookup(expression)
        if not isinstance(expression, Pair):
            return expression

        form = to_list(expression)
        if not form:
            return None
        head, args = form[0], form[1:]

        if isinstance(head, Symbol):
            name = head.name
            if name == "quote":
                if len(args) != 1:
                    raise LispFailure("quote arity")
                return args[0]
            if name == "cond":
                for clause in args:
                    fields = to_list(clause)
                    if not fields:
                        raise LispFailure("empty cond clause")
                    test = fields[0]
                    selected = test is self.sym("else") or self.eval(test, env) is not None
                    if selected:
                        return self.eval_body(tuple(fields[1:]), env) if len(fields) > 1 else self.eval(test, env)
                return None
            if name == "lambda":
                if len(args) < 2:
                    raise LispFailure("lambda arity")
                params = tuple(to_list(args[0]))
                if any(not isinstance(param, Symbol) for param in params):
                    raise LispFailure("lambda parameter is not a symbol")
                if len(set(params)) != len(params):
                    raise LispFailure("duplicate lambda parameter")
                return Closure(params, tuple(args[1:]), env)
            if name == "define":
                if len(args) != 2 or not isinstance(args[0], Symbol):
                    raise LispFailure("define shape")
                value = self.eval(args[1], env)
                env.bind(args[0], value)
                return value
            if name == "set!":
                if len(args) != 2 or not isinstance(args[0], Symbol):
                    raise LispFailure("set! shape")
                value = self.eval(args[1], env)
                env.assign(args[0], value)
                return value
            if name == "if":
                if len(args) != 3:
                    raise LispFailure("if arity")
                return self.eval(args[1] if self.eval(args[0], env) is not None else args[2], env)
            if name == "begin":
                return self.eval_body(tuple(args), env)

        function = self.eval(head, env)
        values = [self.eval(arg, env) for arg in args]
        return self.apply(function, values, env)

    def apply(self, function: Any, args: list[Any], caller: Environment) -> Any:
        if isinstance(function, Primitive):
            name = function.name
            if name == "cons":
                if len(args) != 2:
                    raise LispFailure("cons arity")
                return Pair(args[0], args[1])
            if name == "car":
                if len(args) != 1:
                    raise LispFailure("car arity")
                if args[0] is None:
                    return None
                if not isinstance(args[0], Pair):
                    raise LispFailure("car type")
                return args[0].car
            if name == "cdr":
                if len(args) != 1:
                    raise LispFailure("cdr arity")
                if args[0] is None:
                    return None
                if not isinstance(args[0], Pair):
                    raise LispFailure("cdr type")
                return args[0].cdr
            if name == "eq":
                if len(args) != 2:
                    raise LispFailure("eq arity")
                left, right = args
                same = left is right or (
                    type(left) is int and type(right) is int and left == right
                )
                return self.sym("t") if same else None
            if name == "atom":
                if len(args) != 1:
                    raise LispFailure("atom arity")
                return self.sym("t") if not isinstance(args[0], Pair) else None
            if name == "null":
                if len(args) != 1:
                    raise LispFailure("null arity")
                return self.sym("t") if args[0] is None else None
            if name == "+":
                total = 0
                for value in args:
                    if type(value) is not int:
                        raise LispFailure("integer type")
                    total = self.checked(total + value)
                return total
            if name == "-":
                if not args or any(type(v) is not int for v in args):
                    raise LispFailure("subtraction arguments")
                total = -args[0] if len(args) == 1 else args[0]
                for value in args[1:]:
                    total = self.checked(total - value)
                return self.checked(total)
            if name == "*":
                total = 1
                for value in args:
                    if type(value) is not int:
                        raise LispFailure("integer type")
                    total = self.checked(total * value)
                return total
            if name == "/":
                if len(args) < 2 or any(type(v) is not int for v in args):
                    raise LispFailure("division arguments")
                total = args[0]
                for value in args[1:]:
                    if value == 0:
                        raise LispFailure("division by zero")
                    total = abs(total) // abs(value) * (-1 if (total < 0) ^ (value < 0) else 1)
                    total = self.checked(total)
                return total
            if name == "<":
                if len(args) != 2 or any(type(v) is not int for v in args):
                    raise LispFailure("comparison arguments")
                return self.sym("t") if args[0] < args[1] else None
            if name == "=":
                if len(args) != 2 or any(type(v) is not int for v in args):
                    raise LispFailure("comparison arguments")
                return self.sym("t") if args[0] == args[1] else None

        if isinstance(function, Closure):
            if len(args) != len(function.params):
                raise LispFailure("lambda arity")
            local = Environment(function.environment)
            for name, value in zip(function.params, args):
                local.bind(name, value)
            return self.eval_body(function.body, local)

        raise LispFailure("not callable")


class MovableHeapReference:
    """Independent model of stable handles over moving storage."""

    def __init__(self) -> None:
        self.blocks: dict[int, bytearray] = {}
        self.offsets: dict[int, int] = {}
        self.next_handle = 1

    def allocate(self, data: bytes) -> int:
        handle = self.next_handle
        self.next_handle += 1
        self.blocks[handle] = bytearray(data)
        self.offsets[handle] = sum(len(v) for v in self.blocks.values()) - len(data)
        return handle

    def release(self, handle: int) -> None:
        del self.blocks[handle]
        del self.offsets[handle]

    def compact(self) -> int:
        offset = 0
        moved = 0
        for handle in sorted(self.blocks):
            old = self.offsets[handle]
            self.offsets[handle] = offset
            moved += old != offset
            offset += len(self.blocks[handle])
        return moved

    def read(self, handle: int) -> bytes:
        return bytes(self.blocks[handle])


def run_tests() -> None:
    passed = 0

    def check(name: str, condition: bool) -> None:
        nonlocal passed
        if not condition:
            raise AssertionError(name)
        passed += 1
        print(f"PASS {name}")

    machine = Lisp()
    a, b = machine.sym("alpha"), machine.sym("alpha")
    check("symbol_interning", a is b)

    pair = Pair(11, 22)
    check("cons_car_cdr", pair.car == 11 and pair.cdr == 22)

    quoted = Pair(7, Pair(8, None))
    quoted_result = machine.eval(list_of([machine.sym("quote"), quoted]))
    check("quote_preserves_identity", quoted_result is quoted)

    add = machine.eval(list_of([machine.sym("+"), 2, 3, 4]))
    sub = machine.eval(list_of([machine.sym("-"), 20, 5, 3]))
    mul = machine.eval(list_of([machine.sym("*"), 3, 4, 5]))
    div = machine.eval(list_of([machine.sym("/"), 81, 3, 3]))
    check("arithmetic", (add, sub, mul, div) == (9, 12, 60, 9))

    nested = machine.eval(list_of([
        machine.sym("*"),
        list_of([machine.sym("+"), 1, 2]),
        3,
    ]))
    check("nested_eval_apply", nested == 9)

    cond = machine.eval(list_of([
        machine.sym("cond"),
        list_of([list_of([machine.sym("<"), 2, 1]), 100]),
        list_of([list_of([machine.sym("<"), 1, 2]),
                 list_of([machine.sym("+"), 10, 5]),
                 list_of([machine.sym("*"), 3, 5])]),
        list_of([machine.sym("else"), 0]),
    ]))
    check("cond_branch_and_body", cond == 15)

    machine.eval(list_of([machine.sym("define"), machine.sym("answer"), 42]))
    machine.eval(list_of([machine.sym("set!"), machine.sym("answer"), 99]))
    check("define_set_lookup", machine.eval(machine.sym("answer")) == 99)

    closure = machine.eval(list_of([
        machine.sym("lambda"),
        list_of([machine.sym("x")]),
        list_of([machine.sym("set!"), machine.sym("x"),
                 list_of([machine.sym("+"), machine.sym("x"), 1])]),
        list_of([machine.sym("+"), machine.sym("x"), 1]),
    ]))
    check("lambda_multi_form_body", machine.apply(closure, [40], machine.global_env) == 42)

    maker = list_of([
        machine.sym("lambda"),
        list_of([machine.sym("base")]),
        list_of([
            machine.sym("lambda"),
            list_of([machine.sym("x")]),
            list_of([machine.sym("+"), machine.sym("base"), machine.sym("x")]),
        ]),
    ])
    adder = machine.eval(maker)
    check("closure_captures_environment", machine.apply(machine.apply(adder, [10], machine.global_env), [5], machine.global_env) == 15)

    eq = machine.eval(list_of([machine.sym("eq"), 7, 7]))
    atom = machine.eval(list_of([machine.sym("atom"), 7]))
    check("eq_atom_predicates", eq is machine.sym("t") and atom is machine.sym("t"))

    heap = MovableHeapReference()
    scratch = heap.allocate(bytes(range(32)))
    cons_handle = heap.allocate(bytes([1, 2, 3, 4]))
    buffer_handle = heap.allocate(bytes([9, 8, 7, 6]))
    heap.release(scratch)
    check("compaction_moves_blocks", heap.compact() > 0)
    check("compaction_keeps_handles_and_bytes",
          heap.read(cons_handle) == bytes([1, 2, 3, 4]) and
          heap.read(buffer_handle) == bytes([9, 8, 7, 6]))

    errors = 0
    for operation in (
        lambda: machine.eval(machine.sym("unbound")),
        lambda: machine.eval(list_of([machine.sym("set!"), machine.sym("missing"), 1])),
        lambda: machine.eval(list_of([machine.sym("car"), 1, 2])),
        lambda: machine.eval(list_of([machine.sym("/"), 1, 0])),
        lambda: machine.eval(list_of([machine.sym("+"), INT_MAX, 1])),
    ):
        try:
            operation()
        except LispFailure:
            errors += 1
    check("negative_cases_fail_closed", errors == 5)

    print(f"LISP-CORE-REFERENCE-PASS: {passed} checks")


if __name__ == "__main__":
    run_tests()
