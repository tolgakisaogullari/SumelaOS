#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# setup.sh — SumelaOS Template Interactive Setup
# -----------------------------------------------------------------------------
# Generates project-specific files from templates. Asks the user for
# configuration, copies selected rule templates, generates IDE pointer files,
# optionally registers memory plugins, and runs validation.
#
# Usage:
#   bash scripts/setup.sh                          # interactive
#   bash scripts/setup.sh --non-interactive \      # CI/automation
#     --project-name "MyApp" \
#     --project-purpose "My app purpose" \
#     --interaction-language "English" \
#     --code-language "English" \           # fallback for naming + documentation
#     --naming-language "English" \         # optional; defaults to --code-language
#     --documentation-language "English" \  # optional; defaults to --code-language
#     --stacks "backend,frontend" \
#     --rule-variant "best-practice" \
#     --plugins "qdrant-session-memory,graphify-code-graph" \
#     --ides "claude,cursor,cline,kilo-code,trae,opencode" \
#     --governance "solo"                   # or "team" (PR-gated /evolve)
#     --domains "Card,Payments"             # team mode only: business-domain taxonomy (optional)
#     --hooks-only                          # wire core.hooksPath ONLY (no config generation);
#                                           #   used by /onboardSumela for a teammate's clone
#     --ci                                  # opt in to the GitHub Actions workflow (default: off)
# -----------------------------------------------------------------------------

set -euo pipefail

# --- Colors ---
if command -v tput &>/dev/null && [ -t 1 ]; then
  GREEN=$(tput setaf 2) RED=$(tput setaf 1) YELLOW=$(tput setaf 3) CYAN=$(tput setaf 6) RESET=$(tput sgr0) BOLD=$(tput bold)
else
  GREEN="" RED="" YELLOW="" CYAN="" RESET="" BOLD=""
fi

info()  { echo "${CYAN}[INFO]${RESET} $1"; }
ok()    { echo "${GREEN}[OK]${RESET} $1"; }
# stderr, not stdout: these are called from inside functions whose stdout is
# captured by command substitution (slugify). A warning on stdout becomes the slug,
# and the polluted value is non-empty, so the "unusable slug" guard passes it too.
warn()  { echo "${YELLOW}[WARN]${RESET} $1" >&2; }
err()   { echo "${RED}[ERROR]${RESET} $1" >&2; }

# --- Non-interactive defaults ---
NON_INTERACTIVE=false
NI_PROJECT_NAME=""
NI_PROJECT_PURPOSE=""
NI_INTERACTION_LANG="English"
NI_CODE_LANG="English"
NI_NAMING_LANG=""
NI_DOC_LANG=""
NI_STACKS=""
NI_RULE_VARIANT="best-practice"
NI_PLUGINS=""
NI_IDES=""
NI_GOVERNANCE="solo"
NI_DOMAINS=""   # comma-separated business-domain taxonomy (team mode only)
WITH_CI=false   # CI workflow is opt-in (--ci, or 'y' at the interactive prompt)
HOOKS_WIRED=false
HOOKS_ONLY=false   # --hooks-only: wire core.hooksPath ONLY, no config generation (teammate onboarding)

# --- Parse CLI args ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    --non-interactive) NON_INTERACTIVE=true; shift ;;
    --project-name)    NI_PROJECT_NAME="$2"; shift 2 ;;
    --project-purpose) NI_PROJECT_PURPOSE="$2"; shift 2 ;;
    --interaction-language) NI_INTERACTION_LANG="$2"; shift 2 ;;
    --code-language)   NI_CODE_LANG="$2"; shift 2 ;;
    --naming-language) NI_NAMING_LANG="$2"; shift 2 ;;
    --documentation-language) NI_DOC_LANG="$2"; shift 2 ;;
    --stacks)          NI_STACKS="$2"; shift 2 ;;
    --rule-variant)    NI_RULE_VARIANT="$2"; shift 2 ;;
    --plugins)         NI_PLUGINS="$2"; shift 2 ;;
    --ides)            NI_IDES="$2"; shift 2 ;;
    --governance)      NI_GOVERNANCE="$2"; shift 2 ;;
    --domains)         NI_DOMAINS="$2"; shift 2 ;;
    --hooks-only)      HOOKS_ONLY=true; shift ;;
    --ci)              WITH_CI=true; shift ;;
    *) err "Unknown option: $1"; exit 1 ;;
  esac
done

# --- Cleanup on Ctrl+C ---
cleanup() {
  echo ""
  warn "Setup interrupted. Partial files may exist — re-run to overwrite."
  # A registry write interrupted between its temp file and the rename (scripts/lib/sumela-registry.sh).
  rm -f ".sumela/SKILL_REGISTRY.md.sumela-tmp.$$"
  exit 130
}
trap cleanup INT

# --- Template existence preflight ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

