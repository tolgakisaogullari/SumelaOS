#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_claude_settings.sh - scripts/sumela-claude-settings.sh (R1-30): the one permission
# rule for the wiki digest, added on the user's word only. Fixtures only, HOME a scratch directory.
#   t_nothing_without_the_user      --add-rule shows the rule, the file and the undo, and writes nothing
#   t_exactly_one_narrow_rule       a new file holds that one rule, mode 0600
#   t_merge_keeps_other_keys_and_order   the edit is one inserted text, every other byte as before, in
#                                   every layout; the file's mode is kept; --remove-rule gives the
#                                   old bytes back
#   t_idempotent                    twice changes nothing; removing twice neither
#   t_malformed_json_no_write       invalid or unusual JSON: exit 3, the bytes untouched
#   t_tracked_target_refused, t_links_refused, t_home_refused
#   t_target                        the main checkout's file from a worktree; --target; a foreign repository
#   t_no_parser_refuses             no python3: exit 3, naming /permissions
#   t_unknown_rule_id_refused       free text and unknown ids: exit 2; wiki-digest-pwsh: exit 3
#   t_canary_value_never_printed    no value of the file in any output, errors included
#   t_same_as_powershell            the twins agree on output, exit code and bytes (needs pwsh)
# Run:  bash tests/test_claude_settings.sh     Exit 0 = passed, 1 = a failure.
# -----------------------------------------------------------------------------
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)" && [ -d "$WORK" ] || { echo "FAIL: mktemp"; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)"
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX CLAUDE_CONFIG_DIR USERPROFILE
export HOME="$WORK/home"; mkdir -p "$HOME"
PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1"; printf '      expected: %s\n      got:      %s\n' "$2" "$3"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1"; printf '      wanted: %s\n      in: %s\n' "$3" "$2" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" ;; *) ok "$1" ;; esac; }

