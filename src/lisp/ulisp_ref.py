"""Порт семантики uheap.pas + ulisp_core.pas.

Виконує ті самі тести, що CoreSelfTest у Pascal. Якщо цей раннер
проходить, логіка ядра правильна; синтаксис Pascal це не доводить.
"""
CELL_SIZE = 32
MAX_CELLS = 2048
MAX_HANDLES = 1024

# ---------------- купа ----------------

class Heap:
    def __init__(s):
        s.cells = [bytearray(CELL_SIZE) for _ in range(MAX_CELLS)]
        s.cell_owner = [-1] * MAX_CELLS
        s.handle_cell = [-1] * MAX_HANDLES
        s.handle_used = [False] * MAX_HANDLES
        s.used = 0
        s.moves = 0
        s.compactions = 0

    def alloc(s):
        h = 0
        while h < MAX_HANDLES and s.handle_used[h]:
            h += 1
        if h >= MAX_HANDLES:
            return -1
        c = 0
        while c < MAX_CELLS and s.cell_owner[c] >= 0:
            c += 1
        if c >= MAX_CELLS:
            return -1
        s.handle_cell[h] = c
        s.handle_used[h] = True
        s.cell_owner[c] = h
        s.used += 1
        s.cells[c] = bytearray(CELL_SIZE)
        return h

    def free(s, h):
        if not (0 <= h < MAX_HANDLES) or not s.handle_used[h]:
            return
        c = s.handle_cell[h]
        if c >= 0:
            s.cell_owner[c] = -1
        s.handle_cell[h] = -1
        s.handle_used[h] = False
        s.used -= 1

    def cell(s, h):
        if not (0 <= h < MAX_HANDLES) or not s.handle_used[h]:
            return -1
        return s.handle_cell[h]

    def compact(s):
        """Пересуває зайняті комірки впритул і переписує таблицю."""
        mapping = [-1] * MAX_CELLS
        owner_of = [-1] * MAX_CELLS
        target = 0
        for i in range(MAX_CELLS):
            if s.cell_owner[i] >= 0:
                mapping[i] = target
                owner_of[target] = s.cell_owner[i]
                target += 1
        # Будуємо новий список: у Python присвоєння списку копіює
        # посилання, тож переставляння на місці дало б аліасинг.
        fresh = [bytearray(CELL_SIZE) for _ in range(MAX_CELLS)]
        moved = 0
        for i in range(MAX_CELLS):
            if mapping[i] >= 0:
                fresh[mapping[i]] = s.cells[i]
                if mapping[i] != i:
                    moved += 1
        s.cells = fresh
        s.cell_owner = [-1] * MAX_CELLS
        for h in range(MAX_HANDLES):
            if s.handle_used[h]:
                s.handle_cell[h] = -1
        for i in range(target):
            if owner_of[i] >= 0:
                s.cell_owner[i] = owner_of[i]
                s.handle_cell[owner_of[i]] = i
        s.used = target
        s.moves = moved
        s.compactions += 1
        return moved


# ---------------- значення ----------------

NIL, INT, SYM, CONS, PRIM, CLOSURE, BUF = range(7)

class V:
    __slots__ = ("tag", "payload")
    def __init__(s, tag, payload=0):
        s.tag = tag; s.payload = payload
    def __repr__(s): return f"V({s.tag},{s.payload})"

def make_nil(): return V(NIL, 0)
def make_int(n): return V(INT, int(n))
def make_sym(i): return V(SYM, i)
def make_cons(h): return V(CONS, h)
def make_prim(i): return V(PRIM, i)

# примітиви
(prCons, prCar, prCdr, prEq, prAtom, prAdd, prSub, prMul,
 prDiv, prLt, prNull, prList, prPrint) = range(13)

