#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/smoke.sh — end-to-end smoke test for the SumelaOS setup pipeline.
#
# The script layer (setup.sh self-modifies the project: renders templates,
# registers plugins, edits SKILL_REGISTRY.md, wires hooks) is the highest-risk,
# previously-untested code in the framework — CI only parse-checked it. This test
# runs setup against a throwaway COPY of the repo and asserts the contract:
#
#   1. setup --non-interactive succeeds
#   2. AGENTS.md + every selected IDE pointer (incl. .opencode) is generated
#   3. a selected plugin is registered EXACTLY once
#   4. validate-structure + reconcile --check pass on the result
#   5. a SECOND setup run is idempotent (no duplicate plugin entry, still valid)
#
# It also runs every tests/test_* suite: the older ones by name, every newer one through the
# "Discovered suites" block, so a new suite needs no edit here.
#
# Dependency-free (bash + coreutils + python3 for reconcile). Run from anywhere:
#   bash tests/smoke.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

# Keep the smoke test hermetic: setup wires the memory plugins, but we don't want
# it to pip-install / start Docker / pull models here. (setup-memory.sh is covered
# by its own checks.)
export SUMELA_SKIP_MEMORY_SETUP=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
WORK_TEAM=""
trap 'rm -rf "$WORK" ${WORK_TEAM:+"$WORK_TEAM"}' EXIT

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
# assert_file <path> <label>
assert_file() { if [ -f "$WORK/$1" ]; then ok "$2"; else bad "$2 (missing: $1)"; fi; }
# assert_count <needle> <file> <expected> <label>
assert_count() {
  local n; n="$(grep -cF "$1" "$WORK/$2" 2>/dev/null || echo 0)"
  if [ "$n" = "$3" ]; then ok "$4 (=$3)"; else bad "$4 (expected $3, got $n)"; fi
}

echo "SumelaOS smoke test"
echo "  repo:  $REPO_ROOT"
echo "  work:  $WORK"

# --- Stage a clean copy (no .git, no nested temp/test output) ----------------
# Copy tracked + untracked source but exclude .git so setup's git wiring starts fresh.
stage_copy() {
  # Exclude generated overlay (never in framework source; regenerated per fixture). Without
  # this, a maintainer's prior local `setup.sh` run would leak generated rule files into the
  # fixture and spuriously fail the domain-parity check. (AGENTS.md / RULE_REGISTRY.md are
  # already gitignored, but tar copies the working tree, so exclude them explicitly too.)
  ( cd "$REPO_ROOT" && tar --exclude='./.git' --exclude='./tests/.out' \
      --exclude='./AGENTS.md' --exclude='./.sumela/RULE_REGISTRY.md' \
      --exclude='./.sumela/rules/domains' --exclude='./.github/CODEOWNERS' \
      --exclude='./.sumela/rules/operational_excellence_maintenance.md' \
      --exclude='./.sumela/rules/backend_standards.md' \
      --exclude='./.sumela/rules/frontend_standards.md' \
      --exclude='./.sumela/rules/mobile_standards.md' \
      --exclude='./docs/second-brain/wiki' \
      -cf - . ) | ( cd "$1" && tar -xf - )
  ( cd "$1" && git init -q && git add -A && git -c user.email=smoke@test -c user.name=smoke commit -qm init ) || true
}
stage_copy "$WORK"

run_setup() {
  ( cd "$WORK" && bash scripts/setup.sh --non-interactive \
      --project-name "SmokeProj" \
      --project-purpose "smoke test fixture" \
      --stacks "backend" \
      --plugins "qdrant-session-memory" \
      --ides "claude,cursor,opencode" \
      --governance "solo" ) >"$WORK/setup.log" 2>&1
}

echo ""
echo "Run 1 — fresh setup"
if run_setup; then ok "setup.sh --non-interactive exited 0"; else bad "setup.sh exited non-zero"; sed 's/^/    /' "$WORK/setup.log" | tail -25; fi

