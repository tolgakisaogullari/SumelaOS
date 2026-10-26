#!/usr/bin/env python3
"""Dependency-free test: auto-update-memory.py never writes a `lint` line to the wiki's _LOG.md (R1-11).

Every run used to append "## [<date>] lint | Auto memory update: ..." to the tracked, shared
_LOG.md, burying the human entries under maintenance pings. The status line now goes to stdout
and to the per-developer, gitignored .sumela/.memory-sync.log.

Contract pinned here (t_auto_update_memory_never_writes_log_lint), on a stubbed run (graphify,
the wiki sync and the Qdrant check are stand-ins; nothing leaves the process):
  * the _LOG.md bytes are unchanged (CRLF, non-ASCII text and no final newline included), and
    nothing else under the wiki is written
  * stdout carries the status line, and .sumela/.memory-sync.log gets the same line appended,
    after what the log already held
  * a failing stage is reported in the same line (graphify=FAIL) and _LOG.md still never changes
  * without .sumela/ the run warns and creates nothing
  * --graph-only writes neither

Run directly:

    python3 tests/test_auto_update_memory_log.py

Exits non-zero when an assertion fails. No pytest / third-party deps.
"""
import contextlib
import importlib.util
import io
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MODULE_PATH = REPO / "scripts/auto-update-memory.py"
LOG_BYTES = "# Log\r\n\r\n## [2026-10-01] decision | A human entry — ş ğ ı İ\r\n\r\nLast line, no newline".encode("utf-8")
LINE_RE = r"## \[\d{4}-\d{2}-\d{2}\] lint \| Auto memory update: graphify=%s, wiki_sync=OK, qdrant=OK"


