# shellcheck shell=bash
# _lib.sh — shared logic for SumelaOS memory-sync git hooks.
#
# Re-ingests CHANGED session summaries into the developer's LOCAL Qdrant so that
# decisions a teammate committed become semantically searchable right after a
# `git pull`. The markdown summaries in git are the shared source of truth; each
# developer's Qdrant is a derived local cache, and these hooks are the
# cache-invalidation step ("source changed in my worktree -> refresh my cache").
#
# Design contract (all four must hold):
#   * incremental    — only summaries that changed in the pulled/checked-out range
#   * non-blocking    — ingestion runs in the background; never delays git
#   * best-effort     — missing plugin / down Qdrant -> skip silently, exit 0,
#                       never fail a git operation (the data stays in git)
#   * path-scoped     — fires only when files under the summaries dir changed
#
# This file also provides three more best-effort, non-blocking pull-time refreshers
# of LOCAL derived caches (so a teammate's pulled work becomes searchable/queryable
# on your machine) — none of which touch the tracked tree:
#   * sumela_graph_sync — graphify code graph (gitignored graph dir)
#   * sumela_wiki_sync  — Qdrant `wiki_pages` (re-ingest changed pages; prune removed)
#   * sumela_code_sync  — Qdrant `code_chunks` (prune removed always; re-embed the
#                         CHANGED files incrementally every pull; first build is full)
# All four prune orphans for files deleted upstream EXCEPT chat_history, where a
# removed summary is intentionally retained (deleting a file does not retract a
# past decision from memory).
#
# Two functions show what the wiki tool reports about task records, in the terminal or the
# agent's tool result that ran git. They change nothing and run in the foreground, for at most
# $_sumela_tool_secs seconds (their section at the end of this file says how):
#   * sumela_task_block       — after a branch switch: the branch's task and its rules in force
#   * sumela_record_integrity — after a merge: what the merges it brought in lost of a record
#
# Opt out / tune per developer. This list names every SUMELA_* variable a hook in this
# directory reads, including the three `pre-commit:` lines (that hook, or
# scripts/validate-structure.sh for it, reads them; it does not source this file). The one
# central table, with defaults and the setup, plugin and tool variables too, is the
# Configuration section of .sumela/git-hooks/README.md. In the SumelaOS source repository (its tests/ directory
# is not installed into projects), tests/test_env_tables.sh fails when a variable the
# code reads is missing from either list. Every switch below except SUMELA_GRAPHIFY_VIZ
# is on for ANY non-empty value, 0 and false included: unset it to turn it off.
#   export SUMELA_DISABLE_MEMORY_SYNC=1   # session summaries -> chat_history (default on)
#   export SUMELA_DISABLE_GRAPH_SYNC=1    # graphify code graph              (default on)
#   export SUMELA_DISABLE_WIKI_SYNC=1     # Qdrant wiki_pages                (default on)
#   export SUMELA_DISABLE_CODE_SYNC=1     # Qdrant code_chunks: off entirely (no prune/embed)
#   export SUMELA_PULL_CODE_REINGEST=1    # Qdrant code_chunks: force a FULL tree re-embed
#   export SUMELA_DISABLE_COLLECTION_MIGRATE=1  # skip the one-time per-project Qdrant collection migration
#   export SUMELA_DISABLE_UPDATE_CHECK=1  # don't probe upstream for a newer SumelaOS release
#   export SUMELA_UPDATE_CHECK_INTERVAL=86400   # seconds between upstream probes (default: once a day)
#   export SUMELA_WORKTREE_SYNC=1       # sync on `git worktree add` too (default: skip — see post-checkout)
#   export SUMELA_GRAPHIFY_VIZ=1        # force graphify's graph.html above its ~5000-node viz limit
#                                       # (default: skip — a 2nd clustering pass + a huge unread HTML)
#   export SUMELA_DISABLE_PRECOMMIT=1     # pre-commit: skip the whole hook (structure, mirrors AND
#                                         # the secret scan) — a control weakening: ask first
#   export SUMELA_DISABLE_SECRET_SCAN=1   # pre-commit: skip only the gitleaks scan — a control
#                                         # weakening: ask first (.sumela/rules/security_protocol.md)
#   export SUMELA_DISABLE_BUDGET_WARN=1   # pre-commit: no wiki size and format warnings (lint W01-W05,
#                                         # W15, W21/W22 sizes); the record checks always warn
# Override paths/endpoints: SUMELA_SUMMARIES_DIR, WIKI_PATH, QDRANT_HOST, QDRANT_PORT

# Git's well-known empty-tree object (lets us diff a fresh clone's HEAD against
# "nothing", so every existing summary counts as added on first checkout).
SUMELA_EMPTY_TREE="4b825dc642cb6eb9a060e54bf8d69288fbee4904"

# Is this a LINKED worktree (created by `git worktree add`) rather than the main
# checkout? `git worktree add` hands post-checkout an ALL-ZERO "previous HEAD" —
# byte-for-byte the same signal `git clone` gives — yet the two need opposite
# handling, so the hook has to tell them apart by something other than $1.
#
# --git-dir and --git-common-dir differ ONLY in a linked worktree. Both must be
# normalized to physical paths first, because git returns them in MIXED forms and a
# raw string compare is wrong. Measured here (git 2.50.1):
#
#   main checkout, cwd = repo root:  --git-dir .git                --git-common-dir .git
#   main checkout, cwd = scripts/:   --git-dir /abs/repo/.git      --git-common-dir ../.git
#   linked worktree:                 --git-dir /abs/repo/.git/worktrees/NAME
#                                    --git-common-dir /abs/repo/.git
#
# The second row is the trap: an un-normalized compare reads the MAIN checkout as
# "linked" whenever the hook runs from a subdirectory, which would disable every
# sync for everyone. Any failure (git too old for --git-common-dir, unreadable path)
# returns 1 = "not linked", so the fallback is always the pre-existing behaviour.
_sumela_is_linked_worktree() {
  local gitdir commondir
  gitdir="$(git rev-parse --git-dir 2>/dev/null)"               || return 1
  commondir="$(git rev-parse --git-common-dir 2>/dev/null)"     || return 1
  [ -n "$gitdir" ] && [ -n "$commondir" ]                       || return 1
  gitdir="$(cd "$gitdir" 2>/dev/null && pwd -P)"                || return 1
  commondir="$(cd "$commondir" 2>/dev/null && pwd -P)"          || return 1
  [ "$gitdir" != "$commondir" ]
}

# The SumelaOS install may live in a monorepo SUBDIR, not at the git root. Resolve
# the install root ONCE from this file's own location (it lives at
# <install>/.sumela/git-hooks/_lib.sh), independent of cwd or the git root — so a
# subpackage install syncs its OWN summaries, not paths under the repo root.
if [ -z "${SUMELA_INSTALL_ROOT:-}" ]; then
  _sumela_lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
  SUMELA_INSTALL_ROOT="$(cd "$_sumela_lib_dir/../.." 2>/dev/null && pwd)"
fi

