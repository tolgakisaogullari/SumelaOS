#!/usr/bin/env python3
"""Token report v1 (R1-09): discovery, privacy, sections; quality metrics and baselines (R1-10).

scripts/sumela-token-report.py reads a developer's local Claude Code transcripts, so privacy is
its first requirement: it prints aggregates and allow-listed labels only. This suite builds
throwaway installs (a git repository with .sumela/, a HOME, a CLAUDE_CONFIG_DIR and an
XDG_STATE_HOME, all under one temporary directory) and synthetic transcripts in the JSONL
shapes Claude Code writes. Nothing outside the temporary directory is read or written; the
developer's own ~/.claude is never touched (HOME is redirected for every run).

  t_canaries_never_leak            canaries in every channel (user, assistant and thinking text,
                                   tool inputs and outputs, paths, branch names, ticket-shaped
                                   IDs, review/handoff/upgrade paths, worktree names, tool, MCP,
                                   agent and model names, attachments, task records, cwd, session
                                   ids) never reach stdout, --json, --static or the state seam;
                                   the report writes no file
  t_no_network                     socket.socket raises: the report still runs; no network module
  t_exit_codes_0_2_1               0 ok; 2 no transcripts / no session (with the --static hint);
                                   1 outside an install, usage error, internal error (generic)
  t_compaction_subagent_powershell_worktree_windows_paths
  t_claude_config_dir_honoured
  t_state_key_matches_bash         the Python key equals scripts/lib/sumela-state.sh's (R1-03)
  t_digest_and_boot_reads_detected A4, A5, allow_large, A6
  t_a15_not_satisfied_by_bootstrap_digest_alone
  t_malformed_lines_counted_not_fatal
  R1-10 (quality metrics and baselines):
  t_review_frontmatter_aggregates  Q11 by tier, Q12 rounds and escalations, Q13 from rule_refs or
                                   the body's .sumela/rules/ paths; names never print
  t_q11_not_computable_when_tree_gone
                                   changed_lines from the field, from git (the tree's commit or
                                   the branch tip), or not computable when the tree is gone
  t_test_cmd_prefix_failures       Q14: repeatable --test-cmd, word-bounded prefixes, the final
                                   check before the last commit or push, subagents, background,
                                   exit codes a pipe or a later command decides (unclassified)
  t_baseline_roundtrip_and_schema_rejects_extra_keys
  t_import_day0_roundtrip          a synthetic Day-0 pair under the full-length state key
  t_share_has_no_paths_or_dates
  t_baseline_file_mode_0600
  t_compare_gate_rule_and_insufficient_sample  (and: save then compare prints zero deltas)
  t_q16_mechanical
  t_weekly_baseline_merge_is_idempotent
  t_git_derived_metrics            Q15, Q20, A18, A19 on a fixture history with set dates
  plus: label_path's allow-list, the sanitizer (trailing newlines included), the research
  model's arithmetic (totals and carried chars by hand), --until/--since, handoffs and
  R_continuation (a bare mention is no request), the SumelaOS-session filter, linked and
  removed worktrees' transcript directories, A16/A16b/Q17, hostile text that must not make a
  regex backtrack, git's stderr and tracing, --static, the wrappers, and the framework manifest
  against the source (strict once .sumela/VERSION is past the previous final tag).

Run:  python3 -I tests/test_token_report.py
Exit 0 = all assertions passed, 1 = a failure (printed above). Standard library only.
"""
import contextlib
import hashlib
import importlib.util
import io
import json
import os
import re
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parent.parent
SCRIPT = REPO / "scripts" / "sumela-token-report.py"
SH = REPO / "scripts" / "sumela-token-report.sh"
PS1 = REPO / "scripts" / "sumela-token-report.ps1"
STATE_LIB = REPO / "scripts" / "lib" / "sumela-state.sh"
BUDGETS = REPO / "scripts" / "lib" / "sumela-context-budgets.tsv"
UTC = timezone.utc
FAILS = []


def check(name, cond, detail=""):
    print(("  PASS  " if cond else "  FAIL  ") + name + ("" if cond or not detail else "  (" + str(detail)[:400] + ")"))
    if not cond:
        FAILS.append(name)


def load_module():
    spec = importlib.util.spec_from_file_location("sumela_token_report_under_test", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


M = load_module()


# ---------------------------------------------------------------------------- transcripts
class Tx:
    """One synthetic Claude Code transcript: one line per content block, one message id (and
    one usage record) per API request, tool results in user lines, as Claude Code writes them."""

    def __init__(self, cwd, branch="main", sid="s0", t0=None, version="2.1.300", ctx=20000):
        self.cwd, self.branch, self.sid, self.version = cwd, branch, sid, version
        self.t = t0 or datetime(2026, 10, 1, 9, 0, 0, tzinfo=UTC)
        self.lines = []
        self.n = 0
        self.ctx = ctx

    def _stamp(self, step):
        self.t += timedelta(seconds=step)
        return self.t.strftime("%Y-%m-%dT%H:%M:%S.000Z")

    def _uid(self):
        self.n += 1
        return "%s-u%05d" % (self.sid, self.n)

    def _base(self, typ, step=20):
        return {"type": typ, "timestamp": self._stamp(step), "uuid": self._uid(), "parentUuid": None,
                "sessionId": self.sid, "cwd": self.cwd, "gitBranch": self.branch, "version": self.version,
                "isSidechain": False, "userType": "external"}

    def raw(self, s):
        self.lines.append(s)

    def user(self, text, **kw):
        d = self._base("user")
        d["message"] = {"role": "user", "content": text}
        d.update(kw)
        self.lines.append(json.dumps(d))
        return d["uuid"]

    def usage(self, grow, out, think, ctx=None):
        self.ctx = ctx if ctx is not None else self.ctx + grow
        cr = int(self.ctx * 0.9)
        cc = self.ctx - cr - 3
        return {"input_tokens": 3, "cache_creation_input_tokens": cc, "cache_read_input_tokens": cr, "output_tokens": out,
                "cache_creation": {"ephemeral_5m_input_tokens": 0, "ephemeral_1h_input_tokens": cc},
                "output_tokens_details": {"thinking_tokens": think}, "service_tier": "standard"}

    def assistant(self, blocks, grow=3000, out=200, think=50, model="claude-opus-5-5", step=20, ctx=None, usage=None):
        mid = "msg_%s_%05d" % (self.sid, self.n + 1)
        u = usage if usage is not None else self.usage(grow, out, think, ctx)
        for b in blocks:
            d = self._base("assistant", step)
            step = 1
            d["message"] = {"id": mid, "type": "message", "role": "assistant", "model": model, "content": [b], "usage": u}
            d["requestId"] = "req_" + mid
            d["effort"] = "high"
            self.lines.append(json.dumps(d))
        return mid

    def say(self, text, **kw):
        return self.assistant([{"type": "text", "text": text}], **kw)

    def tool(self, name, inp, result="ok", is_error=False, tur=None, branch_after=None, **kw):
        tid = "toolu_%s_%05d" % (self.sid, self.n + 1)
        self.assistant([{"type": "tool_use", "id": tid, "name": name, "input": inp}], **kw)
        if branch_after:
            self.branch = branch_after
        d = self._base("user", 5)
        d["message"] = {"role": "user", "content": [{"type": "tool_result", "tool_use_id": tid, "content": result,
                                                     "is_error": is_error}]}
        if tur is not None:
            d["toolUseResult"] = tur
        self.lines.append(json.dumps(d))
        return d["uuid"]

    def compact(self, preserved=(), summary="summary of the earlier conversation"):
        d = self._base("system")
        d.update({"subtype": "compact_boundary", "content": "Conversation compacted", "level": "info",
                  "compactMetadata": {"trigger": "auto", "preTokens": self.ctx, "preservedMessages": {"allUuids": list(preserved)}}})
        self.lines.append(json.dumps(d))
        self.ctx = 30000
        d = self._base("user")
        d["isCompactSummary"] = True
        d["message"] = {"role": "user", "content": summary}
        self.lines.append(json.dumps(d))

    def attach(self, att, rendered=None):
        d = self._base("attachment", 1)
        d["attachment"] = att
        if rendered is not None:
            d["rendered"] = [{"content": rendered}]
        self.lines.append(json.dumps(d))

    def snapshot(self, sp_chars=12000, tools=("Bash", "Read", "Edit", "Write", "Agent")):
        self.attach({"type": "prompt_snapshot", "systemPrompt": ["s" * sp_chars],
                     "tools": [{"name": t, "description": "d" * 300, "schema": {"type": "object"}} for t in tools]})

    def contract(self):
        """The bootstrap's read of the contract: this is what makes a session a SumelaOS session."""
        return self.tool("Read", {"file_path": self.cwd + "/.sumela/sumela-prompt.md"}, "c" * 4000)

    def text(self):
        return "\n".join(self.lines) + "\n"


def slug(path):
    return re.sub(r"[/\\:.]", "-", str(path))


class Fx:
    """A throwaway install: HOME, the default CLAUDE_CONFIG_DIR (HOME/.claude), XDG_STATE_HOME and
    a git repository holding .sumela/, all under <base>."""

    def __init__(self, base, name="proj", sub="", home_name="home"):
        self.base = Path(base)
        self.base.mkdir(parents=True, exist_ok=True)
        self.home = self.base / home_name
        self.home.mkdir(exist_ok=True)
        self.state = self.base / "state"
        self.cfg = self.home / ".claude"
        self.repo = self.base / name
        self.repo.mkdir()
        self.root = self.repo / sub if sub else self.repo
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "dev@example.com")
        self.git("config", "user.name", "Dev Example")
        (self.root / ".sumela").mkdir(parents=True)
        (self.root / ".sumela" / "VERSION").write_text("0.20.0\n")
        (self.root / "src").mkdir(exist_ok=True)
        (self.root / "src" / "a.txt").write_text("x\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "init")

    def env(self, **kw):
        e = {k: v for k, v in os.environ.items()
             if not k.startswith("GIT_") and k not in ("CLAUDE_CONFIG_DIR", "XDG_STATE_HOME", "LOCALAPPDATA", "HOME")}
        e.update(HOME=str(self.home), XDG_STATE_HOME=str(self.state), GIT_CONFIG_NOSYSTEM="1")
        e.update({k: str(v) for k, v in kw.items() if v is not None})
        for k in [k for k, v in kw.items() if v is None]:
            e.pop(k, None)
        return e

    def git(self, *args, cwd=None):
        return subprocess.run(["git", "-C", str(cwd or self.repo)] + list(args), check=True, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, env=self.env()).stdout.decode()

    def pdir(self, path=None, cfg=None):
        d = Path(cfg or self.cfg) / "projects" / slug(path or self.root)
        d.mkdir(parents=True, exist_ok=True)
        return d

    def session(self, tx, cfg=None, path=None):
        (self.pdir(path, cfg) / (tx.sid + ".jsonl")).write_text(tx.text(), encoding="utf-8")

    def subagent(self, sid, agent_id, tx, meta, cfg=None):
        d = self.pdir(None, cfg) / sid / "subagents"
        d.mkdir(parents=True, exist_ok=True)
        (d / ("agent-" + agent_id + ".jsonl")).write_text(tx.text(), encoding="utf-8")
        (d / ("agent-" + agent_id + ".meta.json")).write_text(json.dumps(meta), encoding="utf-8")

    def tx(self, sid, **kw):
        return Tx(str(self.root), sid=sid, **kw)

    def run(self, *args, cwd=None, **envkw):
        p = subprocess.run([sys.executable, "-I", str(SCRIPT)] + list(args), cwd=str(cwd or self.root),
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env(**envkw))
        return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")

    def json(self, *args, **kw):
        rc, out, err = self.run("--json", *args, **kw)
        try:
            return rc, json.loads(out), err
        except ValueError:
            return rc, {}, err + out


def sec(rep, *path):
    cur = rep.get("sections", {})
    for p in path:
        if not isinstance(cur, dict) or p not in cur:
            return None
        cur = cur[p]
    return cur


@contextlib.contextmanager
def in_process(fx, cwd=None, **envkw):
    """Run the module in this process with the fixture's environment and working directory."""
    saved_env, saved_cwd = dict(os.environ), os.getcwd()
    os.environ.clear()
    os.environ.update(fx.env(**envkw))
    os.chdir(str(cwd or fx.root))
    try:
        yield
    finally:
        os.chdir(saved_cwd)
        os.environ.clear()
        os.environ.update(saved_env)


def call_main(args):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        rc = M.main(list(args))
    return rc, out.getvalue(), err.getvalue()


def tmpdir():
    return Path(tempfile.mkdtemp(prefix="sumela-tr-")).resolve()


def snapshot_tree(root, skip=()):
    out = {}
    for dp, dns, fns in os.walk(str(root)):
        if any(dp == str(s) or dp.startswith(str(s) + os.sep) for s in skip):
            continue
        for fn in fns:
            p = os.path.join(dp, fn)
            st = os.lstat(p)
            out[p] = (st.st_size, st.st_mtime_ns)
    return out


# ---------------------------------------------------------------------------- t_canaries_never_leak
CANARIES = ["ZqUserCanary", "ZqAsstCanary", "ZqThinkCanary", "ZqCmdCanary", "ZqOutCanary", "zqpathcanary", "zqdircanary",
            "zqfilecanary", "zqbranchcanary", "CNRY-4821", "zqticket", "zqextcnry", "zqskillcanary", "zqrulecanary",
            "zqmcpcanary", "ZqToolCanary", "zqagentcanary", "zqmodelcanary", "ZqHookCanary", "zqattachcanary",
            "zqsidcanary", "zqrepocanary", "zqhomecanary", "zqreviewcanary", "zqhandoffcanary", "zqupgradecanary",
            "zqwikicanary", "zqsumcanary", "zqspeccanary", "zqartdircanary", "zqtaskcanary", "zqwtcanary", "zqcwtcanary",
            "zqversioncanary", "zqmsgmodelcanary", "zqinstrcanary", "zqqueuedcanary", "zqsummarycanary",
            "zqagentpromptcanary", "zqdomaincanary", "zqgrepcanary", "zqeditcanary", "zqmemorycanary",
            "zq\u00f6\u015fcanary", "zqpluginscanary", "zqcorefilecanary", "zqsubcanary", "zqstaticcanary", "zqoutside"]


def build_canary_fixture(base):
    fx = Fx(base, name="proj-zqrepocanary", home_name="zqhomecanary")
    r = str(fx.root)
    # a linked worktree whose directory and branch carry canaries
    fx.git("worktree", "add", "-q", "-b", "feat/zqbranchcanary-CNRY-4821", str(fx.repo / ".worktrees" / "zqwtcanary"))
    wt = str(fx.repo / ".worktrees" / "zqwtcanary")
    # a task record for that branch (A15), with canaries in its name and text
    tasks = fx.root / "docs" / "second-brain" / "wiki" / "_tasks"
    tasks.mkdir(parents=True)
    (tasks / "2026-10-14-zqtaskcanary.md").write_text(
        "---\ntype: task\ntitle: zqtaskcanary CNRY-4821\n---\n\n# Task\n\n## Task Ground Rules\n- R1 \u00b7 2026-10-14 \u00b7 user \u00b7 "
        "zqtaskcanary rule\n\n## Continue Point\n\n### feat/zqbranchcanary-CNRY-4821\n- 2026-10-14 \u00b7 next zqtaskcanary\n",
        encoding="utf-8")
    (fx.root / "scripts" / "lib").mkdir(parents=True)
    shutil.copy(str(BUDGETS), str(fx.root / "scripts" / "lib" / "sumela-context-budgets.tsv"))
    (fx.root / "AGENTS.md").write_text("zqstaticcanary pointer text\n")

    t = fx.tx("zqsidcanary-0001", branch="feat/zqbranchcanary-CNRY-4821", version="zqversioncanary")
    t.snapshot(tools=("Bash", "Read", "ZqToolCanary", "mcp__zqmcpcanary__zqtool"))
    t.attach({"type": "instructions", "files": [{"path": r + "/CLAUDE.md", "content": "pointer", "type": "Project"},
                                                {"path": "/elsewhere/zqinstrcanary/CLAUDE.md", "content": "zqinstrcanary", "type": "User"},
                                                {"path": str(fx.home) + "/.claude/projects/x/memory/MEMORY.md",
                                                 "content": "zqmemorycanary index", "type": "AutoMem"}]},
             rendered="pointer zqinstrcanary zqmemorycanary index")
    t.attach({"type": "file", "filename": r + "/.sumela/sumela-prompt.md", "displayPath": ".sumela/sumela-prompt.md"},
             rendered="contract text")
    t.attach({"type": "file", "filename": r + "/zqattachcanary/notes.md", "displayPath": "zqattachcanary/notes.md"},
             rendered="zqattachcanary attached")
    t.attach({"type": "hook_additional_context", "hookName": "ZqHookCanary", "hookEvent": "SessionStart"},
             rendered="ZqHookCanary context")
    t.attach({"type": "queued_command", "commandMode": "prompt", "prompt": "zqqueuedcanary"}, rendered="zqqueuedcanary")
    t.attach({"type": "skill_listing", "content": "- zqskillcanary: zqskillcanary does things\n- brainstorming: x\n",
              "skillCount": 2}, rendered="- zqskillcanary: zqskillcanary does things")
    t.contract()
    t.user("ZqUserCanary please fix CNRY-4821 in src/zqpathcanary/app.py for Ms. Zq\u00f6\u015fcanary")
    t.assistant([{"type": "thinking", "thinking": "ZqThinkCanary private reasoning", "signature": "sig"}])
    t.say("ZqAsstCanary I will look at zqfilecanary.md and the zqticket-77 ticket", model="claude-zqmsgmodelcanary")
    t.tool("Bash", {"command": "cat src/zqpathcanary/app.py | grep ZqCmdCanary && echo CNRY-4821", "description": "ZqCmdCanary"},
           "ZqOutCanary line\nCNRY-4821\n")
    t.tool("Read", {"file_path": r + "/src/zqdircanary/zqfilecanary.py"}, "ZqOutCanary code")
    t.tool("Read", {"file_path": r + "/zqdircanary/notes.zqextcnry"}, "ZqOutCanary")
    t.tool("Read", {"file_path": "/Users/zqoutside/secret/zqfilecanary.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/.sumela/skills/zqskillcanary/SKILL.md"}, "ZqOutCanary overlay skill")
    t.tool("Read", {"file_path": r + "/.sumela/skills/brainstorming/zqcorefilecanary-notes.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/.sumela/skills/brainstorming/SKILL.md"}, "b" * 3000)
    t.tool("Read", {"file_path": r + "/.sumela/rules/zqrulecanary/security_protocol.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/.sumela/rules/zqrulecanary.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/.sumela/memory-plugins/zqpluginscanary/SKILL.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/.sumela/reviews/feat-zqbranchcanary-zqreviewcanary-r2.md"}, "ZqOutCanary review")
    t.tool("Read", {"file_path": r + "/.sumela/.upgrade/zqupgradecanary/plan.txt"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/zqwikicanary.md"}, "ZqOutCanary page")
    t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/session-summaries/2026-10-14-zqsumcanary.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/zqsubcanary/zqsubcanary.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/docs/second-brain/artifacts/zqartdircanary/x.md"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/src/zq\u00f6\u015fcanary/x.py"}, "ZqOutCanary")
    t.tool("Read", {"file_path": wt + "/src/zqpathcanary.py"}, "ZqOutCanary")
    t.tool("Read", {"file_path": r + "/.claude/worktrees/zqcwtcanary/.sumela/skills/context-handoff/SKILL.md"}, "h" * 2000)
    t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"},
           "rules from docs/second-brain/wiki/_tasks/2026-10-14-zqtaskcanary.md: zqtaskcanary rule")
    t.tool("Grep", {"pattern": "zqgrepcanary", "path": r + "/src/zqpathcanary"}, "ZqOutCanary match")
    t.tool("Edit", {"file_path": wt + "/src/zqpathcanary.py", "old_string": "zqeditcanary", "new_string": "zqeditcanary2"}, "ok")
    t.tool("Write", {"file_path": r + "/docs/second-brain/artifacts/specs/2026-10-14-zqspeccanary.md", "content": "zqspeccanary"}, "ok")
    t.tool("Write", {"file_path": r + "/.sumela/.handoff/2026-10-14-zqhandoffcanary.md",
                     "content": "## Session Handoff \u2014 2026-10-14\nzqhandoffcanary\n### Handoff Completeness\nFull\n"}, "ok")
    t.tool("WebFetch", {"url": "https://zqdomaincanary.example/CNRY-4821", "prompt": "ZqCmdCanary"}, "ZqOutCanary page")
    t.tool("mcp__zqmcpcanary__zqtool", {"query": "ZqCmdCanary"}, "ZqOutCanary mcp " * 400)
    t.tool("ZqToolCanary", {"x": "ZqCmdCanary"}, "ZqOutCanary custom " * 400)
    t.tool("Agent", {"description": "zqagentpromptcanary", "prompt": "You are the Implementer subagent zqagentpromptcanary",
                     "subagent_type": "zqagentcanary"}, "ZqOutCanary agent result", tur={"status": "completed"})
    t.tool("Skill", {"skill": "zqskillcanary", "args": "ZqCmdCanary"}, "Launching skill: zqskillcanary")
    t.user("<command-name>/zqskillcanary</command-name>")
    t.user("Base directory for this skill: " + r + "/.sumela/skills/zqskillcanary\n\nzqskillcanary body", isMeta=True)
    t.compact(preserved=[], summary="zqsummarycanary ZqUserCanary CNRY-4821")
    t.say("ZqAsstCanary after compaction " + "y" * 900)
    fx.session(t)
    # a subagent with a custom type and model, and canaries in its prompt and output
    s = Tx(wt, branch="feat/zqbranchcanary-CNRY-4821", sid="zqsidcanary-0001")
    s.user("You are the Implementer subagent for Task 3: zqagentpromptcanary CNRY-4821")
    s.tool("Bash", {"command": "cat " + wt + "/src/zqpathcanary.py"}, "ZqOutCanary")
    s.say("Status: DONE zqagentpromptcanary")
    fx.subagent("zqsidcanary-0001", "a1zqsubcanary", s, {"agentType": "zqagentcanary", "model": "claude-zqmodelcanary",
                                                         "description": "zqagentpromptcanary CNRY-4821", "spawnDepth": 1})
    return fx