assert_file "AGENTS.md"                    "AGENTS.md generated"
assert_file "CLAUDE.md"                     "Claude pointer generated"
assert_file ".cursor/rules/00-agent.md"     "Cursor pointer generated"
assert_file ".opencode/AGENTS.md"           "OpenCode pointer generated"
assert_file ".sumela/RULE_REGISTRY.md"      "RULE_REGISTRY.md generated"
assert_count "<name>qdrant-session-memory</name>" ".sumela/SKILL_REGISTRY.md" 1 "plugin registered once"

# No unrendered placeholders should survive in the generated overlay.
if grep -rqF '{{' "$WORK/AGENTS.md" "$WORK/.opencode/AGENTS.md" 2>/dev/null; then
  bad "unrendered {{placeholder}} left in generated files"
else
  ok "no unrendered placeholders in generated files"
fi

echo ""
echo "Structure + registry validation"
if ( cd "$WORK" && bash scripts/validate-structure.sh --check-placeholders --post-setup ) >"$WORK/validate.log" 2>&1; then
  ok "validate-structure.sh passed (incl. --post-setup: hooks + gitignore + gitattributes landed)"
else
  bad "validate-structure.sh failed"; sed 's/^/    /' "$WORK/validate.log" | tail -20
fi
if command -v python3 >/dev/null 2>&1; then
  if ( cd "$WORK" && python3 scripts/reconcile-registry.py --check ) >"$WORK/reconcile.log" 2>&1; then
    ok "reconcile-registry --check in sync"
  else
    bad "reconcile-registry --check reported drift"; sed 's/^/    /' "$WORK/reconcile.log" | tail -10
  fi
else
  echo "  SKIP  reconcile-registry (python3 unavailable)"
fi