# Best-effort: read a single frontmatter scalar (first match) from a summary file.
# Only scans the leading `---`…`---` block so body text can't shadow a key.
# awk (not sed) for portability — BSD/macOS sed mishandles a one-line `{ s///p }`.
_sumela_fm() {  # $1 = file, $2 = key  → prints the value (may be empty)
  [ -f "$1" ] || return 0
  awk -v key="$2" '
    NR==1 && $0 !~ /^---[[:space:]]*$/ { exit }     # no frontmatter block
    NR>1  && $0 ~  /^---[[:space:]]*$/ { exit }     # end of frontmatter
    $0 ~ "^[[:space:]]*" key "[[:space:]]*:" {
      sub("^[[:space:]]*" key "[[:space:]]*:[[:space:]]*", ""); print; exit
    }
  ' "$1" 2>/dev/null
}

# Build one human-readable "who / when / what" line for a changed summary, so the
# pull log tells the user WHOSE work and WHICH tasks just became searchable.
#   who   = git author of the commit that brought this change in (from..to)
#   when  = frontmatter session_date, else the commit's short date
#   what  = filename (session id) + frontmatter session_topics
_sumela_summary_desc() {  # $1=repo $2=from $3=to $4=relpath
  local repo="$1" from="$2" to="$3" f="$4" full="$1/$4"
  local id who when topics
  id="$(basename "$f" .md)"
  who="$(git -C "$repo" log -1 --format='%an' "$from..$to" -- "$f" 2>/dev/null)"
  when="$(_sumela_fm "$full" session_date)"
  [ -z "$when" ] && when="$(git -C "$repo" log -1 --format='%ad' --date=short "$from..$to" -- "$f" 2>/dev/null)"
  topics="$(_sumela_fm "$full" session_topics | tr -d "[]\"'" )"
  local line="  • ${who:-unknown}"
  [ -n "$when" ]   && line="$line  ${when}"
  line="$line  ${id}"
  [ -n "$topics" ] && line="$line  [${topics}]"
  printf '%s\n' "$line"
}

sumela_memory_sync() {
  # $1 = "from" ref, $2 = "to" ref. Ingests summaries changed in from..to.
  local from="$1" to="$2"

  [ -n "${SUMELA_DISABLE_MEMORY_SYNC:-}" ] && return 0

  local repo
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$repo" ] || return 0

  # Install dir (absolute) and its path within the repo (empty when at the root).
  # Derive install_rel via git, NOT a prefix-strip of pwd vs the resolved root — those
  # differ under a symlinked root (e.g. /tmp -> /private/tmp, /var -> /private/var) and
  # would silently degrade the diff pathspec to root-relative, skipping a subdir's summaries.
  local install="${SUMELA_INSTALL_ROOT:-$repo}"
  local install_rel
  install_rel="$(git -C "$install" rev-parse --show-prefix 2>/dev/null)"
  install_rel="${install_rel%/}"

  # Qdrant plugin not installed in this project -> nothing to sync.
  local ingest="$install/.sumela/memory-plugins/qdrant-session-memory/scripts/session-ingest.py"
  [ -f "$ingest" ] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  local summaries_dir="${SUMELA_SUMMARIES_DIR:-${WIKI_PATH:-docs/second-brain/wiki}/session-summaries}"
  [ -d "$install/$summaries_dir" ] || return 0

  # The diff runs at the git root, so the pathspec must be root-relative: prefix the
  # install's in-repo path when SumelaOS lives in a subdir.
  local pathspec="${install_rel:+$install_rel/}$summaries_dir"

  # Which summaries were Added/Modified in this range? (Deletes are ignored —
  # removing a summary file does not retract a past decision from memory.)
  # core.quotePath=false: keep non-ASCII paths raw (accented / Unicode filenames)
  # instead of git's default octal-escaped, double-quoted form — otherwise the
  # file-existence guard below would silently skip them. (Newline-in-filename
  # is still unsupported — unrealistic for committed summary slugs.)
  # --no-renames, on EVERY name-only diff in this file: git detects renames by default
  # (diff.renames), and a moved file is then one R entry, which neither
  # --diff-filter=AM nor =D selects. A moved summary was never ingested at its new path,
  # and a moved wiki page or code file kept its OLD path's points forever. Without
  # rename detection a move is D (old path) + A (new path): prune the old, ingest the new.
  local changed
  changed="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=AM "$from" "$to" -- "$pathspec" 2>/dev/null)" || return 0
  [ -n "$changed" ] || return 0

  # Prereq gate: Qdrant must be reachable. If not, skip silently — the summaries
  # are safely in git and the next pull (or a manual re-ingest) will catch up.
  local qhost="${QDRANT_HOST:-localhost}" qport="${QDRANT_PORT:-6333}"
  if ! command -v curl >/dev/null 2>&1 || \
     ! curl -fsS --max-time 2 "http://${qhost}:${qport}/readyz" >/dev/null 2>&1; then
    echo "sumela: memory sync skipped (Qdrant not reachable at ${qhost}:${qport})"
    return 0
  fi

  local count
  count="$(printf '%s\n' "$changed" | grep -c .)"
  local log="$install/.sumela/.memory-sync.log"
  # Keep the per-developer log bounded (truncate past ~512 KB).
  [ -f "$log" ] && [ "$(wc -c <"$log" 2>/dev/null || echo 0)" -gt 524288 ] && : >"$log"

  # Describe WHO and WHICH tasks each arriving summary belongs to (best-effort,
  # cheap for a normal pull). Built once; reused for the inline heads-up and the log.
  local details
  details="$(printf '%s\n' "$changed" | while IFS= read -r f; do
    [ -n "$f" ] || continue
    _sumela_summary_desc "$repo" "$from" "$to" "$f"
  done)"

  # Inline heads-up: header + up to 10 descriptors; the rest (and the ingest
  # results) go to the background log so git is never delayed.
  echo "sumela: ${count} session summary file(s) arrived in this pull — ingesting into local Qdrant in background:"
  printf '%s\n' "$details" | head -10
  [ "$count" -gt 10 ] && echo "  … and $((count - 10)) more — full list + ingest results: .sumela/.memory-sync.log"
  [ "$count" -le 10 ] && echo "  (ingest results: .sumela/.memory-sync.log)"

  # Background subshell so the git operation returns immediately. stdin/stdout/
  # stderr are detached (to a log) so git does not wait on the descriptors.
  (
    cd "$repo" || exit 0
    echo "===== memory-sync: ${count} file(s) @ $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="
    echo "Source (who / when / task):"
    printf '%s\n' "$details"
    echo "-----"
    printf '%s\n' "$changed" | while IFS= read -r f; do
      [ -n "$f" ] || continue
      if [ ! -f "$repo/$f" ]; then
        echo "WARN: changed summary not found on disk, skipping: $f"
        continue
      fi
      echo ">>> ingesting: $f"
      # Attribution fallback: if the summary's frontmatter has no `developer`/`session_date`,
      # stamp the commit's git author + date (the work this summary records arrived in this
      # range). Frontmatter, when present, always wins inside session-ingest.py.
      fa="$(git -C "$repo" log -1 --format='%an' "$from..$to" -- "$f" 2>/dev/null)" || fa=""
      fd="$(git -C "$repo" log -1 --format='%ad' --date=short "$from..$to" -- "$f" 2>/dev/null)" || fd=""
      ingest_args=("$repo/$f")
      [ -n "$fa" ] && ingest_args+=(--fallback-developer "$fa")
      [ -n "$fd" ] && ingest_args+=(--fallback-date "$fd")
      python3 "$ingest" "${ingest_args[@]}" || echo "WARN: ingest failed for $f"
    done
    echo "===== memory-sync: done ====="
  ) >>"$log" 2>&1 </dev/null &

  return 0
}