# Skip the template preflight for --hooks-only: it generates nothing, so the
# config templates are irrelevant. (cd "$ROOT_DIR" above still ran — wire_git_hooks
# needs CWD = repo root.) Without this skip, a teammate onboarding via
# `setup.sh --hooks-only` on a clone that didn't commit the *.template files would
# abort before wiring hooks.
if [ "$HOOKS_ONLY" != true ]; then
  REQUIRED_TEMPLATES=(
    "AGENTS.md.template"
    ".sumela/RULE_REGISTRY.md.template"
    "CLAUDE.md.template"
    ".clinerules.template"
    ".cursor/rules/00-agent.md.template"
    ".kilocode/rules.md.template"
    ".trae/rules/00-agent.md.template"
    ".opencode/AGENTS.md.template"
    "docs/second-brain/template/wiki/_INDEX.md.template"
    "docs/second-brain/template/wiki/_LOG.md.template"
    "docs/second-brain/template/wiki/_SEARCH_INDEX.md.template"
    "docs/second-brain/template/wiki/_improvement-queue/README.md"
    "docs/second-brain/template/wiki/_SCHEMA.md"
    "docs/second-brain/template/wiki/active-project-context.md.template"
    "docs/second-brain/template/wiki/architecture-decisions.md.template"
    "docs/second-brain/template/wiki/task.md.template"
    "docs/second-brain/template/wiki/team-member.md.template"
  )

  MISSING_TEMPLATES=()
  for tmpl in "${REQUIRED_TEMPLATES[@]}"; do
    if [ ! -f "$tmpl" ]; then
      MISSING_TEMPLATES+=("$tmpl")
    fi
  done

  if [ ${#MISSING_TEMPLATES[@]} -gt 0 ]; then
    err "Missing template files:"
    for m in "${MISSING_TEMPLATES[@]}"; do
      echo "  - $m"
    done
    exit 1
  fi
fi

# --- Helper: is python3 actually USABLE? ---------------------------------------
# Presence is not capability: a pyenv/asdf shim for an uninstalled version sits on
# PATH, is executable, and still exits 127 with "command not found". Every optional
# python path in this installer probes through here, and the result is cached so the
# probe costs one spawn per run.
_SUMELA_PY=""
have_python() {
  if [ -z "$_SUMELA_PY" ]; then
    if command -v python3 >/dev/null 2>&1 && python3 -c "pass" >/dev/null 2>&1; then
      _SUMELA_PY=yes
    else
      _SUMELA_PY=no
    fi
  fi
  [ "$_SUMELA_PY" = yes ]
}

# --- Helper: render a template by substituting every exported TMPL_* var --------
# Two implementations that MUST stay byte-identical (pinned by
# tests/test_setup_without_python.sh). python3 is preferred when present so the
# behaviour existing installs already got does not change; the bash path exists
# because README promises the core framework needs only git — and this function,
# on the CORE path (AGENTS.md, RULE_REGISTRY.md, every rule template), was the one
# unguarded python caller in the whole repo. Every other one degrades silently;
# this one killed the install with a bare "python3: command not found".
#
# The bash path uses parameter substitution, NOT sed: `${c//pat/rep}` has no
# regex, no delimiter and no backreference semantics, so `&`, `|`, `/`, `\`,
# newlines, `→`, and glob metacharacters in a value are all literal. Verified on
# bash 3.2.57 (the macOS system bash — the oldest target); `${!TMPL_@}` works
# there too, which matters because 3.2 has no associative arrays.
render_template() {
  local template="$1"
  local output="$2"
  # Try python, but VERIFY it worked rather than trusting `command -v`: a pyenv /
  # asdf shim for an uninstalled version is on PATH, is executable, and still exits
  # 127 with "command not found". Presence is not capability.
  if have_python &&
     python3 -c "
import os, re, sys
with open(sys.argv[1], 'r') as f:
    content = f.read()
for key, val in os.environ.items():
    if key.startswith('TMPL_'):
        placeholder = '{{' + key[5:].lower() + '}}'
        content = content.replace(placeholder, val)
with open(sys.argv[2], 'w') as f:
    f.write(content)
" "$template" "$output" 2>/dev/null && [ -s "$output" ]; then
    if [ -n "${SUMELA_RENDER_TRACE:-}" ]; then echo "render: python $template" >&2; fi
    return
  fi
  if [ -n "${SUMELA_RENDER_TRACE:-}" ]; then echo "render: bash $template" >&2; fi

  local content key lkey val
  # $(cat) strips ALL trailing newlines; printf re-appends exactly one, which is
  # what python's read/write round-trip produces for these templates.
  content="$(cat "$template")"
  for key in ${!TMPL_@}; do
    lkey="$(printf '%s' "${key#TMPL_}" | tr '[:upper:]' '[:lower:]')"
    val="${!key}"
    content="${content//\{\{$lkey\}\}/$val}"
  done
  printf '%s\n' "$content" > "$output"
}

# Slugify a domain name -> filesystem-safe slug. Unicode NFKD strips diacritics across
# languages (umlauts, accents, cedillas, breves -> ASCII, e.g. Cafe/o/u/n variants), then
# lowercases, maps runs of non-alphanumeric chars to a single hyphen, and trims. A few
# Latin letters NFKD does NOT decompose (dotless i, eszett, slashed/stroked letters) are
# mapped first so they are not dropped. Uses python3 (already required by render_template);
# ASCII input yields the same slug as a plain tr pipeline.
slugify() {
  local _slug
  # Probe python rather than trust `command -v`: a pyenv/asdf shim for an
  # uninstalled version is on PATH, is executable, and still exits 127.
  if have_python; then
    _slug="$(python3 -c '"'"'
import sys, unicodedata, re
s = sys.argv[1]
# Latin letters NFKD leaves intact (so encode("ascii","ignore") would drop them) -> map.
nd = {"ı":"i","ß":"ss","ø":"o","Ø":"o","ł":"l","Ł":"l","đ":"d","Đ":"d","æ":"a","Æ":"a"}
s = "".join(nd.get(ch, ch) for ch in s)
s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode("ascii")
print(re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-"))
'"'"' "$1" 2>/dev/null)" && [ -n "$_slug" ] && { printf '%s\n' "$_slug"; return; }
  fi

  # Python-free degradation, deliberately locale-INDEPENDENT.
  #
  # Two locale traps ruled out the obvious implementations. A bracket range like
  # [!\ -~] is COLLATION-ordered, not codepoint-ordered: under en_US.UTF-8 even a
  # plain "P" matches it, so an ASCII name would take the non-ASCII branch. And BSD
  # `sed y///` counts BYTES under LC_ALL=C, so a multibyte transform set is rejected
  # outright ("transform strings are not the same length") for every input.
  #
  # So: the ASCII test is pinned to LC_ALL=C (where the range really is 0x20-0x7E),
  # and the transliteration uses bash parameter substitution, which matches byte
  # sequences literally and gives identical output under C and UTF-8 alike.
  local _s="$1" _pair
  for _pair in "ı:i" "İ:I" "ş:s" "Ş:S" "ğ:g" "Ğ:G" "ü:u" "Ü:U" "ö:o" "Ö:O" "ç:c" "Ç:C" \
               "â:a" "Â:A" "î:i" "Î:I" "û:u" "Û:U" "á:a" "à:a" "ä:a" "ã:a" "Á:A" "À:A" \
               "Ä:A" "Ã:A" "é:e" "è:e" "ë:e" "ê:e" "É:E" "È:E" "Ë:E" "Ê:E" "í:i" "ì:i" \
               "ï:i" "Í:I" "Ì:I" "Ï:I" "ó:o" "ò:o" "õ:o" "ô:o" "Ó:O" "Ò:O" "Õ:O" "Ô:O" \
               "ú:u" "ù:u" "Ú:U" "Ù:U" "ñ:n" "Ñ:N" "å:a" "Å:A" "æ:a" "Æ:A" "ß:ss" \
               "ø:o" "Ø:O" "ł:l" "Ł:L" "đ:d" "Đ:D"; do
    _s="${_s//${_pair%%:*}/${_pair#*:}}"
  done

  # Anything the table could not map is dropped by the squeeze below, so a fully
  # non-Latin name (Greek, Cyrillic, CJK) would slug to empty. Announce that rather
  # than silently producing a different slug than a python-equipped machine would:
  # init-sumela pins slug parity between the two install routes as a hard contract.
  # The warning goes to stderr — this function's stdout IS the slug.
  # `case ... in *[!\ -~]*` cannot be used here: a bracket RANGE is collation-ordered,
  # so under a UTF-8 locale even a plain "P" falls outside ` `..`~` and the warning
  # fired on every ASCII name. Putting LC_ALL=C on a preceding `printf` does NOT fix
  # it — printf emits the same bytes in every locale; the SHELL does the matching.
  # `tr -d` puts the locale on the tool that actually inspects the bytes.
  if [ -n "$(printf '%s' "$_s" | LC_ALL=C tr -d '\040-\176')" ]; then
    warn "python3 unavailable and '$1' has characters this fallback cannot transliterate; its slug may differ from a python-equipped install. Verify .sumela/rules/domains/ and the RULE_REGISTRY rows agree."
  fi

  printf '%s' "$_s" \
    | LC_ALL=C tr '[:upper:]' '[:lower:]' \
    | LC_ALL=C tr -cs 'a-z0-9' '-' \
    | LC_ALL=C sed 's/^-*//; s/-*$//'
  echo
}

# --- Git hook wiring (core.hooksPath) — used by the full install AND by --hooks-only ---
# Helpers for the multi-install (monorepo) dispatcher. core.hooksPath holds ONE path,
# so a second SumelaOS install in the same repo is handled by a root dispatcher that
# fans each git event out to every registered install (see .sumela/git-hooks/_dispatch.sh).
sumela_register_install() {        # $1 = git_root, $2 = install_rel ("" => repo root)
  local reg="$1/.sumela-hooks/installs" entry="${2:-.}"
  [ -z "$entry" ] && entry="."
  touch "$reg"
  grep -qxF "$entry" "$reg" 2>/dev/null || printf '%s\n' "$entry" >> "$reg"
}
sumela_setup_dispatch() {          # $1 = git_root, $2 = install_abs (source of _dispatch.sh)
  local dh="$1/.sumela-hooks" hk
  mkdir -p "$dh"
  for hk in pre-commit post-merge post-checkout post-commit; do
    cp "$2/.sumela/git-hooks/_dispatch.sh" "$dh/$hk"
    chmod +x "$dh/$hk" 2>/dev/null || true
  done
}
# Wire core.hooksPath for THIS install, handling unset / already-this-install /
# existing-dispatcher / other-SumelaOS-install / non-SumelaOS (e.g. Husky) cases.
# Sets the global HOOKS_WIRED. NEVER regenerates project config — so it is safe for
# `--hooks-only` (teammate onboarding) as well as the full install flow.
wire_git_hooks() {
  if [ -d ".sumela/git-hooks" ]; then
    info "Wiring git hooks (pre-commit validation + memory sync)..."
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      GIT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
      INSTALL_ABS="$(pwd)"
      # --show-prefix gives cwd relative to the repo root ("packages/app/" or "" at root),
      # avoiding fragile path subtraction (e.g. macOS /var vs /private/var symlinks).
      INSTALL_REL="$(git rev-parse --show-prefix 2>/dev/null)"
      INSTALL_REL="${INSTALL_REL%/}"                          # strip trailing slash; "" at repo root
      HOOKS_REL="${INSTALL_REL:+$INSTALL_REL/}.sumela/git-hooks"
      chmod +x .sumela/git-hooks/pre-commit .sumela/git-hooks/post-merge .sumela/git-hooks/post-checkout .sumela/git-hooks/post-commit 2>/dev/null || true
      EXISTING_HOOKS_PATH="$(git config --local --get core.hooksPath 2>/dev/null || true)"
      if [ -z "$EXISTING_HOOKS_PATH" ] || [ "$EXISTING_HOOKS_PATH" = "$HOOKS_REL" ]; then
        # Unset, or already pointing at THIS install → wire directly (idempotent).
        git config core.hooksPath "$HOOKS_REL"
        HOOKS_WIRED=true
        ok "Git hooks enabled (core.hooksPath = $HOOKS_REL) — pre-commit validation active (bypass: git commit --no-verify)"
      else
        case "$EXISTING_HOOKS_PATH" in
          .sumela-hooks|*/.sumela-hooks)
            # A SumelaOS dispatcher already owns hooks → just register this install.
            sumela_setup_dispatch "$GIT_ROOT" "$INSTALL_ABS"   # refresh dispatcher scripts
            sumela_register_install "$GIT_ROOT" "$INSTALL_REL"
            HOOKS_WIRED=true
            ok "Registered this install with the existing SumelaOS hook dispatcher (.sumela-hooks/)." ;;
          *.sumela/git-hooks)
            # Another SumelaOS install owns core.hooksPath → promote to a dispatcher that
            # runs BOTH (this + the other) on every git event (multi-install monorepo).
            OTHER_REL="${EXISTING_HOOKS_PATH%/.sumela/git-hooks}"
            [ "$OTHER_REL" = "$EXISTING_HOOKS_PATH" ] && OTHER_REL=""   # other install at root
            sumela_setup_dispatch "$GIT_ROOT" "$INSTALL_ABS"
            sumela_register_install "$GIT_ROOT" "$OTHER_REL"
            sumela_register_install "$GIT_ROOT" "$INSTALL_REL"
            git config core.hooksPath ".sumela-hooks"
            HOOKS_WIRED=true
            ok "Multiple SumelaOS installs detected — installed a hook dispatcher at .sumela-hooks/ that runs all of them."
            info "Commit .sumela-hooks/ so teammates share the dispatcher (each runs setup once to wire core.hooksPath)." ;;
          *)
            warn "core.hooksPath already set to '$EXISTING_HOOKS_PATH' (non-SumelaOS) — not overriding."
            warn "To enable SumelaOS hooks, merge .sumela/git-hooks/{pre-commit,post-merge,post-checkout,post-commit} into '$EXISTING_HOOKS_PATH', or unset it and re-run setup." ;;
        esac
      fi
    else
      warn "Not a git repository — skipping git hook setup."
      warn "After 'git init', run setup again (it wires core.hooksPath automatically)."
    fi
  fi
}

# --- Helper: prompt with default ---
prompt_default() {
  local prompt="$1"
  local default="$2"
  local result
  read -rp "$prompt [$default]: " result
  echo "${result:-$default}"
}

# --- Helper: multi-select from list ---
prompt_multiselect() {
  local prompt="$1"
  shift
  local options=("$@")
  # Menu UI goes to stderr so command substitution captures ONLY the result line.
  echo "$prompt" >&2
  local i
  for i in "${!options[@]}"; do
    echo "  $((i+1)). ${options[$i]}" >&2
  done
  local selection
  read -rp "Enter numbers separated by commas (e.g. 1,3): " selection
  local result=()
  local nums
  IFS=',' read -ra nums <<< "$selection"
  local num
  # ${nums[@]+...} guard: empty-array-safe under `set -u` on bash 3.2 (macOS default).
  for num in ${nums[@]+"${nums[@]}"}; do
    num=$(echo "$num" | tr -d ' ')
    if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le ${#options[@]} ]; then
      result+=("${options[$((num-1))]}")
    fi
  done
  echo "${result[@]+${result[@]}}"
}

# --- Helper: yes/no prompt ---
prompt_yn() {
  local prompt="$1"
  local default="${2:-n}"
  local result
  read -rp "$prompt [y/n, default: $default]: " result
  result="${result:-$default}"
  [[ "$result" =~ ^[yY] ]]
}

# --- --hooks-only: wire git hooks and stop (no config generation). Used by
# /onboardSumela so a teammate's clone gets the SAME hook-wiring logic (incl. the
# monorepo dispatcher + non-SumelaOS-hooksPath cases) WITHOUT regenerating any
# tracked team config. ---
if [ "$HOOKS_ONLY" = true ]; then
  info "Wiring git hooks only (no config generation)..."
  wire_git_hooks
  exit 0
fi

# =============================================================================
# 1. COLLECT CONFIGURATION
# =============================================================================
echo ""
echo "${BOLD}=== SumelaOS Template Setup ===${RESET}"
echo ""

if [ "$NON_INTERACTIVE" = true ]; then
  PROJECT_NAME="$NI_PROJECT_NAME"
  PROJECT_PURPOSE="$NI_PROJECT_PURPOSE"
  INTERACTION_LANG="$NI_INTERACTION_LANG"
  CODE_LANG="$NI_CODE_LANG"
  NAMING_LANG="${NI_NAMING_LANG:-$NI_CODE_LANG}"
  DOC_LANG="${NI_DOC_LANG:-$NI_CODE_LANG}"
  IFS=',' read -ra STACKS <<< "$NI_STACKS"
  RULE_VARIANT="$NI_RULE_VARIANT"
  IFS=',' read -ra PLUGINS <<< "$NI_PLUGINS"
  IFS=',' read -ra IDES <<< "$NI_IDES"
  GOVERNANCE="$NI_GOVERNANCE"

  if [ -z "$PROJECT_NAME" ]; then
    err "--project-name is required in non-interactive mode"
    exit 1
  fi
else
  PROJECT_NAME=$(prompt_default "Project name" "")
  if [ -z "$PROJECT_NAME" ]; then
    err "Project name is required"
    exit 1
  fi

  PROJECT_PURPOSE=$(prompt_default "Project purpose" "A software project")
  INTERACTION_LANG=$(prompt_default "Interaction language (agent chat/explanations)" "English")
  NAMING_LANG=$(prompt_default "Code naming language (services, methods, classes, files)" "English")
  DOC_LANG=$(prompt_default "Code documentation language (comments, docstrings)" "English")
  # CODE_LANG retained for backward-compat consumers; mirrors the naming language.
  CODE_LANG="$NAMING_LANG"

  echo ""
  echo "Select tech stacks (comma-separated numbers):"
  # AI and infra stacks coming soon — not yet available
  # read -ra instead of mapfile (mapfile is bash 4+; macOS ships bash 3.2).
  STACKS=()
  read -ra STACKS <<< "$(prompt_multiselect "Tech stacks:" "backend" "frontend" "mobile")"

  echo ""
  RULE_VARIANT=$(prompt_default "Rule variant for selected stacks (empty/best-practice)" "best-practice")

  echo ""
  PLUGINS=()
  if prompt_yn "Enable qdrant-session-memory plugin?" "n"; then
    PLUGINS+=("qdrant-session-memory")
  fi
  if prompt_yn "Enable graphify-code-graph plugin?" "n"; then
    PLUGINS+=("graphify-code-graph")
  fi

  echo ""
  IDES=()
  read -ra IDES <<< "$(prompt_multiselect "IDEs to generate pointer files for:" "claude" "cursor" "cline" "kilo-code" "trae" "opencode")"

  echo ""
  echo "Governance mode controls how /evolve applies changes to the agent-control surface (rules/skills/prompt/schema):"
  echo "  solo — apply directly (one developer owns the config)"
  echo "  team — route through a pull request so a code owner reviews before it becomes everyone's standard"
  GOVERNANCE=$(prompt_default "Governance mode (solo/team)" "solo")

  echo ""
  echo "Optional: a GitHub Actions workflow that runs the structure validation on push/PR."
  echo "(Skip if you use GitLab/Azure/no CI — see ADOPTION_GUIDE for those.)"
  if prompt_yn "Add the GitHub Actions CI workflow?" "n"; then
    WITH_CI=true
  fi
fi

# Normalize / validate governance value.
GOVERNANCE="$(echo "$GOVERNANCE" | tr '[:upper:]' '[:lower:]' | tr -d ' ')"
if [ "$GOVERNANCE" != "team" ]; then GOVERNANCE="solo"; fi

# --- Business-domain taxonomy (team mode only) ---
# The SET of domains is team-wide and TRACKED — rendered into RULE_REGISTRY
# <domain_scopes> + one rule file each. Which domain(s) a given developer works in
# is per-developer and UNTRACKED (.sumela/local.md `domains:`), asked during
# onboarding (/onboardSumela), NOT here. Blank/solo => no domains; add later.
DOMAINS=()
if [ "$GOVERNANCE" = "team" ]; then
  if [ "$NON_INTERACTIVE" = true ]; then
    IFS=',' read -ra DOMAINS <<< "$NI_DOMAINS"
  else
    echo ""
    echo "Does your team organize work by business domain (e.g. Card, Payments, Onboarding)?"
    echo "Each one gets a rule file the agent loads for developers who work in that domain."
    echo "Leave blank to skip — domains can be added later via /onboardSumela or /evolve."
    DOMAIN_CSV=$(prompt_default "Domains (comma-separated)" "")
    IFS=',' read -ra DOMAINS <<< "$DOMAIN_CSV"
  fi
fi

# Validate the domain taxonomy BEFORE generating anything: reject names that would
# corrupt the registry (table/XML metacharacters) or collide on their slug (two
# distinct names -> one file + duplicate <name>/<path>, which would otherwise pass
# every parity check silently). Fail fast with a clear rename message.
_seen_slugs=""
for dom in ${DOMAINS[@]+"${DOMAINS[@]}"}; do
  dom="$(echo "$dom" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -z "$dom" ] && continue
  case "$dom" in
    *'|'*|*'<'*|*'>'*|*'"'*)
      err "Domain name '$dom' contains an unsupported character (one of | < > \"). Rename it and re-run."; exit 1 ;;
  esac
  _slug="$(slugify "$dom")"
  [ -z "$_slug" ] && { err "Domain name '$dom' has no usable (alphanumeric) characters. Rename it and re-run."; exit 1; }
  case " $_seen_slugs " in
    *" $_slug "*) err "Domain names collide on slug '$_slug' (e.g. '$dom'). Pick names that stay distinct after lowercasing + hyphenation."; exit 1 ;;
  esac
  _seen_slugs="$_seen_slugs $_slug"