class Machine:
    def __init__(s):
        s.heap = Heap()
        s.symbols = []
        s.closures = []
        s.globals = make_nil()
        s.steps = 0
        s.step_limit = 1_000_000
        s.out = ""

    def intern(s, name):
        if name in s.symbols:
            return s.symbols.index(name)
        s.symbols.append(name)
        return len(s.symbols) - 1

    def name_of(s, i):
        return s.symbols[i] if 0 <= i < len(s.symbols) else "?"

    # --- пара в комірці: [0]tag [8]payload [16]tag [24]payload ---
    def get_pair(s, v):
        if v.tag != CONS:
            return make_nil(), make_nil()
        c = s.heap.cell(v.payload)
        if c < 0:
            return make_nil(), make_nil()
        cell = s.heap.cells[c]
        at = cell[0]; ap = int.from_bytes(cell[8:16], "little", signed=True)
        dt = cell[16]; dp = int.from_bytes(cell[24:32], "little", signed=True)
        return V(at, ap), V(dt, dp)

    def set_pair(s, v, a, d):
        c = s.heap.cell(v.payload)
        if c < 0: return
        cell = s.heap.cells[c]
        cell[0] = a.tag
        cell[8:16] = int(a.payload).to_bytes(8, "little", signed=True)
        cell[16] = d.tag
        cell[24:32] = int(d.payload).to_bytes(8, "little", signed=True)

    def cons(s, a, d):
        h = s.heap.alloc()
        if h < 0: return make_nil()
        v = make_cons(h)
        s.set_pair(v, a, d)
        return v

    def car(s, v):
        a, _ = s.get_pair(v); return a
    def cdr(s, v):
        _, d = s.get_pair(v); return d


# ---------------- читання ----------------

def read_all(m, src):
    pos = 0
    def skip():
        nonlocal pos
        while pos < len(src) and src[pos] in " \t\r\n":
            pos += 1
    def read():
        nonlocal pos
        skip()
        if pos >= len(src): return make_nil()
        if src[pos] == "(":
            pos += 1
            items = []
            while True:
                skip()
                if pos >= len(src) or src[pos] == ")":
                    if pos < len(src): pos += 1
                    break
                items.append(read())
            res = make_nil()
            for it in reversed(items):
                res = m.cons(it, res)
            return res
        if src[pos] == "'":
            pos += 1
            return m.cons(make_sym(m.intern("quote")), m.cons(read(), make_nil()))
        start = pos
        while pos < len(src) and src[pos] not in " \t\r\n()":
            pos += 1
        tok = src[start:pos]
        if not tok: return make_nil()
        try:
            return make_int(int(tok))
        except ValueError:
            return make_sym(m.intern(tok))
    return read()


def print_form(m, v):
    if v.tag == NIL: return "nil"
    if v.tag == INT: return str(v.payload)
    if v.tag == SYM: return m.name_of(v.payload)
    if v.tag == PRIM: return "#<prim>"
    if v.tag == CLOSURE: return "#<closure>"
    if v.tag == BUF: return "#<buf>"
    if v.tag == CONS:
        parts, cur, first = [], v, True
        while cur.tag == CONS:
            a, d = m.get_pair(cur)
            parts.append(print_form(m, a))
            cur = d
        body = " ".join(parts)
        if cur.tag != NIL:
            body += " . " + print_form(m, cur)
        return "(" + body + ")"
    return "?"


# ---------------- обчислення ----------------

def is_true(v): return v.tag != NIL

def sym_is(m, v, name):
    return v.tag == SYM and m.name_of(v.payload) == name

def lookup(m, sym, env):
    frame = env
    while frame.tag == CONS:
        pair = m.car(frame)
        if pair.tag == CONS:
            nm = m.car(pair)
            if nm.tag == SYM and nm.payload == sym.payload:
                return m.cdr(pair)
        frame = m.cdr(frame)
    return make_nil()

def bind(m, sym, val, env):
    return m.cons(m.cons(sym, val), env)

def eval_list(m, forms, env):
    if forms.tag != CONS: return make_nil()
    return m.cons(eval_form(m, m.car(forms), env), eval_list(m, m.cdr(forms), env))

def eval_args(m, forms, env):
    if forms.tag != CONS: return make_nil()
    return m.cons(eval_form(m, m.car(forms), env), eval_args(m, m.cdr(forms), env))

def eval_cond(m, clauses, env):
    if clauses.tag != CONS: return make_nil()
    clause = m.car(clauses)
    if clause.tag == CONS:
        test = eval_form(m, m.car(clause), env)
        if is_true(test):
            if m.cdr(clause).tag == NIL: return test
            return eval_form(m, m.car(m.cdr(clause)), env)
    return eval_cond(m, m.cdr(clauses), env)

def eval_body(m, body, env):
    rest, res = body, make_nil()
    while rest.tag == CONS:
        res = eval_form(m, m.car(rest), env)
        rest = m.cdr(rest)
    return res

