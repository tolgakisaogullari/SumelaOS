#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# status.sh — SumelaOS health report (read-only).
#
# One command that answers "is my SumelaOS install healthy, and what (if
# anything) needs attention?" It NEVER modifies anything — every finding routes
# to the automated fixer that resolves it (update.sh, setup, or /evolve), so the
# developer runs one diagnosis and then one fixer, no manual editing.
#
# Usage:   bash scripts/status.sh
#          bash scripts/status.sh --decline agents-tier3
# Exit:    0 = all healthy, 1 = one or more items need attention, 2 = usage
#
# --decline is no report and the one call that writes: the user does not want the AGENTS.md lines
# suggested under "Second brain". It adds that name to status-declined in this developer's state
# directory (scripts/lib/sumela-state.sh) and prints the file; no report suggests them again.
#
# "Second brain" is information only: no row of it is an attention, and a wiki that is missing, old
# or broken never fails the report. It never runs lint; it shows the last whole-wiki run that
# lib/wiki-lint.sh recorded (its header: THE LAST RUN), the W25 count included. Its one longer read
# is the wiki tool's own list of tasks in flight (task list --legacy-pending: refs of the last 30
# days, at most 40).
# -----------------------------------------------------------------------------
set -uo pipefail

DECLINE=""
case "$#:${1:-}" in
  0:) ;;
  2:--decline)
    [ "$2" = agents-tier3 ] || { echo "status: --decline takes agents-tier3" >&2; exit 2; }
    DECLINE="$2" ;;
  *) echo "usage: bash scripts/status.sh [--decline agents-tier3]" >&2; exit 2 ;;
esac

# --- Anchor to the nearest .sumela/ (works from any subdir; monorepo-safe) ---
ROOT="$(pwd)"
while [ "$ROOT" != "/" ] && [ ! -d "$ROOT/.sumela" ]; do ROOT="$(dirname "$ROOT")"; done
[ -d "$ROOT/.sumela" ] || { echo "status: no .sumela/ found from $(pwd) upward."; exit 0; }
cd "$ROOT"

SCRIPTS_DIR="$ROOT/scripts"
WIKI_PATH="${WIKI_PATH:-docs/second-brain/wiki}"

state_dir() {  # this developer's state directory, or nothing
  [ -f "$SCRIPTS_DIR/lib/sumela-state.sh" ] || return 1
  # shellcheck source=lib/sumela-state.sh
  ( . "$SCRIPTS_DIR/lib/sumela-state.sh" && sumela_state_dir --root "$ROOT" ) 2>/dev/null
}
declined() {  # <name>: did the user decline this suggestion?
  local d; d="$(state_dir)" && [ -f "$d/status-declined" ] && tr -d '\r' < "$d/status-declined" | grep -qxF -- "$1"
}
if [ -n "$DECLINE" ]; then
  if ! declined "$DECLINE"; then
    [ -f "$SCRIPTS_DIR/lib/sumela-state.sh" ] || { echo "status: scripts/lib/sumela-state.sh is missing; nothing was recorded" >&2; exit 1; }
    printf '%s\n' "$DECLINE" | ( . "$SCRIPTS_DIR/lib/sumela-state.sh" && sumela_state_write --root "$ROOT" --append status-declined ) && declined "$DECLINE" ||
      { echo "status: the decline was not recorded" >&2; exit 1; }
  fi
  echo "status: $DECLINE is declined; no report suggests it again. To undo: delete that line from $(state_dir)/status-declined"
  exit 0
fi

# --- Colors (plain if no tput / non-terminal) ---
if command -v tput >/dev/null 2>&1 && [ -t 1 ]; then
  GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3); CYAN=$(tput setaf 6); BOLD=$(tput bold); RESET=$(tput sgr0)
else
  GREEN="" YELLOW="" CYAN="" BOLD="" RESET=""
fi