def _load_module():
    spec = importlib.util.spec_from_file_location("auto_update_memory_log_under_test", MODULE_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class FakeRun:
    """Stands in for subprocess.run: `graphify update .` writes graph.json and graph.html (or
    fails with rc), every other call (the wiki sync) succeeds without writing anything."""

    def __init__(self, root: Path, graphify_rc: int = 0):
        self.root = root
        self.graphify_rc = graphify_rc
        self.calls = []

    def __call__(self, cmd, *args, **kwargs):
        cmd = [str(c) for c in cmd]
        self.calls.append(cmd)
        rc = 0
        if cmd[:2] == ["graphify", "update"]:
            rc = self.graphify_rc
            if rc == 0:
                out = self.root / "graphify-out"
                out.mkdir(exist_ok=True)
                (out / "graph.json").write_text(json.dumps({"nodes": [{"id": "n"}], "links": []}), encoding="utf-8")
                (out / "graph.html").write_text("<html></html>", encoding="utf-8")
        return subprocess.CompletedProcess(cmd, rc, stdout="", stderr="" if rc == 0 else "stub failure")


def _project(root: Path, with_sumela: bool = True) -> Path:
    wiki = root / "docs/second-brain/wiki"
    wiki.mkdir(parents=True)
    (wiki / "_LOG.md").write_bytes(LOG_BYTES)
    (wiki / "page.md").write_bytes(b"# Page\n")
    if with_sumela:
        sync = root / ".sumela/memory-plugins/graphify-code-graph/scripts/sync-graphify-to-obsidian.py"
        sync.parent.mkdir(parents=True)
        sync.write_text("# stand-in: the stubbed subprocess.run never runs it\n", encoding="utf-8")
    return root


def _wiki_snapshot(root: Path) -> dict:
    wiki = root / "docs/second-brain/wiki"
    return {str(p.relative_to(wiki)): p.read_bytes() for p in sorted(wiki.rglob("*")) if p.is_file()}


def _run(mod, root: Path, *extra, graphify_rc: int = 0):
    """main() on <root> with the stubs in place -> (stdout, exit code)."""
    fake = FakeRun(root, graphify_rc)
    saved = (mod.subprocess.run, mod.check_qdrant, sys.argv)
    mod.subprocess.run = fake
    mod.check_qdrant = lambda host, port: True
    sys.argv = ["auto-update-memory.py", "--project-root", str(root),
                "--qdrant-host", "127.0.0.1", "--qdrant-port", "1", *extra]
    buf = io.StringIO()
    code = 0
    try:
        with contextlib.redirect_stdout(buf):
            try:
                mod.main()
            except SystemExit as e:
                code = e.code if isinstance(e.code, int) else 1
    finally:
        mod.subprocess.run, mod.check_qdrant, sys.argv = saved
    return buf.getvalue(), code


def check(name, cond, detail=""):
    if cond:
        print(f"  PASS  {name}")
    else:
        print(f"  FAIL  {name}" + (f"\n        {detail}" if detail else ""))
        check.failed += 1
check.failed = 0


def main():
    mod = _load_module()
    print("t_auto_update_memory_never_writes_log_lint")

    # 1. A full run: stdout and .sumela/.memory-sync.log carry the line; _LOG.md never changes.
    with tempfile.TemporaryDirectory() as d:
        root = _project(Path(d).resolve())
        before = _wiki_snapshot(root)
        sync_log = root / ".sumela/.memory-sync.log"
        sync_log.write_bytes(b"===== wiki-sync @ 2026-10-01 00:00:00 =====\n")
        out, code = _run(mod, root)
        ok_re = LINE_RE % "OK"
        printed = [l for l in out.splitlines() if re.fullmatch(ok_re, l)]
        check("the run succeeds", code == 0, f"exit {code}")
        check("_LOG.md bytes are unchanged", (root / "docs/second-brain/wiki/_LOG.md").read_bytes() == LOG_BYTES)
        check("nothing else under the wiki is written", _wiki_snapshot(root) == before)
        check("stdout carries the status line", len(printed) == 1, out)
        logged = sync_log.read_bytes().decode("utf-8")
        check("the same line is appended to .sumela/.memory-sync.log",
              bool(printed) and logged == "===== wiki-sync @ 2026-10-01 00:00:00 =====\n" + printed[0] + "\n", repr(logged))
        check("stdout names the log it wrote", ".sumela/.memory-sync.log" in out)

        out, code = _run(mod, root)
        lines = sync_log.read_bytes().decode("utf-8").split("\n")
        check("a second run appends a second line", len([l for l in lines if re.fullmatch(ok_re, l)]) == 2, repr(lines))
        check("_LOG.md is still unchanged after two runs", (root / "docs/second-brain/wiki/_LOG.md").read_bytes() == LOG_BYTES)

    # 2. A failing stage is reported in the same line; _LOG.md still never changes.
    with tempfile.TemporaryDirectory() as d:
        root = _project(Path(d).resolve())
        out, code = _run(mod, root, graphify_rc=2)
        fail_line = [l for l in out.splitlines() if re.fullmatch(LINE_RE % "FAIL", l)]
        check("graphify failure: exit 1", code == 1, f"exit {code}")
        check("graphify failure: the line says graphify=FAIL", len(fail_line) == 1, out)
        check("graphify failure: logged to .sumela/.memory-sync.log",
              bool(fail_line) and (root / ".sumela/.memory-sync.log").read_text(encoding="utf-8") == fail_line[0] + "\n")
        check("graphify failure: _LOG.md bytes are unchanged", (root / "docs/second-brain/wiki/_LOG.md").read_bytes() == LOG_BYTES)

    # 3. No .sumela/: a warning, nothing created, _LOG.md untouched.
    with tempfile.TemporaryDirectory() as d:
        root = _project(Path(d).resolve(), with_sumela=False)
        out, code = _run(mod, root)
        check("no .sumela/: the status line is still printed", any(re.fullmatch(r"## \[.*\] lint \| .*", l) for l in out.splitlines()), out)
        check("no .sumela/: a WARN names the log", "WARN  could not append to" in out, out)
        check("no .sumela/: no .sumela/ is created", not (root / ".sumela").exists())
        check("no .sumela/: _LOG.md bytes are unchanged", (root / "docs/second-brain/wiki/_LOG.md").read_bytes() == LOG_BYTES)

    # 4. --graph-only (the git hooks): neither the wiki nor the status log.
    with tempfile.TemporaryDirectory() as d:
        root = _project(Path(d).resolve())
        before = _wiki_snapshot(root)
        out, code = _run(mod, root, "--graph-only")
        check("--graph-only: exit 0", code == 0, f"exit {code}")
        check("--graph-only: the wiki is unchanged", _wiki_snapshot(root) == before)
        check("--graph-only: no status log written", not (root / ".sumela/.memory-sync.log").exists())

    if check.failed:
        print(f"\n{check.failed} assertion(s) failed.")
        sys.exit(1)
    print("\nAll auto-update-memory log assertions passed.")


if __name__ == "__main__":
    main()