# Refresh the LOCAL code graph (graphify) after a pull/checkout, so dependency &
# impact queries reflect the code that just arrived (teammates' work AND your own
# merged branch). Design contract (mirrors sumela_memory_sync):
#   * incremental  — only when actual CODE changed in the range (a doc/agent-only
#                    pull is skipped; the graph is unaffected by docs/ or .sumela/)
#   * non-blocking — graphify runs in the background; never delays git
#   * best-effort  — no plugin / no `graphify` CLI / no python3 -> skip silently, exit 0
#   * clean tree   — runs `auto-update-memory.py --graph-only`, which writes ONLY the
#                    gitignored graph dir (NO wiki sync, NO _LOG append), so a pull
#                    NEVER dirties the working tree
sumela_graph_sync() {
  # $1 = "from" ref, $2 = "to" ref.
  local from="$1" to="$2"

  [ -n "${SUMELA_DISABLE_GRAPH_SYNC:-}" ] && return 0

  local repo
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$repo" ] || return 0

  # Resolve the install (may be a monorepo subdir) the same way memory-sync does.
  local install="${SUMELA_INSTALL_ROOT:-$repo}"

  # Self-gate: graphify plugin + CLI + python3 + the updater must all be present.
  [ -d "$install/.sumela/memory-plugins/graphify-code-graph" ] || return 0
  command -v graphify >/dev/null 2>&1 || return 0
  command -v python3  >/dev/null 2>&1 || return 0
  local updater="$install/scripts/auto-update-memory.py"
  [ -f "$updater" ] || return 0

  # Install path within the repo (root-relative; "" at the repo root), for scoping.
  local install_rel
  install_rel="$(git -C "$install" rev-parse --show-prefix 2>/dev/null)"
  install_rel="${install_rel%/}"
  local scope="${install_rel:+$install_rel/}"

  # Did real CODE change in this range? Limit to this install's subtree and exclude
  # the agent/wiki layer (docs/, .sumela/) via git pathspec. If nothing else changed,
  # the graph is unchanged — skip the rebuild. (--no-renames as on every diff here; see
  # sumela_memory_sync.)
  local changed_code
  changed_code="$(git -C "$repo" diff --no-renames --name-only "$from" "$to" -- \
      "${install_rel:-.}" ":(exclude)${scope}docs" ":(exclude)${scope}.sumela" 2>/dev/null | head -1)"
  [ -n "$changed_code" ] || return 0

  local log="$install/.sumela/.graph-sync.log"
  [ -f "$log" ] && [ "$(wc -c <"$log" 2>/dev/null || echo 0)" -gt 524288 ] && : >"$log"
  echo "sumela: code changed in this pull — refreshing local code graph (graphify) in background (log: .sumela/.graph-sync.log)"

  # Background + detached so git returns immediately (graphify can be slow on a big repo).
  (
    cd "$install" || exit 0
    echo "===== graph-sync @ $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="
    python3 "$updater" --project-root "$install" --graph-only || echo "WARN: graph refresh failed"
    echo "===== graph-sync: done ====="
  ) >>"$log" 2>&1 </dev/null &

  return 0
}

# Is the local Qdrant reachable? (cheap pre-check so we don't background an ingest
# that would just fail). Returns 0 if readyz responds within 2s, else 1.
_sumela_qdrant_up() {
  local qhost="${QDRANT_HOST:-localhost}" qport="${QDRANT_PORT:-6333}"
  command -v curl >/dev/null 2>&1 || return 1
  curl -fsS --max-time 2 "http://${qhost}:${qport}/readyz" >/dev/null 2>&1
}

