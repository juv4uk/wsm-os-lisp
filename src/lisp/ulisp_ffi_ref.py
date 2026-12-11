"""Порт семантики ulisp_ffi.pas: 27 функцій моста + прогін тестів.

Будується на ulisp_ref (ядро Ліспа) і verify_desktop (робочий стіл).
Доводить логіку моста; синтаксис Pascal це не доводить.
"""
import ulisp_ref as L
import verify_region as V
import verify_view as VT
import verify_desktop as DT

FFI_COUNT = 27
MAX_RGN = 256
MAX_BUF = 16

# ідентифікатори — той самий порядок, що в ulisp_ffi.pas
(ffWCreate, ffWDestroy, ffWMove, ffWResize, ffWShow, ffWHide, ffWFocus,
 ffWRaise, ffWList, ffWVisibleArea, ffWVisibleRegion, ffMenuSet, ffMenuOwner,
 ffCmdDispatch, ffRgnRect, ffRgnUnion, ffRgnDiff, ffRgnIntersect, ffRgnXor,
 ffRgnArea, ffRgnContains, ffBufCreate, ffBufFree, ffBufSet, ffBufFillRect,
 ffBufFillRegion, ffBufPixel) = range(27)

TABLE = [
    ("w-create", 4, ffWCreate), ("w-destroy", 1, ffWDestroy),
    ("w-move", 3, ffWMove), ("w-resize", 3, ffWResize),
    ("w-show", 1, ffWShow), ("w-hide", 1, ffWHide),
    ("w-focus", 1, ffWFocus), ("w-raise", 1, ffWRaise),
    ("w-list", 0, ffWList), ("w-visible-area", 1, ffWVisibleArea),
    ("w-visible-region", 1, ffWVisibleRegion),
    ("menu-set", 2, ffMenuSet), ("menu-owner", 0, ffMenuOwner),
    ("cmd-dispatch", 1, ffCmdDispatch),
    ("rgn-rect", 4, ffRgnRect), ("rgn-union", 2, ffRgnUnion),
    ("rgn-diff", 2, ffRgnDiff), ("rgn-intersect", 2, ffRgnIntersect),
    ("rgn-xor", 2, ffRgnXor), ("rgn-area", 1, ffRgnArea),
    ("rgn-contains", 3, ffRgnContains),
    ("buf-create", 2, ffBufCreate), ("buf-free", 1, ffBufFree),
    ("buf-set", 4, ffBufSet), ("buf-fill-rect", 6, ffBufFillRect),
    ("buf-fill-region", 3, ffBufFillRegion), ("buf-pixel", 3, ffBufPixel),
]


class State:
    def __init__(s, w, h, bar):
        s.desk = DT.Desk(w, h, bar)
        s.regions = [None] * MAX_RGN
        s.buffers = [None] * MAX_BUF      # (bytearray, w, h)


def arg(m, args, n):
    """n-й аргумент як int, або None."""
    p = args
    for _ in range(n):
        if p.tag != L.CONS:
            return None
        p = m.cdr(p)
    if p.tag != L.CONS:
        return None
    v = m.car(p)
    return v.payload if v.tag == L.INT else None


def get_pixel(buf, w, h, x, y):
    if x < 0 or y < 0 or x >= w or y >= h:
        return 0
    p = (y * w + x) * 3
    return buf[p] | (buf[p+1] << 8) | (buf[p+2] << 16)


def put_pixel(buf, w, h, x, y, color):
    if x < 0 or y < 0 or x >= w or y >= h:
        return
    p = (y * w + x) * 3
    buf[p] = color & 0xFF
    buf[p+1] = (color >> 8) & 0xFF
    buf[p+2] = (color >> 16) & 0xFF