ATTENTION=0
ok()        { echo "  ${GREEN}ok${RESET}        $1"; }
info()      { echo "  ${CYAN}info${RESET}      $1"; }
attention() { echo "  ${YELLOW}attention${RESET} $1"; ATTENTION=$((ATTENTION + 1)); }
section()   { echo ""; echo "${BOLD}$1${RESET}"; }

HAVE_PY3=false; command -v python3 >/dev/null 2>&1 && HAVE_PY3=true

echo "${BOLD}SumelaOS status${RESET}  ($ROOT)"

# --- 1. Version + governance ------------------------------------------------
section "Framework"
if [ -f "$ROOT/.sumela/VERSION" ]; then
  ver="$(head -1 "$ROOT/.sumela/VERSION" | tr -d ' \t\r\n')"
  info "version ${ver:-unknown}  (to upgrade: ask your agent to follow the release's scripts/sumela-migrations/README.md)"
else
  attention ".sumela/VERSION missing — restore it from git: git checkout -- .sumela/VERSION"
fi
if [ -f "$ROOT/AGENTS.md" ]; then
  # "governance: team", or the line setup renders from AGENTS.md.template: **Governance mode:** `team`
  gov="$(grep -ioE '^[[:space:]]*(\*\*)?governance( mode)?(:\*\*|\*\*:|:)[[:space:]]*`?(solo|team)' "$ROOT/AGENTS.md" 2>/dev/null | head -1 | grep -ioE '(solo|team)$' | tr 'A-Z' 'a-z')"
  [ -n "$gov" ] && info "governance: $gov  (AGENTS.md §8)" || info "governance mode not declared in AGENTS.md §8"
fi

# --- Upgrade: an unfinished update, pending migration steps ------------------
section "Upgrade"
if [ -f "$SCRIPTS_DIR/lib/sumela-provenance.sh" ]; then
  # shellcheck source=lib/sumela-provenance.sh
  . "$SCRIPTS_DIR/lib/sumela-provenance.sh"
  rec="$ROOT/.sumela/.last-update.json"
  if [ ! -f "$rec" ]; then
    info "no upgrade recorded (.sumela/.last-update.json is written by the updater)"
  else
    rec_err="$(mktemp)"
    partial="$(sumela_record_get partial_upgrade "$rec" 2>"$rec_err")"; rec_rc=$?
    if [ "$rec_rc" -eq 3 ]; then
      info "cannot read .sumela/.last-update.json: $(head -1 "$rec_err") (update.sh treats it as absent)"
    elif [ "$partial" = true ]; then
      attention "partial upgrade: files wait for your decision (.sumela/.last-update.json) — resume: bash <release clone>/scripts/update.sh --source <release clone> --resolve <path> --take <choice>, for each file in .sumela/.upgrade/unresolved.tsv"
    elif [ "$(sumela_record_get pending_rerun "$rec" 2>/dev/null)" = true ]; then
      # update.sh exit 6: it installed a new scripts/update.sh, which must finish the upgrade.
      attention "unfinished upgrade: a new updater was installed and must run once more (.sumela/.last-update.json) — resume: bash <release clone>/scripts/update.sh --source <release clone> (without a terminal it plans; then --apply-plan)"
    else
      ok "no partial upgrade (.sumela/.last-update.json)"
    fi
    rm -f "$rec_err"
  fi
else
  info "scripts/lib/sumela-provenance.sh not present — upgrade record skipped"