# One-time migration of pre-namespacing Qdrant collections to this project's
# per-project namespaced names. Teammates get framework updates via a plain `git
# pull` (NOT scripts/update.sh, which pulls upstream SumelaOS), so the pull hook is
# the ONLY automatic surface that can migrate their LOCAL Qdrant — without this they
# would silently rebuild (re-embed) instead of adopting their existing collections.
# Same contract as the sync helpers: best-effort, never fails git, writes ONLY to the
# gitignored .sumela/_migration/. MUST run synchronously BEFORE the sync helpers in
# the hook so an ingest can't pre-create the namespaced collection and pre-empt the
# zero-copy adopt. Steady-state cost is a single marker stat (no python spawn):
#   * marker present + matches (instance,slug) -> instant no-op
#   * Qdrant down                              -> skip (retry next pull), no python
# Opt out: SUMELA_DISABLE_COLLECTION_MIGRATE=1.
#
# RETURN CONTRACT: 0 = safe to run the Qdrant sync helpers; 1 = migration DEFERRED for
# this pull (another migrate holds the lock, or a base is unresolved). The caller MUST
# skip the Qdrant syncs (memory/wiki/code) when this returns 1 — otherwise an ingest
# would create the namespaced collection empty and pre-empt the pending adopt. (Not-
# applicable cases — disabled / no plugin / Qdrant down / already-migrated — return 0;
# the syncs self-guard on Qdrant reachability anyway.)
sumela_collections_migrate() {
  [ -n "${SUMELA_DISABLE_COLLECTION_MIGRATE:-}" ] && return 0

  local repo; repo="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$repo" ] || return 0
  local install="${SUMELA_INSTALL_ROOT:-$repo}"

  local mig="$install/.sumela/memory-plugins/qdrant-session-memory/scripts/migrate-collections.py"
  [ -f "$mig" ] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  # Cheap sentinel gate (local file reads only) — skip before any Qdrant probe or
  # python spawn once migration is done for this (instance, slug).
  local qhost="${QDRANT_HOST:-localhost}" qport="${QDRANT_PORT:-6333}"
  # Normalize the port to base-10 so it matches python's int(QDRANT_PORT) in the marker
  # (e.g. "06333" -> 6333). 10# forces decimal (bash would read a leading-zero value as
  # octal). Non-numeric ports are left as-is (python would have failed to write a marker).
  case "$qport" in (""|*[!0-9]*) : ;; (*) qport=$((10#$qport)) ;; esac
  local prefix_file="$install/.sumela/_migration/collection-prefix"
  local marker="$install/.sumela/_migration/.migrated"
  local slug=""
  [ -f "$prefix_file" ] && slug="$(tr -d '[:space:]' < "$prefix_file" 2>/dev/null)"
  if [ -n "$slug" ] && [ -f "$marker" ]; then
    local expected; expected="$(printf '%s:%s\t%s' "$qhost" "$qport" "$slug")"
    grep -qxF "$expected" "$marker" 2>/dev/null && return 0
  fi

  # Not yet migrated for this (instance, slug): only do real work when Qdrant is up.
  _sumela_qdrant_up || return 0

  local log="$install/.sumela/.memory-sync.log"
  [ -f "$log" ] && [ "$(wc -c <"$log" 2>/dev/null || echo 0)" -gt 524288 ] && : >"$log"
  echo "sumela: migrating local Qdrant memory collections to per-project namespacing (one-time; log: .sumela/.memory-sync.log)"
  # Synchronous (NOT backgrounded): must finish before the sync helpers run. It is
  # fast (samples + alias/create) and only does real work once; subsequent pulls hit
  # the marker gate above. Capture the exit code: 75 (EX_DEFERRED) means another migrate
  # is in progress or a base is unresolved -> tell the caller to skip the syncs.
  local rc=0
  { echo "===== collections-migrate @ $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="; } >>"$log" 2>&1
  ( cd "$install" && python3 "$mig" ) >>"$log" 2>&1 </dev/null; rc=$?
  { echo "===== collections-migrate: done (rc=$rc) ====="; } >>"$log" 2>&1
  if [ "$rc" -eq 76 ]; then
    # qdrant-client too old/missing in this developer's venv (git pull can't fix the
    # venv). Surface a VISIBLE, actionable one-liner on the pull's stdout — without it
    # the only trace is the log nobody reads, and retrieval silently returns empty.
    # No marker was written, so the next pull AFTER upgrading migrates automatically.
    echo "sumela: ⚠ memory NOT migrated — qdrant-client is too old/missing for this project's scripts (need >=1.12)."
    echo "        Fix once: bash scripts/setup-memory.sh   (auto-migrates on your next pull after that; details: .sumela/.memory-sync.log)"
    return 1   # skip this pull's Qdrant syncs (they'd fail / pre-empt the pending migration)
  fi
  [ "$rc" -eq 75 ] && return 1   # DEFERRED (lock held / partial) -> caller skips Qdrant syncs this pull
  return 0
}

# Delete Qdrant points for files that were DELETED upstream (orphan cleanup). The
# ingest scripts only re-upsert files they still see on disk, so a removed file's
# embedding lingers and keeps surfacing in search — this drops it by payload key.
# Call from inside the background subshell (it shells out to python3 per file).
#   $1=install  $2=collection  $3=key field  $4=mode (path|basename-md)  $5=newline list
_sumela_delete_orphans() {
  local install="$1" collection="$2" keyfield="$3" mode="$4" list="$5"
  local del="$install/.sumela/memory-plugins/qdrant-session-memory/scripts/delete-from-qdrant.py"
  [ -f "$del" ] || return 0
  printf '%s\n' "$list" | while IFS= read -r f; do
    [ -n "$f" ] || continue
    local val="$f"
    [ "$mode" = "basename-md" ] && { val="$(basename "$f")"; val="${val%.md}"; }
    python3 "$del" --collection "$collection" --key "$keyfield" --value "$val" \
      || echo "WARN: orphan delete failed for $f"
  done
}

# Echo the project-configured EXTRA ingest dirs (repo-relative, one per line; empty
# if none). Single source of truth: the Python resolver does ALL config resolution
# and path validation, so the hook/setup/status never re-implement it (and so the
# three callers can never drift from each other). Best-effort: silent + empty if the
# resolver or python3 is absent.
_sumela_extra_ingest_dirs() {  # $1 = install root
  local install="$1"
  local resolver="$install/.sumela/memory-plugins/qdrant-session-memory/scripts/resolve-ingest-dirs.py"
  [ -f "$resolver" ] || return 0
  command -v python3 >/dev/null 2>&1 || return 0
  ( cd "$install" && python3 "$resolver" 2>/dev/null )
}

# Refresh the Qdrant `wiki_pages` collection after a pull, so semantic search over
# curated wiki pages (and any project-configured extra doc dirs) reflects teammates'
# just-pulled updates. The tracked markdown is already current (git), but its LOCAL
# embedding is not — this re-ingests it. Same contract: incremental (only when a
# tracked doc changed — wiki session-summaries, underscore-special/derived files and
# the wiki root's _tasks/, _team/ and archive/tasks/ are excluded), non-blocking, best-effort, and it
# writes ONLY to Qdrant (a local cache), never the tracked tree.
sumela_wiki_sync() {  # $1 = "from" ref, $2 = "to" ref
  local from="$1" to="$2"
  [ -n "${SUMELA_DISABLE_WIKI_SYNC:-}" ] && return 0

  local repo; repo="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$repo" ] || return 0
  local install="${SUMELA_INSTALL_ROOT:-$repo}"
  local ingest="$install/.sumela/memory-plugins/qdrant-session-memory/scripts/ingest-wiki-to-qdrant.py"
  [ -f "$ingest" ] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  local install_rel; install_rel="$(git -C "$install" rev-parse --show-prefix 2>/dev/null)"; install_rel="${install_rel%/}"
  local scope="${install_rel:+$install_rel/}"
  local wikidir="${WIKI_PATH:-docs/second-brain/wiki}"
  # Normalise the spelling the way git prints paths (no leading ./, no //), or the
  # _tasks/, _team/ and archive/tasks/ prefix test below never matches. git reads the pathspec either way.
  while :; do
    case "$wikidir" in
      ./*)  wikidir="${wikidir#./}" ;;
      *//*) wikidir="${wikidir%%//*}/${wikidir#*//}" ;;
      *)    break ;;
    esac
  done

  # Which CURATED wiki pages changed / were removed? Drop session-summaries
  # (-> chat_history, handled by memory-sync) and the underscore-special/derived
  # files (_LOG/_INDEX/_SEARCH_INDEX/_SCHEMA) the ingest script itself excludes —
  # so e.g. a union-merged _LOG.md alone never triggers a pointless re-ingest.
  # (The wiki root's _tasks/, _team/ and archive/tasks/ are dropped from the union below.)
  # --no-renames (see sumela_memory_sync): a moved page is D old + A new, so the old
  # path's points are pruned and the new path is ingested.
  local wiki_chg wiki_del
  wiki_chg="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=AM "$from" "$to" -- "${scope}${wikidir}" 2>/dev/null \
    | grep -vE '/session-summaries/' | grep -vE '/_[^/]*\.md$' | grep -E '\.md$')"
  wiki_del="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=D "$from" "$to" -- "${scope}${wikidir}" 2>/dev/null \
    | grep -vE '/session-summaries/' | grep -vE '/_[^/]*\.md$' | grep -E '\.md$')"

  # Project-configured EXTRA doc dirs (default none). These are NOT wiki, so the
  # wiki-special filters above do NOT apply — every .md counts, except the wiki
  # root's _tasks/, _team/ and archive/tasks/ (see the union below). Pathspecs go AFTER the `--`,
  # so a dir name can never be read as a git option.
  local extra_chg="" extra_del=""
  local extra_dirs; extra_dirs="$(_sumela_extra_ingest_dirs "$install")"
  if [ -n "$extra_dirs" ]; then
    local -a eps=()
    while IFS= read -r d; do [ -n "$d" ] && eps+=( "${scope}${d}" ); done <<< "$extra_dirs"
    if [ "${#eps[@]}" -gt 0 ]; then
      extra_chg="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=AM "$from" "$to" -- "${eps[@]}" 2>/dev/null | grep -E '\.md$')"
      extra_del="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=D "$from" "$to" -- "${eps[@]}" 2>/dev/null | grep -E '\.md$')"
    fi
  fi

  # Union (sort -u also dedupes a file reachable from both wiki and an extra dir).
  # Then drop the task records and focus files in the wiki root's _tasks/ and _team/
  # and the archived entries of task records in its archive/tasks/ (v0.20.1+), which the
  # ingest never indexes, whichever diff reported them: an extra dir that contains the
  # wiki would bring them back otherwise. Anchored at the wiki root, so a project's own
  # runbooks/_team/ page, or another page under archive/, still counts. A literal prefix test,
  # not a regex: an install directory or WIKI_PATH holding regex characters (c++, (v2),
  # a|b; BSD grep -E rejects the first) cannot break or widen it. git prints
  # repo-root-relative paths, hence the ${scope}.
  local changed deleted wiki_root="${scope}${wikidir%/}/"
  changed="$(printf '%s\n%s\n' "$wiki_chg" "$extra_chg" | grep -E '\.md$' | LC_ALL=C sort -u \
    | LC_ALL=C awk -v w="$wiki_root" 'index($0, w "_tasks/") != 1 && index($0, w "_team/") != 1 && index($0, w "archive/tasks/") != 1')"
  deleted="$(printf '%s\n%s\n' "$wiki_del" "$extra_del" | grep -E '\.md$' | LC_ALL=C sort -u \
    | LC_ALL=C awk -v w="$wiki_root" 'index($0, w "_tasks/") != 1 && index($0, w "_team/") != 1 && index($0, w "archive/tasks/") != 1')"
  [ -n "$changed$deleted" ] || return 0

  _sumela_qdrant_up || { echo "sumela: wiki_pages sync skipped (Qdrant not reachable)"; return 0; }

  local log="$install/.sumela/.memory-sync.log"
  local n_chg n_del
  n_chg="$(printf '%s\n' "$changed" | grep -c .)"; n_del="$(printf '%s\n' "$deleted" | grep -c .)"
  echo "sumela: wiki changed in this pull (${n_chg} updated, ${n_del} removed) — syncing Qdrant wiki_pages in background (log: .sumela/.memory-sync.log)"
  (
    cd "$install" || exit 0
    echo "===== wiki-sync @ $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="
    # Removed pages: drop their orphaned embeddings (page_path = repo-relative path).
    [ -n "$deleted" ] && { echo "Pruning removed pages:"; _sumela_delete_orphans "$install" wiki_pages page_path path "$deleted"; }
    # Added/modified pages: re-ingest (whole-wiki walk; idempotent per-page upsert).
    # Exit 2 is NOT a failure: the ingest ran and named the pages it left stale. Calling
    # that "failed" sends the reader looking for a broken backend that is in fact healthy.
    if [ -n "$changed" ]; then
      echo ">>> re-ingesting wiki pages"
      python3 "$ingest"; _rc=$?
      case "$_rc" in
        0) ;;
        2) echo "NOTE: some wiki pages were left STALE (see the report above) — re-run: python3 $ingest" ;;
        *) echo "WARN: wiki ingest failed (rc=$_rc)" ;;
      esac
    fi
    echo "===== wiki-sync: done ====="
  ) >>"$log" 2>&1 </dev/null &
  return 0
}