def ffi_call(m, st, fn, args):
    T = lambda: L.make_sym(m.intern("t"))

    if fn == ffWCreate:
        x, y, w, h = arg(m, args, 0), arg(m, args, 1), arg(m, args, 2), arg(m, args, 3)
        x = x or 0; y = y or 0; w = w if w is not None else 10; h = h if h is not None else 10
        idx = VT.add_view(st.desk.T, st.desk.T.Root, x, y, w, h, True)
        return L.make_nil() if idx < 0 else L.make_int(idx)

    if fn == ffWDestroy:
        idx = arg(m, args, 0)
        if idx is None or idx <= st.desk.T.Root or idx >= st.desk.T.Count:
            return L.make_nil()
        st.desk.T.Nodes[idx].Visible = False
        st.desk.T.Nodes[idx].IsWindow = False
        DT.mark_dirty_all(st.desk)
        return L.make_int(1)

    if fn == ffWMove:
        idx, x, y = arg(m, args, 0), arg(m, args, 1), arg(m, args, 2)
        if None in (idx, x, y): return L.make_nil()
        if idx <= st.desk.T.Root or idx >= st.desk.T.Count: return L.make_nil()
        DT.mark_dirty_view(st.desk, idx)
        st.desk.T.Nodes[idx].X = x; st.desk.T.Nodes[idx].Y = y
        DT.mark_dirty_view(st.desk, idx)
        return L.make_int(1)

    if fn == ffWResize:
        idx, w, h = arg(m, args, 0), arg(m, args, 1), arg(m, args, 2)
        if None in (idx, w, h): return L.make_nil()
        if idx <= st.desk.T.Root or idx >= st.desk.T.Count: return L.make_nil()
        DT.mark_dirty_view(st.desk, idx)
        st.desk.T.Nodes[idx].W = w; st.desk.T.Nodes[idx].H = h
        DT.mark_dirty_view(st.desk, idx)
        return L.make_int(1)

    if fn in (ffWShow, ffWHide):
        idx = arg(m, args, 0)
        if idx is None or idx <= st.desk.T.Root or idx >= st.desk.T.Count:
            return L.make_nil()
        st.desk.T.Nodes[idx].Visible = (fn == ffWShow)
        DT.mark_dirty_all(st.desk)
        return L.make_int(1)

    if fn == ffWFocus:
        idx = arg(m, args, 0)
        if idx is None: return L.make_nil()
        return L.make_int(1 if DT.focus_view(st.desk, idx) else 0)

    if fn == ffWRaise:
        idx = arg(m, args, 0)
        if idx is None: return L.make_nil()
        VT.bring_to_front(st.desk.T, idx)
        DT.mark_dirty_all(st.desk)
        return L.make_int(1)

    if fn == ffWList:
        res = L.make_nil()
        for i in range(st.desk.T.Count - 1, 0, -1):
            if st.desk.T.Nodes[i].IsWindow:
                res = m.cons(L.make_int(i), res)
        return res

    if fn == ffWVisibleArea:
        idx = arg(m, args, 0)
        if idx is None: return L.make_nil()
        return L.make_int(V.area(VT.visible_region(st.desk.T, idx)))

    if fn == ffWVisibleRegion:
        idx = arg(m, args, 0)
        if idx is None: return L.make_nil()
        for i in range(MAX_RGN):
            if st.regions[i] is None:
                st.regions[i] = VT.visible_region(st.desk.T, idx)
                return L.make_int(i)
        return L.make_nil()

    if fn == ffMenuSet:
        idx, mid = arg(m, args, 0), arg(m, args, 1)
        if None in (idx, mid): return L.make_nil()
        if idx < 0 or idx >= 64: return L.make_nil()
        st.desk.MenuOf[idx] = mid
        return L.make_int(1)

    if fn == ffMenuOwner:
        return L.make_int(st.desk.MenuOwner)

    if fn == ffCmdDispatch:
        cmd = arg(m, args, 0)
        if cmd is None: return L.make_nil()
        return L.make_int(DT.dispatch(st.desk, DT.ekCommand))

    if fn in (ffRgnRect, ffRgnUnion, ffRgnDiff, ffRgnIntersect, ffRgnXor):
        if fn == ffRgnRect:
            x, y, w, h = (arg(m, args, i) for i in range(4))
            if None in (x, y, w, h): return L.make_nil()
            acc = V.rect(x, y, w, h)
        else:
            a1, a2 = arg(m, args, 0), arg(m, args, 1)
            if None in (a1, a2): return L.make_nil()
            if not (0 <= a1 < MAX_RGN) or st.regions[a1] is None: return L.make_nil()
            if not (0 <= a2 < MAX_RGN) or st.regions[a2] is None: return L.make_nil()
            op = {ffRgnUnion: 'or', ffRgnDiff: 'andnot',
                  ffRgnIntersect: 'and', ffRgnXor: 'xor'}[fn]
            acc = V.combine(st.regions[a1], st.regions[a2], op)
        for i in range(MAX_RGN):
            if st.regions[i] is None:
                st.regions[i] = acc
                return L.make_int(i)
        return L.make_nil()

    if fn == ffRgnArea:
        r = arg(m, args, 0)
        if r is None or not (0 <= r < MAX_RGN) or st.regions[r] is None:
            return L.make_nil()
        return L.make_int(V.area(st.regions[r]))

    if fn == ffRgnContains:
        r, x, y = arg(m, args, 0), arg(m, args, 1), arg(m, args, 2)
        if None in (r, x, y): return L.make_nil()
        if not (0 <= r < MAX_RGN) or st.regions[r] is None: return L.make_nil()
        return T() if V.contains(st.regions[r], x, y) else L.make_nil()

    if fn == ffBufCreate:
        w, h = arg(m, args, 0), arg(m, args, 1)
        if None in (w, h) or w <= 0 or h <= 0: return L.make_nil()
        for i in range(MAX_BUF):
            if st.buffers[i] is None:
                st.buffers[i] = (bytearray(w * h * 3), w, h)
                return L.make_int(i)
        return L.make_nil()

    if fn == ffBufFree:
        b = arg(m, args, 0)
        if b is None or not (0 <= b < MAX_BUF) or st.buffers[b] is None:
            return L.make_nil()
        st.buffers[b] = None
        return L.make_int(1)

    if fn == ffBufSet:
        b, x, y, c = (arg(m, args, i) for i in range(4))
        if None in (b, x, y, c): return L.make_nil()
        if not (0 <= b < MAX_BUF) or st.buffers[b] is None: return L.make_nil()
        buf, w, h = st.buffers[b]
        put_pixel(buf, w, h, x, y, c)
        return L.make_int(1)

    if fn == ffBufFillRect:
        b, x, y, w, h, c = (arg(m, args, i) for i in range(6))
        if None in (b, x, y, w, h, c): return L.make_nil()
        if not (0 <= b < MAX_BUF) or st.buffers[b] is None: return L.make_nil()
        buf, bw, bh = st.buffers[b]
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                put_pixel(buf, bw, bh, xx, yy, c)
        return L.make_int(1)

    if fn == ffBufFillRegion:
        b, r, c = arg(m, args, 0), arg(m, args, 1), arg(m, args, 2)
        if None in (b, r, c): return L.make_nil()
        if not (0 <= b < MAX_BUF) or st.buffers[b] is None: return L.make_nil()
        if not (0 <= r < MAX_RGN) or st.regions[r] is None: return L.make_nil()
        buf, bw, bh = st.buffers[b]
        for run in st.regions[r].Runs:
            for xx in range(run.X1, run.X2):
                put_pixel(buf, bw, bh, run.Y, xx, c)
        return L.make_int(1)

    if fn == ffBufPixel:
        b, x, y = arg(m, args, 0), arg(m, args, 1), arg(m, args, 2)
        if None in (b, x, y): return L.make_nil()
        if not (0 <= b < MAX_BUF) or st.buffers[b] is None: return L.make_nil()
        buf, w, h = st.buffers[b]
        return L.make_int(get_pixel(buf, w, h, x, y))

    return L.make_nil()