fi
if [ -f "$SCRIPTS_DIR/sumela-migrate.sh" ]; then
  # Read-only and offline: "pending_repo=<n> pending_developer=<n>" on stdout.
  mig_err="$(mktemp)"
  mig_out="$(bash "$SCRIPTS_DIR/sumela-migrate.sh" status 2>"$mig_err")"; mig_rc=$?
  mig_n="$(printf '%s\n' "$mig_out" | LC_ALL=C sed -n 's/^pending_repo=\([0-9][0-9]*\) pending_developer=\([0-9][0-9]*\)$/\1 \2/p' | head -1)"
  if [ "$mig_rc" -eq 0 ] && [ -n "$mig_n" ]; then
    mig_repo="${mig_n% *}"; mig_dev="${mig_n#* }"
    if [ $((mig_repo + mig_dev)) -gt 0 ]; then
      info "$((mig_repo + mig_dev)) migration step(s) pending ($mig_repo repo, $mig_dev developer) — see: bash scripts/sumela-migrate.sh plan"
    else
      ok "no pending migration steps"
    fi
    mig_n="$(printf '%s\n' "$mig_out" | LC_ALL=C sed -n 's/^declined_repo=\([0-9][0-9]*\) declined_developer=\([0-9][0-9]*\)$/\1 \2/p' | head -1)"
    if [ -n "$mig_n" ]; then
      info "$((${mig_n% *} + ${mig_n#* })) migration step(s) declined (${mig_n% *} repo, ${mig_n#* } developer); they can still be run — see: bash scripts/sumela-migrate.sh plan"
    fi
  else
    head -3 "$mig_err" | sed 's/^ */  /'
    info "migration steps not read (bash scripts/sumela-migrate.sh status: exit $mig_rc)"
  fi
  rm -f "$mig_err"
else
  info "sumela-migrate.sh not present — migration steps skipped"
fi

# --- 2. Structure -----------------------------------------------------------
section "Structure"
if [ -f "$SCRIPTS_DIR/validate-structure.sh" ]; then
  struct_out="$(bash "$SCRIPTS_DIR/validate-structure.sh" 2>&1)"; struct_rc=$?
  summary="$(printf '%s\n' "$struct_out" | grep -E 'All .* checks passed|check.* failed|FAIL' | tail -1)"
  if [ "$struct_rc" -eq 0 ]; then
    ok "${summary:-structure valid}"
  else
    attention "${summary:-structure invalid} — see: bash scripts/validate-structure.sh  (missing framework files: bash <release clone>/scripts/update.sh --source <release clone> --plan --force, then --apply-plan)"
  fi
else
  info "validate-structure.sh not present — skipped"
fi

# --- 3. Skill registry drift ------------------------------------------------
section "Skill registry"
if [ -f "$SCRIPTS_DIR/reconcile-registry.py" ] && [ "$HAVE_PY3" = true ]; then
  reg_out="$(python3 "$SCRIPTS_DIR/reconcile-registry.py" --check 2>&1)"; reg_rc=$?
  if [ "$reg_rc" -eq 0 ]; then
    ok "SKILL_REGISTRY.md in sync with skills on disk"
  else
    printf '%s\n' "$reg_out" | grep -E 'unregistered|ORPHAN' | sed 's/^ */  /'
    attention "registry out of sync — fix: python3 scripts/reconcile-registry.py  (also run by update.sh)"
  fi
else
  info "reconcile-registry.py / python3 unavailable — skipped"
fi
# Each registry <description> must equal its skill's frontmatter description (the routing surface).
if [ -f "$SCRIPTS_DIR/sumela-registry-parity.sh" ]; then
  par_out="$(bash "$SCRIPTS_DIR/sumela-registry-parity.sh" --check 2>&1)"; par_rc=$?
  if [ "$par_rc" -eq 0 ]; then
    par_n="$(printf '%s\n' "$par_out" | LC_ALL=C sed -n 's/^sumela-registry-parity: \([0-9][0-9]*\) checked.*/\1/p' | head -1)"
    ok "skill descriptions match their frontmatter (${par_n:-0} checked)"
  elif [ "$par_rc" -eq 3 ]; then
    printf '%s\n' "$par_out" | LC_ALL=C grep -E '^(DRIFT|ATTENTION|UNPARSEABLE) ' | sed 's/^/  /'
    par_fix="$(printf '%s\n' "$par_out" | LC_ALL=C grep -cE '^(DRIFT|ATTENTION) ')"
    par_unp="$(printf '%s\n' "$par_out" | LC_ALL=C grep -c '^UNPARSEABLE ')"
    if [ "$par_fix" -gt 0 ]; then
      par_hand=""; [ "$par_unp" -eq 0 ] || par_hand="; $par_unp unparseable: fix those by hand, as each row says"
      attention "$par_fix skill description(s) drifted from their frontmatter — fix: bash scripts/sumela-registry-parity.sh --sync$par_hand"
    else
      attention "$par_unp registry entry(ies) unparseable — fix them by hand, as each row says (--sync never rewrites them)"
    fi
  else
    printf '%s\n' "$par_out" | head -3 | sed 's/^ */  /'
    attention "skill-description parity not checked (exit $par_rc) — see: bash scripts/sumela-registry-parity.sh --check"
  fi