WREL=.sumela/skills/using-second-brain/scripts/sumela-wiki.sh
RULE="Bash(bash $WREL digest:*)"
ID=wiki-digest-bash
mk() {  # <dir>: an install in a git repository that ignores .claude/
  mkdir -p "$1/scripts" "$1/${WREL%/*}"
  cp "$REPO_ROOT/scripts/sumela-claude-settings.sh" "$REPO_ROOT/scripts/sumela-claude-settings.ps1" "$1/scripts/"
  printf 'exit 0\n' > "$1/$WREL"; printf '.claude/\n' > "$1/.gitignore"
  git -C "$1" init -q -b main; git -C "$1" config user.email t@example.com; git -C "$1" config user.name Test
  git -C "$1" add -A; git -C "$1" -c commit.gpgsign=false commit -qm init
}
cs() { OUT="$(cd "$I" && bash scripts/sumela-claude-settings.sh "$@" 2>&1)"; RC=$?; }
sum() { cksum < "$1"; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
I="$WORK/a"; mk "$I"; F="$I/.claude/settings.local.json"

echo "t_nothing_without_the_user"
cs --add-rule $ID
same "exit 3" 3 "$RC"
same "nothing is written, .claude included" no "$([ -e "$I/.claude" ] && echo yes || echo no)"
has "it says so, and who decides" "$OUT" "NOTHING IS WRITTEN YET. This is a permission for Claude Code, and the user decides on it, not the agent."
has "the exact rule" "$OUT" "          $RULE"
has "the file" "$OUT" "file:   $F (new)"
has "the undo" "$OUT" "undo:   bash scripts/sumela-claude-settings.sh --remove-rule $ID"
has "it holds everywhere in the repository" "$OUT" "in every worktree and on every branch of this repository"
has "...and an unreviewed branch's script and lib/ run" "$OUT" "On a branch you did not review, that branch's
          sumela-wiki.sh and its lib/ files run without asking"
has "what an agent has to do" "$OUT" "Only after their yes to exactly this, run:"
cs --has-rule $ID; same "--has-rule: no" "0 no" "$RC $OUT"
cs --has-rule $ID --confirmed-by-user; same "the flag belongs to --add-rule" 2 "$RC"

echo "t_exactly_one_narrow_rule"
cs --add-rule $ID --confirmed-by-user
same "exit 0" 0 "$RC"
has "the output names the rule" "$OUT" "rule: $RULE"
same "the file holds that rule and nothing else" "{\"permissions\": {\"allow\": [\"$RULE\"]}}" "$(python3 -I -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))))' "$F")"
same "mode 0600" 600 "$(mode "$F")"
same "nothing else in .claude" settings.local.json "$(ls -A "$I/.claude")"
hasnt "an ignored file: no note" "$OUT" "note:"
cs --has-rule $ID; same "--has-rule: yes" "0 yes" "$RC $OUT"

echo "t_idempotent"
S="$(sum "$F")"; cs --add-rule $ID --confirmed-by-user
same "again: exit 0, the same bytes" "0 $S" "$RC $(sum "$F")"
cs --remove-rule $ID; same "removed: exit 0" 0 "$RC"
has "...from this file only" "$OUT" "removed the rule from this file"
has "...another rule may still allow it" "$OUT" "may still allow the command: /permissions in Claude Code shows them."
hasnt "...no claim that it asks again" "$OUT" "asks again"
cs --has-rule $ID; same "...and gone" no "$OUT"
S="$(sum "$F")"; cs --remove-rule $ID; same "removing again: exit 0, the same bytes" "0 $S" "$RC $(sum "$F")"

echo "t_merge_keeps_other_keys_and_order"
n=0
layout() {  # <label> <text> <the text the edit inserts> [<bytes back after the removal: yes>]
  n=$((n + 1)); printf '%s' "$2" > "$F"; chmod 640 "$F"
  cs --add-rule $ID --confirmed-by-user; same "$1: exit 0" 0 "$RC"
  if WANT="$3" python3 -I - "$F" "$2" <<'PY'
import json, os, sys
new, old, ins = open(sys.argv[1], newline="", encoding="utf-8").read(), sys.argv[2], os.environ["WANT"]
i = new.find(ins)
assert i >= 0 and new[:i] + new[i + len(ins):] == old, new
json.loads(new)
PY
  then ok "$1: one insertion, every other byte kept"; else bad "$1: one insertion, every other byte kept"; fi
  same "$1: the mode is kept" 640 "$(mode "$F")"
  cs --remove-rule $ID
  [ "${4:-yes}" != yes ] || same "$1: --remove-rule gives the old bytes back" "$2" "$(cat "$F")"
}
DEEP='{"z":1.50,"a":"2026-12-01T00:00:00Z","hooks":{"x":[{"y":[{"k":[1,[2,[3]]]}]}]},"permissions":{"deny":["Bash(rm *)"],"allow":["Bash(ls:*)"],"ask":[]},"env":{"b":"\u00e9","B":"x"}}'
layout "one line" "$DEEP" ",\"$RULE\""
layout "indented" "$(printf '{\n  "model": "m",\n  "permissions": {\n    "allow": [\n      "A",\n      "Bash(bash x)"\n    ],\n    "deny": []\n  },\n  "zeta": 0\n}')" "$(printf ',\n      "%s"' "$RULE")"
layout "CRLF and tabs" "$(printf '{\r\n\t"permissions": {\r\n\t\t"allow": [\r\n\t\t\t"A"\r\n\t\t]\r\n\t}\r\n}')" "$(printf ',\r\n\t\t\t"%s"' "$RULE")"
layout "an empty allow" '{"permissions":{"allow":[]},"q":null}' "\"$RULE\""
layout "no allow" "$(printf '{\n  "permissions": {\n    "deny": ["X"]\n  }\n}')" "$(printf ',\n    "allow": ["%s"]' "$RULE")" no
layout "no permissions" "$(printf '{\n  "env": {"allow": ["no"]}\n}')" "$(printf ',\n  "permissions": {"allow": ["%s"]}' "$RULE")" no
layout "an empty object" '{}' "\"permissions\": {\"allow\": [\"$RULE\"]}" no
printf '{"permissions":{"allow":["%s","A","%s","B","%s"]}}' "$RULE" "$(printf '%s' "$RULE" | sed 's/B/\\u0042/')" "$RULE" > "$F"
cs --remove-rule $ID; same "every copy of that string goes, however escaped, and no other rule" '{"permissions":{"allow":["A","B"]}}' "$(cat "$F")"
printf '{"permissions":{"allow":["Bash(bash %s:*)"]}}' "$WREL" > "$F"; S="$(sum "$F")"
cs --remove-rule $ID; same "a wider rule of the user's is not ours: untouched" "0 $S" "$RC $(sum "$F")"

echo "t_malformed_json_no_write"
refused() {  # <label> <printf text> <why>
  printf "$2" > "$F"; local s; s="$(sum "$F")"
  cs --add-rule $ID --confirmed-by-user
  same "$1: exit 3, untouched, nothing left beside it" "3 $s settings.local.json" "$RC $(sum "$F") $(ls -A "$I/.claude")"
  has "$1: why" "$OUT" "$3"
}
refused "cut off"        '{"permissions": {"allow": ["A"' "is not valid JSON"
refused "empty"          ''                               "is not valid JSON"
refused "a comment"      '{ // x\n}'                      "is not valid JSON"
refused "a trailing comma" '{"a":[1,]}'                   "is not valid JSON"
refused "two values"     '{} {}'                          "is not valid JSON"
refused "NaN"            '{"a":NaN}'                      "is not valid JSON"
refused "not UTF-8"      '{"a":"\377"}'                   "is not valid JSON"
refused "a raw control character" '{"a":"\001"}'          "is not valid JSON"
refused "a BOM"          '\357\273\277{}'                 "starts with a byte-order mark"
refused "a key twice"    '{"permissions":{"allow":[]},"permissions":{}}' "holds a key twice"
refused "an array"       '[]'                             "is no JSON object"
refused "permissions no object" '{"permissions":[]}'      'holds a "permissions" that is no object'
refused "allow a string" '{"permissions":{"allow":"A"}}'  "is no list of strings"
refused "allow with a number" '{"permissions":{"allow":["A",1]}}' "is no list of strings"
refused "too deep"       "{\"a\":$(printf '[%.0s' $(seq 70))$(printf ']%.0s' $(seq 70))}" "is nested too deeply"
python3 -I -c 'print("{\"a\":\"" + "x" * 270000 + "\"}")' > "$F"; cs --add-rule $ID --confirmed-by-user; has "over 256 KiB" "$RC $OUT" "is over 256 KiB"

echo "t_tracked_target_refused"
printf '{}\n' > "$F"; git -C "$I" add -f .claude/settings.local.json; S="$(sum "$F")"
for a in "--add-rule $ID --confirmed-by-user" "--add-rule $ID" "--remove-rule $ID"; do
  cs $a; same "$a: exit 3, untouched" "3 $S" "$RC $(sum "$F")"; has "...why" "$OUT" "is tracked by git"
done
has "removal has its own words" "$OUT" "take the line out with /permissions in Claude Code or by hand"
hasnt "...not those of an addition" "$OUT" "a rule in it would reach"
mkdir "$WORK/empty"; git -C "$WORK/empty" init -q
for v in GIT_LITERAL_PATHSPECS=1 GIT_NOGLOB_PATHSPECS=1 GIT_GLOB_PATHSPECS=1 GIT_ICASE_PATHSPECS=1 GIT_INDEX_FILE="$WORK/none" GIT_DIR="$WORK/empty/.git" \
         GIT_WORK_TREE="$WORK/empty" GIT_COMMON_DIR="$WORK/empty/.git" GIT_CEILING_DIRECTORIES="$I" GIT_CONFIG_PARAMETERS="'core.worktree=$WORK/empty'"; do
  OUT="$(cd "$I" && env "$v" bash scripts/sumela-claude-settings.sh --add-rule $ID --confirmed-by-user 2>&1)"; RC=$?
  has "${v%%=*} does not blind the guard" "$RC $(sum "$F") $OUT" "3 $S claude-settings: $F is tracked by git"
done
cp "$I/.git/index" "$WORK/index"; printf 'broken' > "$I/.git/index"
cs --add-rule $ID --confirmed-by-user; has "git cannot answer: refused" "$RC $(sum "$F") $OUT" "3 $S claude-settings: git cannot say whether"
cp "$WORK/index" "$I/.git/index"
git -C "$I" rm -q --cached .claude/settings.local.json
printf '' > "$I/.gitignore"; cs --add-rule $ID; has "a file git does not ignore: a note" "$OUT" "note: git does not ignore this file here. Never commit it"
printf '.claude/\n' > "$I/.gitignore"

echo "t_links_refused"
rm "$F"; printf '{}\n' > "$WORK/elsewhere.json"
if ln -s "$WORK/elsewhere.json" "$F" 2>/dev/null && [ -L "$F" ]; then
  cs --add-rule $ID --confirmed-by-user; has "the file a link" "$RC $OUT" "3 claude-settings: $F is a symbolic link"
  rm "$F"; rmdir "$I/.claude"; mkdir "$WORK/dotclaude"; ln -s "$WORK/dotclaude" "$I/.claude"
  cs --add-rule $ID --confirmed-by-user; has "the directory a link" "$RC $OUT" "3 claude-settings: $I/.claude is a symbolic link"
  same "nothing written through either" "{} " "$(cat "$WORK/elsewhere.json") $(ls -A "$WORK/dotclaude")"
  rm "$I/.claude"
else echo "  SKIP  no symbolic links here"; rm -f "$F"; rmdir "$I/.claude"; fi
mkdir -p "$F"; cs --add-rule $ID --confirmed-by-user; has "the file a directory" "$RC $OUT" "3 claude-settings: $F is no regular file"
rmdir "$F" "$I/.claude"

echo "t_home_refused"
OUT="$(cd "$I" && HOME="$I" bash scripts/sumela-claude-settings.sh --add-rule $ID --confirmed-by-user 2>&1)"; RC=$?
has "the home directory" "$RC $OUT" "3 claude-settings: that is the home directory's .claude"
mkdir "$I/.claude"
OUT="$(cd "$I" && CLAUDE_CONFIG_DIR="$I/.claude" bash scripts/sumela-claude-settings.sh --add-rule $ID --confirmed-by-user 2>&1)"; RC=$?
has "Claude Code's own directory" "$RC $OUT" "3 claude-settings: that is Claude Code's own configuration directory"
same "nothing written in either, nor in HOME" "" "$(ls -A "$I/.claude" "$HOME" | grep -v ':$' | grep .)"
rmdir "$I/.claude"

echo "t_target"
MAIN="$I"; W="$WORK/w t'1"; git -C "$I" worktree add -q "$W" -b side; mk "$WORK/other"
I="$W"; cs --add-rule $ID --confirmed-by-user
same "from a worktree: the main checkout's file" "0 yes no" "$RC $([ -f "$MAIN/.claude/settings.local.json" ] && echo yes || echo no) $([ -e "$W/.claude" ] && echo yes || echo no)"
cs --add-rule $ID --target "$W"
has "--target: the worktree's file" "$OUT" "file:   $W/.claude/settings.local.json (new)"
has "...and where that one holds" "$OUT" "those started in that worktree, whatever branch is checked out there."
has "...and the command it prints is quoted" "$OUT" "--target '$WORK/w t'\\''1' --confirmed-by-user"
CMD="$(printf '%s\n' "$OUT" | tail -1)"; ( cd "$W" && eval "$CMD" ) > /dev/null; cs --has-rule $ID --target "$W"; same "...and runs as printed" yes "$OUT"
cs --remove-rule $ID; cs --add-rule $ID --target "$MAIN"
has "--target naming the main checkout: its file reaches every worktree" "$OUT" "in every worktree and on every branch of this repository"
cs --add-rule $ID --confirmed-by-user
cs --add-rule $ID --target "$WORK/other" --confirmed-by-user
has "another repository" "$RC $OUT" "3 claude-settings: --target is no worktree of this repository"
same "...untouched" no "$([ -e "$WORK/other/.claude" ] && echo yes || echo no)"
I="$MAIN"; rm -r "${I:?}/.claude"
( cd "$WORK" && bash "$I/scripts/sumela-claude-settings.sh" --has-rule $ID ) > /dev/null 2>&1; same "outside an install" 3 $?
mv "$I/.git" "$WORK/git.off"; cs --add-rule $ID --confirmed-by-user; has "no git" "$RC $OUT" "3 claude-settings: not a git work tree"; mv "$WORK/git.off" "$I/.git"
mv "$I/$WREL" "$WORK/tool.off"; cs --add-rule $ID --confirmed-by-user; has "no wiki tool in the install" "$RC $OUT" "so the rule would name nothing"; mv "$WORK/tool.off" "$I/$WREL"

echo "t_no_parser_refuses"
mkdir "$WORK/bin"; printf '#!/bin/sh\nexit 49\n' > "$WORK/bin/python3"; chmod +x "$WORK/bin/python3"      # as the Windows store stub
OUT="$(cd "$I" && PATH="$WORK/bin:$PATH" bash scripts/sumela-claude-settings.sh --add-rule $ID --confirmed-by-user 2>&1)"; RC=$?
same "exit 3, nothing written" "3 no" "$RC $([ -e "$I/.claude" ] && echo yes || echo no)"
has "it names /permissions and the rule" "$OUT" "with /permissions in Claude Code: $RULE"

echo "t_parallel_adds_leave_one"
# A python3 that lets another run add the rule between this run's check and its edit.
REAL="$(command -v python3)"; mkdir "$WORK/bin2" "$I/.claude"
cat > "$WORK/bin2/python3" <<SH
#!/bin/bash
if [ "\${3:-}" = "\$RACE" ]; then printf '%s' "\$RACED" > "$F"; fi
exec "$REAL" "\$@"
SH
chmod +x "$WORK/bin2/python3"
race() { OUT="$(cd "$I" && RACE="$1" RACED="$2" PATH="$WORK/bin2:$PATH" bash scripts/sumela-claude-settings.sh "--$1-rule" $ID $3 2>&1)"; RC=$?; }
printf '{}' > "$F"; T="{\"permissions\":{\"allow\":[\"$RULE\"]}}"
race add "$T" --confirmed-by-user
same "added by another run after the check: left as it is" "0 $T" "$RC $(cat "$F")"; has "...said so" "$OUT" "the rule is there already"
race remove '{"a":1}' ""; same "removed by another run after the check: left as it is" '0 {"a":1}' "$RC $(cat "$F")"
rm -r "${I:?}/.claude"
for k in 1 2 3 4 5 6; do ( cd "$I" && bash scripts/sumela-claude-settings.sh --add-rule $ID --confirmed-by-user > "$WORK/par.$k" 2>&1; echo "$?" >> "$WORK/par.rc" ) & done; wait
same "six at once: all exit 0, one copy, no leftover" "0 1 settings.local.json" "$(sort -u "$WORK/par.rc") $(grep -cF "$RULE" "$F") $(ls -A "$I/.claude")"
rm -r "${I:?}/.claude"

echo "t_unknown_rule_id_refused"
for id in other 'Bash(*)' '' Wiki-digest-bash "wiki-digest-bash "; do cs --add-rule "$id" --confirmed-by-user; same "id '$id': usage" 2 "$RC"; done
cs --add-rule wiki-digest-pwsh --confirmed-by-user; has "wiki-digest-pwsh: not in this release" "$RC $OUT" "3 claude-settings: wiki-digest-pwsh is not in this release"
cs --add-rule; same "no id" 2 "$RC"; cs; same "no mode" 2 "$RC"; cs --add-rule $ID --has-rule $ID; same "two modes" 2 "$RC"; cs --add-rule $ID x; same "a stray word" 2 "$RC"
same "none of them wrote" no "$([ -e "$I/.claude" ] && echo yes || echo no)"

echo "t_canary_value_never_printed"
mkdir "$I/.claude"; ALL=""
for t in '{"env":{"K":"CANARY-1"},"permissions":{"allow":["CANARY-2"]}}' '{"env":{"CANARY-3":CANARY-4}}' '{"permissions":"CANARY-5"}' '{"CANARY-6":1,"CANARY-6":2}'; do
  printf '%s' "$t" > "$F"
  for a in "--add-rule $ID" "--add-rule $ID --confirmed-by-user" "--has-rule $ID" "--remove-rule $ID"; do cs $a; ALL="$ALL$OUT"; done
done
hasnt "no value of the file in any output" "$ALL" CANARY
chmod 000 "$F"; if [ ! -r "$F" ]; then cs --add-rule $ID --confirmed-by-user; same "an unreadable file: exit 1" 1 "$RC"; fi; chmod 600 "$F"

echo "t_same_as_powershell"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) PS="" ;; *) PS="$(command -v pwsh || true)" ;; esac
if [ -n "$PS" ]; then
  twin() {  # <label> <file text, or -> <arguments>...
    local l="$1" t="$2" o1 r1 b1 o2 r2 b2; shift 2
    put() { rm -rf "${I:?}/.claude"; [ "$t" = - ] || { mkdir "$I/.claude"; printf '%s' "$t" > "$F"; }; }
    put; o1="$(cd "$I" && bash scripts/sumela-claude-settings.sh "$@" 2>&1)"; r1=$?; b1="$(cat "$F" 2>/dev/null; echo x)$(mode "$F" 2>/dev/null)"
    put; o2="$(cd "$I" && "$PS" -NoProfile -File scripts/sumela-claude-settings.ps1 "$@" 2>&1)"; r2=$?; b2="$(cat "$F" 2>/dev/null; echo x)$(mode "$F" 2>/dev/null)"
    same "$l" "$r1|$o1|$b1" "$r2|$o2|$b2"
  }
  twin "shown, a new file" - --add-rule $ID
  twin "a new file" - --add-rule $ID --confirmed-by-user
  twin "one line, deep, a date, keys that differ in case" "$DEEP" --add-rule $ID --confirmed-by-user
  twin "indented" "$(printf '{\n  "permissions": {\n    "allow": [\n      "A"\n    ]\n  }\n}\n')" --add-rule $ID --confirmed-by-user
  twin "no allow" "$(printf '{\r\n  "permissions": {\r\n    "deny": []\r\n  }\r\n}\r\n')" --add-rule $ID --confirmed-by-user
  twin "an empty object" '{}' --add-rule $ID --confirmed-by-user
  twin "removed" "{\"permissions\":{\"allow\":[\"A\",\"$RULE\"]}}" --remove-rule $ID
  twin "nothing to remove" '{}' --remove-rule $ID
  git -C "$I" update-index --add --cacheinfo "100644,$(git -C "$I" hash-object -w --stdin </dev/null),.claude/settings.local.json"
  twin "tracked, removal" "{\"permissions\":{\"allow\":[\"$RULE\"]}}" --remove-rule $ID
  git -C "$I" rm -q --cached .claude/settings.local.json
  twin "--has-rule" "{\"permissions\":{\"allow\":[\"$RULE\"]}}" --has-rule $ID
  twin "a key twice" '{"a":1,"a":2}' --add-rule $ID --confirmed-by-user
  twin "a trailing comma" '{"a":[1,]}' --add-rule $ID --confirmed-by-user
  twin "a quoted --target" - --add-rule $ID --target "$W"
  twin "an unknown id" - --add-rule nope --confirmed-by-user
  twin "wiki-digest-pwsh" - --has-rule wiki-digest-pwsh
else echo "  SKIP  no pwsh here (tests/test_claude_settings.ps1 runs the twin's own cases)"; fi

same "HOME was never written" "" "$(find "$HOME" -type f | grep -v '/\.cache/\|/powershell/' )"
echo ""
echo "test_claude_settings: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
