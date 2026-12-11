#!/usr/bin/env python3
"""Read-only inventory of archive debt. Heuristic findings stay :unverified."""
from __future__ import annotations
import json, re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEXT = {".md",".lisp",".py",".sh",".s",".pas",".pp",".rs",".c",".h",".toml",".yml",".yaml",".json",".scm",".txt"}
SOURCE = {".s",".pas",".pp",".lisp",".rs",".c",".h"}
MARKER = re.compile(r"^\s*(?:#|//|;|\*|<!--)\s*(?P<comment_marker>TODO|FIXME|HACK|XXX)\b|\b(?P<label_marker>TODO|FIXME|HACK|XXX)\s*:", re.I)

class ScanError(RuntimeError): pass

def git(*args):
    p = subprocess.run(["git","-C",str(ROOT),*args],capture_output=True,text=True)
    if p.returncode:
        raise ScanError(f"git {' '.join(args)} exited {p.returncode}: {p.stderr.strip()[:400]}")
    return p.stdout

def read(rel):
    data=(ROOT/rel).read_bytes()
    return "" if b"\0" in data else data.decode("utf-8",errors="replace")

def check_marker_recognizer():
    fixtures = [
        ("# TODO: track this", "TODO"),
        ("// FIXME: reject this", "FIXME"),
        (" ; HACK workaround", "HACK"),
        ("<!-- XXX: placeholder -->", "XXX"),
        ("Historical note mentions TODO in an upstream README", None),
        ('(user-journey . ("inventory of TODO markers"))', None),
        ('MARKER = re.compile(r"\\b(TODO|FIXME|HACK|XXX)\\b")', None),
    ]
    for line, expected in fixtures:
        match = MARKER.search(line)
        actual = None if match is None else (
            match.group("comment_marker") or match.group("label_marker")
        ).upper()
        if actual != expected:
            raise ScanError(
                f"marker recognizer mismatch for {line!r}: expected {expected!r}, got {actual!r}"
            )
    return len(fixtures)


