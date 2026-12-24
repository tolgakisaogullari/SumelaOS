#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# sumela-claude-settings.sh - add, look up or remove ONE Claude Code permission rule (v0.20.1+):
# the one that lets a session run the wiki digest (contract STEP 2) without an approval prompt.
# Claude Code only, opt-in. Twin: sumela-claude-settings.ps1, with the same output and exit codes.
#
# THE USER DECIDES. A permission rule widens what an agent may do without asking, so an agent may
# not add one on its own judgement: --add-rule writes nothing and prints the exact rule, the file
# and what the rule allows. An agent shows the user those lines, waits for their yes to exactly
# that, and only then runs the command again with --confirmed-by-user. The flag is a statement
# about the user, not a formality: no tool can check it, and passing it without that yes is adding
# a permission behind the user's back. Offer the rule only when the digest command prompted.
#
# Usage (from inside the project):
#   bash scripts/sumela-claude-settings.sh --add-rule <id> [--target <worktree>] [--confirmed-by-user]
#   bash scripts/sumela-claude-settings.sh --has-rule <id> [--target <worktree>]      prints yes or no
#   bash scripts/sumela-claude-settings.sh --remove-rule <id> [--target <worktree>]
#
# <id>: a fixed template, never free text:
#   wiki-digest-bash   Bash(bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh digest:*)
#   wiki-digest-pwsh   not in this release (exit 3): Claude Code documents PowerShell(...) rules, but
#                      nobody has yet seen one match this command in a session
#
# WHAT THE RULE ALLOWS: that command with any options after "digest", from a directory holding that
# path. Claude Code checks each part of a compound command and each redirect target on its own, so
# nothing chained to it is covered. The rule names a script by its path, not its content: whoever
# can change that file (an agent that may edit files too) changes what runs without a prompt.
#
# THE FILE: .claude/settings.local.json of the main checkout: where Claude Code (2.1.211+) reads
# local settings for the whole repository, every worktree included. On Windows it reads them beside
# .claude/settings.json, so for an install in a subdirectory the file is in the main checkout's copy
# of that directory. --target <worktree>: that worktree's own file, which older versions read for a
# session started there. Never ~/.claude, never a settings.json, never another repository.
#
# SAFETY. Exit 3, nothing changed, when: the file is tracked by git; it, or .claude, is a symbolic
# link or no regular file or directory; it is not plain strict JSON (UTF-8 without a BOM, no
# duplicate key, at most 256 KiB and 64 levels), or permissions is no object, or permissions.allow
# no list of strings; there is no python3 to parse it (then: /permissions in Claude Code).
# The edit is one splice in permissions.allow: every other byte stays, order and layout included.
# It goes to a new file beside it (mode kept; 0600 for a new one), is parsed again, and replaces the
# file by a rename, unless the file changed meanwhile. --remove-rule takes out exactly that string and
# nothing else (an "allow": [] it leaves is harmless). No value of the file is ever printed.
#
# Exit: 0 done, or nothing to do; 1 internal error; 2 usage (an unknown id included); 3 refused, or
# shown and waiting for the user's yes: nothing changed. bash 3.2 compatible.
# -----------------------------------------------------------------------------
set -u
unset CDPATH GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX

say()    { printf '%s\n' "$*"; }
err()    { printf 'claude-settings: %s\n' "$*" >&2; }
refuse() { err "$*. Nothing was changed."; exit 3; }
usage()  {
  err "$1"
  say "usage: sumela-claude-settings --add-rule|--has-rule|--remove-rule wiki-digest-bash [--target <worktree>] [--confirmed-by-user]" >&2
  exit 2
}

MODE="" ID="" TARGET="" CONFIRMED=false
while [ $# -gt 0 ]; do
  case "$1" in
    --add-rule|--has-rule|--remove-rule)
      [ -z "$MODE" ] || usage "one of --add-rule, --has-rule and --remove-rule"
      [ $# -ge 2 ] || usage "$1 needs a rule id"
      MODE="${1#--}"; MODE="${MODE%-rule}"; ID="$2"; shift 2 ;;
    --target)
      [ -z "$TARGET" ] && [ $# -ge 2 ] && [ -n "$2" ] || usage "--target needs one worktree"
      TARGET="$2"; shift 2 ;;
    --confirmed-by-user) CONFIRMED=true; shift ;;
    *) usage "unknown argument" ;;
  esac