else
  info "sumela-registry-parity.sh not present — description parity skipped"
fi

# --- Shared rules (monorepo / org) ------------------------------------------
section "Shared rules"
if [ -f "$SCRIPTS_DIR/sync-shared-rules.py" ] && [ "$HAVE_PY3" = true ]; then
  shr_out="$(python3 "$SCRIPTS_DIR/sync-shared-rules.py" --check 2>&1)"; shr_rc=$?
  case "$shr_out" in
    *"no .sumela-shared/rules"*) info "no org-shared rules configured (.sumela-shared/rules/ above this install)" ;;
    *)
      if [ "$shr_rc" -eq 0 ]; then
        ok "in sync with .sumela-shared/rules/"
      else
        printf '%s\n' "$shr_out" | grep -E 'out of date|not registered|ORPHAN' | sed 's/^ */  /'
        attention "org-shared rules drifted — fix: python3 scripts/sync-shared-rules.py"
      fi ;;
  esac
else
  info "sync-shared-rules.py / python3 unavailable — skipped"
fi

# --- 4. IDE mirror drift ----------------------------------------------------
section "IDE mirrors"
if [ -f "$ROOT/.sumela/mirrors.conf" ] && [ -f "$SCRIPTS_DIR/sync-mirrors.sh" ]; then
  if bash "$SCRIPTS_DIR/sync-mirrors.sh" --check >/dev/null 2>&1; then
    ok "all configured mirrors match .sumela/sumela-prompt.md"
  else
    attention "a mirror has drifted — fix: bash scripts/sync-mirrors.sh  (also enforced by pre-commit)"
  fi
else
  info "no .sumela/mirrors.conf — no IDE mirrors configured"
fi

# --- 5. Improvement queue ---------------------------------------------------
section "Improvement queue"
QDIR="$ROOT/$WIKI_PATH/_improvement-queue"
if [ -d "$QDIR" ]; then
  # Only open signals: applied, rejected and superseded entries stay in the queue.
  pending="$(grep -l '^status: pending' "$QDIR"/IMP-*.md 2>/dev/null | wc -l | tr -d ' ')"
  if [ "${pending:-0}" -gt 0 ]; then
    attention "$pending pending signal(s) — review with /evolve"
  else
    ok "no pending signals"
  fi
else
  info "no _improvement-queue/ under $WIKI_PATH — second-brain not initialized here"
fi