# Maintain the Qdrant `code_chunks` collection after a pull, so semantic code
# search reflects teammates' just-pulled changes. Two parts, both cheap and both in
# the background — same contract as the wiki sync (non-blocking, best-effort, writes
# ONLY to the local Qdrant cache, never the tracked tree):
#   * PRUNE   — drop orphaned points for code files removed in this pull.
#   * RE-EMBED — re-embed just the CHANGED files (added/modified) every pull. The
#     ingest script self-creates the collection and, on a first-ever/empty index,
#     promotes the run to a FULL tree build so the whole corpus gets indexed once.
#   SUMELA_PULL_CODE_REINGEST=1 forces a FULL tree re-embed instead of incremental.
#   Disable everything (no prune, no embed): SUMELA_DISABLE_CODE_SYNC=1
sumela_code_sync() {  # $1 = "from" ref, $2 = "to" ref
  local from="$1" to="$2"
  [ -n "${SUMELA_DISABLE_CODE_SYNC:-}" ] && return 0

  local repo; repo="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$repo" ] || return 0
  local install="${SUMELA_INSTALL_ROOT:-$repo}"
  local ingest="$install/.sumela/memory-plugins/qdrant-session-memory/scripts/ingest-code-to-qdrant.py"
  [ -f "$ingest" ] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  local install_rel; install_rel="$(git -C "$install" rev-parse --show-prefix 2>/dev/null)"; install_rel="${install_rel%/}"
  local scope="${install_rel:+$install_rel/}"

  # Code added/modified vs removed in this range (exclude docs/ + .sumela/).
  # --no-renames (see sumela_memory_sync): a moved file is D old + A new, so the old
  # path's chunks are pruned instead of answering searches with a path that is gone.
  local changed deleted
  changed="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=AM "$from" "$to" -- \
      "${install_rel:-.}" ":(exclude)${scope}docs" ":(exclude)${scope}.sumela" 2>/dev/null)"
  deleted="$(git -C "$repo" -c core.quotePath=false diff --no-renames --name-only --diff-filter=D "$from" "$to" -- \
      "${install_rel:-.}" ":(exclude)${scope}docs" ":(exclude)${scope}.sumela" 2>/dev/null)"
  [ -n "$changed$deleted" ] || return 0

  _sumela_qdrant_up || { echo "sumela: code_chunks sync skipped (Qdrant not reachable)"; return 0; }

  local log="$install/.sumela/.memory-sync.log"

  # PRUNE removed code files (cheap) — always, in the background.
  if [ -n "$deleted" ]; then
    echo "sumela: $(printf '%s\n' "$deleted" | grep -c .) code file(s) removed in this pull — pruning Qdrant code_chunks orphans in background"
    ( cd "$install" || exit 0
      echo "===== code-sync(prune) @ $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="
      _sumela_delete_orphans "$install" code_chunks file_path path "$deleted"
    ) >>"$log" 2>&1 </dev/null &
  fi

  # RE-EMBED — only when code was added/modified.
  [ -n "$changed" ] || return 0

  # SUMELA_PULL_CODE_REINGEST=1 -> full tree re-embed; otherwise incremental on just
  # the changed files. The changed list is handed to the ingest script via a temp
  # file (robust for any number of paths and detached background stdin).
  local full="${SUMELA_PULL_CODE_REINGEST:-}"
  local changed_list=""
  if [ -z "$full" ]; then
    changed_list="$(mktemp 2>/dev/null)" || changed_list=""
    if [ -n "$changed_list" ]; then
      printf '%s\n' "$changed" >"$changed_list"
    else
      full=1   # no temp file available -> fall back to a full re-embed
    fi
  fi

  if [ -n "$full" ]; then
    echo "sumela: re-embedding the full source tree into Qdrant code_chunks in background (log: .sumela/.memory-sync.log)"
  else
    echo "sumela: re-embedding $(printf '%s\n' "$changed" | grep -c .) changed code file(s) into Qdrant code_chunks in background (incremental; log: .sumela/.memory-sync.log)"
  fi

  ( trap '[ -n "$changed_list" ] && rm -f "$changed_list"' EXIT   # clean up even if cd below fails
    cd "$install" || exit 0
    echo "===== code-sync(ingest) @ $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="
    local rc=0
    if [ -n "$full" ]; then
      python3 "$ingest"; rc=$?
    else
      python3 "$ingest" --changed-file "$changed_list"; rc=$?
    fi
    # Three-valued on purpose — see the plugin README. Collapsing 2 into "failed" hid an
    # actionable, re-runnable state behind a backend-outage message.
    case "$rc" in
      0) ;;
      2) echo "NOTE: some code entries were left STALE (see the report above) — re-run: python3 $ingest" ;;
      *) echo "WARN: code ingest failed (rc=$rc)" ;;
    esac
    echo "===== code-sync: done ====="
  ) >>"$log" 2>&1 </dev/null &
  return 0
}