done
[ -n "$MODE" ] || usage "one of --add-rule, --has-rule and --remove-rule"
[ "$MODE" = add ] || [ "$CONFIRMED" = false ] || usage "--confirmed-by-user goes with --add-rule"
SCRIPT_REL=.sumela/skills/using-second-brain/scripts/sumela-wiki.sh
RULE="Bash(bash $SCRIPT_REL digest:*)"
case "$ID" in
  wiki-digest-bash) ;;
  wiki-digest-pwsh) refuse "wiki-digest-pwsh is not in this release: its form is not verified in a session. Add a rule with /permissions in Claude Code instead" ;;
  *) usage "unknown rule id: only wiki-digest-bash" ;;
esac

# --- The target file -----------------------------------------------------------------------------
g() { git -c core.fsmonitor=false -c core.hooksPath=/dev/null/none "$@" 2>/dev/null; }
ROOT="$(pwd -P)"
while [ ! -d "$ROOT/.sumela" ]; do
  [ "$ROOT" != / ] && [ "$ROOT" != // ] || refuse "no .sumela/ found from here upward"
  ROOT="$(dirname "$ROOT")"
done
[ "$MODE" != add ] || [ -f "$ROOT/$SCRIPT_REL" ] || refuse "this install has no $SCRIPT_REL, so the rule would name nothing"
PREFIX="$(g -C "$ROOT" rev-parse --show-prefix)" && COMMON="$(g -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)" ||
  refuse "not a git work tree, so a tracked settings file could not be told"
if [ -n "$TARGET" ]; then
  BASE="$(g -C "$TARGET" rev-parse --show-toplevel)" && [ -n "$BASE" ] &&
    [ "$(g -C "$TARGET" rev-parse --path-format=absolute --git-common-dir)" = "$COMMON" ] ||
    refuse "--target is no worktree of this repository"
else
  BASE="${COMMON%/.git}"
  [ "$BASE" != "$COMMON" ] && [ "$(g -C "$BASE" rev-parse --show-toplevel)" = "$BASE" ] ||
    refuse "the main checkout cannot be told here; name a worktree with --target"
fi
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) [ -z "$PREFIX" ] || BASE="$BASE/${PREFIX%/}"; [ -d "$BASE" ] || refuse "the main checkout has no copy of this install's directory" ;;
esac
case "$BASE" in *[[:cntrl:]]*) refuse "the checkout's path holds a control character" ;; esac
DIR="$BASE/.claude" FILE="$BASE/.claude/settings.local.json"
for h in "${HOME:-}" "${USERPROFILE:-}"; do
  [ -z "$h" ] || ! [ "$BASE" -ef "$h" ] || refuse "that is the home directory's .claude, which holds for every project"
done
[ -z "${CLAUDE_CONFIG_DIR:-}" ] || ! [ "$DIR" -ef "$CLAUDE_CONFIG_DIR" ] || refuse "that is Claude Code's own configuration directory, which holds for every project"
[ ! -L "$DIR" ] || refuse "$DIR is a symbolic link"
[ ! -e "$DIR" ] || [ -d "$DIR" ] || refuse "$DIR is no directory"
[ ! -L "$FILE" ] || refuse "$FILE is a symbolic link"
[ ! -e "$FILE" ] || [ -f "$FILE" ] || refuse "$FILE is no regular file"
if [ "$MODE" != has ]; then
  if [ -d "$DIR" ]; then
    [ "$(g -C "$DIR" rev-parse --show-toplevel)" = "$(g -C "$BASE" rev-parse --show-toplevel)" ] || refuse "$DIR belongs to another git repository"
  fi
  tracked="$(g -C "$BASE" ls-files -- ':(icase).claude/settings.local.json')" || refuse "git cannot say whether $FILE is tracked"
  [ -z "$tracked" ] || refuse "$FILE is tracked by git, so a rule in it would reach everyone who pulls"
fi

# --- The JSON ------------------------------------------------------------------------------------
if ! python3 -I -c 'import json' </dev/null >/dev/null 2>&1; then
  refuse "no JSON parser (python3). Look at or add the rule with /permissions in Claude Code: $RULE"