done

# --- Validate inputs ---
if [ -z "$PROJECT_NAME" ]; then
  err "Project name cannot be empty"
  exit 1
fi

DATE_CREATED="$(date +%Y-%m-%d)"

info "Project: $PROJECT_NAME"
info "Governance: $GOVERNANCE"
info "Stacks: ${STACKS[*]:-none}"
[ "$GOVERNANCE" = "team" ] && info "Domains: ${DOMAINS[*]:-none}"
info "Rule variant: $RULE_VARIANT"
info "Plugins: ${PLUGINS[*]:-none}"
info "IDEs: ${IDES[*]:-none}"
echo ""

# =============================================================================
# 2. GENERATE AGENTS.md
# =============================================================================
info "Generating AGENTS.md from template..."

# Build tech stack summary
TECH_SUMMARY=""
if [[ " ${STACKS[*]:-} " =~ " backend" ]]; then TECH_SUMMARY="Backend"; fi
if [[ " ${STACKS[*]:-} " =~ " frontend" ]]; then
  [ -n "$TECH_SUMMARY" ] && TECH_SUMMARY="$TECH_SUMMARY + "
  TECH_SUMMARY="${TECH_SUMMARY}Frontend"
fi
if [[ " ${STACKS[*]:-} " =~ " mobile" ]]; then
  [ -n "$TECH_SUMMARY" ] && TECH_SUMMARY="$TECH_SUMMARY + "
  TECH_SUMMARY="${TECH_SUMMARY}Mobile"