# Resolve the canonical SumelaOS upstream repo URL. Single source shared with the
# updater: a tracked `.sumela/upstream.conf` (first non-comment line) lets a fork
# point elsewhere; otherwise the shipped default. Keep this default in sync with
# scripts/update.sh REPO_URL_DEFAULT.
_sumela_upstream_repo() {  # $1 = install root
  local conf="$1/.sumela/upstream.conf" url=""
  [ -f "$conf" ] && url="$(grep -vE '^[[:space:]]*(#|$)' "$conf" 2>/dev/null | head -1 | tr -d '[:space:]')"
  [ -n "$url" ] || url="https://github.com/tolgakisaogullari/SumelaOS.git"
  printf '%s' "$url"
}

# _sumela_release_after_fork <repo> <base commit> <prefix> <base version>: exit 0 when that version
# reached the base after this branch forked from it, the two-part test of update.sh's
# base_has_release (its --plan refuses, "merge the base instead", in just these cases): the fork
# point's VERSION is another one, or the base holds a migration ledger of its version that the fork
# point lacks. Otherwise the branch holds that base already (the upgrade worktree after the undo of
# an older updater's commit), and merging it changes nothing. Local objects only, as below.
_sumela_release_after_fork() {
  local mb fork_ver lb lf n
  mb="$(git -C "$1" merge-base "$2" HEAD 2>/dev/null)" && [ -n "$mb" ] || return 0
  fork_ver="$(GIT_NO_LAZY_FETCH=1 GIT_TERMINAL_PROMPT=0 git -C "$1" show "$mb:${3}.sumela/VERSION" 2>/dev/null | tr -d '[:space:]')" || fork_ver=""
  [ "$fork_ver" = "$4" ] || return 0
  lb="$(GIT_NO_LAZY_FETCH=1 git -C "$1" ls-tree --name-only "$2:${3}.sumela/migrations-applied" 2>/dev/null | tr -d '\r')" || lb=""
  lf="$(GIT_NO_LAZY_FETCH=1 git -C "$1" ls-tree --name-only "$mb:${3}.sumela/migrations-applied" 2>/dev/null | tr -d '\r')" || lf=""
  while IFS= read -r n; do
    case "$n" in ?*"@$4") ;; *) continue ;; esac
    printf '%s\n' "$lf" | LC_ALL=C grep -Fxq -- "$n" || return 0
  done <<EOF
$lb
EOF
  return 1
}