# --- Second brain (information only; the header says what it reads) ----------
section "Second brain"
WTOOL=".sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
WRUN="bash $WTOOL"
sb_git() { git -C "$ROOT" -c core.fsmonitor=false "$@" 2>/dev/null; }
second_brain() {
  local gd f l n day z v codes rest agents i old new shown
  if [ ! -d "$ROOT/$WIKI_PATH" ]; then info "no wiki at $WIKI_PATH — skipped"; return 0; fi
  if [ ! -f "$ROOT/$WTOOL" ]; then info "the wiki tool ($WTOOL) is not in this install — skipped"; return 0; fi
  if ! sb_git rev-parse --is-inside-work-tree | grep -qx true; then
    info "not a git work tree — lint, bases, developer key and tasks skipped"
  else
    # The last lint of the whole wiki in this worktree: a line that is not exactly lint's counts as none.
    l=""; gd="$(sb_git rev-parse --absolute-git-dir)"; f="$gd/sumela-wiki/lint-last.tsv"
    if [ -n "$gd" ] && [ ! -L "$gd/sumela-wiki" ] && [ -f "$f" ] && [ ! -L "$f" ]; then
      l="$(head -c 1000 "$f" 2>/dev/null | LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") }
        NR == 1 && NF == 6 && $1 == "sumela-lint" && $2 == "1" && $3 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ &&
        $4 ~ /^[0-9]+$/ && length($4) < 10 && $5 ~ /^(-|W[0-9][0-9]=[0-9]+( W[0-9][0-9]=[0-9]+)*)$/ && $6 ~ /^lint: [ -~]+$/ && length($6) <= 120 {
          z = 0; if (match($5, /W25=[0-9]+/)) z = substr($5, RSTART + 4, RLENGTH - 4)
          print ($4 + 0) "|" substr($3, 1, 10) "|" (z + 0) "|" $6 }')"
    fi
    if [ -z "$l" ]; then
      info "lint not run in this checkout yet — run: $WRUN lint --summary"
    else
      n="${l%%|*}"; l="${l#*|}"; day="${l%%|*}"; l="${l#*|}"; z="${l%%|*}"; l="${l#*|}"
      if [ "$n" = 0 ]; then ok "$l (last run $day)"; else info "$l (last run $day) — list them: $WRUN lint"; fi
      [ "$z" = 0 ] || info "tasks still marked active after their branches landed or went (W25) in that run — list them: $WRUN lint"
    fi
    [ -n "$(sb_git config --local --get-all sumela.baseRefs)" ] ||
      info "sumela.baseRefs unset — I can detect it: $WRUN bases --detect"
    v="$(sb_git config --local --get sumela.devKey)"
    if [ -z "$v" ]; then info "sumela.devKey unset, so no task counts as yours — I can propose one: $WRUN team key --detect"
    elif [ "${v#-}" != "$v" ] || [ "${#v}" -gt 40 ] || [ -n "$(printf '%s' "$v" | LC_ALL=C tr -d 'a-z0-9-')" ]; then info "sumela.devKey is not a valid key — propose one: $WRUN team key --detect"; fi
    n="$(bash "$ROOT/$WTOOL" -C "$ROOT" task list --legacy-pending --mine 2>/dev/null </dev/null | LC_ALL=C grep -c '^branch ')"
    [ "${n:-0}" = 0 ] || info "$n branch(es) in flight with ground rules of the old format and no task record — see: $WRUN task list --legacy-pending --mine"
    # A wiki that git ignores is never checked out, so its line ends are nobody's concern.
    if ! sb_git check-ignore -q -- "$WIKI_PATH/_LOG.md" && [ "$(sb_git check-attr eol -- "$WIKI_PATH/_LOG.md" | sed 's/.*: //')" != lf ]; then
      info "no LF rule for the wiki in .gitattributes — add \"$WIKI_PATH/** text=auto eol=lf\" (migration step 0.20.1-02)"
    fi
    if [ "$(sb_git config --type=bool --get sumela.checkoutDigest)" = false ]; then
      # The scope that wins, and what undoes it there; a value from an included file has no such command.
      v="$(sb_git config --show-scope --get sumela.checkoutDigest)"; v="${v%%$'\t'*}"
      case "$v" in local|worktree|global|system) [ -n "$(sb_git config "--$v" --no-includes --get-all sumela.checkoutDigest)" ] || v="$v-include" ;; esac
      case "$v" in
        local|worktree|global) n="on again: git config --$v --unset-all sumela.checkoutDigest" ;;
        system)    n="on again in this clone: git config --local sumela.checkoutDigest true" ;;
        *-include) v="${v%-include}"; n="set in a file it includes; this names the file, remove the line there: git config --show-origin --get sumela.checkoutDigest" ;;
        command)   n="set by GIT_CONFIG_* variables of this environment; unset them there" ;;
        *)         v="unknown"; n="find it: git config --show-origin --get sumela.checkoutDigest" ;;
      esac
      info "sumela.checkoutDigest is off ($v git configuration): no task rules are printed after a branch switch — $n"
    fi
  fi
  # The AGENTS.md lines of 0.19 that send a reader to whole index files. AGENTS.md is the project's
  # own, so no updater edits it. tests/test_status_rows.sh holds the new lines to AGENTS.md.template.
  agents="$ROOT/AGENTS.md"; shown=false
  [ -f "$agents" ] && ! declined agents-tier3 || return 0
  for i in 1 2 3; do
    case "$i" in
      1) old='| `wiki/_INDEX.md` | Human-readable catalog |'
         new='| `wiki/_INDEX.md` | Human-readable catalog, read with `sumela-wiki.sh catalog index` (never whole) |' ;;
      2) old='| `wiki/_SEARCH_INDEX.md` | Agent-optimized keyword search table |'
         new='| `wiki/_SEARCH_INDEX.md` | Agent-optimized keyword table, searched with `sumela-wiki.sh search "<terms>"` (never read whole) |' ;;
      3) old='| 3 | Obsidian wiki (`_SEARCH_INDEX.md` + pages) | Curated knowledge — ADRs, sprint plans, entity definitions | Architectural rationale, sprint state, domain entities |'
         new='| 3 | Curated wiki (`sumela-wiki.sh catalog index` → `sumela-wiki.sh search "<terms>"`, then the matched pages) | Curated knowledge — ADRs, sprint plans, entity definitions | Architectural rationale, sprint state, domain entities |' ;;
    esac
    tr -d '\r' < "$agents" | grep -qxF -- "$old" || continue
    if [ "$shown" = false ]; then
      shown=true
      info "AGENTS.md names whole index files where the wiki tool now answers. If the user agrees, replace each old line with its new one; if not: bash scripts/status.sh --decline agents-tier3"
    fi
    printf '            old: %s\n            new: %s\n' "$old" "$new"
  done
}
second_brain