fi
[ -z "$TECH_SUMMARY" ] && TECH_SUMMARY="TBD"

# Build package boundaries table rows
PKG_BOUNDARIES=""
if [[ " ${STACKS[*]:-} " =~ " backend" ]]; then
  PKG_BOUNDARIES="| \`src/\` | Backend | \`main\` |"
fi
if [[ " ${STACKS[*]:-} " =~ " frontend" ]]; then
  [ -n "$PKG_BOUNDARIES" ] && PKG_BOUNDARIES="$PKG_BOUNDARIES"$'\n'
  PKG_BOUNDARIES="${PKG_BOUNDARIES}| \`web/\` | Frontend | \`npm run dev\` |"
fi
if [[ " ${STACKS[*]:-} " =~ " mobile" ]]; then
  [ -n "$PKG_BOUNDARIES" ] && PKG_BOUNDARIES="$PKG_BOUNDARIES"$'\n'
  PKG_BOUNDARIES="${PKG_BOUNDARIES}| \`mobile/\` | Mobile | \`npx expo start\` |"
fi
[ -z "$PKG_BOUNDARIES" ] && PKG_BOUNDARIES="| TBD | TBD | TBD |"

# Build commands sections
BACKEND_CMDS="# Add your backend build/run/test commands here"
FRONTEND_CMDS="# Add your frontend build/run/test commands here"
MOBILE_CMDS="# Add your mobile build/run/test commands here"
INFRA_CMDS="# Add your Docker infrastructure commands here"

if [[ " ${STACKS[*]:-} " =~ " backend" ]]; then
  BACKEND_CMDS='```bash
# Build
./gradlew build   # or: dotnet build / mvn package / go build
# Run
./gradlew run     # or: dotnet run / mvn spring-boot:run / go run .
# Test
./gradlew test    # or: dotnet test / mvn test / go test ./...
```'
fi
if [[ " ${STACKS[*]:-} " =~ " frontend" ]]; then
  FRONTEND_CMDS='```bash
# Install dependencies
npm install       # or: yarn / pnpm install
# Run dev server
npm run dev
# Build
npm run build
# Test
npm run test
```'
fi
if [[ " ${STACKS[*]:-} " =~ " mobile" ]]; then
  MOBILE_CMDS='```bash
# Install dependencies
npx expo install
# Start dev server
npx expo start
# Build for Android
npx expo run:android
# Build for iOS
npx expo run:ios
```'
fi

# Build project-specific security
PROJECT_SECURITY=""
if [[ " ${STACKS[*]:-} " =~ " backend" ]]; then
  PROJECT_SECURITY=$'\n'"- Skill path: \`.sumela/rules/backend_standards.md\` — backend-specific security patterns."
fi

# Build dependency flow
DEP_FLOW='```'"$PROJECT_NAME"' → Application → Domain
         ↑
   Infrastructure