def main():
    paths=[x for x in git("ls-files","-z").split("\0") if x and not x.startswith(("external/","artifacts/","target/"))]
    marker_fixtures=check_marker_recognizer()
    todos=[]
    for rel in paths:
        if rel in {"scripts/scan-archive.py","tasks.lisp"}: continue
        if Path(rel).suffix.lower() not in TEXT: continue
        for n,line in enumerate(read(rel).splitlines(),1):
            m=MARKER.search(line)
            if m: todos.append({"kind":"todo-marker","status":":unverified","path":rel,"line":n,"marker":(m.group("comment_marker") or m.group("label_marker")).upper(),"excerpt":line.strip()[:160]})

    docs=[read(p).casefold() for p in paths if p.startswith("docs/") and p.lower().endswith(".md")]
    doc_candidates=[]
    for rel in paths:
        if rel.startswith("src/") and Path(rel).suffix.lower() in SOURCE:
            name=Path(rel).name.casefold()
            if not any(name in d for d in docs):
                doc_candidates.append({"kind":"documentation-reference","status":":unverified","path":rel,"reason":"source basename absent from docs/*.md; review manually"})

    modules=subprocess.run(["git","-C",str(ROOT),"config","-f",".gitmodules","--get-regexp",r"^submodule\..*\.path$"],capture_output=True,text=True)
    if modules.returncode not in (0,1): raise ScanError("cannot parse .gitmodules: "+modules.stderr.strip())
    configured={line.split(None,1)[1] for line in modules.stdout.splitlines() if len(line.split(None,1))==2}
    actual={}
    for line in git("ls-tree","-r","HEAD").splitlines():
        left,sep,path=line.partition("\t")
        f=left.split()
        if sep and len(f)==3 and f[0]=="160000" and f[1]=="commit": actual[path]=f[2]
    pin_errors=[]
    pin_findings=[]
    for path in sorted(configured-set(actual)): pin_errors.append(f".gitmodules declares {path} without a HEAD gitlink")
    for path in sorted(set(actual)-configured): pin_errors.append(f"HEAD gitlink {path} is not declared in .gitmodules")
    for path,sha in sorted(actual.items()):
        manifest=f"refs/{Path(path).name}-pin.lisp"
        if not (ROOT/manifest).is_file():
            pin_findings.append({"kind":"pin-manifest","status":":unverified","path":path,"commit":sha,"reason":f"missing conventional {manifest}"})
            continue
        m=re.search(r'\(commit\s+\.\s+"([0-9a-f]{40})"\)',read(manifest))
        if not m: pin_errors.append(f"{manifest} has no parseable 40-hex commit field")
        elif m.group(1)!=sha: pin_errors.append(f"{path} gitlink {sha} differs from {manifest} commit {m.group(1)}")
        else: pin_findings.append({"kind":"pin-match","status":":verified","path":path,"manifest":manifest,"commit":sha})

    wf="\n".join(read(p) for p in paths if p.startswith(".github/workflows/") and Path(p).suffix.lower() in {".yml",".yaml"})
    test_paths=[p for p in paths if (p.startswith("tests/") or (p.startswith("scripts/test-") and Path(p).suffix.lower() in {".sh",".py"})) and Path(p).suffix.lower() in TEXT]
    legacy_doc=read("docs/LEGACY-PRE-ADR004-SCRIPTS.md") if (ROOT/"docs/LEGACY-PRE-ADR004-SCRIPTS.md").is_file() else ""
    legacy_tests=[{"kind":"test-wiring-disposition","status":":verified-legacy","path":p,"source":"docs/LEGACY-PRE-ADR004-SCRIPTS.md"} for p in test_paths if p not in wf and Path(p).name in legacy_doc]
    test_candidates=[{"kind":"test-wiring","status":":unverified","path":p,"reason":"not statically named in workflow and no explicit legacy disposition; indirect invocation may still exist"} for p in test_paths if p not in wf and Path(p).name not in legacy_doc]

    head=git("rev-parse","HEAD").strip()
    report={"schema":"wsm-os-lisp/archive-scan/1","commit":head,"tracked_paths_scanned":len(paths),"todo_markers":todos,"documentation_candidates":doc_candidates,"pin_findings":pin_findings,"pin_integrity_errors":pin_errors,"test_wiring_candidates":test_candidates,"legacy_test_dispositions":legacy_tests,"summary":{"marker_fixtures_passed":marker_fixtures,"todo_markers":len(todos),"documentation_candidates_unverified":len(doc_candidates),"pin_integrity_errors":len(pin_errors),"test_wiring_candidates_unverified":len(test_candidates),"legacy_test_dispositions_verified":len(legacy_tests)}}
    out=ROOT/"evidence/archive-scan.json"
    out.parent.mkdir(parents=True,exist_ok=True)
    out.write_text(json.dumps(report,ensure_ascii=False,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(f"ARCHIVE-SCAN: commit={head} tracked={len(paths)}")
    print(f"ARCHIVE-SCAN-MARKER-FIXTURES: {marker_fixtures}/{marker_fixtures} PASS")
    print("ARCHIVE-SCAN-SUMMARY: "+ " ".join(f"{k}={v}" for k,v in report["summary"].items()))
    for error in pin_errors: print("PIN-INTEGRITY-FAIL: "+error)
    for item in (todos+doc_candidates+pin_findings+legacy_tests+test_candidates)[:60]: print("FINDING: "+json.dumps(item,ensure_ascii=False,sort_keys=True))
    result="FAIL" if pin_errors else "PASS"
    print("RESULT: "+result)
    return 1 if pin_errors else 0

if __name__=="__main__":
    try: sys.exit(main())
    except (ScanError,OSError) as exc:
        print("ARCHIVE-SCAN-ERROR: "+str(exc),file=sys.stderr)
        print("RESULT: FAIL")
        sys.exit(1)
