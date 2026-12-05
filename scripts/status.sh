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
# Exit:    0 = all healthy, 1 = one or more items need attention
# -----------------------------------------------------------------------------
set -uo pipefail

# --- Anchor to the nearest .sumela/ (works from any subdir; monorepo-safe) ---
ROOT="$(pwd)"
while [ "$ROOT" != "/" ] && [ ! -d "$ROOT/.sumela" ]; do ROOT="$(dirname "$ROOT")"; done
[ -d "$ROOT/.sumela" ] || { echo "status: no .sumela/ found from $(pwd) upward."; exit 0; }
cd "$ROOT"

SCRIPTS_DIR="$ROOT/scripts"
WIKI_PATH="${WIKI_PATH:-docs/second-brain/wiki}"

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
section "Memory plugins"
if [ -d "$ROOT/.sumela/memory-plugins" ]; then
  found=""
  for p in "$ROOT"/.sumela/memory-plugins/*/; do
    [ -d "$p" ] || continue
    found="$found $(basename "$p")"
  done
  [ -n "$found" ] && info "installed:$found" || info "no memory plugins installed (optional)"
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