```'
if [[ ! " ${STACKS[*]:-} " =~ " backend" ]]; then
  DEP_FLOW="# Define your project dependency flow here"
fi

# Perform template replacements via environment variables (TMPL_ prefix)
export TMPL_PROJECT_NAME="$PROJECT_NAME"
export TMPL_PROJECT_PURPOSE="$PROJECT_PURPOSE"
export TMPL_TECH_STACK_SUMMARY="$TECH_SUMMARY"
export TMPL_INTERACTION_LANGUAGE="$INTERACTION_LANG"
export TMPL_NAMING_LANGUAGE="$NAMING_LANG"
export TMPL_DOCUMENTATION_LANGUAGE="$DOC_LANG"
export TMPL_BACKEND_COMMANDS="$BACKEND_CMDS"
export TMPL_FRONTEND_COMMANDS="$FRONTEND_CMDS"
export TMPL_MOBILE_COMMANDS="$MOBILE_CMDS"
export TMPL_INFRASTRUCTURE_COMMANDS="$INFRA_CMDS"
export TMPL_DEPENDENCY_FLOW="$DEP_FLOW"
export TMPL_PACKAGE_BOUNDARIES="$PKG_BOUNDARIES"
export TMPL_GOVERNANCE_MODE="$GOVERNANCE"
export TMPL_NAMING_CONVENTIONS="# Define your naming conventions here"
export TMPL_TECHNICAL_CONSTRAINTS="# Define your technical constraints here"
export TMPL_PROJECT_SPECIFIC_SECURITY="$PROJECT_SECURITY"

# Non-destructive guard: setup.sh is the deterministic (greenfield-oriented) path and
# does NOT do the brownfield merge that /initSumela does. If the user already has an
# AGENTS.md, back it up rather than silently clobbering it, and point them at the merge.
if [ -f AGENTS.md ] && ! grep -qF "SumelaOS" AGENTS.md 2>/dev/null; then
  AGENTS_BAK="AGENTS.md.bak"; [ -e "$AGENTS_BAK" ] && AGENTS_BAK="AGENTS.md.bak.$(date +%Y%m%d%H%M%S)"
  cp AGENTS.md "$AGENTS_BAK"
  warn "Existing AGENTS.md detected — backed up to $AGENTS_BAK (gitignored). For a proper merge of your existing config, use the /initSumela agent flow (brownfield merge) instead of setup.sh."
fi
render_template AGENTS.md.template AGENTS.md

ok "AGENTS.md generated"

# =============================================================================
# 3. GENERATE RULE_REGISTRY.md
# =============================================================================
info "Generating RULE_REGISTRY.md from template..."

# Build stack scopes
STACK_SCOPES=""
if [[ " ${STACKS[*]:-} " =~ " backend" ]]; then
  STACK_SCOPES="| \`backend\` | \`src/\`, \`*.cs\`, \`*.java\`, \`*.go\`, \`*.py\`, \`api/\`, \`server/\` |"
fi
if [[ " ${STACKS[*]:-} " =~ " frontend" ]]; then
    [ -n "$STACK_SCOPES" ] && STACK_SCOPES="$STACK_SCOPES"$'\n'
    STACK_SCOPES="${STACK_SCOPES}| \`frontend\` | \`web/\`, \`*.tsx\`, \`*.jsx\`, \`*.vue\`, \`*.svelte\` |"
fi
if [[ " ${STACKS[*]:-} " =~ " mobile" ]]; then
    [ -n "$STACK_SCOPES" ] && STACK_SCOPES="$STACK_SCOPES"$'\n'
    STACK_SCOPES="${STACK_SCOPES}| \`mobile\` | \`mobile/\`, \`*.swift\`, \`*.kt\`, \`app/\` |"
fi
[ -z "$STACK_SCOPES" ] && STACK_SCOPES="| \`default\` | All project files |"

# Build stack rules entries
STACK_RULES=""
for stack in ${STACKS[@]+"${STACKS[@]}"}; do
  stack=$(echo "$stack" | tr -d ' ')
  case "$stack" in
    backend)
      STACK_RULES="${STACK_RULES}
<rule activation=\"stack-conditional\" applies_phases=\"planning,implementation,verification,code_review,debugging\" stack=\"backend\">
<name>backend_standards</name>
<description>Use when the task scope includes backend — architecture layers, naming conventions, data access, API design, error handling, testing, security.</description>
<path>.sumela/rules/backend_standards.md</path>
</rule>
"
      ;;
    frontend)
      STACK_RULES="${STACK_RULES}
<rule activation=\"stack-conditional\" applies_phases=\"planning,implementation,verification,code_review,debugging\" stack=\"frontend\">
<name>frontend_standards</name>
<description>Use when the task scope includes frontend — component architecture, state management, styling, accessibility, build tooling, testing.</description>
<path>.sumela/rules/frontend_standards.md</path>
</rule>
"
      ;;
    mobile)
      STACK_RULES="${STACK_RULES}
<rule activation=\"stack-conditional\" applies_phases=\"planning,implementation,verification,code_review,debugging\" stack=\"mobile\">
<name>mobile_standards</name>
<description>Use when the task scope includes mobile — navigation, offline-first, push notifications, platform conventions, performance, testing.</description>
<path>.sumela/rules/mobile_standards.md</path>
</rule>
"
      ;;
  esac
done

# Build domain scopes + domain-conditional rule entries (team-mode taxonomy).
DOMAIN_SCOPES=""
DOMAIN_RULES=""
for dom in ${DOMAINS[@]+"${DOMAINS[@]}"}; do
  dom="$(echo "$dom" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -z "$dom" ] && continue
  dom_slug="$(slugify "$dom")"
  [ -z "$dom_slug" ] && continue
  dom_name="${dom_slug//-/_}_domain"
  [ -n "$DOMAIN_SCOPES" ] && DOMAIN_SCOPES="$DOMAIN_SCOPES"$'\n'
  DOMAIN_SCOPES="${DOMAIN_SCOPES}| \`${dom}\` | Work scoped to the ${dom} domain (from a developer's \`domains:\` or an explicit mention) |"
  DOMAIN_RULES="${DOMAIN_RULES}
<rule activation=\"domain-conditional\" applies_phases=\"all\" domain=\"${dom}\">
<name>${dom_name}</name>
<description>Use when the task scope includes the ${dom} domain — business rules, vocabulary, invariants, and conventions specific to ${dom} (applies across all stacks).</description>
<path>.sumela/rules/domains/${dom_slug}.md</path>
</rule>
"
done
[ -z "$DOMAIN_SCOPES" ] && DOMAIN_SCOPES="| \`(none)\` | No domains configured — add via /onboardSumela or /evolve |"

# Build phase matrix rows (5 columns: Phase | Universal | Phase-conditional | Stack-conditional | Domain-conditional)
PHASE_MATRIX='| `ideation` | engineering_philosophy, identity_and_behavior | architecture_patterns | (load matching stack rules) | (load matching domain rules) |
| `specification` | engineering_philosophy, identity_and_behavior | architecture_patterns | (load matching stack rules) | (load matching domain rules) |
| `planning` | engineering_philosophy, identity_and_behavior | architecture_patterns, operational_excellence_maintenance | (load matching stack rules) | (load matching domain rules) |
| `implementation` | engineering_philosophy, identity_and_behavior | audit_and_output | (load matching stack rules) | (load matching domain rules) |
| `verification` | engineering_philosophy, identity_and_behavior | audit_and_output | (load matching stack rules) | (load matching domain rules) |
| `code_review` | engineering_philosophy, identity_and_behavior | audit_and_output, git_workflow_mandatory_review_protocol | (load matching stack rules) | (load matching domain rules) |
| `branch_finish` | engineering_philosophy, identity_and_behavior | git_workflow_mandatory_review_protocol, operational_excellence_maintenance | (load matching stack rules) | (load matching domain rules) |
| `shipping` | engineering_philosophy, identity_and_behavior | operational_excellence_maintenance | (load matching stack rules) | (load matching domain rules) |
| `debugging` | engineering_philosophy, identity_and_behavior | audit_and_output | (load matching stack rules) | (load matching domain rules) |'

export TMPL_STACK_SCOPES="$STACK_SCOPES"
export TMPL_STACK_RULES="$STACK_RULES"
export TMPL_DOMAIN_SCOPES="$DOMAIN_SCOPES"
export TMPL_DOMAIN_RULES="$DOMAIN_RULES"
export TMPL_PHASE_MATRIX_ROWS="$PHASE_MATRIX"
export TMPL_EXAMPLE_OVERRIDE="backend"

render_template .sumela/RULE_REGISTRY.md.template .sumela/RULE_REGISTRY.md

ok "RULE_REGISTRY.md generated"

# =============================================================================
# 4. COPY RULE TEMPLATES
# =============================================================================
info "Copying rule templates (variant: $RULE_VARIANT)..."

# Map stack name -> template file name (case fn instead of associative array; bash 3.2 compat).
stack_rule_name() {
  case "$1" in
    backend)  echo "backend_standards" ;;
    frontend) echo "frontend_standards" ;;
    mobile)   echo "mobile_standards" ;;
    *)        echo "" ;;
  esac
}

# Copy stack-specific rule templates
for stack in ${STACKS[@]+"${STACKS[@]}"}; do
  stack=$(echo "$stack" | tr -d ' ')
  rule_name="$(stack_rule_name "$stack")"
  if [ -n "$rule_name" ]; then
    src=".sumela/rules/templates/${rule_name}.md.${RULE_VARIANT}"
    dst=".sumela/rules/${rule_name}.md"
    if [ -f "$src" ]; then
      export TMPL_DATE_CREATED="$DATE_CREATED"
      render_template "$src" "$dst"
      ok "Copied $dst"
    else
      warn "Template not found: $src — skipping"
    fi
  else
    warn "No rule template for stack '$stack' — skipping"
  fi
done

# Copy operational_excellence_maintenance (always needed)
OP_SRC=".sumela/rules/templates/operational_excellence_maintenance.md.${RULE_VARIANT}"
OP_DST=".sumela/rules/operational_excellence_maintenance.md"
if [ -f "$OP_SRC" ]; then
  export TMPL_DATE_CREATED="$DATE_CREATED"
  render_template "$OP_SRC" "$OP_DST"
  ok "Copied $OP_DST"
else
  warn "Template not found: $OP_SRC — skipping"
fi

# Copy domain rule templates (team-mode taxonomy). One .empty file per domain; NEVER
# clobber an existing (possibly customized) domain rule — generation is idempotent.
DOMAIN_TMPL=".sumela/rules/templates/domain_standards.md.empty"
for dom in ${DOMAINS[@]+"${DOMAINS[@]}"}; do
  dom="$(echo "$dom" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -z "$dom" ] && continue
  dom_slug="$(slugify "$dom")"
  [ -z "$dom_slug" ] && continue
  dst=".sumela/rules/domains/${dom_slug}.md"
  if [ -f "$dst" ]; then
    info "Domain rule exists, leaving as-is: $dst"
    continue
  fi
  if [ -f "$DOMAIN_TMPL" ]; then
    mkdir -p .sumela/rules/domains
    export TMPL_DATE_CREATED="$DATE_CREATED"
    export TMPL_DOMAIN_NAME="$dom"
    render_template "$DOMAIN_TMPL" "$dst"
    ok "Copied $dst"
  else
    warn "Template not found: $DOMAIN_TMPL — skipping"
  fi
done
unset TMPL_DOMAIN_NAME 2>/dev/null || true

# Prune orphaned domain rules: re-running setup with a NARROWER domain list regenerates
# RULE_REGISTRY.md without the dropped domain, but its .sumela/rules/domains/<slug>.md
# would linger — unregistered — and fail domain parity (blocking commits). Quarantine
# (never delete) such files to the gitignored _migration dir, with a clear warning.
if [ -d .sumela/rules/domains ]; then
  CUR_SLUGS=""
  for dom in ${DOMAINS[@]+"${DOMAINS[@]}"}; do
    dom="$(echo "$dom" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"; [ -z "$dom" ] && continue
    CUR_SLUGS="$CUR_SLUGS $(slugify "$dom")"
  done
  for f in .sumela/rules/domains/*.md; do
    [ -e "$f" ] || continue
    fslug="$(basename "$f" .md)"
    case " $CUR_SLUGS " in
      *" $fslug "*) : ;;                          # still in the taxonomy — keep
      *)
        QDIR=".sumela/_migration/domains-$DATE_CREATED"
        mkdir -p "$QDIR"
        mv "$f" "$QDIR/" 2>/dev/null && \
          warn "Domain '$fslug' is no longer in the taxonomy — quarantined $f to $QDIR/ (gitignored). If unintended, move it back and re-add the domain." ;;
    esac
  done
fi

# =============================================================================
# 5. GENERATE IDE POINTER FILES
# =============================================================================
info "Generating IDE pointer files..."

# Map IDE name -> "dst:template" (case fn instead of associative array; bash 3.2 compat).
ide_file_map() {
  case "$1" in
    claude)    echo "CLAUDE.md:CLAUDE.md.template" ;;
    cursor)    echo ".cursor/rules/00-agent.md:.cursor/rules/00-agent.md.template" ;;
    cline)     echo ".clinerules:.clinerules.template" ;;
    kilo-code) echo ".kilocode/rules.md:.kilocode/rules.md.template" ;;
    trae)      echo ".trae/rules/00-agent.md:.trae/rules/00-agent.md.template" ;;
    opencode)  echo ".opencode/AGENTS.md:.opencode/AGENTS.md.template" ;;
    *)         echo "" ;;
  esac
}

for ide in ${IDES[@]+"${IDES[@]}"}; do
  ide=$(echo "$ide" | tr -d ' ')
  ide_mapping="$(ide_file_map "$ide")"
  if [ -n "$ide_mapping" ]; then
    IFS=':' read -r dst tmpl <<< "$ide_mapping"
    if [ -f "$tmpl" ]; then
      # Ensure parent directory exists
      mkdir -p "$(dirname "$dst")"
      export TMPL_PROJECT_NAME="$PROJECT_NAME"
      render_template "$tmpl" "$dst"
      ok "Generated $dst"
    else
      warn "Template not found: $tmpl — skipping"
    fi
  else
    warn "Unknown IDE: $ide — skipping"
  fi
done

# =============================================================================
# 6. COPY WIKI TEMPLATES
# =============================================================================
info "Copying wiki templates..."

mkdir -p docs/second-brain/wiki
mkdir -p docs/second-brain/wiki/_improvement-queue
mkdir -p docs/second-brain/raw_sources
mkdir -p docs/second-brain/artifacts/plans
mkdir -p docs/second-brain/artifacts/specs

# task.md.template and team-member.md.template are not in this list: they are the format of the files
# `sumela-wiki.sh task` and `team` write, never a page of the wiki.
WIKI_TEMPLATES=(
  "_INDEX.md.template:_INDEX.md"
  "_LOG.md.template:_LOG.md"
  "_SEARCH_INDEX.md.template:_SEARCH_INDEX.md"
  "_SCHEMA.md:_SCHEMA.md"
  "active-project-context.md.template:active-project-context.md"
  "architecture-decisions.md.template:architecture-decisions.md"
)

# Was this wiki already initialized before this run? Pages that must arrive TOGETHER
# with their _INDEX/_SEARCH_INDEX rows can only be created on a fresh wiki: on an
# existing one the keep-guard preserves the old index files, so writing the page here
# would produce exactly the "present but unlinked" orphan that `using-second-brain`
# operation 5 treats as a defect. On an existing wiki that operation creates the page
# AND its rows together, which is the only way to land it linked.
# Pages in LINKED_ON_CREATE are referenced by _INDEX.md / _SEARCH_INDEX.md, so page and rows
# must agree. Decide per page by asking the question that actually matters — do the indexes
# already link it? If they DO, the page must exist or the link dangles. If they do NOT (an
# install that upgraded from before the page shipped, and whose own index files the keep-guard
# preserves), writing it would land it orphaned — unreachable from Tier-3 search — so leave it
# to `using-second-brain` operation 5, which creates the page AND its rows together on the first
# AD write, and also repairs a present-but-unlinked page. Both index files are rendered earlier
# in this same loop, so by the time we get here they are in their final state.
WIKI_PAGES_WRITTEN=0
WIKI_PAGES_KEPT=0
LINKED_ON_CREATE=( "architecture-decisions.md" )

wiki_page_is_linked() {  # $1 = page basename, e.g. architecture-decisions.md
  local slug="${1%.md}"
  grep -qs -- "$slug" docs/second-brain/wiki/_INDEX.md docs/second-brain/wiki/_SEARCH_INDEX.md
}

for entry in "${WIKI_TEMPLATES[@]}"; do
  IFS=':' read -r src_name dst_name <<< "$entry"
  needs_link=false
  for n in "${LINKED_ON_CREATE[@]}"; do [ "$dst_name" = "$n" ] && needs_link=true; done
  src="docs/second-brain/template/wiki/$src_name"
  dst="docs/second-brain/wiki/$dst_name"
  if [ ! -f "$src" ]; then
    warn "Template not found: $src — skipping"
  elif [ ! -f "$dst" ] && [ "$needs_link" = true ] && ! wiki_page_is_linked "$dst_name"; then
    ok "Skipped $dst (indexes do not link it — the first AD write creates page + rows together)"
  elif [ -f "$dst" ] && [ "$dst_name" != "_SCHEMA.md" ]; then
    # Wiki pages accumulate content the framework must never destroy: the sprint
    # state in active-project-context, the AD record whose own rule is "never delete
    # a decision", the _LOG ledger. setup.sh is a documented re-runnable flow, so an
    # unconditional render silently wiped all of it on the second run. _SCHEMA.md is
    # the one exception: it is framework-derived, so it is refreshed (update.sh
    # refreshes it too, with consent).
    WIKI_PAGES_KEPT=$((WIKI_PAGES_KEPT + 1))
    ok "Kept $dst (already present — not overwritten)"
  else
    export TMPL_PROJECT_NAME="$PROJECT_NAME"
    export TMPL_DATE_CREATED="$DATE_CREATED"
    render_template "$src" "$dst"
    WIKI_PAGES_WRITTEN=$((WIKI_PAGES_WRITTEN + 1))
    ok "Copied $dst"
  fi
done

# Improvement queue is a DIRECTORY (one file per signal) — copy its README anchor.
IQ_SRC="docs/second-brain/template/wiki/_improvement-queue/README.md"
IQ_DST="docs/second-brain/wiki/_improvement-queue/README.md"
if [ -f "$IQ_SRC" ]; then
  export TMPL_PROJECT_NAME="$PROJECT_NAME"
  render_template "$IQ_SRC" "$IQ_DST"
  # Counted here because setup.ps1 renders this one inside its wiki loop; without this
  # the two installers would report different page counts for the same install.
  WIKI_PAGES_WRITTEN=$((WIKI_PAGES_WRITTEN + 1))
  ok "Copied $IQ_DST"
else
  warn "Template not found: $IQ_SRC — skipping"
fi

# =============================================================================
# 6b. CONFIGURE .gitattributes (append-only ledger merge; LF for the framework scripts)
# =============================================================================
info "Ensuring .gitattributes union-merge for the append-only log..."
GITATTR_LINE="docs/second-brain/wiki/_LOG.md merge=union"
if [ -f .gitattributes ] && grep -qF "$GITATTR_LINE" .gitattributes; then
  ok ".gitattributes already has the union-merge rule"
else
  {
    # -s (not -f): the redirect creates the file before this runs, so -f would
    # be true even on a brand-new empty file and emit a spurious leading blank.
    [ -s .gitattributes ] && echo ""
    echo "# SumelaOS — append-only ledger: concurrent log appends combine instead of conflicting"
    echo "$GITATTR_LINE"
  } >> .gitattributes
  ok ".gitattributes union-merge rule added"
fi

# LF line ends for the wiki: a CRLF checkout (Git for Windows' default) would make a tool that
# compares lines byte for byte miss one. text=auto, not text: git must leave an image saved under
# the wiki as it is. An existing install gets this line from migration step 0.20.1-02.
GITATTR_WIKI_LINE="docs/second-brain/wiki/** text=auto eol=lf"
if tr -d '\r' < .gitattributes | grep -qxF -- "$GITATTR_WIKI_LINE"; then
  ok ".gitattributes already keeps the wiki on LF line ends"
else
  {
    [ -z "$(tail -c 1 .gitattributes)" ] || echo ""   # end an unterminated last line first
    echo "$GITATTR_WIKI_LINE"
  } >> .gitattributes
  ok ".gitattributes keeps the wiki on LF line ends"
fi

# LF line ends for the framework's own scripts and hooks: a CRLF checkout (Git for Windows'
# default core.autocrlf=true) leaves bash in WSL, Linux or macOS unable to run them (Git Bash
# runs them). The lines are the SINGLE SOURCE scripts/lib/sumela-gitattributes.list, written in
# its order under one marker; setup.ps1 writes the same lines and migration step 0.20.0-02 adds
# them to an existing install. Each line is matched whole (CRs ignored), so a re-run adds nothing
# and a line the project already has is not repeated.
GITATTR_EOL_MARKER="# SumelaOS — LF line ends for framework files: bash in WSL, Linux or macOS cannot run them with CRLF"
_ga_list="$SCRIPT_DIR/lib/sumela-gitattributes.list"
if [ ! -f "$_ga_list" ]; then
  warn "scripts/lib/sumela-gitattributes.list missing — skipping the line-ending rules"
else
  _ga_has() { [ -f .gitattributes ] && tr -d '\r' < .gitattributes | grep -qxF -- "$1"; }
  _ga_missing="$(tr -d '\r' < "$_ga_list" | { grep -vE '^[[:space:]]*(#|$)' || true; } | while IFS= read -r _ga_l; do
    _ga_has "$_ga_l" || printf '%s\n' "$_ga_l"
  done)"
  if [ -z "$_ga_missing" ]; then
    ok ".gitattributes already pins the framework's scripts and hooks to LF"
  else
    if _ga_has "$GITATTR_EOL_MARKER"; then _ga_head=false; else _ga_head=true; fi
    {
      if [ "$_ga_head" = true ]; then
        [ -s .gitattributes ] && echo ""
        echo "$GITATTR_EOL_MARKER"
      elif [ -n "$(tail -c 1 .gitattributes)" ]; then
        echo ""   # the file ends without a newline: end its last line first
      fi
      printf '%s\n' "$_ga_missing"
    } >> .gitattributes
    ok ".gitattributes pins the framework's scripts and hooks to LF ($(printf '%s\n' "$_ga_missing" | wc -l | tr -d ' ') lines added)"
  fi
fi

# =============================================================================
# 6c. CONFIGURE .gitignore (per-developer / runtime artifacts — never commit)
# =============================================================================
info "Ensuring .gitignore covers per-developer / runtime artifacts..."
GITIGNORE_MARKER="# SumelaOS — per-developer / runtime artifacts"
# The managed pattern list is the SINGLE SOURCE shared with update.sh's reconcile
# (scripts/lib/sumela-gitignore.sh), so new entries can't reach fresh installs while
# silently missing on the upgrade path.
_gi_lib="$SCRIPT_DIR/lib/sumela-gitignore.sh"
[ -f "$_gi_lib" ] && . "$_gi_lib"
if ! command -v sumela_gitignore_lines >/dev/null 2>&1; then
  warn "scripts/lib/sumela-gitignore.sh missing — skipping .gitignore artifact seeding"
else
  # First-time: write the grouped, marked block. Guard on the stable marker so re-runs
  # and the framework repo's own .gitignore don't duplicate it.
  if [ ! -f .gitignore ] || ! grep -qF "$GITIGNORE_MARKER" .gitignore; then
    {
      [ -s .gitignore ] && echo ""
      echo "$GITIGNORE_MARKER (never commit)"
      sumela_gitignore_lines
    } >> .gitignore
    ok ".gitignore SumelaOS block added"
  fi
  # Backfill any managed pattern missing — covers upgraded projects whose block
  # predates newer entries. Idempotent (grep -qxF) and order-preserving; never
  # touches the user's own lines. Same list update.sh reconciles against.
  _added=0
  while IFS= read -r _ln; do
    [ -n "$_ln" ] || continue
    grep -qxF "$_ln" .gitignore 2>/dev/null || { printf '%s\n' "$_ln" >> .gitignore; _added=$((_added+1)); }
  done <<EOF
$(sumela_gitignore_lines)
EOF
  [ "$_added" -gt 0 ] && ok ".gitignore backfilled (+$_added managed entr$([ "$_added" -eq 1 ] && echo y || echo ies))" || ok ".gitignore already covers per-developer artifacts"
fi

# Secret-file baseline — never commit credentials. Idempotent via its own marker
# (not a single content line) so all patterns land even when the project already
# ignored `.env`. The pre-commit hook adds a gitleaks scan on top if it's installed.
SECRET_MARKER="# SumelaOS — common secret files"
if [ -f .gitignore ] && grep -qF "$SECRET_MARKER" .gitignore; then
  ok ".gitignore already covers secret files"
else
  {
    [ -s .gitignore ] && echo ""
    echo "$SECRET_MARKER (never commit; see .sumela/rules/security_protocol.md)"
    echo ".env"
    echo ".env.*"
    echo "!.env.example"
    echo "!.env.*.example"
    echo "*.pem"
    echo "*.key"
    echo "*.p12"
    echo "*.pfx"
    echo "*.secret"
    echo "secrets.json"
  } >> .gitignore
  ok ".gitignore secret-file baseline added"
fi

# =============================================================================
# 7. REGISTER MEMORY PLUGINS
# =============================================================================
# One writer for every plugin registration: sumela_registry_register_plugin
# (scripts/lib/sumela-registry.sh, shared with setup-memory.sh) copies the plugin's
# frontmatter description verbatim (the registry <description> is the dispatcher's routing
# surface; scripts/sumela-registry-parity.sh checks it) with bash and awk only (python3 is
# not guaranteed here), through a temp file and a rename, keeping every other byte of the
# registry; it re-reads the entry and records the write in the provenance record.
if [ ${#PLUGINS[@]} -gt 0 ]; then
  info "Registering memory plugins in SKILL_REGISTRY.md..."
  if [ ! -f "$SCRIPT_DIR/lib/sumela-registry.sh" ]; then
    warn "scripts/lib/sumela-registry.sh missing — memory plugins not registered (re-run bootstrap)"
  elif [ ! -f .sumela/SKILL_REGISTRY.md ]; then
    warn ".sumela/SKILL_REGISTRY.md not found — memory plugins not registered"
  else
    # shellcheck source=lib/sumela-registry.sh
    . "$SCRIPT_DIR/lib/sumela-registry.sh"
    for plugin in ${PLUGINS[@]+"${PLUGINS[@]}"}; do
      plugin=$(echo "$plugin" | tr -d ' ')
      if [ ! -f ".sumela/memory-plugins/$plugin/SKILL.md" ]; then
        warn "Plugin SKILL.md not found: .sumela/memory-plugins/$plugin/SKILL.md"
        continue
      fi
      _rc=0; sumela_registry_register_plugin "$PWD" "$plugin" || _rc=$?
      case "$_rc" in
        0) ok "Registered plugin: $plugin" ;;
        5) info "Plugin already registered: $plugin — skipping" ;;      # the shipped registry may list it
        3) warn "Plugin $plugin not registered: its SKILL.md has no one-line frontmatter description" ;;
        4) warn "Plugin $plugin not registered: its name or description cannot be held by the registry (<, >, </description> or </skill>)" ;;
        7) ok "Registered plugin: $plugin"
           warn "Plugin $plugin: the provenance record (.sumela/.last-update.json) was not updated (see the message above)" ;;
        *) warn "Plugin $plugin not registered in .sumela/SKILL_REGISTRY.md (see the message above)" ;;
      esac
    done
    unset _rc
  fi
fi

# =============================================================================
# 7b-memory. BRING UP THE MEMORY RUNTIME (auto-safe + confirm-invasive)
# =============================================================================
# Copying the plugin files isn't enough — the developer would still have to install
# Qdrant/Ollama/graphify by hand. setup-memory.sh closes that: it auto-installs the
# cheap/safe deps (pip) and confirms-and-runs the invasive ones (start Qdrant via
# Docker, pull the Ollama model, install the graphify CLI), leaving no manual homework.
# When it fails (exit not 0: no python3, say), setup says so and names the command that runs it
# again, then goes on: memory is optional, so this is a warning like the other optional parts'
# and setup's exit code stays as it was (setup.ps1 does the same).
if [ ${#PLUGINS[@]} -gt 0 ] && [ -f scripts/setup-memory.sh ] && [ -z "${SUMELA_SKIP_MEMORY_SETUP:-}" ]; then
  MEM_LIST="$(IFS=,; echo "${PLUGINS[*]}")"; MEM_LIST="$(echo "$MEM_LIST" | tr -d ' ')"
  info "Setting up the memory runtime (auto-installs safe deps; asks before invasive steps)..."
  _mem_rc=0
  if [ "$NON_INTERACTIVE" = true ]; then
    # CI/automation: never start services silently — print exact commands instead.
    bash scripts/setup-memory.sh --plugins "$MEM_LIST" --non-interactive || _mem_rc=$?
  else
    bash scripts/setup-memory.sh --plugins "$MEM_LIST" || _mem_rc=$?
  fi
  if [ "$_mem_rc" -ne 0 ]; then
    warn "Memory setup did not finish (setup-memory.sh exited $_mem_rc). Run it again: bash scripts/setup-memory.sh --plugins \"$MEM_LIST\""
  fi
  unset _mem_rc
fi

# =============================================================================
# 7c. INSTALL GIT HOOKS (core.hooksPath — pre-commit validation + memory sync)
# =============================================================================
# Wired whenever the project is a git repo: the pre-commit validation hook is
# useful for everyone, and the post-merge/post-checkout memory hooks self-gate
# (they no-op unless the Qdrant plugin + summaries + a reachable Qdrant exist).
# Logic lives in wire_git_hooks() near the top (shared with the --hooks-only path).
wire_git_hooks

# =============================================================================
# 7d. GOVERNANCE — CODEOWNERS for the agent-control surface (team mode only)
# =============================================================================
if [ "$GOVERNANCE" = "team" ]; then
  info "Ensuring CODEOWNERS covers the agent-control surface (team mode)..."
  CODEOWNERS_FILE=".github/CODEOWNERS"
  CODEOWNERS_MARKER="# SumelaOS agent-control surface"
  if [ -f "$CODEOWNERS_FILE" ] && grep -qF "$CODEOWNERS_MARKER" "$CODEOWNERS_FILE"; then
    ok "CODEOWNERS already covers the agent-control surface"
  else
    mkdir -p .github
    {
      [ -s "$CODEOWNERS_FILE" ] && echo ""
      echo "$CODEOWNERS_MARKER — changes here alter every developer's agent."
      echo "# Replace @OWNER with your team/maintainer handle (e.g. @org/maintainers)."
      echo "/AGENTS.md                          @OWNER"
      echo "/.sumela/rules/                     @OWNER"
      echo "/.sumela/skills/                    @OWNER"
      echo "/.sumela/sumela-prompt.md           @OWNER"
      echo "/.sumela/RULE_REGISTRY.md           @OWNER"
      echo "/.sumela/SKILL_REGISTRY.md          @OWNER"
      echo "/.sumela/git-hooks/                 @OWNER"
      echo "/docs/second-brain/wiki/_SCHEMA.md  @OWNER"
    } >> "$CODEOWNERS_FILE"
    ok "CODEOWNERS updated ($CODEOWNERS_FILE) — replace @OWNER with your handle"
  fi
fi

# =============================================================================
# 7e. CI WORKFLOW — run validate-structure on push/PR (opt-in: --ci / prompt)
# =============================================================================
if [ "$WITH_CI" = true ]; then
  CI_FILE=".github/workflows/sumela-validate.yml"
  if [ -f "$CI_FILE" ]; then
    ok "CI workflow already present ($CI_FILE)"
  else
    info "Adding CI validation workflow ($CI_FILE)..."
    mkdir -p .github/workflows
    cat > "$CI_FILE" <<'YAML'
name: SumelaOS Validate

# Enforces the SumelaOS structure contract on every push / PR. Mirrors
# scripts/validate-structure.sh — the same check the pre-commit hook runs locally.
# Not on GitHub? See docs/second-brain/ADOPTION_GUIDE.md for a GitLab / Azure equivalent.

on:
  push:
    branches: ["**"]
  pull_request:

permissions:
  contents: read

jobs:
  validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Validate SumelaOS structure (+ unfilled placeholders)
        run: bash scripts/validate-structure.sh --check-placeholders
      - name: IDE mirror drift check (no-op unless .sumela/mirrors.conf lists mirrors)
        run: bash scripts/sync-mirrors.sh --check
      - name: Shell script syntax check
        run: |
          set -e
          # Every tracked shell script of the framework, then its hooks (they have no extension).
          git ls-files -z -- 'scripts/*.sh' '.sumela/*.sh' | xargs -0 -n1 bash -n
          for h in .sumela/git-hooks/*; do
            case "${h##*/}" in *.*) ;; *) bash -n "$h" ;; esac
          done
      - name: PowerShell script parse check
        shell: pwsh
        run: |
          # git ls-files: on Linux, Get-ChildItem -Recurse never enters a dot-directory such as .sumela/.
          $bad = 0
          git -c core.quotepath=off ls-files -- '*.ps1' | ForEach-Object {
            $file = Join-Path $PWD $_; $tokens = $null; $errs = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$errs)
            if ($errs) { Write-Host "::error::Parse errors in $file"; $errs | ForEach-Object { Write-Host "  $($_.Extent.StartLineNumber): $($_.Message)" }; $bad = 1 }
          }
          if ($bad) { exit 1 } else { Write-Host "PowerShell scripts parse clean." }
YAML
    ok "CI workflow added — GitHub Actions; delete it if you use other CI (GitLab/Azure: see ADOPTION_GUIDE)"
  fi
fi

# =============================================================================
# 7f. SYNC ORG-SHARED RULES (monorepo — no-op unless .sumela-shared/rules/ exists)
# =============================================================================
if [ -f scripts/sync-shared-rules.py ] && have_python; then
  shr_out="$(python3 scripts/sync-shared-rules.py --check 2>&1)"
  case "$shr_out" in
    *"no .sumela-shared/rules"*) : ;;   # not a shared-rules monorepo — silent
    *)
      info "Syncing org-shared rules from .sumela-shared/rules/ ..."
      python3 scripts/sync-shared-rules.py | sed 's/^/  /'
      ok "Org-shared rules synced + registered (universal)." ;;
  esac
fi

# =============================================================================
# 8. RUN VALIDATION
# =============================================================================
echo ""
info "Running structure validation..."
echo ""

VALIDATION_FAILED=false
if bash scripts/validate-structure.sh --check-placeholders --post-setup; then
  echo ""
  ok "Validation passed"
else
  echo ""
  warn "Validation had failures — review output above"
  VALIDATION_FAILED=true
fi

# =============================================================================
# 9. SUMMARY
# =============================================================================
echo ""
echo "${BOLD}=== Setup Complete ===${RESET}"
echo ""
echo "  Project:    $PROJECT_NAME"
echo "  Purpose:    $PROJECT_PURPOSE"
echo "  Governance: $GOVERNANCE"
echo "  Stacks:     ${STACKS[*]:-none}"
echo "  Rule variant: $RULE_VARIANT"
echo "  Plugins:    ${PLUGINS[*]:-none}"
echo "  IDEs:       ${IDES[*]:-none}"
echo ""
echo "  Files generated:"
echo "    - AGENTS.md"
echo "    - .sumela/RULE_REGISTRY.md"
echo "    - .sumela/rules/ (stack-specific rules)"
if [ "$WIKI_PAGES_KEPT" -gt 0 ]; then
  echo "    - docs/second-brain/wiki/ ($WIKI_PAGES_WRITTEN written, $WIKI_PAGES_KEPT kept)"
else
  echo "    - docs/second-brain/wiki/ ($WIKI_PAGES_WRITTEN wiki pages)"
fi
[ ${#IDES[@]} -gt 0 ] && echo "    - IDE pointer files"
[ ${#PLUGINS[@]} -gt 0 ] && echo "    - SKILL_REGISTRY.md (plugins appended)"
[ "$HOOKS_WIRED" = true ] && echo "    - git hooks wired (core.hooksPath = .sumela/git-hooks; pre-commit validation)"
[ "$GOVERNANCE" = "team" ] && echo "    - .github/CODEOWNERS (agent-control surface — replace @OWNER)"
[ "$WITH_CI" = true ] && echo "    - .github/workflows/sumela-validate.yml (CI structure check)"
echo ""
echo "  Next steps:"
echo "    1. Edit AGENTS.md — fill in project-specific commands and conventions"
echo "    2. Edit .sumela/rules/*.md — customize stack standards"
echo "    3. Edit docs/second-brain/wiki/active-project-context.md — add current sprint"
echo "    4. Review .sumela/RULE_REGISTRY.md — adjust stack scopes if needed"
[ ${#PLUGINS[@]} -gt 0 ] && echo "    5. Install plugin dependencies: pip install -r .sumela/memory-plugins/*/requirements.txt"
echo ""

# Exit non-zero if our own validation failed — otherwise the "Setup Complete" banner
# masks a broken project (e.g. a registered rule whose file is missing), and the user
# only discovers it when the pre-commit hook blocks their next commit.
if [ "$VALIDATION_FAILED" = true ]; then
  err "Setup finished but structure validation FAILED — fix the issues listed above before committing (the pre-commit hook will otherwise block you)."
  exit 1
fi