# Best-effort "a newer SumelaOS is available" notice. Piggybacks on the pull/checkout
# hooks. Refreshes the upstream's latest release tag at most once per interval
# (default 24h) in a DETACHED background probe (`git ls-remote --tags` — the caller's
# git auth, works for public AND private upstreams, no clone), cached in a gitignored
# file; the non-blocking one-liner is printed SYNCHRONOUSLY from that cache, so a
# newly-tagged release shows on the next pull. Silent on any failure (offline, no git,
# no tags yet); the probe is backgrounded + protocol-restricted so it can never block,
# prompt, or be hijacked. Opt out: SUMELA_DISABLE_UPDATE_CHECK=1.
sumela_update_check() {
  [ -n "${SUMELA_DISABLE_UPDATE_CHECK:-}" ] && return 0
  command -v git >/dev/null 2>&1 || return 0

  local repo install
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  install="${SUMELA_INSTALL_ROOT:-$repo}"
  local verfile="$install/.sumela/VERSION"
  [ -f "$verfile" ] || return 0
  local local_ver; local_ver="$(tr -d '[:space:]' < "$verfile" 2>/dev/null)"
  [ -n "$local_ver" ] || return 0

  local cache="$install/.sumela/.update-check"      # gitignored: "<epoch>\t<remote_ver>"
  local interval="${SUMELA_UPDATE_CHECK_INTERVAL:-86400}"
  local now last=0 remote=""
  now="$(date +%s 2>/dev/null || echo 0)"
  if [ -f "$cache" ]; then
    last="$(awk 'NR==1{print $1}' "$cache" 2>/dev/null)"
    case "$last" in ""|*[!0-9]*) last=0 ;; esac          # tolerate a corrupt/garbled cache
    remote="$(awk 'NR==1{print $2}' "$cache" 2>/dev/null)"
    case "$remote" in *[!0-9.]*) remote="" ;; esac       # only a dotted-numeric version is usable
  fi

  # Refresh at most once per interval, in a DETACHED background probe so a slow or
  # unreachable upstream can NEVER block the pull (there is no portable `timeout` —
  # macOS ships neither timeout nor gtimeout). The notice below is printed
  # synchronously from whatever the cache already holds, so a freshly-published
  # release surfaces on the NEXT pull. The probe is hardened:
  #   * GIT_ALLOW_PROTOCOL — refuse ext::/file:: etc. so a poisoned upstream.conf
  #     (a tracked file, pullable from an untrusted branch) can't turn this auto-run
  #     probe into code execution via git's ext:: transport.
  #   * GIT_TERMINAL_PROMPT=0 + ssh BatchMode — never prompt for credentials.
  if [ "$((now - last))" -ge "$interval" ]; then
    local url; url="$(_sumela_upstream_repo "$install")"
    # Claim the interval slot now (sync) so concurrent/next pulls don't re-spawn.
    printf '%s\t%s\n' "$now" "$remote" > "$cache" 2>/dev/null
    ( fresh="$(env GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL=https:ssh:git \
          GIT_SSH_COMMAND='ssh -oBatchMode=yes -oConnectTimeout=5' \
          GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=5 \
          git ls-remote --tags --refs "$url" 2>/dev/null \
        | sed -n 's#.*refs/tags/v\([0-9][0-9.]*\)$#\1#p' | sort -V | tail -1)"
      [ -n "$fresh" ] && printf '%s\t%s\n' "$now" "$fresh" > "$cache" 2>/dev/null
    ) >/dev/null 2>&1 </dev/null &
  fi

  # Notice (from cache) only if the upstream version is STRICTLY newer than local.
  [ -n "$remote" ] || return 0
  [ "$remote" = "$local_ver" ] && return 0
  [ "$(printf '%s\n%s\n' "$local_ver" "$remote" | sort -V | tail -1)" = "$remote" ] || return 0
  # Never a bare update.sh: on a pre-0.20 branch that names the old updater, which overwrites
  # forks [RU-C2]. A branch whose base got past it after the fork merges the base instead. The base is read
  # from local objects only: in a partial clone a missing blob is never fetched (git 2.44+), and
  # nothing prompts on the pull. Every assignment survives a caller's set -e.
  local base base_id="" prefix base_ver=""
  base="$(git -C "$repo" config --local --get sumela.baseRefs 2>/dev/null | LC_ALL=C awk '{ sub(/\r$/, ""); print $1; exit }')" || base=""
  [ -n "$base" ] || base=origin/HEAD
  # The base's commit id, never "$base:<path>": Git for Windows' MSYS2 hands git.exe an argument
  # such as origin/HEAD:.sumela/VERSION as the path list origin\HEAD;.sumela\VERSION.
  if base_id="$(git -C "$repo" rev-parse -q --verify "$base^{commit}" 2>/dev/null)" && [ -n "$base_id" ]; then
    prefix="$(git -C "$install" rev-parse --show-prefix 2>/dev/null)" || prefix=""
    base_ver="$(GIT_NO_LAZY_FETCH=1 GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -oBatchMode=yes' \
      git -C "$repo" show "$base_id:${prefix}.sumela/VERSION" 2>/dev/null | tr -d '[:space:]')" || base_ver=""
    case "$base_ver" in *[!0-9.]*) base_ver="" ;; esac  # a release candidate on the base is not a release
  fi
  if [ -n "$base_ver" ] && [ "$base_ver" != "$local_ver" ] &&
     [ "$(printf '%s\n%s\n' "$local_ver" "$base_ver" | sort -V | tail -1)" = "$base_ver" ] &&
     _sumela_release_after_fork "$repo" "$base_id" "$prefix" "$base_ver"; then
    printf 'sumela: SumelaOS %s is already on %s — merge %s into this branch (you are on %s).  (silence: export SUMELA_DISABLE_UPDATE_CHECK=1)\n' "$base_ver" "$base" "$base" "$local_ver"
  else
    printf "sumela: SumelaOS %s is available (you are on %s). Ask your agent to upgrade by the release's scripts/sumela-migrations/README.md — never run an older update.sh or update.ps1.  (silence: export SUMELA_DISABLE_UPDATE_CHECK=1)\n" "$remote" "$local_ver"
  fi
  return 0
}

# --- Task records: the checkout block and the merge check ------------------------------------
#
# Both functions run the wiki tool of this install (.sumela/skills/using-second-brain/scripts/
# sumela-wiki.sh) on the checkout git just changed: "$PWD" (git runs a hook at the top of the
# work tree), plus the install's directory in the repository when it is not at the top. On
# `git worktree add` that is the main checkout's tool reading the new worktree.
#
#   * They never change a hook's exit status: they return 0 whatever happens.
#   * They print the tool's result, or nothing, or, when the tool failed or ran out of time, one
#     line. Nothing when there is nothing to run or to read: a checkout without .sumela/, an
#     install without the tool, a tool that refuses (exit 3: a version without the subcommand).
#   * They run at most $_sumela_tool_secs seconds, plus one for a tool that ignores TERM (macOS
#     has no `timeout`). The tool runs in a process group of its own, which is killed as a whole
#     when the time is up, when git is interrupted, and after the tool has ended; its temporary
#     files go to one private directory, removed at the end. It cannot prompt (no stdin), and
#     its git takes no optional lock, so a kill leaves no index.lock behind.
#   * They do nothing inside a rebase or `git am`.

_sumela_tool_secs=8        # the time limit; not an environment variable
_sumela_loss_lines=20      # the most losses printed one by one after a merge

# In the subshell of a function below: finds the tool and the install it reads. Sets _st_tool
# and _st_at; 1 when there is nothing to run.
_sumela_tool_find() {
  local prefix p
  # In a linked worktree git hands its hooks a GIT_DIR, which would answer for any directory.
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX CDPATH
  [ -n "${SUMELA_INSTALL_ROOT:-}" ] || return 1
  _st_tool="$SUMELA_INSTALL_ROOT/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
  [ -f "$_st_tool" ] || return 1
  # cd, not git -C: Git Bash does not turn /c/x into C:/x for git when the path holds a ' ` or ;
  prefix="$(cd "$SUMELA_INSTALL_ROOT" && git rev-parse --show-prefix)" || return 1
  _st_at="$PWD${prefix:+/${prefix%/}}"
  [ -d "$_st_at/.sumela" ] || return 1
  for p in rebase-merge rebase-apply; do
    p="$(git rev-parse --git-path "$p")" || return 1
    [ ! -d "$p" ] || return 1
  done
}

# _sumela_tool_run <argument>...: runs the tool on $_st_at within the time limit. Sets _st_dir
# (its stdout is $_st_dir/out) and _st_rc: its exit status, "late" when the time ran out.
# Call it once per subshell, with stderr closed off (bash reports a killed job there).
_sumela_tool_run() {
  _st_dir="" _st_pid="" _st_dog="" _st_rc=1
  trap _sumela_tool_end EXIT
  trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  _st_dir="$(mktemp -d "${TMPDIR:-/tmp}/sumela-hook.XXXXXX")" && [ -n "$_st_dir" ] && [ -d "$_st_dir" ] ||
    { _st_dir=""; return 0; }
  set -m            # each background job leads its own process group
  TMPDIR="$_st_dir" GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 \
    bash "$_st_tool" -C "$_st_at" "$@" > "$_st_dir/out" 2> /dev/null < /dev/null &
  _st_pid=$!
  ( sleep "$_sumela_tool_secs"; : > "$_st_dir/late"; kill -TERM -- "-$_st_pid"
    sleep 1; kill -KILL -- "-$_st_pid" ) > /dev/null 2>&1 < /dev/null &
  _st_dog=$!
  set +m
  wait "$_st_pid"; _st_rc=$?
  if [ "$_st_rc" -ne 0 ] && [ -e "$_st_dir/late" ]; then _st_rc=late; fi
  _sumela_tool_stop
  return 0
}
_sumela_tool_stop() {   # both groups gone and reaped, whatever they still ran
  local p
  for p in $_st_dog $_st_pid; do kill -KILL -- "-$p"; wait "$p"; done
  _st_dog="" _st_pid=""
}
_sumela_tool_end() {
  trap '' HUP INT TERM
  _sumela_tool_stop
  [ -z "$_st_dir" ] || rm -rf -- "${_st_dir:?}"
}