fi
json() {  # json has|check|add|remove: prints yes or no (has, check), or why it refuses (exit 3)
  SUMELA_RULE="$RULE" PYTHONUTF8=1 python3 -I - "$1" "$FILE" <<'PY'
import json, os, re, stat, sys
from json.decoder import scanstring

mode, path = sys.argv[1], sys.argv[2]
rule = os.environ["SUMELA_RULE"]
quoted = json.dumps(rule)
MAX_BYTES, MAX_DEPTH = 256 * 1024, 64


class No(Exception):
    pass


def bad(*_):
    raise ValueError


def pairs(items):
    out = dict(items)
    if len(out) != len(items):
        raise No("holds a key twice in one object")
    return out


def deep(v, d=1):
    if isinstance(v, (dict, list)):
        if d > MAX_DEPTH:
            raise No("is nested too deeply")
        for x in v.values() if isinstance(v, dict) else v:
            deep(x, d + 1)


def ws(t, i):
    return re.compile(r"[ \t\r\n]*").match(t, i).end()


def children(t, i):
    """The members or elements of the container at t[i]: (key, start, value start, value end)."""
    dec, obj, close = json.JSONDecoder(), t[i] == "{", "}" if t[i] == "{" else "]"
    out, i = [], ws(t, i + 1)
    while t[i] != close:
        start, key = i, None
        if obj:
            key, i = scanstring(t, i + 1)
            i = ws(t, ws(t, i) + 1)
        val, end = i, dec.raw_decode(t, i)[1]
        out.append((key, start, val, end))
        i = ws(t, end)
        if t[i] == ",":
            i = ws(t, i + 1)
    return out


def load(raw):
    if len(raw) > MAX_BYTES:
        raise No("is over 256 KiB")
    if raw[:3] == b"\xef\xbb\xbf":
        raise No("starts with a byte-order mark")
    try:
        t = raw.decode("utf-8")
        data = json.loads(t, object_pairs_hook=pairs, parse_constant=bad)
        deep(data)
    except (ValueError, RecursionError):
        raise No("is not valid JSON")
    if not isinstance(data, dict):
        raise No("is no JSON object")
    perm = data.get("permissions", {})
    if not isinstance(perm, dict):
        raise No('holds a "permissions" that is no object')
    allow = perm.get("allow", [])
    if not isinstance(allow, list) or not all(isinstance(x, str) for x in allow):
        raise No('holds a "permissions.allow" that is no list of strings')
    return t, data, allow


def append(t, i, new):
    """t with <new> as the last member or element of the container at t[i], laid out as the last one."""
    kids = children(t, i)
    if not kids:
        return t[:i + 1] + new + t[i + 1:]
    start, end = kids[-1][1], kids[-1][3]
    gap = start
    while t[gap - 1] in " \t\r\n":
        gap -= 1
    return t[:end] + "," + t[gap:start] + new + t[end:]


def find(t, i, key):
    return next((k[2] for k in children(t, i) if k[0] == key), None)


def added(t):
    top = ws(t, 0)
    perm = find(t, top, "permissions")
    if perm is None:
        return append(t, top, '"permissions": {"allow": [' + quoted + "]}")
    allow = find(t, perm, "allow")
    if allow is None:
        return append(t, perm, '"allow": [' + quoted + "]")
    return append(t, allow, quoted)


def removed(t):
    while True:
        allow = find(t, find(t, ws(t, 0), "permissions"), "allow")
        kids = children(t, allow)
        n = next((k for k, c in enumerate(kids) if json.loads(t[c[2]:c[3]]) == rule), None)
        if n is None:
            return t
        if len(kids) == 1:
            t = t[:allow + 1] + t[ws(t, kids[0][3]):]
        elif n + 1 < len(kids):
            t = t[:kids[n][1]] + t[kids[n + 1][1]:]
        else:
            t = t[:kids[n - 1][3]] + t[kids[n][3]:]


def read():
    try:
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_BINARY", 0))
    except FileNotFoundError:
        return None, None
    with os.fdopen(fd, "rb") as fh:
        return fh.read(MAX_BYTES + 1), stat.S_IMODE(os.fstat(fh.fileno()).st_mode)


def main():
    raw, perms = read()
    if raw is None:
        t, data, allow = "", {}, []
    else:
        t, data, allow = load(raw)
    if mode in ("has", "check"):
        return "yes" if rule in allow else "no"
    if mode == "add":
        if raw is None:
            new = '{\n  "permissions": {\n    "allow": [\n      ' + quoted + "\n    ]\n  }\n}\n"
        else:
            new = added(t)
        data.setdefault("permissions", {})["allow"] = allow + [rule]
    else:
        new = removed(t)
        data["permissions"]["allow"] = [x for x in allow if x != rule]
    out = new.encode("utf-8")
    if load(out)[1] != data:
        raise RuntimeError("the edited text does not read back as expected")
    tmp = os.path.join(os.path.dirname(path), ".sumela-settings.%d" % os.getpid())
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_BINARY", 0), 0o600)
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(out)
            fh.flush()
            os.fsync(fh.fileno())
        if perms is not None:
            os.chmod(tmp, perms)
        if os.path.islink(path) or read()[0] != raw:
            raise No("changed while it was edited; run this again")
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise
    if read()[0] != out:
        raise RuntimeError("the file does not read back as written")
    return "done"


try:
    said, code = main(), 0
except No as e:
    said, code = str(e), 3
except Exception as e:  # the type only: a message could quote the file
    said, code = type(e).__name__, 1
sys.stdout.buffer.write(said.encode("ascii") + b"\n")
sys.exit(code)
PY
}
edit() {  # edit <mode> -> SAID; leaves on a refusal or an error
  SAID="$(json "$1")"
  case $? in
    0) ;;
    3) refuse "$FILE $SAID" ;;
    *) err "editing or reading $FILE failed (${SAID:-python3 stopped})"; exit 1 ;;
  esac
}
q() { case "$1" in *[!A-Za-z0-9_./:+-]*) printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;; *) printf '%s' "$1" ;; esac; }
CMD="bash scripts/sumela-claude-settings.sh" AT=""
[ -z "$TARGET" ] || AT=" --target $(q "$TARGET")"
ignored_note() {
  g -C "$BASE" check-ignore -q -- .claude/settings.local.json ||
    say "note: git does not ignore this file here. Never commit it: the rule would reach everyone who pulls."
}