# Regression guard: get_repo_root() must resolve the repo root (not the plugin
# dir) in a vendored adoption layout, else Qdrant ingestion silently no-ops.
if command -v python3 >/dev/null 2>&1; then
  if python3 "$REPO_ROOT/tests/test_get_repo_root.py" >"$WORK/get_repo_root.log" 2>&1; then
    ok "get_repo_root resolves repo root across layouts"
  else
    bad "get_repo_root unit test failed"; sed 's/^/    /' "$WORK/get_repo_root.log" | tail -15
  fi
  # Regression guard: the '## Decisions Made' heading is parsed by session-ingest.py and
  # read by context-handoff's decision triage. If the _SCHEMA template's heading drifts from
  # what the parser accepts, every summary extracts ZERO decisions, silently.
  if python3 "$REPO_ROOT/tests/test_decision_heading_parity.py" >"$WORK/decision_parity.log" 2>&1; then
    ok "decision-heading parity (schema <-> parser <-> context-handoff)"
  else
    bad "decision-heading parity test failed"; sed 's/^/    /' "$WORK/decision_parity.log" | tail -15
  fi
  # Regression guard: a session summary is prose that can quote a DSN inline, lands in a
  # git-tracked file AND a vector index, and had no secret filter at all; and DECISION_HEADERS
  # needs a full-line match, so '## Key decisions' extracted nothing while reporting SUCCESS.
  if python3 "$REPO_ROOT/tests/test_session_ingest_guards.py" >"$WORK/ingest_guards.log" 2>&1; then
    ok "session-ingest guards (secret redaction, near-miss headings, root CORE file)"
  else
    bad "session-ingest guards test failed"; sed 's/^/    /' "$WORK/ingest_guards.log" | tail -20
  fi
  # Extra-ingest-dirs config resolution + path validation (env/conf precedence,
  # reject absolute/escape/glob/symlink, skip-missing, dedupe).
  if python3 "$REPO_ROOT/tests/test_extra_ingest_dirs.py" >"$WORK/extra_ingest.log" 2>&1; then
    ok "extra ingest dirs: config resolution + path validation"
  else
    bad "extra ingest dirs unit test failed"; sed 's/^/    /' "$WORK/extra_ingest.log" | tail -20
  fi
  # Embedding input bounds: an over-long prompt aborts the Ollama model runner, which
  # 500s every concurrent request too — silently losing chunks from the index.
  if python3 "$REPO_ROOT/tests/test_embedding_bounds.py" >"$WORK/embed_bounds.log" 2>&1; then
    ok "embedding bounds: byte-based token cap, num_batch, retry, degenerate vectors"
  else
    bad "embedding bounds unit test failed"; sed 's/^/    /' "$WORK/embed_bounds.log" | tail -20
  fi
  # Delete guard: a failed delete-by-filter used to fall through to the upsert, leaving
  # a shrunk file's stale tail in the index and reporting SUCCESS with exit 0.
  if python3 "$REPO_ROOT/tests/test_ingest_delete_guard.py" >"$WORK/delete_guard.log" 2>&1; then
    ok "ingest delete guard: failed delete skips the upsert (code + wiki twins)"
  else
    bad "ingest delete guard test failed"; sed 's/^/    /' "$WORK/delete_guard.log" | tail -20
  fi
  # Skill structure, measured as Anthropic's guidance measures it: SKILL.md under 500
  # LINES, every sibling named directly from SKILL.md (a file reached through another
  # referenced file may be read only partially), a TOC on long reference files.
  if python3 "$REPO_ROOT/tests/test_skill_structure.py" >"$WORK/skill_structure.log" 2>&1; then
    ok "skill structure: line budget, one-level references, TOC on long references"
  else
    bad "skill structure check failed"; sed 's/^/    /' "$WORK/skill_structure.log" | tail -25
  fi
  # Code-review skill contracts: diff-only lanes, a duplicated (and column-swapped)
  # severity table, a self-scored size gate, and a self-matching artifact key are all
  # invisible to validate-structure.sh and reconcile-registry.py.
  if python3 "$REPO_ROOT/tests/test_code_review_invariants.py" >"$WORK/code_review.log" 2>&1; then
    ok "code-review invariants: scope/evidence, one severity model, mechanical tier"
  else
    bad "code-review invariants test failed"; sed 's/^/    /' "$WORK/code_review.log" | tail -25
  fi
  # Secure-coding content, not shape: three rules in the v0.16.0 body sent the agent to
  # a bypassable control (client-declared MIME type, ../-stripping, JWT with no algorithm
  # allowlist), and the checklist could be ticked with no evidence and no way to say N/A.
  if python3 "$REPO_ROOT/tests/test_secure_coding_standard.py" >"$WORK/secure_coding.log" 2>&1; then
    ok "secure-coding standard: corrected controls, evidence-gated checklist, OWASP coverage"
  else
    bad "secure-coding standard test failed"; sed 's/^/    /' "$WORK/secure_coding.log" | tail -25
  fi
  # Graph viz: forcing graph.html past graphify's node limit re-ran clustering and
  # wrote hundreds of MB on every pull, for a file nothing in the query path reads.
  if python3 "$REPO_ROOT/tests/test_graph_viz_not_forced.py" >"$WORK/graph_viz.log" 2>&1; then
    ok "graph viz: not forced by default, graph.json is the success gate"
  else
    bad "graph viz unit test failed"; sed 's/^/    /' "$WORK/graph_viz.log" | tail -20
  fi
else
  echo "  SKIP  python unit tests (get_repo_root, extra-ingest, embedding bounds, delete guard, skill structure, code review, secure coding, graph viz) — python3 unavailable"
fi

# setup-memory graph gate: a failed `graphify update` over a stale graph.json must not
# report "Code graph built" — and the skipped viz must not be forced or flagged as a to-do.
if bash "$REPO_ROOT/tests/test_setup_memory_graph_gate.sh" >"$WORK/graph_gate.log" 2>&1; then
  ok "setup-memory: graph build gate (exit code AND artifact)"
else
  bad "setup-memory graph gate test failed"; sed 's/^/    /' "$WORK/graph_gate.log" | tail -25
fi

# post-checkout: `git worktree add` hands the hook an all-zero prev HEAD, the same
# signal `git clone` gives — treating it as a clone re-embedded the whole tree.
# README promises the core framework needs only git; render_template called python3
# unguarded on the CORE path, so a python-less machine got a bare "command not found".
# Pins the python-free install AND that both renders stay byte-identical.
if bash "$REPO_ROOT/tests/test_setup_without_python.sh" >"$WORK/nopython.log" 2>&1; then
  ok "setup.sh installs without python3 (renders byte-identical to the python path)"
else
  bad "python-free install test failed"; sed 's/^/    /' "$WORK/nopython.log" | tail -20
fi