# _sumela_tool_cmd <arguments>: the command that runs the tool on this checkout from any
# directory, as one line that can be pasted into a POSIX shell or PowerShell. Paths are quoted;
# with one that no quoting makes safe in both (a quote, a control or an invisible character), it
# says it in words instead. The arguments must need no quoting.
_sumela_tool_cmd() {
  local LC_ALL=C p q="" w
  for p in "$_st_tool" "$_st_at"; do
    case "$p" in
      *[[:cntrl:]]*|*\'*|*$'\342\200'*|*$'\342\201'*|*$'\302'[$'\200'-$'\237']*|*$'\302\255'*|*$'\330\234'*|*$'\341\240\216'*|*$'\357\273\277'*|*$'\363\240'*)
        printf 'the wiki tool (sumela-wiki.sh) in this checkout: %s' "$1"; return 0 ;;
      *[!A-Za-z0-9_./:@%+=,-]*) w="'$p'" ;;
      *) w="$p" ;;
    esac
    q="$q${q:+ -C }$w"
  done
  printf 'bash %s %s' "$q" "$1"
}
_sumela_tool_why() {  # why the tool gave no result
  if [ "$_st_rc" = late ]; then printf 'stopped after %s s' "$_sumela_tool_secs"; else printf 'the wiki tool failed, exit %s' "$_st_rc"; fi
}

# After a branch checkout: the task of the branch, its rules in force first, as `digest --branch
# --if-record` prints it (at most 2,900 B, "-- end of wiki digest" last); nothing when the branch
# has no record. An agent that switches branches or enters a worktree reads it in its own tool
# result. Off: git config sumela.checkoutDigest false
sumela_task_block() {
  ( _sumela_task_block ) 2> /dev/null < /dev/null || :
  return 0
}
_sumela_task_block() {
  local last=""
  _sumela_tool_find || return 0
  [ "$(git config --type=bool --get sumela.checkoutDigest)" != false ] || return 0
  git symbolic-ref -q HEAD > /dev/null || return 0           # a detached HEAD has no task
  # No records directory, no record: most projects' checkouts end here, without the tool
  [ -n "${WIKI_PATH:-}" ] || [ -d "$_st_at/docs/second-brain/wiki/_tasks" ] || return 0
  _sumela_tool_run digest --branch --if-record
  [ "$_st_rc" != 3 ] || return 0
  if [ "$_st_rc" = 0 ]; then
    [ -s "$_st_dir/out" ] || return 0
    last="$(tail -n 1 "$_st_dir/out")"
    case "$last" in "-- end of wiki digest ("*) cat "$_st_dir/out"; return 0 ;; esac
  fi
  printf 'sumela: the task rules of this branch are not shown (%s). Before the first edit, run: %s\n' \
    "$(_sumela_tool_why)" "$(_sumela_tool_cmd 'digest --branch')"
}

# After a merge: every rule, decision, question, note, strike, confirmation or home of a task
# record that a merge in the range lost, from any of its parents, unless this checkout's copy
# holds it already (`task verify-merge --unrepaired`), each with the command that repairs it.
#   sumela_record_integrity merge     from post-merge: the merges in <HEAD before>..HEAD
#   sumela_record_integrity commit    from post-commit, HEAD being a merge: HEAD^1..HEAD, the
#                                     merge and those it brought in; HEAD alone after an amend,
#                                     which brings in nothing new
sumela_record_integrity() {  # $1 = merge | commit
  ( _sumela_record_integrity "$1" ) 2> /dev/null < /dev/null || :
  return 0
}
_sumela_record_integrity() {
  local range n=0 line key rest
  _sumela_tool_find || return 0
  if [ "$1" = commit ]; then
    range="$(git rev-parse --verify --quiet HEAD)" && [ -n "$range" ] || return 0
    case "$(git -c log.showSignature=false log -g -1 --format=%gs HEAD)" in
      'commit (amend)'*) ;;
      *) key="$(git rev-parse --verify --quiet 'HEAD^1')" && [ -n "$key" ] || return 0
         range="$key..$range" ;;
    esac
  else
    range="$(_sumela_merge_range)" && [ -n "$range" ] || return 0
  fi
  case "$range" in *..*) [ -n "$(git rev-list --merges --max-count=1 "$range")" ] || return 0 ;; esac
  _sumela_tool_run task verify-merge --unrepaired "$range"
  [ "$_st_rc" != 3 ] || return 0
  if [ "$_st_rc" != 0 ]; then
    printf 'sumela: the task records of this merge are not checked (%s). To check them, run: %s\n' \
      "$(_sumela_tool_why)" "$(_sumela_tool_cmd "task verify-merge --unrepaired $range")"
    return 0
  fi
  while IFS= read -r line; do
    rest="${line#record }"; key="${rest%% *}"
    [ "$rest" != "$line" ] || continue
    case "$key" in ''|-*|*[!a-z0-9-]*) continue ;; esac
    n=$((n + 1))
    [ "$n" -le "$_sumela_loss_lines" ] || continue
    printf 'sumela: %s — run: %s\n' "$line" "$(_sumela_tool_cmd "task merge --repair $key")"
  done < "$_st_dir/out"
  [ "$n" -le "$_sumela_loss_lines" ] ||
    printf 'sumela: +%s more — run: %s\n' "$((n - _sumela_loss_lines))" "$(_sumela_tool_cmd "task verify-merge --unrepaired $range")"
}

# The range the merge that just ended brought in, as <commit>..<commit> (a command printed with
# it means the same later), or HEAD's id alone, or nothing. git writes ORIG_HEAD before every
# merge, and HEAD's reflog then holds the same commit one entry back. Another program that runs
# this hook may leave an ORIG_HEAD of an earlier merge, rebase or reset, or none: the reflog
# wins when it is the later of the two, and an ORIG_HEAD outside HEAD's history does not count.
_sumela_merge_range() {
  local head orig log
  head="$(git rev-parse --verify --quiet 'HEAD^{commit}')" || return 1
  orig="$(git rev-parse --verify --quiet 'ORIG_HEAD^{commit}')" || orig=""
  [ -z "$orig" ] || git merge-base --is-ancestor "$orig" "$head" || orig=""
  log="$(git -c log.showSignature=false log -g -2 --format=%H HEAD)" || log=""
  case "$log" in "$head"$'\n'*) log="${log#*$'\n'}" ;; *) log="" ;; esac
  [ -z "$log" ] || git merge-base --is-ancestor "$log" "$head" || log=""
  if [ -n "$log" ] && [ "$log" != "$orig" ] && { [ -z "$orig" ] || git merge-base --is-ancestor "$orig" "$log"; }; then
    orig="$log"
  fi
  if [ -n "$orig" ]; then printf '%s..%s' "$orig" "$head"; else printf '%s' "$head"; fi
}