# --- 6. Git hooks -----------------------------------------------------------
# Recognize ALL three wiring forms setup produces (see scripts/setup.sh), not just
# the root one — otherwise a monorepo subdir/dispatcher install is mis-flagged as
# "not wired" and the suggested fix would actually break it:
#   * root install   → core.hooksPath = .sumela/git-hooks
#   * subdir install → core.hooksPath = <install-rel>/.sumela/git-hooks
#   * multi-install  → core.hooksPath = .sumela-hooks (dispatcher fans out to every
#                      install listed in <git-root>/.sumela-hooks/installs)
# The single correct fixer for every drift case is rerunning setup.
section "Git hooks"
if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  hp="$(git -C "$ROOT" config --get core.hooksPath 2>/dev/null || true)"
  git_root="$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null)"
  # This install's path relative to the git root (via git → robust to symlinked roots).
  inst_rel="$(git -C "$ROOT" rev-parse --show-prefix 2>/dev/null)"; inst_rel="${inst_rel%/}"
  expected="${inst_rel:+$inst_rel/}.sumela/git-hooks"
  reg_entry="${inst_rel:-.}"
  if [ ! -d "$ROOT/.sumela/git-hooks" ]; then
    info "no .sumela/git-hooks present — skipped"
  elif [ "$hp" = "$expected" ]; then
    ok "core.hooksPath = $hp (validation + memory-sync active)"
  elif [ "${hp##*/}" = ".sumela-hooks" ]; then
    # A dispatcher owns hooks — healthy only if THIS install is registered with it.
    if grep -qxF "$reg_entry" "$git_root/.sumela-hooks/installs" 2>/dev/null; then
      ok "core.hooksPath = $hp (multi-install dispatcher; this install registered)"
    else
      attention "dispatcher active but this install isn't registered — fix: bash scripts/setup.sh --hooks-only (or run /onboardSumela)"
    fi
  elif [ -n "$hp" ]; then
    attention "core.hooksPath = '$hp' (not this install) — fix: bash scripts/setup.sh --hooks-only (or run /onboardSumela)"
  else
    attention "hooks not wired — fix: bash scripts/setup.sh --hooks-only (or run /onboardSumela)"
  fi
else
  info "not a git repository — hooks skipped"