def t_canaries_never_leak():
    print("== t_canaries_never_leak")
    base = tmpdir()
    try:
        fx = build_canary_fixture(base)
        # R1-10: review reports whose names, branches, trees and bodies carry canaries
        rv = fx.root / ".sumela" / "reviews"
        rv.mkdir()
        (rv / "2026-10-01T10-00-00Z-feat-zqbranchcanary-zqreviewcanary.md").write_text(
            "---\nreviewed_state: tree:%s\nbranch: feat/zqbranchcanary-CNRY-4821\nreviewed_at: 2026-10-01T10:00:00Z\n"
            "tier: zqreviewcanary\nround: 2\nverdict: zqreviewcanary\nuser_decision: zqreviewcanary\n"
            "findings: critical=1 important=1\nrule_refs: .sumela/rules/zqrulecanary.md\n---\n\n- r2.F1 ZqOutCanary\n" % ("c" * 40),
            encoding="utf-8")
        before = snapshot_tree(base, skip=[fx.state])
        outs = {}
        for args in ([], ["--json"], ["--all-sessions"], ["--all-sessions", "--json"], ["--static"], ["--static", "--json"],
                     ["--until", "2026-10-01T09:05:00Z", "--json"],
                     ["--test-cmd", "cat src/zqpathcanary", "--save-baseline", "zqb"], ["--compare", "zqb", "--json"],
                     ["--compare", "zqb"], ["--share"], ["--share", "--json"], ["--split-at", "2026-10-01T09:05:00Z", "--json"]):
            rc, out, err = fx.run(*args)
            outs[" ".join(args) or "(text)"] = (rc, out, err)
        rc, rep, err = fx.json()
        check("the canary fixture reports (exit 0)", rc == 0, err)
        check("the report saw the canary session", sec(rep, "data_quality", "sessions_included") == 1, sec(rep, "data_quality"))
        check("every label passed the allow-list (labels_redacted = 0)", sec(rep, "data_quality", "labels_redacted") == 0,
              sec(rep, "data_quality", "labels_redacted"))
        check("every line of the fixture was processed (unprocessable_lines = 0)",
              sec(rep, "data_quality", "unprocessable_lines") == 0, sec(rep, "data_quality"))
        files = sec(rep, "framework_reads", "by_file") or {}
        for want in (".sumela/skills/brainstorming/SKILL.md", ".sumela/skills/<overlay>/*.md", ".sumela/rules/<overlay>/*.md",
                     ".sumela/<runtime>/*.md", ".sumela/<runtime>/*.txt", ".sumela/skills/brainstorming/*.md",
                     "docs/second-brain/wiki/<page>/*.md", "docs/second-brain/wiki/session-summaries/*.md",
                     "docs/second-brain/artifacts/<dir>/*.md", ".sumela/skills/context-handoff/SKILL.md",
                     ".sumela/memory-plugins/<overlay>/*.md", ".sumela/sumela-prompt.md"):
            check("framework reads label the canary path as %s" % want, want in files, sorted(files))
        check("the subagent's custom type prints as <custom>", "<custom>" in (sec(rep, "subagents", "by_agent_type") or {}))
        check("the subagent's custom model prints as <other>", "<other>" in (sec(rep, "subagents", "by_model") or {}))
        check("the custom tool and the MCP tool print as other and mcp:other",
              {"tool_result:other", "tool_result:mcp:other"} <= set(sec(rep, "composition", "all", "shares_pct") or {}))
        check("A15 saw the canary branch's record", (sec(rep, "second_brain", "a15_continuity") or {}).get("n") == 1)
        # the state seam (R1-10 writes baselines through it): a saved report holds no canary either
        with in_process(fx):
            path = M.write_state_file(str(fx.root), "token-report/canary-check.json", M.render_json(rep).encode())
        st = os.stat(path)
        check("the state seam writes 0600", stat.S_IMODE(st.st_mode) == 0o600, oct(st.st_mode))
        check("…inside a 0700 directory", stat.S_IMODE(os.stat(os.path.dirname(path)).st_mode) == 0o700)
        check("…under XDG_STATE_HOME/sumela/<key>/, never under ~/.claude",
              path.startswith(str(fx.state) + "/sumela/") and "/.claude/" not in path, path)
        saved = ""
        for dp, _, fns in os.walk(str(fx.state)):
            for fn in fns:
                saved += Path(dp, fn).read_text(encoding="utf-8", errors="replace")
        outs["state directory"] = (0, saved, "")
        leaks = []
        for label, (rc, out, err) in outs.items():
            low = (out + "\n" + err).lower()
            for c in CANARIES:
                if c.lower() in low:
                    leaks.append("%s: %s" % (label, c))
            for p in (str(base), str(fx.home), str(fx.repo)):
                if p in out or p in err:
                    leaks.append("%s: an absolute fixture path" % label)
        check("no canary in stdout, stderr, --json, --static, a baseline, --compare, --share or the state directory (0 leaks)",
              not leaks, leaks[:12])
        check("the saved baseline came from the canary session and its review",
              len(load_saved(fx, "zqb")["sessions"]) == 1 and len(load_saved(fx, "zqb")["reviews"]) == 1)
        check("nothing needed redacting in any output (the quality, baseline, compare and share sections included)",
              not [k for k, v in outs.items() if "<redacted>" in v[1]], [k for k, v in outs.items() if "<redacted>" in v[1]])
        check("every run exited 0 or 2", all(v[0] in (0, 2) for k, v in outs.items() if k != "state directory"),
              {k: v[0] for k, v in outs.items()})
        check("the outputs are ASCII", all(v[1].isascii() for v in outs.values()))
        after = snapshot_tree(base, skip=[fx.state])
        check("the report wrote no file outside the state directory", before == after,
              sorted(set(after) ^ set(before))[:5])
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


# ---------------------------------------------------------------------------- simple sessions
def basic_session(fx, sid="s1", n=6, **kw):
    t = fx.tx(sid, **kw)
    t.snapshot()
    t.user("start the session")
    t.contract()
    for i in range(n):
        t.say("working %d" % i)
    fx.session(t)
    return t


def t_no_network():
    print("== t_no_network")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)
        src = SCRIPT.read_text(encoding="utf-8")
        mods = re.findall(r"^\s*(?:import|from)\s+([A-Za-z0-9_.]+)", src, re.M)
        net = {"socket", "ssl", "http", "urllib", "ftplib", "smtplib", "poplib", "imaplib", "telnetlib", "xmlrpc",
               "asyncio", "requests", "urllib3", "selectors"}
        check("the report imports no network module", not (set(m.split(".")[0] for m in mods) & net), mods)
        saved = (socket.socket, socket.create_connection, socket.getaddrinfo)

        def boom(*a, **k):
            raise AssertionError("network access")

        class NoSocket(socket.socket):
            def __init__(self, *a, **k):
                raise AssertionError("network access")
        socket.socket, socket.create_connection, socket.getaddrinfo = NoSocket, boom, boom
        try:
            with in_process(fx):
                rc, out, err = call_main(["--json"])
        finally:
            socket.socket, socket.create_connection, socket.getaddrinfo = saved
        check("with socket.socket raising, the report still runs (exit 0)", rc == 0, err)
        check("…and prints its report", '"status": "ok"' in out)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_exit_codes_0_2_1():
    print("== t_exit_codes_0_2_1")
    base = tmpdir()
    try:
        fx = Fx(base)
        rc, out, err = fx.run()
        check("no transcripts for this install: exit 2", rc == 2, (rc, err))
        check("…with the --static hint", "--static" in out, out)
        rc, rep, _ = fx.json()
        check("…and --json says no_transcripts with the hint", rc == 2 and rep.get("status") == "no_transcripts"
              and "--static" in rep.get("hint", ""), rep)
        basic_session(fx)
        rc, out, err = fx.run()
        check("a SumelaOS session: exit 0", rc == 0, err)
        check("…nothing on stderr", err == "", err)
        rc, out, err = fx.run("--since", "2027-01-01")
        check("no session in the window: exit 2", rc == 2, (rc, err))
        check("…with the --static hint", "--static" in out, out)
        rc, out, err = fx.run(cwd=str(base))
        check("outside any install: exit 1", rc == 1, (rc, out))
        check("…one generic line on stderr, nothing on stdout", out == "" and len(err.strip().splitlines()) == 1, err)
        nogit = base / "nogit-zqpathcanary"
        (nogit / ".sumela").mkdir(parents=True)
        p = subprocess.run([sys.executable, "-I", str(SCRIPT)], cwd=str(nogit), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env=fx.env(GIT_CEILING_DIRECTORIES=str(base)))
        err = p.stderr.decode()
        check("an install git cannot read: exit 1, one fixed line naming no path (git's own message is not printed)",
              p.returncode == 1 and len(err.strip().splitlines()) == 1 and "zqpathcanary" not in err
              and "git status" in err and p.stdout == b"", err)
        wtb = fx.repo / ".worktrees" / "zqbrokenwt"
        fx.git("worktree", "add", "-q", "-b", "zqbroken", str(wtb))
        shutil.rmtree(str(fx.repo / ".git" / "worktrees" / "zqbrokenwt"))
        rc, out, err = fx.run(cwd=str(wtb))
        check("a worktree whose git link is broken: exit 1 and one fixed stderr line naming no path",
              rc == 1 and len(err.strip().splitlines()) == 1 and str(base) not in err and "zqbroken" not in err, err)
        rc, out, err = fx.run(GIT_TRACE2="1", GIT_TRACE="1", GIT_TRACE_SETUP="1")
        check("git tracing in the environment: nothing reaches stderr", rc == 0 and err == "", err[:300])
        trace = base / "zqtrace.json"
        rc, out, err = fx.run(GIT_TRACE2_EVENT=str(trace))
        check("…and a trace2 event target gets no record of the tool's git calls", rc == 0 and not trace.exists(), err[:200])
        rc, out, err = fx.run("--bogus")
        check("a usage error: exit 1 with the usage", rc == 1 and "usage:" in err and out == "", (rc, err))
        rc, out, err = fx.run("--until", "not-a-date")
        check("an invalid date: exit 1", rc == 1, (rc, err))
        rc, out, err = fx.run("--help")
        check("--help: exit 0 with the usage", rc == 0 and "usage:" in out, (rc, out))
        rc, out, err = fx.run("--static")
        check("--static without the budget table: exit 2", rc == 2 and "sumela-context-budgets.tsv" in out, (rc, out))
        # an internal error prints a generic line only: the exception's text could carry data
        saved = M.parse_corpus

        def broken(*a, **k):
            raise RuntimeError("zqerrcanary /Users/someone/secret CNRY-4821")
        M.parse_corpus = broken
        try:
            with in_process(fx):
                rc, out, err = call_main([])
        finally:
            M.parse_corpus = saved
        check("an internal error: exit 1", rc == 1, (rc, err))
        check("…stdout empty, one generic stderr line naming only the class",
              out == "" and err.strip() == "sumela-token-report: could not run (internal error: RuntimeError); no data was printed", err)
        check("…the exception's text never printed", "zqerrcanary" not in err and "CNRY" not in err and "/Users" not in err)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


# ---------------------------------------------------------------------------- compaction, subagents, PowerShell, worktrees, Windows
def t_compaction_subagent_powershell_worktree_windows_paths():
    print("== t_compaction_subagent_powershell_worktree_windows_paths")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        t = fx.tx("s1")
        t.snapshot()
        keep = t.user("the task: " + "p" * 1000)
        t.contract()
        t.tool("Read", {"file_path": r + "/.sumela/skills/context-handoff/SKILL.md"}, "h" * 5000)
        t.say("ok")
        t.compact(preserved=[keep])
        t.say("after the compaction")
        t.tool("PowerShell", {"command": "Get-Content -Path .sumela\\skills\\using-second-brain\\SKILL.md -TotalCount 40"}, "u" * 3000)
        t.tool("PowerShell", {"command": "gc docs\\second-brain\\wiki\\_INDEX.md | Select-Object -First 5"}, "i" * 500)
        t.tool("Read", {"file_path": r + "/.claude/worktrees/feat-zqwt/.sumela/skills/writing-plans/SKILL.md"}, "w" * 1500)
        t.tool("Read", {"file_path": r + "/.worktrees/feat-zqwt2/src/app.py"}, "code")
        t.tool("Agent", {"description": "task 3", "prompt": "You are the Implementer subagent for Task 3"}, "DONE",
               tur={"status": "completed"})
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh task close 2026-10-14-x --promoted D1"}, "closed")
        fx.session(t)
        s = Tx(r, sid="s1")
        s.user("You are the Implementer subagent for Task 3: implement it")
        s.tool("Read", {"file_path": r + "/.sumela/skills/subagent-driven-development/implementer-prompt.md"}, "x" * 800)
        s.compact()
        s.tool("SubagentHandback", {"message": "Status: DONE_WITH_CONCERNS\nall good"}, "ok")
        fx.subagent("s1", "a1", s, {"agentType": "general-purpose", "model": "claude-sonnet-4-5", "spawnDepth": 1})
        s2 = Tx(r, sid="s1")
        s2.user("Explore the code")
        s2.say("found it")
        fx.subagent("s1", "a2", s2, {"agentType": "Explore"})
        rc, rep, err = fx.json()
        check("exit 0", rc == 0, err)
        check("one compaction in the main thread", sec(rep, "session_shape", "compactions", "main") == 1,
              sec(rep, "session_shape", "compactions"))
        check("…and one in a subagent", sec(rep, "subagents", "compactions") == 1)
        check("two subagent threads", sec(rep, "subagents", "threads") == 2, sec(rep, "subagents"))
        roles = sec(rep, "subagents", "by_role") or {}
        check("roles from the framework's prompt phrases: implementer and explore",
              roles.get("implementer", {}).get("threads") == 1 and roles.get("explore", {}).get("threads") == 1, roles)
        check("agent types and models print from the fixed lists",
              set(sec(rep, "subagents", "by_agent_type") or {}) == {"general-purpose", "Explore"}
              and set(sec(rep, "subagents", "by_model") or {}) == {"claude-sonnet-4-5", "<none>"},
              (sec(rep, "subagents", "by_agent_type"), sec(rep, "subagents", "by_model")))
        ti = sec(rep, "guardrails", "turn_inflation") or {}
        check("the implementer's handback status counts as a completed task; task close is reported, never added",
              ti.get("completed_tasks") == 1 and ti.get("task_close_calls") == 1, ti)
        files = sec(rep, "framework_reads", "by_file") or {}
        check("PowerShell Get-Content reads are framework reads", ".sumela/skills/using-second-brain/SKILL.md" in files, sorted(files))
        check("…gc too (the wiki index)", "docs/second-brain/wiki/_INDEX.md" in files, sorted(files))
        check("a Claude Code worktree path prints without its name", ".sumela/skills/writing-plans/SKILL.md" in files, sorted(files))
        rc, out, _ = fx.run()
        check("worktree names never print", "zqwt" not in out)
        tot = sec(rep, "totals", "main") or {}
        # the preserved prompt (1,000+ chars) survives the compaction: carried by every request
        n_req = tot.get("requests")
        user_carried = (tot.get("carried_chars_by_group") or {}).get("user")
        check("a preserved message is carried by every request after the compaction too",
              user_carried is not None and user_carried >= 1010 * n_req, (user_carried, n_req))
        # ---- Windows paths, in process: git cannot produce a drive-letter root on this machine
        win_root = "C:/Users/dev/proj"
        pdir = Path(base, "wincfg", "projects", "C--Users-dev-proj")
        pdir.mkdir(parents=True)
        w = Tx("C:\\Users\\dev\\proj", sid="w1")
        w.snapshot()
        w.user("hello")
        w.tool("Read", {"file_path": "C:\\Users\\dev\\proj\\.sumela\\sumela-prompt.md"}, "c" * 400)
        w.tool("Read", {"file_path": "c:\\users\\dev\\proj\\docs\\second-brain\\wiki\\_INDEX.md"}, "i" * 400)
        w.tool("PowerShell", {"command": "Get-Content \"C:\\Users\\dev\\proj\\.sumela\\skills\\context-handoff\\SKILL.md\""}, "h" * 900)
        w.tool("Bash", {"command": "cat /c/Users/dev/proj/.sumela/rules/security_protocol.md"}, "r" * 300)
        w.tool("Read", {"file_path": "C:\\Users\\dev\\proj\\.claude\\worktrees\\zqwinwt\\.sumela\\skills\\writing-plans\\SKILL.md"}, "w" * 300)
        (pdir / "w1.jsonl").write_text(w.text(), encoding="utf-8")
        inst = M.Install(win_root, [(win_root, None)], "", str(Path(base, "wincfg")), "C:/Users/dev",
                         [(str(pdir), win_root, True)], {"main"})
        opts = M.Opts()
        wrep = M.report_from_install(inst, opts)
        check("Windows: the contract read by a drive-letter path makes a SumelaOS session",
              sec(wrep, "data_quality", "sessions_included") == 1, sec(wrep, "data_quality"))
        wf = sec(wrep, "framework_reads", "by_file") or {}
        for want in (".sumela/sumela-prompt.md", "docs/second-brain/wiki/_INDEX.md", ".sumela/skills/context-handoff/SKILL.md",
                     ".sumela/rules/security_protocol.md", ".sumela/skills/writing-plans/SKILL.md"):
            check("Windows: %s labelled from a backslash, lower-case or /c/ path" % want, want in wf, sorted(wf))
        check("Windows: a whole-file read of the index by a lower-case path counts for A5",
              (sec(wrep, "second_brain", "a5_whole_file_reads") or {}).get("attempts") == 1)
        check("Windows: an outside drive is <outside>", M.label_path("D:\\zq\\x.md", inst.roots) == "<outside>/*.md")
        check("Windows: the slug maps the drive colon and backslashes",
              "C--Users-dev-proj" in M.slugs("C:/Users/dev/proj") and "C--Users-dev-proj" in M.slugs("C:\\Users\\dev\\proj"))
        check("Windows: labels_redacted = 0", sec(wrep, "data_quality", "labels_redacted") == 0)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_claude_config_dir_honoured():
    print("== t_claude_config_dir_honoured")
    base = tmpdir()
    try:
        fx = Fx(base)
        alt = base / "altcfg"
        for sid in ("a1", "a2"):
            t = fx.tx(sid)
            t.contract()
            t.say("x")
            fx.session(t, cfg=alt)
        basic_session(fx, sid="decoy")
        rc, rep, err = fx.json(CLAUDE_CONFIG_DIR=str(alt))
        check("CLAUDE_CONFIG_DIR is read (2 sessions there)", rc == 0 and sec(rep, "data_quality", "sessions_included") == 2,
              (rc, err, sec(rep, "data_quality")))
        rc, rep, err = fx.json()
        check("without it, ~/.claude is read (the 1 session there)", rc == 0 and sec(rep, "data_quality", "sessions_included") == 1,
              (rc, err))
        empty = base / "emptycfg"
        empty.mkdir()
        rc, rep, err = fx.json(CLAUDE_CONFIG_DIR=str(empty))
        check("an empty CLAUDE_CONFIG_DIR: exit 2, never a fall-back to ~/.claude", rc == 2 and rep.get("status") == "no_transcripts")
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_state_key_matches_bash():
    print("== t_state_key_matches_bash")
    base = tmpdir()
    try:
        fx = Fx(base)
        fx.git("worktree", "add", "-q", "-b", "topic", str(base / "wt"))
        mono = Fx(base / "m", name="mono", sub="svc/a")
        uni = Fx(base / "u", name="\u00f6 \u015f dir")
        cases = [(fx, fx.root, fx.root), (fx, base / "wt", base / "wt"), (fx, fx.root / "src", fx.root),
                 (mono, mono.root, mono.root), (uni, uni.root, uni.root)]
        for f, cwd, root in cases:
            p = subprocess.run(["bash", "-c", '. "$1"; cd "$2" && sumela_state_dir', "_", str(STATE_LIB), str(cwd)],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=f.env())
            want = p.stdout.decode("utf-8", "surrogateescape").strip()
            with in_process(f, cwd=str(cwd)):
                got = M.state_dir(str(root))
                found = M.find_install_root(None)
            label = str(cwd)[len(str(base)):]
            check("Python's state directory equals sumela_state_dir (%s)" % label, p.returncode == 0 and got == want, (want, got))
            check("…the install root is found from the working directory (%s)" % label, found is not None)
        with in_process(fx, XDG_STATE_HOME="relative/dir"):
            got = M.state_dir(str(fx.root))
        check("a relative XDG_STATE_HOME is ignored, as in bash", got.startswith(str(fx.home) + "/.local/state/sumela/"), got)
        with in_process(fx):
            try:
                M.write_state_file(str(fx.root), "../escape.json", b"x")
                refused = False
            except M.Failure:
                refused = True
            p = M.write_state_file(str(fx.root), "a.json", b"one")
            p2 = M.write_state_file(str(fx.root), "a.json", b"two")
        check("write_state_file refuses '..'", refused)
        check("write_state_file replaces in place", p == p2 and Path(p).read_bytes() == b"two")
        check("…and leaves no temporary file", not [n for n in os.listdir(os.path.dirname(p)) if "sumela-tmp" in n])
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