def eval_form(m, form, env):
    m.steps += 1
    if m.steps > m.step_limit: return make_nil()
    if form.tag in (NIL, INT, PRIM, CLOSURE, BUF): return form
    if form.tag == SYM:
        r = lookup(m, form, env)
        if r.tag == NIL and not sym_is(m, form, "nil"):
            r = lookup(m, form, m.globals)
        return r
    if form.tag != CONS: return make_nil()

    head = m.car(form)

    if sym_is(m, head, "quote"): return m.car(m.cdr(form))
    if sym_is(m, head, "if"):
        v = eval_form(m, m.car(m.cdr(form)), env)
        if is_true(v): return eval_form(m, m.car(m.cdr(m.cdr(form))), env)
        body = m.cdr(m.cdr(m.cdr(form)))
        return eval_form(m, m.car(body), env) if body.tag == CONS else make_nil()
    if sym_is(m, head, "cond"): return eval_cond(m, m.cdr(form), env)
    if sym_is(m, head, "lambda"):
        m.closures.append((m.car(m.cdr(form)), m.cdr(m.cdr(form)), env))
        return V(CLOSURE, len(m.closures) - 1)
    if sym_is(m, head, "define"):
        sym = m.car(m.cdr(form))
        val = eval_form(m, m.car(m.cdr(m.cdr(form))), env)
        m.globals = bind(m, sym, val, m.globals)
        return sym
    if sym_is(m, head, "set!"):
        sym = m.car(m.cdr(form))
        val = eval_form(m, m.car(m.cdr(m.cdr(form))), env)
        m.globals = bind(m, sym, val, m.globals)
        return val

    fn = eval_form(m, head, env)
    args = eval_args(m, m.cdr(form), env)
    return apply_fn(m, fn, args)

def apply_fn(m, fn, args):
    if fn.tag == PRIM:
        i = fn.payload
        if i == prCons: return m.cons(m.car(args), m.car(m.cdr(args)))
        if i == prCar:  return m.car(m.car(args))
        if i == prCdr:  return m.cdr(m.car(args))
        if i == prEq:
            a, d = m.car(args), m.car(m.cdr(args))
            return make_sym(m.intern("t")) if (a.tag == d.tag and a.payload == d.payload) else make_nil()
        if i == prAtom:
            return make_nil() if m.car(args).tag == CONS else make_sym(m.intern("t"))
        if i == prNull:
            return make_sym(m.intern("t")) if m.car(args).tag == NIL else make_nil()
        if i == prList: return args
        if i in (prAdd, prSub, prMul, prDiv):
            if i == prMul:
                acc = 1
            elif i == prSub:
                # Віднімання: перший аргумент мінус решта, а не 0 мінус усе.
                acc = m.car(args).payload if m.car(args).tag == INT else 0
                args = m.cdr(args)
            else:
                acc = 0
            p = args
            while p.tag == CONS:
                v = m.car(p)
                if v.tag == INT:
                    if i == prAdd: acc += v.payload
                    elif i == prSub: acc -= v.payload
                    elif i == prMul: acc *= v.payload
                    elif v.payload != 0: acc //= v.payload
                p = m.cdr(p)
            return make_int(acc)
        if i == prLt:
            a, d = m.car(args), m.car(m.cdr(args))
            ok = a.tag == INT and d.tag == INT and a.payload < d.payload
            return make_sym(m.intern("t")) if ok else make_nil()
        if i == prPrint:
            p = args
            while p.tag == CONS:
                m.out += print_form(m, m.car(p))
                p = m.cdr(p)
            return m.car(args)
        return make_nil()

    if fn.tag == CLOSURE:
        params, body, cenv = m.closures[fn.payload]
        new_env, values = cenv, args
        while params.tag == CONS:
            sym = m.car(params)
            val = make_nil()
            if values.tag == CONS:
                val = m.car(values); values = m.cdr(values)
            new_env = bind(m, sym, val, new_env)
            params = m.cdr(params)
        return eval_body(m, body, new_env)

    return make_nil()

def install_globals(m):
    for name, pid in (("cons", prCons), ("car", prCar), ("cdr", prCdr),
                      ("eq", prEq), ("atom", prAtom), ("null", prNull),
                      ("list", prList), ("+", prAdd), ("-", prSub),
                      ("*", prMul), ("/", prDiv), ("<", prLt),
                      ("print", prPrint)):
        m.globals = bind(m, make_sym(m.intern(name)), make_prim(pid), m.globals)
    # t — символ, зв'язаний сам із собою; інакше (if t ...) завжди хибний.
    m.globals = bind(m, make_sym(m.intern("t")), make_sym(m.intern("t")), m.globals)