fi

# --- 7. Secret scanning -----------------------------------------------------
section "Secret scanning"
if command -v gitleaks >/dev/null 2>&1; then
  ok "gitleaks installed — pre-commit scans staged changes for secrets"
else
  info "no secret scanner — install gitleaks to auto-scan commits (see .sumela/rules/security_protocol.md)"
fi

# --- 8. Memory plugins ------------------------------------------------------
# Bootstrap vendors every plugin directory and the shipped registry lists them all, so neither says
# that a plugin works here. What does is its artifact on this machine, in the main checkout, whose
# caches every worktree uses: for qdrant-session-memory .sumela/_migration/.migrated (written once a
# script reached Qdrant), for graphify-code-graph graphify-out/graph.json.
section "Memory plugins"
plugin_set_up() {  # <plugin>: 0 set up on this machine, 1 not, 2 no signal known
  local d
  for d in "$ROOT" "$MAIN_INSTALL"; do
    case "$1" in
      qdrant-session-memory) [ ! -s "$d/.sumela/_migration/.migrated" ] || return 0 ;;
      graphify-code-graph)   [ ! -s "$d/graphify-out/graph.json" ] || return 0 ;;
      *) return 2 ;;
    esac
  done
  return 1
}
if [ -d "$ROOT/.sumela/memory-plugins" ]; then
  MAIN_INSTALL="$ROOT"
  _c="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  case "$_c" in */.git) MAIN_INSTALL="${_c%/.git}/$(git -C "$ROOT" rev-parse --show-prefix 2>/dev/null)"; MAIN_INSTALL="${MAIN_INSTALL%/}" ;; esac
  up="" down="" other=""
  for p in "$ROOT"/.sumela/memory-plugins/*/; do
    [ -d "$p" ] || continue
    p="${p%/}"; p="${p##*/}"; plugin_set_up "$p"; _r=$?
    p="$(printf '%s' "$p" | LC_ALL=C tr -c 'A-Za-z0-9._-' '?' | LC_ALL=C tr -s '?' | cut -c1-64)"      # printed names only
    case $_r in 0) up="$up $p" ;; 1) down="$down $p" ;; *) other="$other $p" ;; esac
  done
  [ -z "$up" ]    || info "set up on this machine:$up"
  [ -z "$down" ]  || info "files only, not set up on this machine (optional):$down — to set one up: bash scripts/setup-memory.sh --plugins <name>"
  [ -z "$other" ] || info "present:$other"
  [ -n "$up$down$other" ] || info "no memory plugins present (optional)"
else
  info "no memory-plugins directory (optional)"
fi

# Extra documentation ingest dirs (project-configured via EXTRA_INGEST_DIRS /
# .sumela/ingest.conf; default none). The resolver returns only validated, existing,
# repo-contained dirs; rejected/missing entries surface on its stderr.
_resolver="$ROOT/.sumela/memory-plugins/qdrant-session-memory/scripts/resolve-ingest-dirs.py"
if [ -f "$_resolver" ] && command -v python3 >/dev/null 2>&1; then
  _extra_err="$(mktemp)"
  _extra="$( cd "$ROOT" && python3 "$_resolver" 2>"$_extra_err" )"
  if [ -n "$_extra" ]; then
    while IFS= read -r d; do [ -n "$d" ] && ok "extra ingest dir: $d"; done <<< "$_extra"
  else
    info "no extra ingest dirs configured (.sumela/ingest.conf — optional)"
  fi
  while IFS= read -r line; do [ -n "$line" ] && info "${line#\[warn\] }"; done < "$_extra_err"
  rm -f "$_extra_err"
fi

# --- Summary ----------------------------------------------------------------
echo ""
if [ "$ATTENTION" -eq 0 ]; then
  echo "${GREEN}${BOLD}Healthy.${RESET} Nothing needs attention."
  exit 0
else
  echo "${YELLOW}${BOLD}$ATTENTION item(s) need attention${RESET} — each line above lists the one command that fixes it."
  exit 1
fi