if bash "$REPO_ROOT/tests/test_post_checkout_worktree.sh" >"$WORK/worktree_hook.log" 2>&1; then
  ok "post-checkout: clone vs. \`git worktree add\` discrimination"
else
  bad "post-checkout worktree test failed"; sed 's/^/    /' "$WORK/worktree_hook.log" | tail -25
fi

# --- Discovered suites (v0.20.0+) ---------------------------------------------------------
# Every tests/test_* not run explicitly above runs here: a new suite needs no edit to this file
# and cannot be forgotten. Python suites need python3 (run isolated, -I), PowerShell suites pwsh.
LEGACY_SUITES=" test_get_repo_root.py test_decision_heading_parity.py test_session_ingest_guards.py \
test_extra_ingest_dirs.py test_embedding_bounds.py test_ingest_delete_guard.py test_skill_structure.py \
test_code_review_invariants.py test_secure_coding_standard.py test_graph_viz_not_forced.py \
test_setup_memory_graph_gate.sh test_setup_without_python.sh test_post_checkout_worktree.sh "
# suite_excerpt <log>: each failure line before the last 25 lines with the 3 lines after it (the first
# 160 lines of those), then the last 25: a suite can fail long before its end.
suite_excerpt() {
  LC_ALL=C awk '
    { L[NR] = $0 }
    END {
      t = NR - 25; if (t < 0) t = 0
      for (i = 1; i <= t; i++) {
        if (L[i] ~ /^[ \t]*(FAIL|not ok)/) { k = 4; f++ }
        if (k-- > 0) { if (++n <= 160) print "    " substr(L[i], 1, 600); else if (L[i] ~ /^[ \t]*(FAIL|not ok)/) more++ }
      }
      if (more) print "    [" more " more failure lines not shown]"
      if (f) print "    [the last 25 lines]"
      for (i = t + 1; i <= NR; i++) print "    " L[i]
    }' "$1"
}
echo ""; echo "Discovered suites"
for t in "$REPO_ROOT"/tests/test_*; do
  [ -f "$t" ] || continue
  n="$(basename "$t")"
  case "$LEGACY_SUITES" in *" $n "*) continue ;; esac
  case "$n" in
    *.sh)  runner="bash" ;;
    *.py)  command -v python3 >/dev/null 2>&1 || { echo "  SKIP  $n (python3 unavailable)"; continue; }; runner="python3 -I" ;;
    *.ps1) command -v pwsh >/dev/null 2>&1 || { echo "  SKIP  $n (pwsh unavailable)"; continue; }; runner="pwsh -NoProfile -File" ;;
    *) continue ;;
  esac
  if $runner "$t" >"$WORK/$n.log" 2>&1; then ok "$n"; else bad "$n"; suite_excerpt "$WORK/$n.log"; fi
done

echo ""
echo "Run 2 — idempotency (re-run must not duplicate)"
# Wiki pages ACCUMULATE (sprint state, the AD record whose own rule is "never delete a
# decision", the _LOG ledger) and setup.sh is a documented re-runnable flow. It used to
# render them unconditionally, so a second run silently wiped everything written since
# the first. Plant a sentinel in each accumulating page BEFORE the re-run; exit code and
# registry counts cannot catch this, which is why the bug survived until v0.18.0.
for f in active-project-context architecture-decisions _LOG _INDEX _SEARCH_INDEX; do
  if [ -f "$WORK/docs/second-brain/wiki/$f.md" ]; then
    echo "SMOKE-SENTINEL-$f" >> "$WORK/docs/second-brain/wiki/$f.md"
  else
    bad "Run 1 never created wiki/$f.md (cannot test preservation)"
  fi
done
# _SCHEMA.md is the deliberate exception — it MUST be overwritten from the template.
# Sentinel it the other way round: this line has to be GONE after the re-run.
if [ -f "$WORK/docs/second-brain/wiki/_SCHEMA.md" ]; then
  echo "SMOKE-SENTINEL-schema-must-not-survive" >> "$WORK/docs/second-brain/wiki/_SCHEMA.md"
else
  bad "Run 1 never created wiki/_SCHEMA.md (cannot test the refresh exception)"
