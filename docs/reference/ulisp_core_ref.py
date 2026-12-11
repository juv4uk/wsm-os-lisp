#!/usr/bin/env python3
"""Independent clean-room semantic oracle for ulisp_core.pas.

The oracle intentionally uses Python objects, not translated Pascal code.
It checks the Lisp-visible contract and a small handle/compaction model:
TCell identities remain stable while movable heap offsets change.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Callable


INT_MIN = -(1 << 28)
INT_MAX = (1 << 28) - 1


class LispError(Exception):
    pass


class _Nil:
    def __repr__(self) -> str:
        return "nil"


NIL = _Nil()


@dataclass(eq=False, frozen=True)
class Symbol:
    name: str


@dataclass(eq=False)
class Cons:
    car: Any
    cdr: Any


@dataclass(eq=False)
class Closure:
    params: tuple[Symbol, ...]
    body: tuple[Any, ...]
    env: "Environment"


@dataclass
class Environment:
    parent: "Environment | None" = None
    values: dict[Symbol, Any] = field(default_factory=dict)

    def define(self, name: Symbol, value: Any) -> None:
        self.values[name] = value

    def lookup(self, name: Symbol) -> Any:
        frame: Environment | None = self
        while frame is not None:
            if name in frame.values:
                return frame.values[name]
            frame = frame.parent
        raise LispError(f"unbound symbol: {name.name}")

    def set_existing(self, name: Symbol, value: Any) -> None:
        frame: Environment | None = self
        while frame is not None:
            if name in frame.values:
                frame.values[name] = value
                return
            frame = frame.parent
        raise LispError(f"set! of unbound symbol: {name.name}")


@dataclass(frozen=True)
class Primitive:
    name: str
    function: Callable[..., Any]


_symbols: dict[str, Symbol] = {}


def sym(name: str) -> Symbol:
    if name not in _symbols:
        _symbols[name] = Symbol(name)
    return _symbols[name]


def list_(*items: Any) -> Any:
    result: Any = NIL
    for item in reversed(items):
        result = Cons(item, result)
    return result


def unpack_list(value: Any) -> list[Any]:
    result: list[Any] = []
    seen: set[int] = set()
    current = value
    while current is not NIL:
        if not isinstance(current, Cons):
            raise LispError("expected a proper list")
        identity = id(current)
        if identity in seen:
            raise LispError("cyclic list")
        seen.add(identity)
        result.append(current.car)
        current = current.cdr
    return result


def check_int(value: int) -> int:
    if not isinstance(value, int) or isinstance(value, bool):
        raise LispError("expected integer")
    if value < INT_MIN or value > INT_MAX:
        raise LispError("29-bit integer overflow")
    return value


def truth(value: Any) -> bool:
    return value is not NIL


def eq_value(left: Any, right: Any) -> bool:
    if isinstance(left, (Cons, Closure)) or isinstance(right, (Cons, Closure)):
        return left is right
    return left is right or (
        isinstance(left, int)
        and not isinstance(left, bool)
        and isinstance(right, int)
        and not isinstance(right, bool)
        and left == right
    )


class Lisp:
    def __init__(self) -> None:
        self.global_env = Environment()
        self.primitives: dict[str, Primitive] = {}
        self.global_env.define(sym("nil"), NIL)
        self.global_env.define(sym("t"), sym("t"))
        self._install()

    def _primitive(self, name: str, function: Callable[..., Any]) -> None:
        primitive = Primitive(name, function)
        self.primitives[name] = primitive
        self.global_env.define(sym(name), primitive)

    def _install(self) -> None:
        self._primitive("cons", lambda a, b: Cons(a, b))
        self._primitive("car", self._car)
        self._primitive("cdr", self._cdr)
        self._primitive("eq", lambda a, b: sym("t") if eq_value(a, b) else NIL)
        self._primitive("atom", lambda a: sym("t") if not isinstance(a, Cons) else NIL)
        self._primitive("null", lambda a: sym("t") if a is NIL else NIL)
        self._primitive("+", self._add)
        self._primitive("-", self._subtract)
        self._primitive("*", self._multiply)
        self._primitive("/", self._divide)
        self._primitive("<", lambda a, b: sym("t") if check_int(a) < check_int(b) else NIL)
        self._primitive("=", lambda a, b: sym("t") if check_int(a) == check_int(b) else NIL)

    @staticmethod
    def _car(value: Any) -> Any:
        if value is NIL:
            return NIL
        if not isinstance(value, Cons):
            raise LispError("car expects cons or nil")
        return value.car

    @staticmethod
    def _cdr(value: Any) -> Any:
        if value is NIL:
            return NIL
        if not isinstance(value, Cons):
            raise LispError("cdr expects cons or nil")
        return value.cdr

    @staticmethod
    def _add(*values: Any) -> int:
        total = 0
        for value in values:
            total = check_int(total + check_int(value))
        return total

    @staticmethod
    def _subtract(*values: Any) -> int:
        if not values:
            raise LispError("- expects at least one argument")
        result = check_int(values[0])
        if len(values) == 1:
            return check_int(-result)
        for value in values[1:]:
            result = check_int(result - check_int(value))
        return result

    @staticmethod
    def _multiply(*values: Any) -> int:
        result = 1
        for value in values:
            result = check_int(result * check_int(value))
        return result

    @staticmethod
    def _divide(*values: Any) -> int:
        if len(values) < 2:
            raise LispError("/ expects at least two arguments")
        result = check_int(values[0])
        for value in values[1:]:
            divisor = check_int(value)
            if divisor == 0:
                raise LispError("division by zero")
            result = check_int(int(result / divisor))
        return result

    def run_expr(self, expression: Any, env: Environment | None = None, depth: int = 0) -> Any:
        if depth >= 256:
            raise LispError("maximum RunExpr depth")
        if env is None:
            env = self.global_env

        if isinstance(expression, Symbol):
            return env.lookup(expression)
        if not isinstance(expression, Cons):
            return expression

        form = unpack_list(expression)
        if not form:
            return NIL
        head, *args = form

        if isinstance(head, Symbol):
            if head.name == "quote":
                if len(args) != 1:
                    raise LispError("quote expects one argument")
                return args[0]

            if head.name == "define":
                if len(args) != 2 or not isinstance(args[0], Symbol):
                    raise LispError("define expects a symbol and a value")
                value = self.run_expr(args[1], env, depth + 1)
                env.define(args[0], value)
                return value

            if head.name == "set!":
                if len(args) != 2 or not isinstance(args[0], Symbol):
                    raise LispError("set! expects a symbol and a value")
                value = self.run_expr(args[1], env, depth + 1)
                env.set_existing(args[0], value)
                return value

            if head.name == "lambda":
                if len(args) < 2:
                    raise LispError("lambda expects parameters and a body")
                parameters = unpack_list(args[0])
                if any(not isinstance(p, Symbol) for p in parameters):
                    raise LispError("lambda parameters must be symbols")
                if len(set(parameters)) != len(parameters):
                    raise LispError("duplicate lambda parameter")
                if not all(isinstance(p, Symbol) for p in parameters):
                    raise LispError("invalid parameter")
                return Closure(tuple(parameters), tuple(args[1:]), env)

            if head.name == "cond":
                for clause in args:
                    parts = unpack_list(clause)
                    if not parts:
                        raise LispError("empty cond clause")
                    test = parts[0]
                    passed = True if test is sym("else") else truth(self.run_expr(test, env, depth + 1))
                    if passed:
                        if len(parts) == 1:
                            return sym("t") if test is sym("else") else self.run_expr(test, env, depth + 1)
                        result: Any = NIL
                        for body_form in parts[1:]:
                            result = self.run_expr(body_form, env, depth + 1)
                        return result
                return NIL

            if head.name == "if":
                if len(args) != 3:
                    raise LispError("if expects three arguments")
                branch = args[1] if truth(self.run_expr(args[0], env, depth + 1)) else args[2]
                return self.run_expr(branch, env, depth + 1)

            if head.name == "begin":
                result: Any = NIL
                for item in args:
                    result = self.run_expr(item, env, depth + 1)
                return result

        function = self.run_expr(head, env, depth + 1)
        values = [self.run_expr(argument, env, depth + 1) for argument in args]
        return self.apply(function, values, env, depth + 1)

    def apply(self, function: Any, arguments: list[Any], env: Environment, depth: int) -> Any:
        if depth >= 256:
            raise LispError("maximum Apply depth")
        if isinstance(function, Primitive):
            try:
                return function.function(*arguments)
            except TypeError as exc:
                raise LispError(f"wrong arity for {function.name}") from exc
        if isinstance(function, Closure):
            if len(arguments) != len(function.params):
                raise LispError("wrong closure arity")
            frame = Environment(function.env)
            frame.values.update(zip(function.params, arguments))
            result: Any = NIL
            for item in function.body:
                result = self.run_expr(item, frame, depth + 1)
            return result
        raise LispError("attempt to call a non-function")


@dataclass
class HeapBlock:
    handle: int
    offset: int
    data: bytearray


class MovableHeapModel:
    """Small independent model of stable handles over movable heap blocks."""

    def __init__(self) -> None:
        self._next_handle = 1
        self.blocks: dict[int, HeapBlock] = {}

    def alloc(self, size: int, initial: bytes = b"") -> int:
        if size <= 0 or len(initial) > size:
            raise ValueError("bad allocation")
        handle = self._next_handle
        self._next_handle += 1
        end = max((b.offset + len(b.data) for b in self.blocks.values()), default=0)
        data = bytearray(size)
        data[:len(initial)] = initial
        self.blocks[handle] = HeapBlock(handle, end, data)
        return handle

    def release(self, handle: int) -> None:
        del self.blocks[handle]

    def compact(self) -> int:
        cursor = 0
        moved = 0
        for handle in sorted(self.blocks):
            block = self.blocks[handle]
            if block.offset != cursor:
                block.offset = cursor
                moved += 1
            cursor += len(block.data)
        return moved

    def read(self, handle: int) -> bytes:
        return bytes(self.blocks[handle].data)


def main() -> int:
    machine = Lisp()
    tests: list[tuple[str, Callable[[], bool]]] = []

    def add(name: str, check: Callable[[], bool]) -> None:
        tests.append((name, check))

    add("intern_symbols", lambda: sym("alpha") is sym("alpha") and sym("alpha") is not sym("beta"))
    add("cons_car_cdr", lambda: machine._car(Cons(11, 22)) == 11 and machine._cdr(Cons(11, 22)) == 22)
    add("nil_car_cdr", lambda: machine._car(NIL) is NIL and machine._cdr(NIL) is NIL)
    add("quote", lambda: machine.run_expr(list_(sym("quote"), list_(1, 2))) is not NIL)
    add("add_variadic", lambda: machine.run_expr(list_(sym("+"), 2, 3, 4)) == 9)
    add("subtract", lambda: machine.run_expr(list_(sym("-"), 20, 5, 3)) == 12)
    add("multiply", lambda: machine.run_expr(list_(sym("*"), 3, 4, 5)) == 60)
    add("divide", lambda: machine.run_expr(list_(sym("/"), 81, 3, 3)) == 9)
    add("less_than", lambda: machine.run_expr(list_(sym("<"), 2, 3)) is sym("t"))
    add("numeric_equal", lambda: machine.run_expr(list_(sym("="), 3, 3)) is sym("t"))
    add("define", lambda: machine.run_expr(list_(sym("define"), sym("answer"), 42)) == 42
        and machine.run_expr(sym("answer")) == 42)
    add("set_bang", lambda: machine.run_expr(list_(sym("set!"), sym("answer"), 99)) == 99
        and machine.run_expr(sym("answer")) == 99)
    add("cond_true_clause", lambda: machine.run_expr(list_(
        sym("cond"),
        list_(list_(sym("<"), 2, 1), 100),
        list_(list_(sym("<"), 1, 2), list_(sym("+"), 10, 5), list_(sym("*"), 3, 5)),
        list_(sym("else"), 0))) == 15)

    local_set = list_(
        list_(sym("lambda"), list_(sym("x")),
              list_(sym("set!"), sym("x"), list_(sym("+"), sym("x"), 1)),
              list_(sym("+"), sym("x"), 1)),
        40)
    add("lambda_multi_body", lambda: machine.run_expr(local_set) == 42)

    maker = list_(
        sym("define"), sym("make-adder"),
        list_(sym("lambda"), list_(sym("base")),
              list_(sym("lambda"), list_(sym("x")),
                    list_(sym("+"), sym("base"), sym("x")))))
    machine.run_expr(maker)
    adder = machine.run_expr(list_(sym("make-adder"), 10))
    add("closure_captures_environment", lambda:
        machine.run_expr(Cons(adder, list_(5))) == 15)

    def expect_error(expression: Any) -> bool:
        try:
            machine.run_expr(expression)
        except LispError:
            return True
        return False

    add("unbound_symbol_error", lambda: expect_error(sym("not-bound")))
    add("set_unbound_error", lambda: expect_error(list_(sym("set!"), sym("missing"), 1)))
    add("wrong_arity_error", lambda: expect_error(list_(sym("car"), 1, 2)))
    add("division_zero_error", lambda: expect_error(list_(sym("/"), 10, 0)))
    add("integer_range_error", lambda: expect_error(list_(sym("+"), INT_MAX, 1)))

    for name, check in tests:
        try:
            if check():
                print(f"PASS {name}")
            else:
                print(f"FAIL {name}")
                return 1
        except Exception as exc:  # the runner reports the first mismatched law
            print(f"FAIL {name}: {type(exc).__name__}: {exc}")
            return 1

    # Prove the handle rule independently from the run_expruator model.
    heap = MovableHeapModel()
    scratch = heap.alloc(64, b"scratch")
    cons_handle = heap.alloc(8, b"\x01\x00\x00\x00\x02\x00\x00\x00")
    closure_handle = heap.alloc(12, b"closure-data")
    buffer_handle = heap.alloc(16, b"buffer-data")
    cons_word = (cons_handle << 3) | 3
    closure_word = (closure_handle << 3) | 5
    buffer_word = (buffer_handle << 3) | 6
    expected_cons = heap.read(cons_handle)
    expected_closure = heap.read(closure_handle)
    expected_buffer = heap.read(buffer_handle)
    heap.release(scratch)
    moved = heap.compact()

    stable = (
        moved == 3
        and cons_word == ((cons_handle << 3) | 3)
        and closure_word == ((closure_handle << 3) | 5)
        and buffer_word == ((buffer_handle << 3) | 6)
        and heap.read(cons_handle) == expected_cons
        and heap.read(closure_handle) == expected_closure
        and heap.read(buffer_handle) == expected_buffer
    )
    if stable:
        print("PASS stable_handles_after_compaction")
    else:
        print("FAIL stable_handles_after_compaction")
        return 1

    print(f"{len(tests) + 1} Python reference checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