# --- підключення до ядра Ліспа ---

_current = {"st": None}


def install_ffi(m, w=80, h=40, bar=1):
    st = State(w, h, bar)
    _current["st"] = st
    for name, _arity, fid in TABLE:
        m.globals = L.bind(m, L.make_sym(m.intern(name)),
                           L.V(L.PRIM + 100 + fid, fid), m.globals)
    # перехоплюємо виклик: тег PRIM+100+fid -> наша функція
    orig = L.apply_fn

    def patched(m2, fn, args):
        if fn.tag >= L.PRIM + 100:
            return ffi_call(m2, _current["st"], fn.payload, args)
        return orig(m2, fn, args)

    L.apply_fn = patched
    return st


# --- тести ---

fails = []
def check(name, got, want):
    if got != want:
        fails.append(f"{name}: отримано «{got}», очікувалось «{want}»")

# таблиця
check("кількість функцій", len(TABLE), 27)
check("Id = індекс", all(t[2] == i for i, t in enumerate(TABLE)), True)
check("імена унікальні", len({t[0] for t in TABLE}), 27)

m = L.Machine()
L.install_globals(m)
st = install_ffi(m)

check("створення вікна", L.eval_string(m, "(define w1 (w-create 0 0 30 20))"), "w1")
L.eval_string(m, "(define w2 (w-create 20 10 30 20))")
check("видима площа w1", L.eval_string(m, "(w-visible-area w1)"), "500")
check("видима площа w2", L.eval_string(m, "(w-visible-area w2)"), "600")
check("фокус", L.eval_string(m, "(w-focus w1)"), "1")
check("меню перейшло", L.eval_string(m, "(menu-owner)"), "1")

check("створення регіону", L.eval_string(m, "(define r1 (rgn-rect 0 0 10 10))"), "r1")
check("площа регіону", L.eval_string(m, "(rgn-area r1)"), "100")
check("точка в регіоні", L.eval_string(m, "(rgn-contains r1 5 5)"), "t")
check("точка поза", L.eval_string(m, "(rgn-contains r1 50 5)"), "nil")
L.eval_string(m, "(define r2 (rgn-rect 5 5 10 10))")
check("перетин", L.eval_string(m, "(rgn-area (rgn-intersect r1 r2))"), "25")
check("об'єднання", L.eval_string(m, "(rgn-area (rgn-union r1 r2))"), "175")
check("різниця", L.eval_string(m, "(rgn-area (rgn-diff r1 r2))"), "75")

check("створення буфера", L.eval_string(m, "(define b (buf-create 8 8))"), "b")
check("запис пікселя", L.eval_string(m, "(buf-set b 1 1 255)"), "1")
check("читання пікселя", L.eval_string(m, "(buf-pixel b 1 1)"), "255")
L.eval_string(m, "(buf-fill-rect b 0 0 8 8 16711680)")
check("заливка прямокутника", L.eval_string(m, "(buf-pixel b 7 7)"), "16711680")
check("звільнення буфера", L.eval_string(m, "(buf-free b)"), "1")

check("чужий id регіону", L.eval_string(m, "(rgn-area 999)"), "nil")
check("чужий id буфера", L.eval_string(m, "(buf-pixel 99 0 0)"), "nil")
check("ядро живеться", L.eval_string(m, "(+ 1 2)"), "3")

print(f"{len(fails)} невдач" if fails else "усі тести пройдено")
for f in fails:
    print("  FAIL", f)