# ---------------------------------------------------------------------------- second brain
def t_digest_and_boot_reads_detected():
    print("== t_digest_and_boot_reads_detected")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        t = fx.tx("s1")
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest"}, "digest output")
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/_INDEX.md"},
               "<tool_use_error>File content (604.0KB) exceeds maximum allowed size (256KB).</tool_use_error>", is_error=True)
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/active-project-context.md", "offset": 1, "limit": 50}, "a" * 900)
        t.tool("Bash", {"command": "cat docs/second-brain/wiki/active-project-context.md | head -50"}, "a" * 700)
        t.tool("Grep", {"pattern": "Sprint", "path": r + "/docs/second-brain/wiki/_INDEX.md"}, "match")
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/architecture-decisions.md", "allow_large": True}, "d" * 3000)
        fx.session(t)
        t2 = fx.tx("s2")
        t2.contract()
        for i in range(11):
            t2.say("step %d" % i)
        t2.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest"}, "late digest")
        fx.session(t2)
        t3 = fx.tx("s3")
        t3.contract()
        t3.tool("PowerShell", {"command": "pwsh -NoProfile -File scripts/sumela-wiki.ps1 -C ..\\wt digest --branch"}, "x")
        t3.tool("Bash", {"command": "grep -n 'sumela-wiki digest' docs/notes.md"}, "x")
        fx.session(t3)
        rc, rep, err = fx.json()
        check("exit 0", rc == 0, err)
        sb = sec(rep, "second_brain") or {}
        check("A4: a digest among the first 10 requests in 2 of 3 sessions",
              sb.get("a4_digest_in_first_10_requests", {}).get("k") == 2 and sb["a4_digest_in_first_10_requests"].get("n") == 3,
              sb.get("a4_digest_in_first_10_requests"))
        a5 = sb.get("a5_whole_file_reads", {})
        check("A5: two whole-file reads of wiki special files, one refused at the size limit",
              a5.get("attempts") == 2 and a5.get("failures") == 1 and a5.get("size_refused") == 1, a5)
        check("A5: the failure is a boot-time one and its file is labelled",
              a5.get("failures_first_30_requests") == 1 and
              (a5.get("by_file") or {}).get("docs/second-brain/wiki/_INDEX.md", {}).get("failures") == 1, a5)
        check("A5: a ranged read is not a whole-file read",
              "docs/second-brain/wiki/active-project-context.md" not in (a5.get("by_file") or {}))
        check("allow_large: one call, on a wiki file", sb.get("allow_large_reads") == {"calls": 1, "on_wiki_files": 1},
              sb.get("allow_large_reads"))
        a6 = sb.get("a6_calls_naming_boot_files", {})
        check("A6: four calls name the boot files (Read, Read, cat, Grep), in one session",
              a6.get("calls") == 4 and a6.get("sessions") == 1 and a6.get("calls_by_file") == {"_INDEX.md": 2, "active-project-context.md": 2},
              a6)
        calls = sb.get("wiki_tool_calls", {})
        check("wiki tool calls: 2 digests and 1 digest --branch (a grep for the phrase is no call)",
              calls.get("digest") == 2 and calls.get("digest_branch") == 1, calls)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_a15_not_satisfied_by_bootstrap_digest_alone():
    print("== t_a15_not_satisfied_by_bootstrap_digest_alone")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        rec = "2026-10-14-zqa15task.md"
        tasks = fx.root / "docs" / "second-brain" / "wiki" / "_tasks"
        tasks.mkdir(parents=True)
        (tasks / rec).write_text("---\ntype: task\n---\n\n# Task\r\n\r\n## Task Ground Rules\r\n\r\n## Continue Point\r\n\r\n"
                                 "### feat/zqa15branch\r\n- 2026-10-14 \u00b7 next\r\n\r\n### feat/zqa15second\r\n- 2026-10-14 \u00b7 next\r\n"
                                 "\r\n## Sessions\r\n", encoding="utf-8")
        block = "Task rules (from docs/second-brain/wiki/_tasks/%s):\n- R1 rule" % rec
        br = "feat/zqa15branch"

        def edit(t):
            t.tool("Edit", {"file_path": r + "/src/a.txt", "old_string": "x", "new_string": "y"}, "ok")

        # S1: the bootstrap digest (no --branch) names the record: not enough
        t = fx.tx("s1", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest"}, block)
        edit(t)
        fx.session(t)
        # S2: digest --branch naming the record, then the edit: satisfied
        t = fx.tx("s2", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, block)
        edit(t)
        fx.session(t)
        # S3: digest --branch, then a compaction, then the edit: not satisfied
        t = fx.tx("s3", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, block)
        t.compact()
        edit(t)
        fx.session(t)
        # S4: the rules obtained on the base, then a branch switch, then the edit: not satisfied
        t = fx.tx("s4", branch="main")
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, block)
        t.tool("Bash", {"command": "git switch " + br}, "Switched to branch", branch_after=br)
        edit(t)
        fx.session(t)
        # S5: the post-checkout block names the record after the switch: satisfied
        t = fx.tx("s5", branch="main")
        t.contract()
        t.tool("Bash", {"command": "git checkout " + br}, "Switched to branch\n" + block, branch_after=br)
        edit(t)
        fx.session(t)
        # S6: an edit on a branch without a record does not qualify
        t = fx.tx("s6", branch="feat/no-record")
        t.contract()
        edit(t)
        fx.session(t)
        # S7: task show naming the record: satisfied
        t = fx.tx("s7", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh task show --task 2026-10-14-zqa15task --rules"}, block)
        edit(t)
        fx.session(t)
        # S8: the rules shown on the main checkout, then a cd into the branch's linked worktree (no
        # gitBranch change recorded), then an edit there: not satisfied (a worktree entry)
        wt = base / "wt15"
        fx.git("worktree", "add", "-q", "-b", br, str(wt))
        t = fx.tx("s8", branch="main")
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh task show --task 2026-10-14-zqa15task"}, block)
        t.tool("Bash", {"command": "cd ../wt15 && git status"}, "On branch")
        t.tool("Edit", {"file_path": str(wt) + "/src/a.txt", "old_string": "x", "new_string": "y"}, "ok")
        fx.session(t)
        # S9: the same, but digest --branch after the cd: satisfied
        t = fx.tx("s9", branch="main")
        t.contract()
        t.tool("Bash", {"command": "cd " + str(wt)}, "")
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, block)
        t.tool("Edit", {"file_path": str(wt) + "/src/a.txt", "old_string": "x", "new_string": "y"}, "ok")
        fx.session(t)
        # S10: a session working in the worktree prefixes its commands with cd <wt>: no new entry
        t = Tx(str(wt), sid="s10", branch=br)
        t.contract()
        t.tool("Bash", {"command": "cd " + str(wt) + " && bash scripts/sumela-wiki.sh digest --branch"}, block)
        t.tool("Bash", {"command": "cd " + str(wt) + " && git status"}, "On branch")
        t.tool("Edit", {"file_path": str(wt) + "/src/a.txt", "old_string": "x", "new_string": "y"}, "ok")
        fx.session(t)
        # S11: a path checkout (git checkout .) is no branch switch
        t = fx.tx("s11", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, block)
        t.tool("Bash", {"command": "git checkout ."}, "Updated 1 path")
        edit(t)
        fx.session(t)
        # S12: an explicit switch whose block prints at once; gitBranch shows it one line later
        t = fx.tx("s12", branch="main")
        t.contract()
        t.tool("Bash", {"command": "git switch " + br}, "Switched to branch\n" + block)
        t.branch = br
        t.say("now on the branch")
        edit(t)
        fx.session(t)
        # S13: a temp-file write first is no edit on the branch; the repo edit follows the rules
        t = fx.tx("s13", branch=br)
        t.contract()
        t.tool("Write", {"file_path": "/tmp/scratch-notes.md", "content": "notes"}, "ok")
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, block)
        edit(t)
        fx.session(t)
        # S14: task show --task <key> whose output prints the rules but not the record's path
        t = fx.tx("s14", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh task show --task 2026-10-14-zqa15task --rules"}, "- R1 rule")
        edit(t)
        fx.session(t)
        # S15: digest --branch naming the record by its key only
        t = fx.tx("s15", branch=br)
        t.contract()
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh digest --branch"}, "Your current task 2026-10-14-zqa15task, rules:\n- R1")
        edit(t)
        fx.session(t)
        # S16: git worktree add prints the block (R1-22b); the cd into that new worktree keeps it
        t = fx.tx("s16", branch="main")
        t.contract()
        t.tool("Bash", {"command": "git worktree add .worktrees/zqa15add -b feat/zqa15second"}, "Preparing worktree\n" + block)
        t.tool("Bash", {"command": "cd .worktrees/zqa15add"}, "")
        t.branch = "feat/zqa15second"
        t.tool("Edit", {"file_path": r + "/.worktrees/zqa15add/src/a.txt", "old_string": "x", "new_string": "y"}, "ok")
        fx.session(t)
        # S17: EnterWorktree's own result carries the block
        t = fx.tx("s17", branch="main")
        t.contract()
        t.tool("EnterWorktree", {"name": "zqa15second"}, "Entered the worktree\n" + block, branch_after="feat/zqa15second")
        t.tool("Edit", {"file_path": r + "/src/a.txt", "old_string": "x", "new_string": "y"}, "ok")
        fx.session(t)
        rc, rep, err = fx.json()
        a15 = sec(rep, "second_brain", "a15_continuity") or {}
        check("exit 0", rc == 0, err)
        check("sixteen sessions edit on a branch whose task has a record (a CRLF record is read)", a15.get("n") == 16, a15)
        check("twelve obtained the rules after the last switch, worktree entry or compaction", a15.get("k") == 12, a15)
        # each case on its own, so a regression names the rule it broke
        want = {"s1": False, "s2": True, "s3": False, "s4": False, "s5": True, "s7": True, "s8": False, "s9": True,
                "s10": True, "s11": True, "s12": True, "s13": True, "s14": True, "s15": True, "s16": True, "s17": True}
        opts = M.Opts()
        with in_process(fx):
            inst = M.discover(opts)
            inst.until = None
            cp = M.parse_corpus(inst)
        got = {th.sid: (th.x.a15_ok if th.x.a15_qual else None) for th in cp.threads if th.kind == "main"}
        for sid, ok in sorted(want.items(), key=lambda kv: int(kv[0][1:])):
            check("A15 case %s: %s" % (sid, "satisfied" if ok else "not satisfied"), got.get(sid) is ok, got.get(sid))
        check("A15 case s6: an edit on a branch without a record does not qualify", got.get("s6") is None, got.get("s6"))
        check("the record count is reported", a15.get("task_records_with_branch_blocks") == 1, a15)
        rc, out, _ = fx.run()
        check("the branch and the record never print", "zqa15" not in out.lower())
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_planning_lookups_and_task_records():
    print("== t_planning_lookups_and_task_records (A16, A16b, Q17)")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        wiki = "bash scripts/sumela-wiki.sh "
        t = fx.tx("p1")
        t.contract()
        t.tool("Skill", {"skill": "brainstorming"}, "Launching skill: brainstorming")
        t.tool("Bash", {"command": wiki + "catalog specs --match login"}, "x")
        t.tool("Write", {"file_path": r + "/docs/second-brain/artifacts/specs/2026-10-14-x.md", "content": "spec"}, "ok")
        fx.session(t)
        t = fx.tx("p2")
        t.contract()
        t.user("Base directory for this skill: " + r + "/.sumela/skills/writing-plans\n\nbody", isMeta=True)
        t.tool("Write", {"file_path": r + "/docs/second-brain/artifacts/plans/2026-10-14-x.md", "content": "plan"}, "ok")
        t.tool("Bash", {"command": wiki + "search \"login\""}, "x")
        fx.session(t)
        t = fx.tx("p3")
        t.contract()
        t.tool("Bash", {"command": wiki + "entry architecture-decisions.md --list"}, "x")
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/topic-page.md"}, "page")
        fx.session(t)
        t = fx.tx("p4")
        t.contract()
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/insights/note.md"}, "page")
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/topic-page.md"}, "page")
        fx.session(t)
        t = fx.tx("p5")
        t.contract()
        t.tool("Read", {"file_path": r + "/.sumela/skills/using-second-brain/task-records.md"}, "procedure")
        t.tool("Bash", {"command": wiki + "task show"}, "x")
        t.tool("Bash", {"command": wiki + "task rule \"no new deps\" --by user"}, "x")
        fx.session(t)
        t = fx.tx("p6")
        t.contract()
        t.tool("Bash", {"command": wiki + "task --task 2026-10-14-x decide \"use the queue\""}, "x")
        t.tool("Read", {"file_path": r + "/.sumela/skills/using-second-brain/task-records.md"}, "procedure")
        fx.session(t)
        t = fx.tx("p7")
        t.contract()
        t.tool("Skill", {"skill": "writing-plans"}, "Launching skill: writing-plans")
        t.tool("Bash", {"command": wiki + "entry architecture-decisions.md AD-12"}, "x")
        t.tool("Write", {"file_path": r + "/docs/second-brain/artifacts/plans/2026-10-15-y.md", "content": "plan"}, "ok")
        fx.session(t)
        t = fx.tx("p8")
        t.contract()
        t.tool("Bash", {"command": wiki + "entry tech-debt-and-known-issues.md TD-3 --move archive"}, "x")
        t.tool("Read", {"file_path": r + "/docs/second-brain/wiki/topic-page.md"}, "page")
        fx.session(t)
        rc, rep, err = fx.json()
        sb = sec(rep, "second_brain") or {}
        check("exit 0", rc == 0, err)
        check("A16: 1 of 3 planning sessions ran catalog, search or entry --list before the first artifact write "
              "(entry <id> is no such lookup)",
              sb.get("a16_lookup_before_planning_artifact", {}).get("n") == 3 and sb["a16_lookup_before_planning_artifact"].get("k") == 1,
              sb.get("a16_lookup_before_planning_artifact"))
        check("A16b: 1 of 3 sessions reading a curated page looked up first (entry --move is no lookup)",
              sb.get("a16b_lookup_before_curated_page_read", {}).get("n") == 3 and sb["a16b_lookup_before_curated_page_read"].get("k") == 1,
              sb.get("a16b_lookup_before_curated_page_read"))
        q17 = sb.get("q17_task_records_read_before_first_task_write", {})
        check("Q17: task-records.md read before the first task write in 1 of 2 writing sessions (task show is no write)",
              q17.get("n") == 2 and q17.get("k") == 1, q17)
        check("…and the framework-reads section carries the same Q17 counter",
              sec(rep, "framework_reads", "read_before_acting", "task_records_read_before_first_task_write") == q17)
        calls = sb.get("wiki_tool_calls", {})
        check("wiki tool calls: catalog, search, entry --list, task show, two task writes",
              (calls.get("catalog"), calls.get("search"), calls.get("entry_list"), calls.get("task_show"), calls.get("task_write"))
              == (1, 1, 1, 1, 2), calls)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_handoffs_and_continuation():
    print("== t_handoffs_and_continuation")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        heading = "## Session Handoff \u2014 2026-10-14\n"
        # H1: the user asks; the skill runs; the template's handoff is printed (Full)
        t = fx.tx("h1")
        t.contract()
        t.user("the context is getting long, please prepare a handoff for a new session")
        t.tool("Skill", {"skill": "context-handoff"}, "Launching skill: context-handoff")
        t.user("Base directory for this skill: " + r + "/.sumela/skills/context-handoff\n\n" + "s" * 30000, isMeta=True)
        t.say(heading + "body " * 300 + "\n### Handoff Completeness\n\"Full\"\n")
        fx.session(t)
        # H2: the manual read at boot (no trigger), then an improvised handoff file without the heading
        t = fx.tx("h2")
        t.contract()
        t.tool("Read", {"file_path": r + "/.sumela/skills/context-handoff/SKILL.md"}, "m" * 36000)
        t.say("working")
        t.tool("Write", {"file_path": r + "/.sumela/.handoff/2026-10-14-ab12cd34.md", "content": "next: finish the parser " * 40}, "ok")
        fx.session(t)
        # H2b: the agent invokes the skill itself (its own trigger): the body is no read "before any trigger"
        t = fx.tx("h2b")
        t.contract()
        t.tool("Skill", {"skill": "context-handoff"}, "Launching skill: context-handoff")
        t.user("Base directory for this skill: " + r + "/.sumela/skills/context-handoff\n\n" + "m" * 1000, isMeta=True)
        fx.session(t)
        # H4: a bare mention ("a new session cookie") with a long, structured reply is no handoff
        t = fx.tx("h4")
        t.contract()
        t.user("fix the bug where a new session cookie is not set after the handoff to the payment page")
        t.say("## Findings\n" + "explanation " * 120)
        fx.session(t)
        # H3: starts from a pasted handoff (a continuation), edits, then task continue at its end
        t = fx.tx("h3", ctx=60000)
        t.user(heading + "pasted " * 200)
        t.contract()
        t.tool("Read", {"file_path": r + "/docs/second-brain/artifacts/plans/x.md"}, "p" * 4000, grow=40000)
        t.tool("Edit", {"file_path": r + "/src/a.txt", "old_string": "x", "new_string": "y"}, "ok", grow=5000)
        r_at_edit = t.ctx
        t.say("done")
        t.tool("Bash", {"command": "bash scripts/sumela-wiki.sh task continue \"wire the CLI\""}, "ok")
        fx.session(t)
        rc, rep, err = fx.json()
        h = sec(rep, "handoffs") or {}
        check("exit 0", rc == 0, err)
        check("three handoffs detected, one per session", h.get("detected") == 3 and h.get("sessions_with_a_handoff") == 3, h)
        check("signals: template 1, user phrase 1, handoff file 1, task continue near the end 1",
              h.get("by_signal") == {"template": 1, "user_phrase": 1, "handoff_file": 1, "task_continue_near_end": 1},
              h.get("by_signal"))
        check("two were improvised (no template heading)", h.get("detected_without_the_template_heading") == 2, h)
        check("Full share: 1 of 1 template handoffs", h.get("full_share_of_template_handoffs", {}).get("k") == 1
              and h["full_share_of_template_handoffs"].get("n") == 1, h.get("full_share_of_template_handoffs"))
        check("one continuation session; R_continuation is its context at the first edit",
              h.get("continuation_sessions") == 1 and (h.get("r_continuation_tokens") or {}).get("p50") == r_at_edit,
              (h.get("r_continuation_tokens"), r_at_edit))
        ch = sec(rep, "framework_reads", "context_handoff") or {}
        check("context-handoff/ read before any trigger in 1 session (the boot read), 36,000 chars",
              ch.get("sessions_reading_before_any_trigger") == 1 and ch.get("chars_read_before_any_trigger_total") == 36000, ch)
        check("…three sessions read it at all; the agent's own Skill call is a trigger, a bare mention is none",
              ch.get("sessions_reading") == 3 and ch.get("sessions_with_a_trigger") == 2, ch)
        rba = sec(rep, "framework_reads", "read_before_acting", "handoff_procedure_read_before_handoff") or {}
        check("Q17: the procedure was read before 2 of the 3 handoffs", rba.get("n") == 3 and rba.get("k") == 2, rba)
        check("Q17: after the last trigger in 1 of 3 (the boot read alone does not count there)",
              rba.get("after_last_trigger_k") == 1, rba)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_sumela_session_filter():
    print("== t_sumela_session_filter")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        a = fx.tx("a")
        a.contract()
        a.say("x")
        fx.session(a)
        b = fx.tx("b")
        b.attach({"type": "file", "filename": r + "/.sumela/sumela-prompt.md", "displayPath": ".sumela/sumela-prompt.md"},
                 rendered="contract")
        b.say("x")
        fx.session(b)
        c = fx.tx("c")
        c.say("no contract here")
        fx.session(c)
        d = fx.tx("d")
        d.tool("Bash", {"command": "cat .sumela/sumela-prompt.md"}, "contract")
        fx.session(d)
        e = fx.tx("e")
        e.attach({"type": "edited_text_file", "filename": r + "/.sumela/sumela-prompt.md"}, rendered="diff")
        e.say("x")
        fx.session(e)
        rc, rep, err = fx.json()
        dq = sec(rep, "data_quality") or {}
        check("sessions that read (Read, cat) or attach the contract count", dq.get("sessions_included") == 3, dq)
        check("the rest are excluded and counted (an edit notice is no read)",
              (dq.get("excluded_sessions") or {}).get("not_a_sumela_session") == 2, dq)
        orphan = Tx(r, sid="gone")
        orphan.user("You are the Implementer subagent for Task 1")
        orphan.say("Status: DONE")
        fx.subagent("gone", "o1", orphan, {"agentType": "general-purpose"})
        rc, rep, err = fx.json()
        check("an orphan subagent thread (no main transcript) is counted, not included",
              sec(rep, "data_quality", "orphan_subagent_threads") == 1 and sec(rep, "subagents", "threads") == 0,
              (sec(rep, "data_quality"), sec(rep, "subagents", "threads")))
        rc, rep, err = fx.json("--all-sessions")
        check("--all-sessions counts every session", sec(rep, "data_quality", "sessions_included") == 5)
        check("…and the orphan subagent thread, as the research scripts did", sec(rep, "subagents", "threads") == 1
              and sec(rep, "data_quality", "orphan_subagent_threads_included") is True, sec(rep, "subagents"))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_linked_worktree_transcripts():
    print("== t_linked_worktree_transcripts (and --main-checkout-only)")
    base = tmpdir()
    try:
        fx = Fx(base)
        wt = base / "proj-feature"
        fx.git("worktree", "add", "-q", "-b", "feat/zqwtdirbranch", str(wt))
        basic_session(fx, sid="m1")
        t = Tx(str(wt), sid="w1", branch="feat/zqwtdirbranch")
        t.contract()
        t.say("in the worktree")
        fx.session(t, path=wt)
        rc, rep, err = fx.json()
        dq = sec(rep, "data_quality") or {}
        check("the main checkout's and the linked worktree's transcript directories are both read",
              rc == 0 and dq.get("project_dirs_scanned") == 2 and dq.get("sessions_included") == 2, (rc, err, dq))
        check("…and the worktree's sessions are counted apart", dq.get("sessions_from_linked_worktree_dirs") == 1, dq)
        gone = str(fx.root) + "/.worktrees/zqgonewt"          # a worktree folder git no longer lists
        t = Tx(gone, sid="g1", branch="feat/zqgone")
        t.contract()
        t.say("in a removed worktree")
        fx.session(t, path=gone)
        rc, rep, err = fx.json()
        dq = sec(rep, "data_quality") or {}
        check("a removed nested worktree's transcript directory is still read",
              dq.get("project_dirs_scanned") == 3 and dq.get("sessions_from_linked_worktree_dirs") == 2, dq)
        rc, rep, err = fx.json("--main-checkout-only")
        dq = sec(rep, "data_quality") or {}
        check("--main-checkout-only reads the main checkout's directory only (the research scripts' scope)",
              rc == 0 and dq.get("project_dirs_scanned") == 1 and dq.get("sessions_included") == 1, dq)
        rc, out, _ = fx.run()
        check("the worktree's directory name and branch never print", "proj-feature" not in out and "zqwtdir" not in out)
        rc, rep, err = fx.json(cwd=str(wt))
        check("run from inside the linked worktree, the report finds the same sessions",
              rc == 0 and sec(rep, "data_quality", "sessions_included") == 3, (rc, err))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_malformed_lines_counted_not_fatal():
    print("== t_malformed_lines_counted_not_fatal")
    base = tmpdir()
    try:
        fx = Fx(base)
        t = fx.tx("s1")
        t.contract()
        t.raw("{not json")
        t.raw("")
        t.raw("[1, 2, 3]")
        t.raw('{"type": "assistant", "message": {"id": "x", "content": [')
        t.raw('{"type": "assistant", "message": "a string"}')
        t.raw('{"type": "assistant", "message": {"id": "m9", "usage": {"input_tokens": "12"}, "content": "text"}}')
        t.raw('{"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "nope", "content": 5}]}}')
        t.raw('{"type": "attachment", "attachment": {"type": "instructions", "files": "x"}, "rendered": 7}')
        t.raw('{"type": "system", "subtype": "compact_boundary", "compactMetadata": "x"}')
        t.raw('{"type": "assistant", "timestamp": "yesterday", "message": {"id": "m8", "model": "<synthetic>", '
              '"usage": {"input_tokens": 5}, "content": [{"type": "tool_use", "id": 3, "name": 7, "input": "x"}]}}')
        # unhashable values where strings are expected: guarded, never a TypeError
        t.raw('{"type": "assistant", "uuid": ["u"], "gitBranch": {"b": 1}, "cwd": 5, "message": {"id": ["m7"], "usage": '
              '{"input_tokens": 9}, "content": [{"type": "tool_use", "id": ["t7"], "name": ["Read"], "input": {"file_path": ["x"]}}]}}')
        t.raw('{"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": ["t7"], "content": [{"type": "text", "text": 5}]}]}}')
        t.raw('{"type": "system", "subtype": "compact_boundary", "compactMetadata": {"preservedMessages": {"allUuids": 7}}}')
        t.raw('{"type": "attachment", "attachment": {"type": "instructions", "files": 7}, "rendered": [{"content": "x"}]}')
        t.raw('{"type": "assistant", "message": {"id": "m6", "usage": {"input_tokens": 4}, "content": [{"type": "tool_use", '
              '"id": "t6", "name": "MultiEdit", "input": {"file_path": "a", "edits": 3}}]}}')
        t.raw('{"type": "assistant", "timestamp": "0001-01-01T00:00:00+05:00", "message": {"id": "o1", "usage": {"input_tokens": 5}, "content": []}}')
        t.raw('{"type": "assistant", "timestamp": "9999-12-31T23:59:59-05:00", "message": {"id": "o2", "usage": {"input_tokens": 5}, "content": []}}')
        t.raw('{"type": "assistant", "message": {"id": "o3", "usage": {"input_tokens": 1e999, "cache_read_input_tokens": Infinity}, "content": []}}')
        t.raw('{"type": "assistant", "message": {"id": "o4", "usage": {"input_tokens": 1' + "0" * 400 + '}, "content": []}}')
        t.raw('{"type": "assistant", "message": {"id": "o5", "usage": {"input_tokens": NaN, "output_tokens": -7}, "content": []}}')
        t.raw('{"type": "assistant", "version": "2.1.300\\n", "message": {"id": "o6", "usage": {"input_tokens": 4}, "content": []}}')
        t.say("still fine")
        p = fx.pdir() / "s1.jsonl"
        data = t.text().encode("utf-8") + b"\xff\xfe\xfa not utf-8\n"
        p.write_bytes(data)
        rc, rep, err = fx.json()
        dq = sec(rep, "data_quality") or {}
        check("malformed lines do not stop the report (exit 0)", rc == 0, err)
        check("three malformed lines counted (bad JSON, truncated, not UTF-8); blank lines are not malformed",
              dq.get("malformed_lines") == 3, dq)
        check("one non-object line counted", dq.get("non_object_lines") == 1, dq)
        check("the synthetic message is not a request", dq.get("synthetic_or_zero_usage_messages", 0) >= 1, dq)
        check("the session still counts", dq.get("sessions_included") == 1, dq)
        check("unhashable and odd shapes are handled, not counted as unprocessable", dq.get("unprocessable_lines") == 0, dq)
        check("extreme timestamps and token counts (1e999, Infinity, NaN, 10**400) do not stop the report",
              rc == 0 and dq.get("sessions_included") == 1, dq)
        check("a version with a trailing newline is not printed", dq.get("claude_code_versions") == ["2.1.300"], dq)
        sub_dir = fx.pdir() / "s1" / "subagents"
        sub_dir.mkdir(parents=True)
        (sub_dir / "agent-x.jsonl").write_text(fx.tx("s1").text() + json.dumps({"type": "user", "message": {"content": "hi"}}) + "\n")
        (sub_dir / "agent-x.meta.json").write_text('{"agentType": ["list"], "model": {"m": 1}}')
        rc, rep, err = fx.json()
        check("a meta.json with unhashable values does not stop the report", rc == 0, err)
        # the per-line safety net: an unexpected shape costs one line, never the report
        saved = M.attachment

        def odd(th, d, uuid):
            raise TypeError("zqshapecanary")
        M.attachment = odd
        try:
            with in_process(fx):
                rc, out, err = call_main(["--json"])
        finally:
            M.attachment = saved
        rep = json.loads(out) if out else {}
        check("an exception inside one line is counted (unprocessable_lines) and the report still exits 0",
              rc == 0 and sec(rep, "data_quality", "unprocessable_lines", ) >= 1 and "zqshapecanary" not in out + err, (rc, err))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


# ---------------------------------------------------------------------------- the model, reproducibly
def t_hostile_text_stays_linear():
    print("== t_hostile_text_stays_linear")
    import time
    # Sizes at which the unbounded forms took seconds (cubic or quadratic backtracking): a regression
    # fails here instead of hanging the suite. The bounded forms are instant.
    pats = [("COMPLETENESS", M.COMPLETENESS, "### Handoff Completeness" + "\n \n" * 500 + "!"),
            ("STATUS_RE", M.STATUS_RE, "Status:" + " " * 30000 + "x"),
            ("REDIRECT_HANDOFF", M.REDIRECT_HANDOFF, ">" + "<a>" * 20000),
            ("HANDOFF_SHAPE", M.HANDOFF_SHAPE, "\n" * 30000 + "x"),
            ("HANDOFF_HEADING", M.HANDOFF_HEADING, "#" + " " * 100000 + "x"),
            ("HANDOFF_PHRASE", M.HANDOFF_PHRASE, "yeni session" + "a" * 100000 + " " * 1000),
            ("split_shell heredocs", None, "cat " + "<< " * 40000)]
    for name, rx, text in pats:
        t0 = time.time()
        if rx is None:
            M.split_shell(text)
        else:
            rx.search(text)
        dt = time.time() - t0
        check("%s on hostile text runs in under a second (%.2fs)" % (name, dt), dt < 1.0)
    base = tmpdir()
    try:
        fx = Fx(base)
        t = fx.tx("s1")
        t.contract()
        t.user("please prepare a handoff for a new session")
        t.say("### Handoff Completeness" + "\n \n" * 500 + "! " * 500)
        t.tool("Bash", {"command": "cat <<EOF > out.txt\n" + "<a>" * 20000 + "\nEOF"}, "ok")
        s2 = Tx(str(fx.root), sid="s1")
        s2.user("You are the Implementer subagent for Task 1")
        s2.say("Status:" + " " * 30000 + "DONE")
        fx.subagent("s1", "a1", s2, {"agentType": "general-purpose"})
        fx.session(t)
        t0 = time.time()
        rc, out, err = fx.run("--json")
        dt = time.time() - t0
        check("a transcript full of hostile text reports in seconds (%.1fs)" % dt, rc == 0 and dt < 20, (rc, err[:200]))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_research_model_by_hand():
    print("== t_research_model_by_hand (totals, carried chars, >=500K, --until, --since)")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        t = fx.tx("s1", t0=datetime(2026, 10, 2, 8, 0, 0, tzinfo=UTC))
        keep = t.user("u" * 1000)                                                  # k=0, preserved
        t.tool("Read", {"file_path": r + "/.sumela/sumela-prompt.md"}, "c" * 2000, ctx=100000)  # req 1, result at k=1
        t.assistant([{"type": "text", "text": "a" * 300}, {"type": "text", "text": "b" * 200}], ctx=200000)  # req 2, two blocks
        t.assistant([{"type": "text", "text": "z"}], model="<synthetic>",
                    usage={"input_tokens": 0, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0, "output_tokens": 0})
        t.say("d" * 100, ctx=600000)                                               # req 3, >=500K
        t.compact(preserved=[keep], summary="s" * 400)                             # at k=3
        t.say("e" * 50, ctx=40000)                                                 # req 4
        t.say("late", ctx=50000, step=3600 * 24 * 10)                              # req 5, ten days later
        fx.session(t)
        rc, rep, err = fx.json("--until", "2026-10-05")
        tot = sec(rep, "totals", "main") or {}
        check("exit 0", rc == 0, err)
        check("--until drops the late line: 4 requests (two blocks of one message are one; synthetic dropped)",
              tot.get("requests") == 4, tot)
        check("context tokens are input + cache creation + cache read, summed",
              tot.get("context_tokens") == 100000 + 200000 + 600000 + 40000, tot.get("context_tokens"))
        check("lines after --until are counted", sec(rep, "data_quality", "lines_after_until") == 1, sec(rep, "data_quality"))
        carried = tot.get("carried_chars_by_group") or {}
        raw = tot.get("raw_chars_by_group") or {}
        # user: the 1,000-char prompt, re-sent by requests 1-3, preserved, then by request 4 (4 sends);
        #       the 400-char summary arrives after the boundary and is re-sent by request 4 (1 send)
        check("carried user chars: 1,000 x 4 + 400 x 1", carried.get("user") == 1000 * 4 + 400, carried)
        # tr_read: the 2,000-char result arrives after request 1, re-sent by requests 2 and 3
        check("carried Read chars: 2,000 x 2 (the compaction drops it)", carried.get("tr_read") == 2000 * 2, carried)
        # assistant text: 300 + 200 re-sent by request 3; the synthetic message's "z" is context too
        # (it is no request); the 100 chars after request 3 are never re-sent before the boundary
        check("assistant text: (300 + 200 + 1) x 1", carried.get("asst_text") == 501, carried)
        check("raw chars are counted once", raw.get("user") == 1400 and raw.get("tr_read") == 2000, raw)
        ge = sec(rep, "session_shape", "ge_500k", "main") or {}
        check(">=500K share of main context = 600,000 / 940,000",
              abs((ge.get("context_pct") or 0) - 100.0 * 600000 / 940000) < 1e-6 and ge.get("requests_pct") == 25.0, ge)
        check("the calibration falls back to the research defaults on a tiny corpus",
              sec(rep, "calibration", "fit_status") == "defaults"
              and sec(rep, "calibration", "tokens_per_char", "tr_read") == 0.42
              and sec(rep, "calibration", "tokens_per_char", "image") == 0.25, sec(rep, "calibration"))
        rc, rep, err = fx.json("--since", "2026-10-03")
        check("--since drops a session that started before it", rc == 2 and
              (sec(rep, "data_quality", "excluded_sessions") or {}).get("before_since") == 1, (rc, sec(rep, "data_quality")))
        # the regression itself, on a known linear relation: coefficients come back exactly
        rows = [([float(i % 7), float((i * 3) % 11), 1.0], 0.4 * (i % 7) + 0.25 * ((i * 3) % 11) + 5.0) for i in range(120)]
        fit = M.ols_multi(rows, ["a", "b", "intercept"])
        check("ols_multi recovers known coefficients", fit and abs(fit["a"] - 0.4) < 1e-9 and abs(fit["b"] - 0.25) < 1e-9
              and abs(fit["intercept"] - 5.0) < 1e-9, fit)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


# ---------------------------------------------------------------------------- the allow-list itself
def t_label_path_allow_list():
    print("== t_label_path_allow_list")
    R = "/r/proj"
    roots = [R]
    cases = [
        (R + "/src/zq/app.py", "src/**/*.py"), ("zqdir/app.py", "<dir>/**/*.py"), ("README.md", "<root>/*.md"),
        ("./src/x.ts", "src/**/*.ts"), ("/Users/x/zq.md", "<outside>/*.md"), ("~/notes/zq.md", "<outside>/*.md"),
        ("/r/proj-other/x.md", "<outside>/*.md"), (R, "<root>/*<noext>"), ("", "<none>"), (None, "<none>"),
        (".sumela/sumela-prompt.md", ".sumela/sumela-prompt.md"), ("AGENTS.md", "AGENTS.md"), (R + "/CLAUDE.md", "CLAUDE.md"),
        ("src/CLAUDE.md", "src/**/*.md"),
        (".sumela/skills/brainstorming/SKILL.md", ".sumela/skills/brainstorming/SKILL.md"),
        (".sumela/skills/brainstorming/scripts/server.cjs", ".sumela/skills/brainstorming/scripts/server.cjs"),
        (".sumela/skills/brainstorming/zqnotes.md", ".sumela/skills/brainstorming/*.md"),
        (".sumela/skills/brainstorming/proj-4821.md", ".sumela/skills/brainstorming/*.md"),
        (".sumela/skills/using-second-brain/task-records.md", ".sumela/skills/using-second-brain/task-records.md"),
        (".sumela/skills/zqoverlay/SKILL.md", ".sumela/skills/<overlay>/*.md"),
        (".sumela/skills/qdrant-session-memory/SKILL.md", ".sumela/skills/<overlay>/*.md"),
        (".sumela/memory-plugins/qdrant-session-memory/scripts/query-qdrant.py",
         ".sumela/memory-plugins/qdrant-session-memory/scripts/query-qdrant.py"),
        (".sumela/memory-plugins/zq/SKILL.md", ".sumela/memory-plugins/<overlay>/*.md"),
        (".sumela/rules/security_protocol.md", ".sumela/rules/security_protocol.md"),
        (".sumela/rules/templates/backend_standards.md.empty", ".sumela/rules/templates/backend_standards.md.empty"),
        (".sumela/rules/zqsub/security_protocol.md", ".sumela/rules/<overlay>/*.md"),
        (".sumela/rules/zqrule.md", ".sumela/rules/<overlay>/*.md"), (".sumela/rules/domains/acme.md", ".sumela/rules/<overlay>/*.md"),
        (".sumela/reviews/feat-zq-1.md", ".sumela/<runtime>/*.md"), (".sumela/.handoff/latest-ab12.md", ".sumela/<runtime>/*.md"),
        (".sumela/.upgrade/plan.json", ".sumela/<runtime>/*.json"), (".sumela/VERSION", ".sumela/<runtime>/*<noext>"),
        ("docs/second-brain/wiki/_INDEX.md", "docs/second-brain/wiki/_INDEX.md"),
        ("docs/second-brain/wiki/zqpage.md", "docs/second-brain/wiki/<page>/*.md"),
        ("docs/second-brain/wiki/session-summaries/2026-zq.md", "docs/second-brain/wiki/session-summaries/*.md"),
        ("docs/second-brain/wiki/_tasks/2026-10-14-zq.md", "docs/second-brain/wiki/_tasks/*.md"),
        ("docs/second-brain/artifacts/specs/zq.md", "docs/second-brain/artifacts/specs/*.md"),
        ("docs/second-brain/artifacts/zqdir/zq.md", "docs/second-brain/artifacts/<dir>/*.md"),
        ("docs/second-brain/artifacts/zq.md", "docs/second-brain/artifacts/<dir>/*.md"),
        (".worktrees/feat-zq/src/a.py", "src/**/*.py"), (".claude/worktrees/zq/AGENTS.md", "AGENTS.md"),
        (R + "/worktrees/feat-CNRY-1/.sumela/sumela-prompt.md", ".sumela/sumela-prompt.md"),
        ("src/app.zqcanry", "src/**/*.<other>"), ("src/Makefile", "src/**/*<noext>"), ("src/app.PY", "src/**/*.py"),
        ("C:\\Users\\dev\\proj\\x.md", "<outside>/*.md"),
    ]
    for p, want in cases:
        got = M.label_path(p, roots)
        check("label_path(%r) = %s" % (p, want), got == want, got)
        check("…and the sanitizer accepts it", M.valid_path_label(got), got)
    # every label_path output is a valid label, over adversarial inputs
    weird = ["a/b/c/d/e/f.md", "../../etc/passwd", "~", "/", "C:", "C:/", "\\\\server\\share\\x.md", ".sumela/", ".sumela",
             ".sumela/skills/", ".sumela/skills/brainstorming", "docs/second-brain/wiki/", "docs/second-brain/wiki/x/y/z.md",
             "docs/second-brain/artifacts/specs", "x" * 400 + ".md", "\u00f6\u015f/\u0130.md", "a b/c d.md", "src/.env",
             ".sumela/rules/templates/zq.md", ".sumela/rules/templates/", "$(rm -rf)/x", "`x`/y", "src/x.tar.gz"]
    bad = [w for w in weird if not M.valid_path_label(M.label_path(w, roots))]
    check("every label_path output passes the independent check", not bad, [(w, M.label_path(w, roots)) for w in bad])
    for lab in ("src/zq/**/*.py", "zq/**/*.py", ".sumela/skills/brainstorming/zq.md", ".sumela/rules/zq/x.md",
                "docs/second-brain/wiki/zq/*.md", "<root>/*.zqcanry", "feat/login", "CNRY-4821"):
        check("the independent check refuses %r" % lab, not M.valid_path_label(lab))


def t_sanitize_redacts_unknown():
    print("== t_sanitize_redacts_unknown")
    rep = {"schema": M.SCHEMA, "status": "ok", "generated_utc": "2026-10-14T00:00:00Z",
           "sections": {"data_quality": {"labels_redacted": 0, "claude_code_versions": ["2.1.3", "zqver", "2.1.300\n"],
                                         "window": {"until": "2026-10-14T00:00:00Z\n"}},
                        "framework_reads": {"by_file": {"zq/secret.md": {"reads": 1}, "AGENTS.md": {"reads": 2},
                                                        "<root>/*.md\n": {"reads": 1},
                                                        ".sumela/skills/brainstorming/SKILL.md\n": {"reads": 1}}},
                        "other": {"Bad Key": 1, "ok_key": "zqstring", "nested": {"feat/branch": 3}, "snake_key\n": 1},
                        "composition": {"all": {"shares_pct": {"tool_result:Bash\n": 1.0, "tool_result:Bash": 2.0}}},
                        "subagents": {"by_model": {"claude-opus-5-5": {"threads": 1}, "claude-zq": {"threads": 1},
                                                   "claude-opus-4\n": {"threads": 1}}}}}
    clean = M.finalize(rep)
    text = json.dumps(clean)
    check("an unknown path label, key, string, version and model are redacted",
          all(s not in text for s in ("zq/secret.md", "Bad Key", "zqstring", "zqver", "feat/branch", "claude-zq\"")), text)
    check("a trailing newline never passes a validator (versions, date-times, labels, keys, models)", "\\n" not in text, text)
    check("…allowed ones survive", "AGENTS.md" in text and "claude-opus-5-5" in text and "2.1.3" in text, text)
    check("…and every redaction is counted", sec(clean, "data_quality", "labels_redacted") == 13, sec(clean, "data_quality"))


def t_static_footprint():
    print("== t_static_footprint")
    base = tmpdir()
    try:
        fx = Fx(base)
        (fx.root / "scripts" / "lib").mkdir(parents=True)
        shutil.copy(str(BUDGETS), str(fx.root / "scripts" / "lib" / "sumela-context-budgets.tsv"))
        (fx.root / "AGENTS.md").write_bytes(b"line one\r\nline two\r\n")
        rc, rep, err = fx.json("--static")
        eager = sec(rep, "static_footprint", "eager_set") or {}
        check("--static: exit 0 without any transcript", rc == 0, err)
        check("--static measures the live AGENTS.md (CRLF read as LF)", eager.get("AGENTS.md", {}).get("bytes") == 18
              and eager["AGENTS.md"].get("live") is True, eager.get("AGENTS.md"))
        check("--static falls back to the template when the live file is absent (CLAUDE.md)",
              eager.get("CLAUDE.md", {}).get("live") is False, eager.get("CLAUDE.md"))
        pinned = [int(r.split("\t")[2]) for r in BUDGETS.read_text(encoding="utf-8").splitlines() if r.startswith("eager-total\t")]
        check("--static reports the pinned eager total", [sec(rep, "static_footprint", "eager_total_pinned_bytes")] == pinned)
        rc, out, err = fx.run("--static")
        check("--static text output", rc == 0 and "Static footprint" in out, out[:200])
        tsv = fx.root / "scripts" / "lib" / "sumela-context-budgets.tsv"
        tsv.write_text(tsv.read_text(encoding="utf-8").replace("\t457\t", "\t45\u00b2\t"), encoding="utf-8")
        rc, rep, err = fx.json("--static")
        check("--static: a non-ASCII digit in the budget table is no number (exit 0, no pin)",
              rc == 0 and (sec(rep, "static_footprint", "eager_set") or {}).get("CLAUDE.md", {}).get("pinned_bytes", 0) is None,
              (rc, err[:200]))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_wrappers():
    print("== t_wrappers (sh, ps1)")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)
        p = subprocess.run(["bash", str(SH), "--json"], cwd=str(fx.root), stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=fx.env())
        rc, out, _ = fx.run("--json")
        strip = lambda s: re.sub(r'"generated_utc": "[^"]*"', "", s)
        check("sh wrapper: the report's exit code and output", p.returncode == 0 and strip(p.stdout.decode()) == strip(out),
              p.stderr.decode()[:300])
        p = subprocess.run(["bash", str(SH), "--since", "2030-01-01"], cwd=str(fx.root), stdout=subprocess.PIPE, env=fx.env())
        check("sh wrapper: passes exit 2 through", p.returncode == 2)
        nopy = base / "nopy"
        nopy.mkdir()
        os.symlink(shutil.which("dirname"), str(nopy / "dirname"))
        p = subprocess.run([shutil.which("bash"), str(SH)], cwd=str(fx.root), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env=fx.env(PATH=str(nopy)))
        check("sh wrapper without Python: exit 1, 'optional tool: needs Python >=3.9'",
              p.returncode == 1 and "optional tool: needs Python >=3.9" in p.stderr.decode(), (p.returncode, p.stderr.decode()))
        old = base / "oldpy"
        old.mkdir()
        (old / "python3").write_text("#!/bin/sh\nexit 1\n")
        os.chmod(str(old / "python3"), 0o755)
        os.symlink(sys.executable, str(old / "python"))
        os.symlink(shutil.which("dirname"), str(old / "dirname"))
        p = subprocess.run([shutil.which("bash"), str(SH), "--help"], cwd=str(fx.root), stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, env=fx.env(PATH=str(old)))
        check("sh wrapper: a python3 that fails the probe falls through to python",
              p.returncode == 0 and "usage:" in p.stdout.decode(), (p.returncode, p.stderr.decode()))
        check("ps1 wrapper is ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI)", PS1.read_bytes().isascii())
        check("the report itself is ASCII-only", SCRIPT.read_bytes().isascii())
        src = PS1.read_text()
        check("ps1 wrapper never bypasses the execution policy", "Bypass" not in src)
        check("ps1 wrapper probes python3, py -3, python and sets PYTHONUTF8",
              "@('python3'), @('py', '-3'), @('python')" in src and "$env:PYTHONUTF8 = '1'" in src)
        pwsh = shutil.which("pwsh") or (str(Path.home() / ".local/bin/pwsh") if (Path.home() / ".local/bin/pwsh").exists() else None)
        if not pwsh:
            print("  SKIP  ps1 wrapper runs (pwsh unavailable)")
            return
        p = subprocess.run([pwsh, "-NoProfile", "-NonInteractive", "-File", str(PS1), "--json"], cwd=str(fx.root),
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=fx.env())
        check("ps1 wrapper (pwsh): the report's exit code and output",
              p.returncode == 0 and strip(p.stdout.decode()) == strip(out), p.stderr.decode()[:300])
        p = subprocess.run([pwsh, "-NoProfile", "-NonInteractive", "-File", str(PS1), "--since", "2030-01-01"], cwd=str(fx.root),
                           stdout=subprocess.PIPE, env=fx.env())
        check("ps1 wrapper (pwsh): passes exit 2 through", p.returncode == 2)
        p = subprocess.run([pwsh, "-NoProfile", "-NonInteractive", "-Command",
                            "Remove-Item Env:PYTHONUTF8 -ErrorAction SilentlyContinue; & $env:T_PS1 --help | Out-Null; "
                            "'unset:' + (Test-Path Env:PYTHONUTF8); $env:PYTHONUTF8 = '0'; & $env:T_PS1 --help | Out-Null; "
                            "'kept:' + $env:PYTHONUTF8"], cwd=str(fx.root), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env=fx.env(T_PS1=str(PS1)))
        o = p.stdout.decode()
        check("ps1 wrapper (pwsh): a caller's PYTHONUTF8 is left as it was (unset stays unset, 0 stays 0)",
              "unset:False" in o and "kept:0" in o, (o, p.stderr.decode()[:200]))
        p = subprocess.run([pwsh, "-NoProfile", "-NonInteractive", "-File", str(PS1)], cwd=str(fx.root),
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=fx.env(PATH=str(nopy)))
        check("ps1 wrapper (pwsh) without Python: exit 1, 'optional tool: needs Python >=3.9'",
              p.returncode == 1 and "optional tool: needs Python >=3.9" in p.stderr.decode(), (p.returncode, p.stderr.decode()))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_core_manifest_matches_source():
    print("== t_core_manifest_matches_source")
    dirs = set()
    for kind in ("skills", "memory-plugins"):
        for d in (REPO / ".sumela" / kind).iterdir():
            if d.is_dir() and (d / "SKILL.md").exists():
                dirs.add(kind + "/" + d.name)
    check("the report's core skills and plugins are exactly the framework's", set(M.CORE_SKILLS) == dirs,
          sorted(set(M.CORE_SKILLS) ^ dirs))
    planned = {"skills/using-second-brain/task-records.md", "skills/using-second-brain/compaction.md"}
    stale = [u + "/" + f for u, fs in M.CORE_SKILL_FILES.items() for f in fs
             if not (REPO / ".sumela" / u / f).is_file() and u + "/" + f not in planned]
    check("every manifest file exists in the framework (task-records.md, compaction.md are planned)", not stale, stale)
    rules = set()
    for p in (REPO / ".sumela" / "rules").rglob("*"):
        if p.is_file():
            rules.add(str(p.relative_to(REPO / ".sumela" / "rules")).replace(os.sep, "/"))
    check("every framework rule file is a core rule", rules <= set(M.CORE_RULES), sorted(rules - set(M.CORE_RULES)))
    # Framework files the manifest does not name print as "*.<ext>": safe, but the report loses
    # them by name. As in tests/test_eager_budget.py, that is reported while a release is under
    # way and fails once .sumela/VERSION is past the previous final tag (the release task adds them).
    tracked = subprocess.run(["git", "-C", str(REPO), "ls-files", "--", ".sumela/skills", ".sumela/memory-plugins"],
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode("utf-8", "replace").split("\n")
    missing = []
    for line in tracked:
        parts = line.strip().split("/")
        if len(parts) >= 4 and parts[1] + "/" + parts[2] in M.CORE_SKILL_FILES:
            if "/".join(parts[3:]) not in M.CORE_SKILL_FILES[parts[1] + "/" + parts[2]]:
                missing.append("/".join(parts[1:]))
    tag = subprocess.run(["git", "-C", str(REPO), "describe", "--tags", "--abbrev=0", "--match", "v[0-9]*",
                          "--exclude", "*-rc.*", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode().strip()
    version = (REPO / ".sumela" / "VERSION").read_text(encoding="utf-8").strip() if (REPO / ".sumela" / "VERSION").exists() else ""
    as_tuple = lambda v: tuple(int(x) for x in v.split(".")) if re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", v) else None
    releasing = bool(tag) and as_tuple(tag[1:]) is not None and as_tuple(version) is not None and as_tuple(version) > as_tuple(tag[1:])
    if releasing:
        check("every tracked framework skill or plugin file is in the report's manifest (release %s)" % version, not missing, missing)
    elif missing:
        print("  NOTE  framework files the manifest does not name yet (they print as *.<ext>; the release task adds them): %s"
              % missing[:10])
    else:
        check("every tracked framework skill or plugin file is in the report's manifest", True)


# ---------------------------------------------------------------------------- R1-10: quality metrics and baselines
def write_review(fx, name, body="", **fm):
    """A .sumela/reviews/ report in the main checkout, frontmatter in the canonical order."""
    d = fx.root / ".sumela" / "reviews"
    d.mkdir(parents=True, exist_ok=True)
    keys = ("reviewed_state", "branch", "reviewed_at", "tier", "round", "verdict", "user_decision", "findings",
            "changed_lines", "rule_refs")
    lines = ["---"] + ["%s: %s" % (k, fm[k]) for k in keys if k in fm] + ["---", "", body]
    (d / name).write_text("\n".join(lines) + "\n", encoding="utf-8")


def baseline_file(fx, name):
    with in_process(fx):
        return Path(M.baseline_path(str(fx.root), name))


def load_saved(fx, name):
    return json.loads(baseline_file(fx, name).read_text(encoding="utf-8"))


def gitd(fx, when, *args, cwd=None):
    """git with fixed author and committer dates (an ISO 8601 UTC string)."""
    env = fx.env(GIT_AUTHOR_DATE=when, GIT_COMMITTER_DATE=when)
    return subprocess.run(["git", "-C", str(cwd or fx.repo)] + list(args), check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, env=env).stdout.decode()


def t_review_frontmatter_aggregates():
    print("== t_review_frontmatter_aggregates")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)
        one, two = "feat/zqrevcanary-one", "feat/two"
        write_review(fx, "2026-10-01T10-00-00Z-feat-zqrevcanary-one.md", branch=one, reviewed_at="2026-10-01T10:00:00Z",
                     tier="Deep", round=1, verdict="No", user_decision="none", changed_lines=300, rule_refs="none",
                     findings="critical=1 important=2 minor=5 unproven=0 rejected=0")
        write_review(fx, "2026-10-02T10-00-00Z-feat-zqrevcanary-one.md", branch=one, reviewed_at="2026-10-02T10:00:00Z",
                     tier="Deep", round=2, verdict="With fixes", user_decision="proceed", changed_lines=100,
                     rule_refs=".sumela/rules/security_protocol.md, .sumela/rules/zqrulecanary.md",
                     findings="critical=0 important=1 minor=0 unproven=0 rejected=0")
        write_review(fx, "2026-10-03T10-00-00Z-feat-two.md", branch=two, reviewed_at="2026-10-03T10:00:00Z",
                     tier="Focused", round=1, verdict="Yes", user_decision="none", changed_lines=50,
                     findings="critical=0 important=0 minor=1 unproven=0 rejected=0",
                     body="## Issues\n### Minor\n- r1.F1 zqrevcanary ignores .sumela/rules/security_protocol.md\n- r1.F2 naming\n"
                          "A paragraph that names .sumela/rules/x.md without a finding id\n")
        write_review(fx, "2026-10-04T10-00-00Z-feat-two.md", branch=two, reviewed_at="2026-10-04T10:00:00Z",
                     tier="Deep", round=2, verdict="No", user_decision="none", changed_lines=50, rule_refs="none",
                     findings="critical=2 important=0 minor=0 unproven=0 rejected=0")
        (fx.root / ".sumela" / "reviews" / "zqnotes-zqrevcanary.md").write_text("no frontmatter here\n")
        (fx.root / ".sumela" / "reviews" / "zqrevcanary.txt").write_text("---\nbranch: x\n---\n")
        rc, rep, err = fx.json()
        q = sec(rep, "quality") or {}
        check("exit 0, and the quality section is there, every input read", rc == 0 and bool(q)
              and q.get("git_or_file_inputs_failed") == 0, (err, q.get("git_or_file_inputs_failed")))
        q11 = q.get("q11_crit_imp_per_100_changed_lines") or {}
        check("Q11: 4 reports read, all with changed_lines from the field; the file without frontmatter is skipped",
              (q11.get("reports"), q11.get("lines_from_the_field"), q11.get("skipped_files")) == (4, 4, 1), q11)
        gi = q.get("gate_inputs") or {}
        v = (gi.get("q11_crit_imp_per_100_changed_lines") or {})
        check("Q11 pooled: (3 + 1 + 0 + 2) per 500 lines = 1.2 per 100, n = 4, reported only in Release 1",
              abs((v.get("value") or 0) - 1.2) < 1e-9 and v.get("n") == 4 and v.get("status") == "reported_only", v)
        tiers = q11.get("by_tier") or {}
        check("Q11 by tier: deep 6 per 450 lines, focused 0 per 50",
              abs((tiers.get("deep") or {}).get("value", 0) - 600.0 / 450) < 1e-5 and (tiers.get("deep") or {}).get("n") == 3
              and (tiers.get("focused") or {}).get("value") == 0 and (tiers.get("focused") or {}).get("n") == 1, tiers)
        q12 = q.get("q12_re_review") or {}
        check("Q12: 2 branches, 2 rounds each, both with 2+ rounds",
              q12.get("branches") == 2 and q12.get("rounds_per_branch") == 2.0
              and (q12.get("branches_with_2plus_rounds") or {}).get("k") == 2, q12)
        check("Q12: one tier escalation (Focused, then Deep) and one user escalation (proceed)",
              q12.get("branches_with_a_tier_escalation") == 1 and q12.get("reports_with_a_user_escalation") == 1, q12)
        q13 = q.get("q13_rule_findings") or {}
        check("Q13: rule_refs counted where the field exists (2), the body's finding lines elsewhere (1, not the bare mention)",
              (q13.get("reports_with_rule_refs"), q13.get("rule_findings"), q13.get("reports_citing_a_rule")) == (3, 3, 2), q13)
        check("Q13: reported until 20 reports carry rule_refs",
              q13.get("reports_with_rule_refs_needed") == 20 and gi.get("q13_rule_findings_per_report", {}).get("rule") == "report")
        check("Q13 per report: 3 / 4", gi.get("q13_rule_findings_per_report", {}).get("value") == 0.75, gi.get("q13_rule_findings_per_report"))
        rc, rep, err = fx.json("--until", "2026-10-02")
        q11 = sec(rep, "quality", "q11_crit_imp_per_100_changed_lines") or {}
        check("--until applies to reviewed_at: 2 reports in the window, 2 outside it",
              q11.get("reports") == 2 and q11.get("outside_window") == 2, q11)
        rc, out, err = fx.run()
        _, js, _ = fx.run("--json")
        check("report file names, branches and rule paths never print",
              not any(c in out + js for c in ("zqrevcanary", "zqrulecanary", "feat/two", "security_protocol")), out[-400:])
        check("labels_redacted = 0", sec(json.loads(js), "data_quality", "labels_redacted") == 0)
        check("a frontmatter value loses the template's trailing # comment, not a # inside it",
              M.frontmatter("---\r\nround: 2   # second\r\nbranch: fix/#12\r\n---\r\nbody")[0] == {"round": "2", "branch": "fix/#12"})
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_q11_not_computable_when_tree_gone():
    print("== t_q11_not_computable_when_tree_gone")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)
        fx.git("checkout", "-q", "-b", "feat/q11")
        (fx.root / "src" / "a.txt").write_text("y\nz\n")                       # -1 +2
        (fx.root / "src" / "b.txt").write_text("1\n2\n3\n4\n")                 # +4
        fx.git("add", "-A")
        fx.git("commit", "-qm", "q11 work")
        tree = fx.git("rev-parse", "HEAD^{tree}").strip()
        # a tree no commit has (a review of unstaged work): the branch tip stands in for its commit
        idx = base / "tmp-index"
        genv = fx.env(GIT_INDEX_FILE=str(idx))
        run = lambda *a, **k: subprocess.run(["git", "-C", str(fx.repo)] + list(a), check=True, stdout=subprocess.PIPE,
                                             stderr=subprocess.PIPE, env=genv, **k).stdout.decode().strip()
        run("read-tree", "HEAD")
        blob = run("hash-object", "-w", "--stdin", input=b"c1\nc2\nc3\nc4\nc5\n")
        run("update-index", "--add", "--cacheinfo", "100644,%s,src/c.txt" % blob)
        dangling = run("write-tree")
        fx.git("checkout", "-q", "main")
        now = datetime.now(UTC).replace(microsecond=0)
        stamp = lambda dt: dt.strftime("%Y-%m-%dT%H:%M:%SZ")
        common = dict(reviewed_at=stamp(now + timedelta(hours=1)), tier="Deep", round=1, verdict="No", user_decision="none")
        write_review(fx, "a.md", reviewed_state="tree:" + tree, branch="feat/q11",
                     findings="critical=1 important=0 minor=0 unproven=0 rejected=0", **common)
        write_review(fx, "b.md", reviewed_state="tree:" + "e" * 40, branch="feat/zqgone",
                     findings="critical=5 important=0 minor=0 unproven=0 rejected=0", **common)
        write_review(fx, "c.md", reviewed_state="tree:" + "f" * 40, branch="feat/c", changed_lines=93,
                     findings="critical=1 important=0 minor=0 unproven=0 rejected=0", **common)
        write_review(fx, "d.md", reviewed_state="tree:" + dangling, branch="feat/q11",
                     findings="critical=0 important=0 minor=0 unproven=0 rejected=0", **common)
        rc, rep, err = fx.json()
        q11 = sec(rep, "quality", "q11_crit_imp_per_100_changed_lines") or {}
        check("exit 0", rc == 0, err)
        check("one report from its changed_lines field, two from git, one not computable (its tree is gone)",
              (q11.get("lines_from_the_field"), q11.get("lines_from_git"), q11.get("not_computable_tree_gone"),
               q11.get("with_changed_lines")) == (1, 2, 1, 3), q11)
        v = sec(rep, "quality", "gate_inputs", "q11_crit_imp_per_100_changed_lines") or {}
        # a: 7 lines (the commit whose tree it is); d: 12 (the branch tip's merge-base to the dangling tree); c: 93
        check("Q11 = (1 + 0 + 1) per (7 + 12 + 93) lines; the gone tree's 5 findings are not counted",
              v.get("n") == 3 and abs((v.get("value") or 0) - 200.0 / 112) < 1e-5, v)
        # the branch merges after the review and is deleted: its commit is on the base now, so the
        # merge-base is taken with the base as it was at reviewed_at (else the change would count 0 lines)
        gitd(fx, stamp(now + timedelta(hours=2)), "merge", "-q", "--no-ff", "-m", "Merge branch 'feat/q11'", "feat/q11")
        fx.git("branch", "-q", "-D", "feat/q11")
        rc, rep, err = fx.json()
        q11 = sec(rep, "quality", "q11_crit_imp_per_100_changed_lines") or {}
        v = sec(rep, "quality", "gate_inputs", "q11_crit_imp_per_100_changed_lines") or {}
        check("after the merge, the reviewed commit still counts its 7 lines (the base as of reviewed_at)",
              rc == 0 and q11.get("lines_from_git") == 1 and abs((v.get("value") or 0) - 200.0 / 100) < 1e-5, (q11, v))
        check("…and the dangling tree, without its branch, has no commit: not computable, the report still exits 0",
              q11.get("not_computable_other") == 1, q11)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_test_cmd_prefix_failures():
    print("== t_test_cmd_prefix_failures")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        fail = "Exit code 1\n1 failed"

        def sess(sid, steps):
            t = fx.tx(sid)
            t.contract()
            for name, inp, res, err in steps:
                t.tool(name, inp, res, is_error=err)
            fx.session(t)
            return t
        sess("s1", [("Bash", {"command": "pytest -q"}, fail, True), ("Bash", {"command": "git commit -qm x"}, "ok", False)])
        sess("s2", [("Bash", {"command": "FOO=1 pytest tests/"}, fail, True),
                    ("Bash", {"command": "cd sub && python -m pytest -k x | tail -5"}, "ok", False),
                    ("Bash", {"command": "git -C . commit -m y"}, "ok", False)])
        sess("s3", [("Bash", {"command": "pytest"}, "ok", False), ("Bash", {"command": "git push origin HEAD"}, "ok", False),
                    ("Bash", {"command": "pytest"}, fail, True)])
        sess("s4", [("Bash", {"command": "pytest --lf", "run_in_background": True}, "started", False)])
        sess("s6", [("Bash", {"command": "pytest-watch"}, "ok", False), ("Bash", {"command": "echo pytest"}, fail, True)])
        sess("s7", [("PowerShell", {"command": "pytest -x"}, "Exit code 2\nboom", False)])
        sess("s8", [("Bash", {"command": "set -o pipefail; pytest -q | tail -3"}, fail, True)])
        sess("s9", [("Bash", {"command": "pytest; echo done"}, "done", False), ("Bash", {"command": "bash tests/smoke.sh"}, "ok", False)])
        t = sess("s5", [])
        s = Tx(r, sid="s5")
        s.user("You are the Implementer subagent for Task 1")
        s.tool("Bash", {"command": "pytest tests/unit"}, fail, is_error=True)
        s.say("Status: BLOCKED")
        fx.subagent("s5", "a1", s, {"agentType": "general-purpose"})
        rc, rep, err = fx.json("--test-cmd", "pytest", "--test-cmd", "python -m pytest", "--test-cmd", "bash tests/")
        q14 = sec(rep, "quality", "q14_test_runs") or {}
        check("exit 0", rc == 0, err)
        check("11 test runs: 6 failed (is_error or a leading 'Exit code N'), 2 passed, 1 in the background, 2 whose exit code "
              "a later stage or command decides (| tail, ; echo): neither a pass nor a fail",
              (q14.get("runs"), q14.get("failed"), q14.get("passed"), q14.get("background_unclassified"),
               q14.get("exit_code_hidden_unclassified")) == (11, 6, 2, 1, 2), q14)
        check("pytest-watch and echo pytest are no test runs (prefixes match whole words at a stage's start)",
              q14.get("runs") == 11, q14)
        v = sec(rep, "quality", "gate_inputs", "q14_failed_final_check_pct") or {}
        check("final checks: 7 sessions; failed in s1, s2 (its piped run is unclassified), s5 (its subagent), s7 and s8 "
              "(pipefail): 5 of 7; s3's check is the run before its push, s9's the run under bash tests/",
              v.get("n") == 7 and abs((v.get("value") or 0) - 500.0 / 7) < 1e-5, v)
        check("…below 20 sessions the gate input says insufficient_sample", v.get("status") == "insufficient_sample", v)
        rc, rep, err = fx.json("--test-cmd", "pytest")
        v = sec(rep, "quality", "gate_inputs", "q14_failed_final_check_pct") or {}
        check("with pytest alone, s9 has no classified run (its pytest is followed by ; echo): 5 of 6",
              v.get("n") == 6 and abs((v.get("value") or 0) - 500.0 / 6) < 1e-5, v)
        kind = lambda cmd, shell="sh", p=(("pytest",),): M.test_run_kind(cmd, shell, p)
        check("test_run_kind: only a test stage that ends the command (or its last pipeline under pipefail) gives the exit code",
              [kind("pytest -q 2>&1 | tail -5"), kind("set -euo pipefail\npytest | tail"), kind("pytest && git commit -m x"),
               kind("cd x && timeout 600 pytest"), kind("pytest -x | Select-Object -Last 5", "ps"), kind("pytest -x", "ps"),
               kind("pytestx"), kind("bash tests/smoke.sh", p=(("bash", "tests/"),)), kind("bash testsuite.sh", p=(("bash", "tests/"),))]
              == ["hidden", "run", "hidden", "run", "hidden", "run", None, "run", None])
        rc, rep, err = fx.json()
        q14 = sec(rep, "quality", "q14_test_runs") or {}
        v = sec(rep, "quality", "gate_inputs", "q14_failed_final_check_pct") or {}
        check("without --test-cmd Q14 is not computable (the framework guesses no test runner)",
              q14.get("status") == "not_computable" and q14.get("reason") == "no_test_cmd" and v.get("status") == "not_computable"
              and v.get("value") is None, (q14, v))
        rc, out, err = fx.run("--test-cmd", "")
        check("an empty --test-cmd is a usage error", rc == 1 and "usage:" in err, err)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_baseline_roundtrip_and_schema_rejects_extra_keys():
    print("== t_baseline_roundtrip_and_schema_rejects_extra_keys")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx, sid="s1")
        basic_session(fx, sid="s2")
        write_review(fx, "r1.md", branch="feat/x", reviewed_at="2026-10-01T10:00:00Z", tier="Standard", round=1,
                     verdict="Yes", user_decision="none", changed_lines=40, findings="critical=0 important=1")
        rc, out, _ = fx.run("--has-baseline", "rt")
        check("--has-baseline before a save: no (exit 0)", rc == 0 and out == "no\n", out)
        rc, out, err = fx.run("--save-baseline", "rt", "--test-cmd", "pytest")
        check("--save-baseline: exit 0, prints what it saved", rc == 0 and "saved" in out and "rt" in out, (rc, err))
        rc, out, _ = fx.run("--has-baseline", "rt")
        check("--has-baseline after it: yes", out == "yes\n", out)
        d = load_saved(fx, "rt")
        check("the saved file passes the schema check and has exactly the v1 keys",
              M.baseline_problem(d) is None and set(d) == set(M.BASELINE_KEYS) and d["schema"] == "sumela-token-report/baseline v1",
              sorted(d))
        check("units are keyed by 16-hex ids, never by session id or file name",
              len(d["sessions"]) == 2 and len(d["reviews"]) == 1 and all(re.fullmatch(r"[0-9a-f]{16}", k) for k in
                                                                         list(d["sessions"]) + list(d["reviews"]))
              and "s1" not in json.dumps(d) and "r1.md" not in json.dumps(d), list(d["sessions"]))
        exported = base / "exported.json"
        shutil.copy(str(baseline_file(fx, "rt")), str(exported))
        rc, out, _ = fx.run("--drop-baseline", "rt")
        check("--drop-baseline: dropped", rc == 0 and out == "dropped\n", out)
        rc, out, _ = fx.run("--drop-baseline", "rt")
        check("…again: absent, still exit 0 (a rollback step can run twice)", rc == 0 and out == "absent\n", out)
        rc, out, err = fx.run("--import-baseline", str(exported))
        check("--import-baseline of a v1 file: exit 0, copied in under its own name", rc == 0 and "copied" in out, (rc, err))
        check("…and the round trip is exact", load_saved(fx, "rt") == d)
        fx.run("--drop-baseline", "rt")

        def mutated(fn, label):
            m = json.loads(exported.read_text(encoding="utf-8"))
            fn(m)
            p = base / ("bad-%s.json" % label)
            p.write_text(json.dumps(m) if not isinstance(m, str) else m, encoding="utf-8")
            rc, out, err = fx.run("--import-baseline", str(p))
            rc2, out2, _ = fx.run("--has-baseline", "rt")
            check("schema rejects %s: exit 1, one generic line, nothing written" % label,
                  rc == 1 and out == "" and len(err.strip().splitlines()) == 1 and out2 == "no\n", (rc, err, out2))
        sid = next(iter(d["sessions"]))
        rid = next(iter(d["reviews"]))
        mutated(lambda m: m.update(zqextra=1), "an extra top-level key")
        mutated(lambda m: m["sessions"][sid].update(zqextra=1), "an extra key in a session")
        mutated(lambda m: m["reviews"][rid].update(branch_name="feat/x"), "an extra key in a review")
        mutated(lambda m: m["sessions"][sid]["m"].update(zqmetric=[1, 1]), "an unknown metric")
        mutated(lambda m: m["sessions"].update({"s1-raw-session-id": m["sessions"][sid]}), "a raw id")
        mutated(lambda m: m["reviews"][rid].update(crit_imp="1"), "a string for a number")
        mutated(lambda m: m["snapshot"].update(zqsnap=None), "an extra snapshot key")
        mutated(lambda m: m["imported"].update(q14_failed_final_check_pct={"value": 1.0, "n": 2, "k": 1, "source": "x",
                                                                          "note": "x"}), "an extra key in an import")
        p = base / "bad-nan.json"
        p.write_text(exported.read_text(encoding="utf-8").replace('"week": "', '"zq": NaN, "week": "', 1), encoding="utf-8")
        rc, out, err = fx.run("--import-baseline", str(p))
        check("schema rejects NaN and the key it came with: exit 1", rc == 1, err)
        p = base / "other.json"
        p.write_text('{"hello": 1}', encoding="utf-8")
        rc, out, err = fx.run("--import-baseline", str(p))
        check("an unknown JSON file: exit 1, not a baseline this tool knows", rc == 1 and "not a baseline" in err, err)
        # a saved file changed on disk: every read checks it again
        fx.run("--import-baseline", str(exported))
        f = baseline_file(fx, "rt")
        t = json.loads(f.read_text(encoding="utf-8"))
        t["zqextra"] = "zqtampercanary"
        f.write_text(json.dumps(t), encoding="utf-8")
        rc, out, err = fx.run("--compare", "rt")
        check("--compare against a tampered baseline: exit 1, no data printed",
              rc == 1 and out == "" and "zqtampercanary" not in err and "schema" in err, (rc, err))
        rc, out, _ = fx.run("--has-baseline", "rt")
        check("…--has-baseline says no", out == "no\n", out)
        rc, out, err = fx.run("--save-baseline", "rt")
        check("…and --save-baseline refuses to merge into it (exit 1)", rc == 1, err)
        rc, out, _ = fx.run("--drop-baseline", "rt")
        check("…--drop-baseline removes it", out == "dropped\n", out)
        for args in (["--save-baseline", "../x"], ["--save-baseline", ".x"], ["--compare", "a b"],
                     ["--save-baseline", "a", "--compare", "a"], ["--share", "--split-at", "2026-10-01"],
                     ["--import-baseline", "x", "--has-baseline", "x"], ["--split-at", "not-a-date"]):
            rc, out, err = fx.run(*args)
            check("usage error: %s" % " ".join(args), rc == 1 and "usage:" in err, (rc, err))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def day0_pair(label="pre-0.19.9"):
    """A synthetic Day-0 research pair: the shapes the converter reads, numbers made up, canaries in
    every field it must not keep."""
    share = lambda k, n: {"k": k, "n": n, "share": k / float(n), "ci95": [0.0, 1.0]}
    dist = lambda n, mean: {"n": n, "mean": mean, "p50": mean, "p90": mean, "min": 0, "max": 9}
    quality = {
        "schema": "zqresearch-quality/9", "label": label, "captured_at": "2026-09-30T00:00:00Z", "privacy": "zqday0canary",
        "epochs": [["0.19.0", "zqday0canary"]], "data_window": {"transcripts": {"main_sessions_by_week": {"2026-W30": 3}}},
        "headline": {"Q14_zqday0canary-2026-08-30": 0.5},
        "metrics": {
            "Q11": {"all_reports_incl_generated": {"changed_lines": 2000, "crit_imp": 30, "reports": 26, "reports_with_lines": 25,
                                                   "confidence": "zq", "pooled_per_100_lines": 1.5},
                    "by_week": {"zqday0canary": {"crit_imp": 1}}},
            "Q12": {"reports": {"max_round_per_branch": dist(21, 1.8), "final_verdict_per_branch": {"zqday0canary": 1}}},
            "Q13": {"per_report_rule_path_findings": dist(26, 0.1)},
            "Q14": {"session_final_check": {"fail_share_of_classified": share(3, 24)},
                    "commit_last_test_status": {"zqday0canary test": {"counts": {"fail": 1}}}},
            "Q15": {"all_authors": {"with_fix_commit_14d": share(4, 40)}},
            "Q16": {"handoff_prompts": {"since_marker_in_template": {"completeness_full": share(9, 12), "handoff_prompts": 12}}},
            "Q17": {"procedure_read_earlier_in_session": share(10, 14)},
            "Q18": {"implementer_returns": {"needs_context_or_blocked_per_task": dist(30, 0.2)},
                    "plan_review_rounds": {"rounds_per_plan": dist(14, 2.5)}},
            "context": {"zqday0canary": 1}}}
    tokens = {"schema": "zqresearch-tokens/9", "label": label, "calibration": {"method": "zqday0canary"},
              "totals": {"all": {"cr": 950, "inp": 10, "cc": 40, "n_req": 99}}, "corpus": {"zqday0canary": {}},
              "source": {"main_sessions_with_requests": 30, "scope": "zqday0canary"},
              "sessions": [{"n": 1, "week": "2026-W30", "epoch": "zqday0canary"}], "by_week": {"zqday0canary": {}}}
    return quality, tokens