fi
if run_setup; then ok "second setup.sh run exited 0"; else bad "second setup.sh run exited non-zero"; sed 's/^/    /' "$WORK/setup.log" | tail -25; fi
assert_count "<name>qdrant-session-memory</name>" ".sumela/SKILL_REGISTRY.md" 1 "plugin still registered exactly once after re-run"
for f in active-project-context architecture-decisions _LOG _INDEX _SEARCH_INDEX; do
  if grep -q "SMOKE-SENTINEL-$f" "$WORK/docs/second-brain/wiki/$f.md" 2>/dev/null; then
    ok "re-run preserved wiki/$f.md"
  else
    bad "re-run DESTROYED user content in wiki/$f.md"
  fi
done
if grep -q "SMOKE-SENTINEL-schema-must-not-survive" "$WORK/docs/second-brain/wiki/_SCHEMA.md" 2>/dev/null; then
  bad "_SCHEMA.md was NOT refreshed on re-run (it is framework-derived, not user content)"
else
  ok "re-run still refreshes the derived _SCHEMA.md"
fi

echo ""
echo "Run 3 — team mode + domains (domain-scope generation + parity)"
WORK_TEAM="$(mktemp -d)" && [ -n "$WORK_TEAM" ] && [ -d "$WORK_TEAM" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
stage_copy "$WORK_TEAM"
if ( cd "$WORK_TEAM" && bash scripts/setup.sh --non-interactive \
      --project-name "SmokeTeam" \
      --project-purpose "smoke team fixture" \
      --stacks "backend" \
      --ides "claude" \
      --governance "team" \
      --domains "Card, Payments" ) >"$WORK_TEAM/setup.log" 2>&1; then
  ok "team+domains setup exited 0"
else
  bad "team+domains setup exited non-zero"; sed 's/^/    /' "$WORK_TEAM/setup.log" | tail -25
fi
# Domain rule files are generated, slugified (Card -> card, "Payments" -> payments).
[ -f "$WORK_TEAM/.sumela/rules/domains/card.md" ]     && ok "domain rule card.md generated"     || bad "domain rule card.md missing"
[ -f "$WORK_TEAM/.sumela/rules/domains/payments.md" ] && ok "domain rule payments.md generated" || bad "domain rule payments.md missing"
# Exactly two registered domain rule paths + the scopes section. Count real
# <path> entries (the example comment uses <slug>, which this pattern won't match).
dom_n="$(grep -cE '<path>\.sumela/rules/domains/[^<]+</path>' "$WORK_TEAM/.sumela/RULE_REGISTRY.md" 2>/dev/null || echo 0)"
if [ "$dom_n" = "2" ]; then ok "2 registered domain rule paths (=2)"; else bad "expected 2 domain rule paths, got $dom_n"; fi
if grep -qF '<domain_scopes>' "$WORK_TEAM/.sumela/RULE_REGISTRY.md"; then ok "<domain_scopes> section present"; else bad "<domain_scopes> section missing"; fi
# The {{domain_name}} placeholder must be rendered (no stray braces) in the rule file.
if grep -qF '{{' "$WORK_TEAM/.sumela/rules/domains/card.md" 2>/dev/null; then bad "unrendered placeholder in domain rule file"; else ok "domain rule placeholders rendered"; fi
# Validation + parity must pass on the team project (domain rule <-> registry).
if ( cd "$WORK_TEAM" && bash scripts/validate-structure.sh --check-placeholders --post-setup ) >"$WORK_TEAM/validate.log" 2>&1; then
  ok "team: validate-structure passed (incl. domain parity)"
else
  bad "team: validate-structure failed"; sed 's/^/    /' "$WORK_TEAM/validate.log" | tail -20
fi
if command -v python3 >/dev/null 2>&1; then
  if ( cd "$WORK_TEAM" && python3 scripts/reconcile-registry.py --check ) >"$WORK_TEAM/reconcile.log" 2>&1; then
    ok "team: reconcile --check in sync (domain parity)"
  else
    bad "team: reconcile --check drift"; sed 's/^/    /' "$WORK_TEAM/reconcile.log" | tail -10
  fi
fi

echo ""
echo "-------------------------------------------"
echo "smoke: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