def eval_string(m, src):
    m.steps = 0
    m.out = ""
    form = read_all(m, src)
    res = eval_form(m, form, make_nil())
    out = print_form(m, res)
    return (m.out + out) if m.out else out


# ---------------- тести ----------------

fails = []
def check(name, got, want):
    if got != want:
        fails.append(f"{name}: отримано «{got}», очікувалось «{want}»")

# --- купа окремо ---
h = Heap()
a = h.alloc(); b = h.alloc(); c = h.alloc()
h.cells[h.cell(a)][0] = 11; h.cells[h.cell(b)][0] = 22; h.cells[h.cell(c)][0] = 33
check("зайнято комірок", h.used, 3)
h.free(b)
check("після звільнення", h.used, 2)
check("A до ущільнення", h.cells[h.cell(a)][0], 11)
check("C до ущільнення", h.cells[h.cell(c)][0], 33)
h.compact()
check("A після ущільнення", h.cells[h.cell(a)][0], 11)
check("C після ущільнення", h.cells[h.cell(c)][0], 33)
check("C пересунуто", h.cell(c), 1)
d = h.alloc(); h.cells[h.cell(d)][0] = 44
check("зайнято після виділення", h.used, 3)
check("D дістала вільну комірку", h.cell(d), 2)
h.free(a); h.compact()
check("C після другого ущільнення", h.cells[h.cell(c)][0], 33)
check("D після другого ущільнення", h.cells[h.cell(d)][0], 44)
check("звільнений handle", h.cell(a), -1)

# --- ядро ---
m = Machine(); install_globals(m)
check("число", eval_string(m, "42"), "42")
check("nil", eval_string(m, "nil"), "nil")
check("символ", eval_string(m, "(quote foo)"), "foo")
check("quote", eval_string(m, "'(a b c)"), "(a b c)")
check("quote довгий", eval_string(m, "(quote (1 2))"), "(1 2)")
check("cons", eval_string(m, "(cons 1 2)"), "(1 . 2)")
check("car", eval_string(m, "(car (cons 1 2))"), "1")
check("cdr", eval_string(m, "(cdr (cons 1 2))"), "2")
check("car списку", eval_string(m, "(car '(a b))"), "a")
check("cdr списку", eval_string(m, "(cdr '(a b))"), "(b)")
check("додавання", eval_string(m, "(+ 1 2 3)"), "6")
check("віднімання", eval_string(m, "(- 10 4)"), "6")
check("множення", eval_string(m, "(* 2 3 4)"), "24")
check("менше", eval_string(m, "(< 1 2)"), "t")
check("не менше", eval_string(m, "(< 2 1)"), "nil")
check("atom числа", eval_string(m, "(atom 1)"), "t")
check("atom списку", eval_string(m, "(atom '(1))"), "nil")
check("eq рівні", eval_string(m, "(eq 'a 'a)"), "t")
check("null", eval_string(m, "(null nil)"), "t")
check("if істина", eval_string(m, "(if t 1 2)"), "1")
check("if хиба", eval_string(m, "(if nil 1 2)"), "2")
check("cond", eval_string(m, "(cond (nil 1) (t 2))"), "2")
check("define", eval_string(m, "(define sq (lambda (x) (* x x)))"), "sq")
check("виклик замикання", eval_string(m, "(sq 7)"), "49")
eval_string(m, "(define addx (lambda (x) (lambda (y) (+ x y))))")
eval_string(m, "(define add5 (addx 5))")
check("лексична видимість", eval_string(m, "(add5 3)"), "8")
eval_string(m, "(define fact (lambda (n) (if (< n 2) 1 (* n (fact (- n 1))))))")
check("факторіал", eval_string(m, "(fact 5)"), "120")

# цілісність після ущільнення
eval_string(m, "(define keep (cons 11 22))")
before = m.heap.used
m.heap.compact()
after = m.heap.used
# Порівнюємо одразу після ущільнення: наступні обчислення виділяють
# комірки, тож пізніший лічильник більший законно.
check("ущільнення не втратило комірок", after, before)
check("car після ущільнення", eval_string(m, "(car keep)"), "11")
check("cdr після ущільнення", eval_string(m, "(cdr keep)"), "22")
check("факторіал після ущільнення", eval_string(m, "(fact 5)"), "120")

print(f"{len(fails)} невдач" if fails else "усі тести пройдено")
for f in fails: print("  FAIL", f)