def t_import_day0_roundtrip():
    print("== t_import_day0_roundtrip")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)
        rc, out, err = fx.run("--import-baseline", "day0")
        check("no Day-0 directory: exit 1, one generic line", rc == 1 and len(err.strip().splitlines()) == 1, err)
        quality, tokens = day0_pair()
        key = hashlib.sha256(str(fx.repo).encode("utf-8")).hexdigest()       # the full-length key, not R1-03's 16 hex
        d0 = fx.state / "sumela" / key / "baseline"
        d0.mkdir(parents=True)
        (d0 / "quality-pre-0.19.9.json").write_text(json.dumps(quality), encoding="utf-8")
        (d0 / "tokens-pre-0.19.9.json").write_text(json.dumps(tokens), encoding="utf-8")
        (d0 / "README.md").write_text("zqday0canary notes\n", encoding="utf-8")
        before = {p.name: p.read_bytes() for p in d0.iterdir()}
        rc, out, err = fx.run("--import-baseline", "day0")
        check("--import-baseline day0: exit 0, both files converted into the label's baseline",
              rc == 0 and out.count("converted") == 2 and "pre-0.19.9" in out, (rc, err, out[-300:]))
        check("…the Day-0 files are left as they were", {p.name: p.read_bytes() for p in d0.iterdir()} == before)
        rc, out, _ = fx.run("--has-baseline", "pre-0.19.9")
        check("--has-baseline pre-0.19.9: yes", out == "yes\n", out)
        d = load_saved(fx, "pre-0.19.9")
        imp = d.get("imported") or {}
        want = {"q11_crit_imp_per_100_changed_lines": (1.5, 25, None), "q12_rounds_per_branch": (1.8, 21, None),
                "q13_rule_findings_per_report": (0.1, 26, None), "q14_failed_final_check_pct": (12.5, 24, 3),
                "q15_post_merge_fix_pct": (10.0, 40, 4), "q16_agent_full_pct": (75.0, 12, 9),
                "q17_procedure_read_before_handoff_pct": (100.0 * 10 / 14, 14, 10),
                "q18_needs_context_or_blocked_per_task": (0.2, 30, None), "q18_plan_review_rounds_per_plan": (2.5, 14, None),
                "cache_read_share_pct": (95.0, 30, None)}
        got = {k: (v["value"], v["n"], v["k"]) for k, v in imp.items()}
        check("the converted numbers are exactly the Day-0 ones (shares as 100 k / n)",
              set(got) == set(want) and all(abs(got[k][0] - want[k][0]) < 1e-9 and got[k][1:] == want[k][1:] for k in want),
              got)
        check("…sources are labelled", imp["cache_read_share_pct"]["source"] == "day0_tokens"
              and imp["q14_failed_final_check_pct"]["source"] == "day0_quality")
        check("…the converted baseline is a valid v1 file with no units", M.baseline_problem(d) is None
              and not d["sessions"] and not d["reviews"])
        raw = baseline_file(fx, "pre-0.19.9").read_text(encoding="utf-8")
        check("nothing but the mapped numbers was kept (no canary, no Day-0 schema, label only as the name)",
              "zqday0canary" not in raw and "zqresearch" not in raw and "2026-W30" not in raw, raw[:300])
        if os.name != "nt":
            check("the converted baseline is 0600",
                  stat.S_IMODE(os.stat(str(baseline_file(fx, "pre-0.19.9"))).st_mode) == 0o600)
        rc, out, err = fx.run("--import-baseline", str(d0 / "quality-pre-0.19.9.json"))
        check("importing the quality file again by path: exit 0, the same aggregates",
              rc == 0 and load_saved(fx, "pre-0.19.9")["imported"] == imp, err)
        rc, rep, err = fx.json("--compare", "pre-0.19.9")
        rows = sec(rep, "compare", "metrics") or {}
        check("--compare against the Day-0 baseline: exit 0", rc == 0, err)
        check("…an imported share resamples its k of n; any other imported aggregate is held fixed",
              (rows.get("q14_failed_final_check_pct") or {}).get("baseline_kind") == "imported_share"
              and (rows.get("q12_rounds_per_branch") or {}).get("baseline_kind") == "imported_fixed"
              and (rows.get("cache_read_share_pct") or {}).get("baseline") == 95.0, {k: rows.get(k) for k in ("q14_failed_final_check_pct",)})
        _, text, _ = fx.run("--compare", "pre-0.19.9")
        check("…the text says when a baseline side is a fixed aggregate", "fixed aggregate" in text)
        bad = json.loads(json.dumps(quality))
        bad["label"] = "pre-bad"
        bad["metrics"]["Q14"]["session_final_check"]["fail_share_of_classified"]["k"] = "3"
        p = base / "quality-bad.json"
        p.write_text(json.dumps(bad), encoding="utf-8")
        rc, out, err = fx.run("--import-baseline", str(p))
        rc2, out2, _ = fx.run("--has-baseline", "pre-bad")
        check("a Day-0 block of the wrong type: exit 1 and nothing written", rc == 1 and out2 == "no\n", (rc, err))
        bad["metrics"]["Q14"]["session_final_check"]["fail_share_of_classified"]["k"] = 30
        p.write_text(json.dumps(bad), encoding="utf-8")
        rc, out, err = fx.run("--import-baseline", str(p))
        check("a share with k > n: exit 1", rc == 1, err)
        nolabel = dict(quality, label="no label here")
        p = base / "quality-pre-0.19.8.json"
        p.write_text(json.dumps(nolabel), encoding="utf-8")
        rc, out, err = fx.run("--import-baseline", str(p))
        rc2, out2, _ = fx.run("--has-baseline", "pre-0.19.8")
        check("an unusable label: the name comes from the file name", rc == 0 and out2 == "yes\n", (rc, err))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_share_has_no_paths_or_dates():
    print("== t_share_has_no_paths_or_dates")
    base = tmpdir()
    try:
        fx = build_canary_fixture(base)
        write_review(fx, "2026-10-01T10-00-00Z-feat-zqbranchcanary-CNRY-4821.md", branch="feat/zqbranchcanary-CNRY-4821",
                     reviewed_at="2026-10-01T10:00:00Z", tier="Deep", round=1, verdict="No", user_decision="none",
                     reviewed_state="tree:" + "a" * 40, findings="critical=1 important=0",
                     body="- r1.F1 zqreviewcanary .sumela/rules/zqrulecanary.md\n")
        outs = {}
        for args in (["--share"], ["--share", "--json"], ["--share", "--test-cmd", "zqtestcmdcanary run"]):
            outs[" ".join(args)] = fx.run(*args)
        rc, rep, err = fx.json("--share")
        check("--share: exit 0", rc == 0, err)
        check("--share: its own schema, one share section, no other section",
              rep.get("schema") == "sumela-token-report/share v1" and set(rep.get("sections", {})) == {"share"}, sorted(rep))
        leaves = []

        def walk(o, key=None):
            if isinstance(o, dict):
                for k, v in o.items():
                    leaves.append(("key", k))
                    walk(v, k)
            elif isinstance(o, list):
                for v in o:
                    walk(v, key)
            else:
                leaves.append((key, o))
        walk(rep)
        strings = [(k, v) for k, v in leaves if isinstance(v, str) and k != "key"]
        check("the only strings are the schema, the status and ISO weeks",
              all(k in ("schema", "status") or re.fullmatch(r"[0-9]{4}-W[0-9]{2}", v) for k, v in strings), strings)
        keys = [v for k, v in leaves if k == "key"]
        check("every key is snake_case or an ISO week",
              all(re.fullmatch(r"[a-z][a-z0-9_]*", v) or re.fullmatch(r"[0-9]{4}-W[0-9]{2}", v) for v in keys),
              [v for v in keys if not re.fullmatch(r"[a-z][a-z0-9_]*", v)][:5])
        leaks = []
        for label, (rc, out, err) in outs.items():
            low = (out + err).lower()
            leaks += ["%s: %s" % (label, c) for c in CANARIES + ["zqtestcmdcanary"] if c.lower() in low]
            if re.search(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", out):
                leaks.append(label + ": a date")
            if str(base) in out or "/" in out.replace("sumela-token-report/share v1", ""):
                leaks.append(label + ": a path")
            for word in ("0.20.0", "2.1.300", "Bash", "claude-", "<dir>", "<page>", ".md"):
                if word in out:
                    leaks.append("%s: %s" % (label, word))
        check("no canary, path, date, version, tool or model name in any --share output", not leaks, leaks[:10])
        check("…and the outputs are ASCII", all(v[1].isascii() for v in outs.values()))
        share = sec(rep, "share") or {}
        check("--share carries counts and rates: sessions, reviews, a rate per gate metric, sessions by week",
              (share.get("counts") or {}).get("sessions") == 1 and (share.get("counts") or {}).get("review_reports") == 1
              and set(share.get("rates") or {}) == set(M.GATES) and sum((share.get("sessions_by_week") or {}).values()) == 1,
              share.get("counts"))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_baseline_file_mode_0600():
    print("== t_baseline_file_mode_0600")
    if os.name == "nt":
        print("  SKIP  POSIX file modes (Windows: the state directory is the user's %LOCALAPPDATA%)")
        return
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)
        fx.run()
        fx.run("--compare", "modes")
        check("a run that saves nothing writes no state (no unit-id key either)", not fx.state.exists())
        old = os.umask(0o002)                   # a permissive umask must not widen the files
        try:
            rc, out, err = fx.run("--save-baseline", "modes")
        finally:
            os.umask(old)
        f = baseline_file(fx, "modes")
        check("--save-baseline: exit 0", rc == 0, err)
        check("the baseline file is 0600", stat.S_IMODE(os.stat(str(f)).st_mode) == 0o600, oct(os.stat(str(f)).st_mode))
        key = f.parent.parent / "unit-id.key"
        check("the unit ids' key is 32 random bytes in hex, 0600, beside the baselines",
              re.fullmatch(r"[0-9a-f]{64}\n", key.read_text(encoding="ascii")) is not None
              and stat.S_IMODE(os.stat(str(key)).st_mode) == 0o600)
        legacy = hashlib.sha256(("sumela-token-report/unit-ids\0%s\0" % fx.repo).encode("utf-8")).digest()
        sid = next(iter(load_saved(fx, "modes")["sessions"]))
        check("…and the ids are not keyed by anything a reader could guess (the install's path)",
              sid != M.hmac.new(legacy, b"session\0s1", hashlib.sha256).hexdigest()[:16]
              and sid == M.hmac.new(bytes.fromhex(key.read_text(encoding="ascii")), b"session\0s1", hashlib.sha256).hexdigest()[:16])
        for d in (f.parent, f.parent.parent, f.parent.parent.parent):
            check("…inside a 0700 directory (%s)" % d.name[:8], stat.S_IMODE(os.stat(str(d)).st_mode) == 0o700,
                  oct(os.stat(str(d)).st_mode))
        check("…under XDG_STATE_HOME/sumela/<16-hex key>/token-report/baselines/",
              re.search(r"/sumela/[0-9a-f]{16}/token-report/baselines/modes\.json\Z", str(f)) is not None
              and str(f).startswith(str(fx.state)), str(f))
        os.chmod(str(f), 0o644)
        fx.run("--save-baseline", "modes")
        check("a weekly re-save restores 0600", stat.S_IMODE(os.stat(str(f)).st_mode) == 0o600)
        exported = base / "exported.json"
        shutil.copy(str(f), str(exported))
        os.chmod(str(exported), 0o644)
        fx.run("--drop-baseline", "modes")
        fx.run("--import-baseline", str(exported))
        check("an imported copy is 0600 whatever the source's mode", stat.S_IMODE(os.stat(str(f)).st_mode) == 0o600)
        check("…and no temporary file is left", not [n for n in os.listdir(str(f.parent)) if "sumela-tmp" in n])
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_compare_gate_rule_and_insufficient_sample():
    print("== t_compare_gate_rule_and_insufficient_sample")
    U = lambda k, n: [(1, 1)] * k + [(0, 1)] * (n - k)
    side = M.side
    cm = M.compare_metric
    q14 = "q14_failed_final_check_pct"
    r = cm(q14, 1, side(q14, U(0, 5)), side(q14, U(0, 5)))
    check("below the minimum sample (5 < 20): insufficient_sample, never a pass", r["verdict"] == "insufficient_sample", r)
    r = cm(q14, 1, side(q14, U(0, 25)), side(q14, U(0, 19)))
    check("…on either side (19 now)", r["verdict"] == "insufficient_sample", r)
    r = cm(q14, 1, side(q14, U(0, 400)), side(q14, U(0, 400)))
    check("not_higher, both sides 0 of 400: pass (the interval is [0, 0])", r["verdict"] == "pass"
          and r["interval_90"] == [0.0, 0.0] and r["margin"] == 5.0, r)
    r = cm(q14, 1, side(q14, U(0, 30)), side(q14, U(1, 30)))
    check("the gate rule: a 3.3 pp rise is inside the 5 pp margin, but the interval's upper bound is not: fail",
          r["verdict"] == "fail" and r["delta"] < r["margin"] < r["degradation_upper_90"], r)
    r = cm(q14, 1, side(q14, U(10, 200)), side(q14, U(30, 200)))
    check("a clear rise (5% to 15%): fail", r["verdict"] == "fail" and r["interval_90"][0] > 0, r)
    a15 = "a15_continuity_pct"
    r = cm(a15, 2, side(a15, U(380, 400)), side(a15, U(390, 400)))
    check("not_lower (A15 in Release 2), better now: pass", r["verdict"] == "pass", r)
    r = cm(a15, 2, None, side(a15, U(30, 30)))
    check("…without a baseline: no_baseline", r["verdict"] == "no_baseline", r)
    r = cm(a15, 1, None, side(a15, U(30, 30)))
    check("an absolute floor (A15 >= 90% in Release 1) needs no baseline: 30 of 30 passes", r["verdict"] == "pass", r)
    r = cm(a15, 1, None, side(a15, U(28, 30)))
    check("…28 of 30 (93%) fails: the interval's lower end is below 90", r["verdict"] == "fail", r)
    cr = "cache_read_share_pct"
    r = cm(cr, 1, None, side(cr, [(97, 100)] * 25))
    check("cache-read share 97% in 25 sessions: pass (at least 95)", r["verdict"] == "pass", r)
    r = cm(cr, 1, None, side(cr, [(97, 100)] * 24 + [(50, 100)]))
    check("…one session at 50%: fail", r["verdict"] == "fail", r)
    r = cm("a5_failed_wiki_reads_at_boot_per_session", 1, None, side("a5_failed_wiki_reads_at_boot_per_session", [(0, 1)] * 19 + [(1, 1)]))
    check("A5 at most 0: one failed boot read in 20 sessions fails", r["verdict"] == "fail", r)
    q11 = "q11_crit_imp_per_100_changed_lines"
    units = [(2, 3.0)] * 25
    r = cm(q11, 1, side(q11, units), side(q11, units))
    check("Q11 in Release 1: reported, with its delta", r["verdict"] == "reported" and r["delta"] == 0.0, r)
    r = cm(q11, 2, side(q11, units), side(q11, [(1, 3.0)] * 25))
    check("Q11 in Release 2 (not lower, 10% of the baseline): half the yield fails", r["verdict"] == "fail"
          and abs(r["margin"] - 0.1 * 2.0 / 3) < 1e-9, r)
    r = cm(q14, 1, side(q14, U(1, 30)), None)
    check("no current data: not_computable (never a pass)", r["verdict"] == "not_computable", r)
    ti = "turn_inflation_requests_per_completed_task"
    r = cm(ti, 1, side(ti, [(10, 0)] * 25), side(ti, [(10, 0)] * 25))
    check("a ratio with no denominator (no completed task): not_computable", r["verdict"] == "not_computable", r)
    imp = {q14: {"value": 10.0, "n": 30, "k": 3, "source": "day0_quality"},
           "q12_rounds_per_branch": {"value": 1.5, "n": 25, "k": None, "source": "day0_quality"}}
    s = side(q14, None, imp)
    check("an imported share is its k of n exactly", s["kind"] == "imported_share" and s["value"] == 10.0 and s["n"] == 30, s)
    s = side("q12_rounds_per_branch", None, imp)
    check("…another imported aggregate is held fixed", s["kind"] == "imported_fixed" and s["units"] is None, s)
    r1 = cm(q14, 1, side(q14, U(3, 40)), side(q14, U(4, 40)))
    r2 = cm(q14, 1, side(q14, U(3, 40)), side(q14, U(4, 40)))
    check("the bootstrap is seeded per metric: the same input, the same interval", r1 == r2)
    check("release_of: 0.20.x is 1, 0.21.x is 2, 0.22 and later 3, unknown 1",
          [M.release_of(v) for v in ("0.20.0", "0.20.9", "0.21.3", "0.22.0", "0.23.1", None, "x")] == [1, 1, 2, 3, 3, 1, 1])
    check("the gate table holds spec 6.1's margins and minimum samples",
          M.GATES[q14][2:] == (("pp", 5.0), 20) and M.GATES["q16_handoff_complete_pct"][2:] == (("pp", 5.0), 10)
          and M.GATES[q11][2:] == (("rel", 10.0), 20) and M.GATES[ti][2:] == (("rel", 5.0), 20)
          and M.GATES["q18_needs_context_or_blocked_per_task"][2:] == (("rel", 10.0), 20)
          and M.GATES["a16_lookup_before_planning_artifact_pct"][1] == {1: ("min", 90.0)})
    # acceptance: --save-baseline, then --compare on the same fixture, prints zero deltas
    base = tmpdir()
    try:
        fx = Fx(base)
        for i in range(3):
            t = fx.tx("c%d" % i)
            t.snapshot()
            t.contract()
            t.tool("Bash", {"command": "pytest"}, "Exit code 1" if i == 0 else "ok", is_error=i == 0)
            t.say("done")
            fx.session(t)
        write_review(fx, "r.md", branch="feat/x", reviewed_at="2026-10-01T10:00:00Z", tier="Deep", round=2,
                     user_decision="none", changed_lines=80, findings="critical=1 important=1")
        rc, out, err = fx.run("--save-baseline", "acc", "--test-cmd", "pytest")
        check("acceptance: --save-baseline exits 0", rc == 0, err)
        rc, rep, err = fx.json("--compare", "acc", "--test-cmd", "pytest")
        rows = sec(rep, "compare", "metrics") or {}
        both = {k: v for k, v in rows.items() if v.get("baseline") is not None and v.get("current") is not None}
        check("acceptance: --compare exits 0 and compares every metric of the table, plus Q20",
              rc == 0 and set(rows) == set(M.GATES) | {"q20_zombies"}, (rc, err))
        check("acceptance: zero deltas on every metric with both sides (%d metrics)" % len(both),
              len(both) >= 6 and all(v["delta"] == 0 for v in both.values()), {k: v["delta"] for k, v in both.items()})
        check("…a 3-session window is insufficient for every gated metric, so the gate is incomplete, not pass",
              sec(rep, "compare", "gate") == "incomplete"
              and all(v["verdict"] != "pass" for v in rows.values() if v["rule"] in ("not_higher", "not_lower")), sec(rep, "compare", "gate"))
        _, text, _ = fx.run("--compare", "acc", "--test-cmd", "pytest")
        check("acceptance: the text prints 'delta 0' on those lines",
              sum(1 for ln in text.split("\n") if "; delta 0 " in ln) == len(both), text[-800:])
        rc, rep, err = fx.json("--compare", "nosuch")
        check("--compare with no such baseline: exit 1", rc == 1, err)
        q14_of = lambda d: sorted(tuple(v["m"].get("q14_failed_final_check_pct") or ()) for v in d["sessions"].values())
        a = load_saved(fx, "acc")
        rc, out, err = fx.run("--save-baseline", "acc")
        b = load_saved(fx, "acc")
        check("a weekly save that forgot --test-cmd keeps the Q14 numbers of the sessions it saves again",
              rc == 0 and q14_of(b) == q14_of(a) == [(0, 1), (0, 1), (1, 1)] and b["test_cmd_set"] == a["test_cmd_set"], (err, q14_of(b)))
        rc, out, err = fx.run("--save-baseline", "acc", "--test-cmd", "python -m pytest")
        check("…and one with another --test-cmd set is refused (exit 1, the baseline unchanged)",
              rc == 1 and "test-cmd" in err and load_saved(fx, "acc") == b, err)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_q16_mechanical():
    print("== t_q16_mechanical")
    base = tmpdir()
    try:
        fx = Fx(base)
        r = str(fx.root)
        br, key = "feat/zq16", "2026-10-14-zq16task"
        tasks = fx.root / "docs" / "second-brain" / "wiki" / "_tasks"
        tasks.mkdir(parents=True)
        (tasks / (key + ".md")).write_text("---\ntype: task\nstatus: active\n---\n\n# Task\n\n## Continue Point\n\n### %s\n"
                                           "- 2026-10-14 · next\n" % br, encoding="utf-8")
        (fx.root / ".sumela" / "memory-plugins" / "qdrant-session-memory").mkdir(parents=True)
        block = ("### Task Ground Rules — in force for this task (from docs/second-brain/wiki/_tasks/%s.md)\n"
                 "- R1 · 2026-10-14 · user · no new dependencies — keep the footprint\n"
                 "- R2 · 2026-10-14 · user · tests first — always\n" % key)
        wiki = "bash scripts/sumela-wiki.sh "

        def handoff(rules):
            return ("## Session Handoff — 2026-10-14\n\n### Continue Point\nnext: the parser\n\n### Task Ground Rules\n"
                    + rules + "\n### Handoff Completeness\nFull\n" + "context " * 200)

        def sess(sid, branch=br, show=True, summary=True, ingest=True, cont=True, text=None):
            t = fx.tx(sid, branch=branch)
            t.contract()
            if show:
                t.tool("Bash", {"command": wiki + "task show --task %s --handoff-block" % key}, block)
            if summary:
                t.tool("Write", {"file_path": r + "/docs/second-brain/wiki/session-summaries/2026-10-14-%s.md" % sid,
                                 "content": "summary"}, "ok")
            if ingest:
                t.tool("Bash", {"command": "python3 .sumela/memory-plugins/qdrant-session-memory/scripts/session-ingest.py"},
                       "ingested 3 chunks")
            if cont:
                t.tool("Bash", {"command": wiki + "task continue \"wire the CLI\""}, "ok")
            t.say(text if text is not None else handoff(block))
            fx.session(t)
        sess("h1")                                                            # complete
        sess("h2", text=handoff(block + "- R9 · added by hand\n"))       # the rules were edited by hand
        sess("h3", cont=False)                                               # no task continue
        sess("h4", ingest=False)                                             # the summary was not ingested
        sess("h5", show=False)                                               # no --handoff-block in the session
        sess("h6", branch="feat/norecord", show=False)                       # no record, no block: does not qualify
        sess("h7", text=handoff(block.split("\n", 1)[1]))                    # the block pasted under the template heading
        rc, rep, err = fx.json()
        q16 = sec(rep, "quality", "q16_handoff_completeness") or {}
        check("exit 0", rc == 0, err)
        check("6 qualifying handoffs (the session without a record or a block call does not qualify), 2 complete",
              q16.get("qualifying_handoffs") == 6 and (q16.get("complete") or {}).get("k") == 2, q16)
        check("the rules block equals --handoff-block's output in 4 (an extra rule, or no block call, breaks it)",
              q16.get("rules_block_equals_handoff_block") == 4, q16)
        check("summary written and ingested in 5 sessions, Continue Point updated in 5",
              q16.get("sessions_with_summary_written_and_ingested") == 5 and q16.get("sessions_with_continue_point_updated") == 5, q16)
        check("the agent's own Full is reported beside it: 7 of 7 template handoffs",
              (q16.get("agent_full_share") or {}).get("k") == 7 and (q16.get("agent_full_share") or {}).get("n") == 7, q16)
        v = sec(rep, "quality", "gate_inputs", "q16_handoff_complete_pct") or {}
        check("Q16 gate input: 2 of 6 handoffs, insufficient below 10", abs((v.get("value") or 0) - 100.0 / 3) < 1e-5
              and v.get("n") == 6 and v.get("status") == "insufficient_sample", v)
        rc, out, _ = fx.run()
        check("the rules text, the record key and the branch never print",
              not any(c in out for c in ("no new dependencies", "zq16", "R9")), out[-300:])
        # an install as of v0.20.0: no record, no block call
        base2 = base / "old"
        fx2 = Fx(base2)
        t = fx2.tx("o1")
        t.contract()
        t.say(handoff("- R1 · a rule\n"))
        fx2.session(t)
        rc, rep, err = fx2.json()
        q16 = sec(rep, "quality", "q16_handoff_completeness") or {}
        v = sec(rep, "quality", "gate_inputs", "q16_handoff_complete_pct") or {}
        check("no task record and no --handoff-block: Q16 is not computable",
              q16.get("status") == "not_computable" and q16.get("reason") == "no_task_record_or_handoff_block"
              and v.get("status") == "not_computable" and v.get("value") is None, (q16, v))
        fx2.run("--save-baseline", "old")
        rc, rep, err = fx2.json("--compare", "old")
        check("…and its comparison says not_computable, never pass",
              (sec(rep, "compare", "metrics", "q16_handoff_complete_pct") or {}).get("verdict") == "not_computable")
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_weekly_baseline_merge_is_idempotent():
    print("== t_weekly_baseline_merge_is_idempotent")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx, sid="w1")
        basic_session(fx, sid="w2", t0=datetime(2026, 10, 8, 9, 0, 0, tzinfo=UTC))
        fx.git("checkout", "-q", "-b", "feat/w")
        (fx.root / "src" / "w.txt").write_text("1\n2\n3\n")
        fx.git("add", "-A")
        fx.git("commit", "-qm", "w")
        tree = fx.git("rev-parse", "HEAD^{tree}").strip()
        fx.git("checkout", "-q", "main")
        write_review(fx, "ra.md", branch="feat/a", reviewed_at="2026-10-01T10:00:00Z", tier="Deep", round=1,
                     changed_lines=30, findings="critical=1 important=0")
        write_review(fx, "rb.md", branch="feat/w", reviewed_at="2026-10-02T10:00:00Z", tier="Deep", round=1,
                     reviewed_state="tree:" + tree, findings="critical=0 important=1")
        strip = lambda d: {k: v for k, v in d.items() if k != "updated_utc"}
        rc, out, err = fx.run("--save-baseline", "wk")
        a = load_saved(fx, "wk")
        rc2, out2, err2 = fx.run("--save-baseline", "wk")
        b = load_saved(fx, "wk")
        check("two saves of the same window: exit 0 twice, the same baseline (only updated_utc moves)",
              rc == 0 and rc2 == 0 and strip(a) == strip(b), (err, err2))
        check("…and the second save reports nothing new", "sessions_new: 0" in out2 and "reviews_new: 0" in out2, out2[-500:])
        rb = [v for v in a["reviews"].values() if v["changed_lines"] == 3]
        check("the git-derived changed_lines of rb is captured (3)", len(rb) == 1, a["reviews"])
        # a week later: ra was pruned, rb's tree was gc'd, a new session ran
        (fx.root / ".sumela" / "reviews" / "ra.md").unlink()
        write_review(fx, "rb.md", branch="feat/w", reviewed_at="2026-10-02T10:00:00Z", tier="Deep", round=1,
                     reviewed_state="tree:" + "d" * 40, findings="critical=0 important=1")
        basic_session(fx, sid="w3", t0=datetime(2026, 10, 15, 9, 0, 0, tzinfo=UTC))
        rc, out, err = fx.run("--save-baseline", "wk")
        c = load_saved(fx, "wk")
        check("the weekly save adds the new session and keeps the pruned report",
              rc == 0 and len(c["sessions"]) == 3 and len(c["reviews"]) == 2 and "sessions_new: 1" in out, (err, out[-400:]))
        check("…and keeps the changed_lines of the review whose tree is gone",
              sorted(v["changed_lines"] for v in c["reviews"].values()) == [3, 30], c["reviews"])
        check("…while the older units are unchanged", all(c["sessions"][k] == v for k, v in a["sessions"].items()))
        fx.run("--save-baseline", "wk")
        d = load_saved(fx, "wk")
        check("saving again is idempotent", strip(c) == strip(d))
        rc, out, err = fx.run("--save-baseline", "wk", "--until", "2026-10-02")
        e = load_saved(fx, "wk")
        check("a save over a shorter window loses nothing", rc == 0 and strip(e) == strip(d), err)
        check("the merge keeps created_utc", e["created_utc"] == a["created_utc"])
        rc, out, err = fx.run("--save-baseline", "early", "--split-at", "2026-10-08")
        f = load_saved(fx, "early")
        check("--save-baseline --split-at saves only the part before the split (w1; ra was pruned, rb is before it)",
              rc == 0 and len(f["sessions"]) == 1 and len(f["reviews"]) == 1, (err, len(f["sessions"])))
        rc, rep, err = fx.json("--compare", "early", "--split-at", "2026-10-08")
        check("--compare --split-at compares the part from the split (2 sessions) with the baseline (1)",
              rc == 0 and sec(rep, "compare", "current_sessions") == 2 and sec(rep, "compare", "baseline_sessions") == 1,
              (err, sec(rep, "compare", "current_sessions")))
        (fx.root / ".sumela" / "VERSION").write_text("0.20.1\n")
        gitd(fx, "2026-10-10T00:00:00Z", "commit", "-qam", "upgrade")
        rc, rep, err = fx.json("--split-at", "0.20.1")
        check("--split-at a version: split at the first commit whose .sumela/VERSION reached it (2 sessions before, 1 from)",
              rc == 0 and sec(rep, "compare", "baseline_sessions") == 2 and sec(rep, "compare", "current_sessions") == 1
              and sec(rep, "compare", "split_week") == "2026-W41", (err, sec(rep, "compare", "split_week")))
        rc, out, err = fx.run("--split-at", "9.9.9")
        check("--split-at a version no commit reaches: exit 1", rc == 1, err)
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def t_git_derived_metrics():
    print("== t_git_derived_metrics (Q15, Q20, A18, A19)")
    base = tmpdir()
    try:
        fx = Fx(base)
        basic_session(fx)

        def commit(when, files, msg, cwd=None):
            root = Path(cwd) if cwd else fx.root
            for rel, text in files.items():
                p = root / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(text, encoding="utf-8")
            gitd(fx, when, "add", "-A", cwd=cwd)
            gitd(fx, when, "commit", "-qm", msg, cwd=cwd)

        def record(name, status, branch):
            return {"docs/second-brain/wiki/_tasks/%s.md" % name:
                    "---\ntype: task\nstatus: %s\n---\n\n# Task\n\n## Continue Point\n\n### %s\n- next\n" % (status, branch)}

        def merge(when, branch):
            gitd(fx, when, "merge", "-q", "--no-ff", "-m", "Merge branch '%s'" % branch, branch)
        commit("2026-09-01T08:00:00Z", dict(record("2026-09-01-zqe", "active", "feat/zqe"), **record("2026-09-01-zqf", "done", "feat/zqf")),
               "records")
        commit("2026-09-01T09:00:00Z", {"docs/second-brain/artifacts/specs/2026-09-01-zqspec-a.md": "a",
                                        "docs/second-brain/artifacts/specs/2026-09-02-zqspec-b.md": "b",
                                        "docs/second-brain/artifacts/specs/2026-09-03-zqspec-c.md": "c",
                                        "docs/second-brain/wiki/topic-zq.md": "# Topic\n\n## Sources\n- [[2026-09-01-zqspec-a]]\n"
                                        "- docs/second-brain/artifacts/specs/2026-09-02-zqspec-b.md\n\n## Notes\n2026-09-03-zqspec-c\n",
                                        "docs/second-brain/wiki/session-summaries/s.md": "## Sources\n2026-09-03-zqspec-c\n"},
               "specs and pages")
        fx.git("checkout", "-q", "-b", "feat/zqa")
        commit("2026-09-02T10:00:00Z", {"src/x.py": "x = 1\n"}, "x")
        commit("2026-09-04T10:00:00Z", record("2026-09-02-zqa", "active", "feat/zqa"), "record")
        fx.git("checkout", "-q", "main")
        merge("2026-09-07T10:00:00Z", "feat/zqa")
        commit("2026-09-10T10:00:00Z", {"src/x.py": "x = 2\n"}, "fix: correct x")
        fx.git("checkout", "-q", "-b", "feat/zqb")
        commit("2026-09-12T10:00:00Z", {"src/y.py": "y = 1\n"}, "y")
        fx.git("checkout", "-q", "main")
        merge("2026-09-14T10:00:00Z", "feat/zqb")
        fx.git("checkout", "-q", "-b", "feat/zqd")
        commit("2026-10-19T10:00:00Z", {"src/z.py": "z = 1\n"}, "z")
        fx.git("checkout", "-q", "main")
        merge("2026-10-20T10:00:00Z", "feat/zqd")
        # an in-flight task branch in a linked worktree, pushed: its record block lands half-way
        wt = base / "wt-zqc"
        fx.git("worktree", "add", "-q", "-b", "feat/zqc", str(wt), "main")
        commit("2026-09-20T10:00:00Z", {"src/c.py": "c = 1\n"}, "c1", cwd=wt)
        commit("2026-09-22T10:00:00Z", record("2026-09-20-zqc", "active", "feat/zqc"), "c2", cwd=wt)
        commit("2026-09-24T10:00:00Z", {"src/c.py": "c = 2\n"}, "c3", cwd=wt)
        bare = base / "remote.git"
        subprocess.run(["git", "init", "-q", "--bare", str(bare)], check=True, env=fx.env())
        fx.git("remote", "add", "origin", str(bare))
        fx.git("push", "-q", "origin", "main", "feat/zqc")
        fx.git("fetch", "-q", "origin")
        rc, rep, err = fx.json("--since", "2026-09-01", "--until", "2026-10-26")
        q = sec(rep, "quality") or {}
        check("exit 0, every git input read", rc == 0 and q.get("git_or_file_inputs_failed") == 0, (err, q.get("git_or_file_inputs_failed")))
        q15 = q.get("q15_post_merge_fixes") or {}
        check("Q15: 3 merges; the youngest is censored; a fix touched the first one's files within 14 days: 1 of 2",
              q15.get("merges") == 3 and q15.get("censored_younger_than_14_days") == 1
              and (q15.get("with_a_fix_within_14_days") or {}).get("k") == 1
              and (q15.get("with_a_fix_within_14_days") or {}).get("n") == 2 and q15.get("status") == "reported_only", q15)
        q20 = q.get("q20_zombies") or {}
        check("Q20: 3 records on the base, 2 active; one whose branch merged 7+ days ago is a zombie",
              (q20.get("task_records_on_base"), q20.get("active_on_base"), q20.get("zombies")) == (3, 2, 1), q20)
        a18 = q.get("a18_in_flight_coverage") or {}
        check("A18: one pushed task branch, its record visible for 2 of its 4 committed days (50%)",
              a18.get("pushed_task_branches") == 1 and abs((a18.get("visible_share_of_lifetime_pct") or 0) - 50.0) < 1e-6
              and a18.get("overlap_flag_precision") == "not_computable", a18)
        a19 = q.get("a19_synthesis_coverage") or {}
        check("A19: 2 of 3 specs named in a topic page's ## Sources (not in another section, not in a summary)",
              (a19.get("specs_on_base"), a19.get("specs_referenced")) == (3, 2) and abs((a19.get("share_pct") or 0) - 200.0 / 3) < 1e-5,
              a19)
        rc, out, _ = fx.run("--since", "2026-09-01", "--until", "2026-10-26")
        check("branch, record, spec and page names never print", not re.search(r"zq[a-f]\b|zqspec|topic-zq|zqc|zqa", out), out[-300:])
        rc, rep, err = fx.json("--since", "2026-09-01", "--until", "2026-10-26", "--save-baseline", "git")
        d = load_saved(fx, "git")
        check("the baseline keeps the merges (fix or censored) and the Q20, A18, A19 snapshot",
              len(d["merges"]) == 3 and sorted(str(v["fix_14d"]) for v in d["merges"].values()) == ["False", "None", "True"]
              and d["snapshot"]["q20"]["zombies"] == 1 and d["snapshot"]["a19"]["specs_referenced"] == 2, d["snapshot"])
        rc, rep, err = fx.json("--compare", "git", "--since", "2026-09-01", "--until", "2026-10-26")
        z = sec(rep, "compare", "metrics", "q20_zombies") or {}
        check("Q20 in a comparison: one zombie fails its target of 0", z.get("verdict") == "fail" and z.get("current") == 1, z)
        # an input of an unexpected shape costs its metric, never the report
        saved = M.merge_units

        def odd(*a, **k):
            raise ValueError("zqshapecanary")
        M.merge_units = odd
        try:
            with in_process(fx):
                rc, out, err = call_main(["--json", "--since", "2026-09-01", "--until", "2026-10-26"])
        finally:
            M.merge_units = saved
        rep = json.loads(out) if out else {}
        check("a failing git input: the report still exits 0, Q15 is not computable, the failure is counted",
              rc == 0 and sec(rep, "quality", "q15_post_merge_fixes", "status") == "not_computable"
              and sec(rep, "quality", "git_or_file_inputs_failed") == 1 and "zqshapecanary" not in out + err, (rc, err))
    finally:
        shutil.rmtree(str(base), ignore_errors=True)