edit check
case "$MODE" in
  has) say "$SAID" ;;
  add)
    if [ "$SAID" = yes ]; then say "claude-settings: the rule is there already; nothing was changed"; say "  file: $FILE"; exit 0; fi
    if [ "$CONFIRMED" = false ]; then
      say "claude-settings: NOTHING IS WRITTEN YET. This is a permission for Claude Code, and the user decides on it, not the agent."
      say "  file:   $FILE$([ -e "$FILE" ] || printf ' (new)')"
      say "  adds:   one line in permissions.allow, and nothing else:"
      say "          $RULE"
      say "  allows: Claude Code runs that command, with any options after \"digest\", without asking you."
      say "          The rule goes by the script's path: it also covers a version of the script that someone, or an agent, changed."
      say "  undo:   $CMD --remove-rule $ID$AT"
      ignored_note
      say "Agent: show the user these lines and wait. Only after their yes to exactly this, run:"
      say "  $CMD --add-rule $ID$AT --confirmed-by-user"
      exit 3
    fi
    made=false
    if [ ! -d "$DIR" ]; then mkdir "$DIR" 2>/dev/null || { err "cannot create $DIR"; exit 1; }; made=true; fi
    trap '[ "$made" = false ] || rmdir "$DIR" 2>/dev/null' EXIT      # an empty directory only
    edit add
    say "claude-settings: added one permission rule for Claude Code, as the user decided"
    say "  file: $FILE"
    say "  rule: $RULE"
    say "  undo: $CMD --remove-rule $ID$AT"
    ignored_note ;;
  remove)
    if [ "$SAID" = no ]; then say "claude-settings: the rule is not there; nothing was changed"; say "  file: $FILE"; exit 0; fi
    edit remove
    say "claude-settings: removed the rule; Claude Code asks again before that command"
    say "  file: $FILE"
    say "  rule: $RULE" ;;
esac
exit 0