def main():
    if not SCRIPT.is_file():
        print("FAIL: %s missing" % SCRIPT)
        return 1
    for t in (t_label_path_allow_list, t_sanitize_redacts_unknown, t_canaries_never_leak, t_no_network, t_exit_codes_0_2_1,
              t_compaction_subagent_powershell_worktree_windows_paths, t_claude_config_dir_honoured, t_state_key_matches_bash,
              t_digest_and_boot_reads_detected, t_a15_not_satisfied_by_bootstrap_digest_alone,
              t_planning_lookups_and_task_records, t_handoffs_and_continuation, t_sumela_session_filter, t_linked_worktree_transcripts,
              t_malformed_lines_counted_not_fatal, t_hostile_text_stays_linear, t_research_model_by_hand, t_static_footprint, t_wrappers,
              t_core_manifest_matches_source,
              t_review_frontmatter_aggregates, t_q11_not_computable_when_tree_gone, t_test_cmd_prefix_failures,
              t_baseline_roundtrip_and_schema_rejects_extra_keys, t_import_day0_roundtrip, t_share_has_no_paths_or_dates,
              t_baseline_file_mode_0600, t_compare_gate_rule_and_insufficient_sample, t_q16_mechanical,
              t_weekly_baseline_merge_is_idempotent, t_git_derived_metrics):
        try:
            t()
        except Exception as e:      # a crashing case is a failure, never a skip
            import traceback
            traceback.print_exc()
            check(t.__name__ + " ran to the end", False, type(e).__name__)
    print()
    print("  %d failed" % len(FAILS) if FAILS else "  all passed")
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
