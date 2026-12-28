#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# lib/sumela-refresh.sh - bring framework text that setup once wrote into a file the PROJECT owns
# (AGENTS.md, the CI workflow, .gitattributes, the maintenance rule) up to this release, for the migration steps of
# 0.20.1 (v0.20.1+). No updater touches those files, so without this an agent would edit by hand.
#
#   bash scripts/lib/sumela-refresh.sh <group> --check | --plan | --apply | --revert
#
# <group>, and the file it is about:
#   agents-lookup    AGENTS.md: the three lines that send a reader to whole index files
#   agents-upgrade   AGENTS.md: the "Upgrade" bullet that names the project's own updater
#   ci-parse         .github/workflows/sumela-validate.yml: the two parse steps that skip .sumela/
#   maintenance-rule .sumela/rules/operational_excellence_maintenance.md: the wiki checks that name whole-file parity
#   wiki-eol         .gitattributes: LF line ends for the wiki ($WIKI_PATH, default docs/second-brain/wiki)
#   lf-pins          .gitattributes: the lines of sumela-gitattributes.list, by sumela-eol.sh --pins/--add-pins
#
# ONLY TEXT SETUP WROTE IS REPLACED. The old and new text of the first four groups is in
# sumela-refresh.list beside this file. An item is
#   pending   the old text is there, whole and byte for byte (a CR before a line end is ignored):
#             --apply replaces it, --plan shows it
#   ok        the new text's key phrase is there (also in the project's own wording), or the file
#             says nothing about the item's subject
#   edited    the file is about the subject, in words of the project's own: never changed. --plan
#             and --apply print the new text, for a person to decide
# --check changes nothing and ends with one line: "<group> ok" (exit 0), else
# "<group> pending=<n> edited=<n>" or "<group> absent: no <file>" (exit 1).
# --plan prints each pending and edited item, then that line, and exits 0.
# --revert puts back, for each item whose new text is there, the old text, when HEAD's copy of the
# file has that old text (wiki-eol, lf-pins: takes out the lines HEAD's copy lacks). Once the new text
# is committed there is nothing to compare with: it says so (exit 3), and the commit is undone first.
#
# Every other byte of the file stays: order, line ends, a missing newline at the end, the mode. The
# new content goes to a file beside it and replaces it by a rename. A symbolic link, or anything but
# a regular file, is refused.
#
# Exit: 0 done; 1 --check found something to do, or an internal error; 2 usage; 3 refused, or --apply
# left an edited item. bash 3.2 compatible, POSIX awk. BINMODE=3 on every awk that rewrites a file:
# without it Git for Windows' awk drops the CR of each CRLF (sumela-registry.sh says why).
# -----------------------------------------------------------------------------
set -u
export LC_ALL=C
unset CDPATH ${!GIT_@}

err() { printf 'sumela-refresh: %s\n' "$*" >&2; }
usage() { err "$1"; echo "usage: sumela-refresh.sh agents-lookup|agents-upgrade|ci-parse|maintenance-rule|wiki-eol|lf-pins --check|--plan|--apply|--revert" >&2; exit 2; }

[ $# -eq 2 ] || usage "a group and one mode"
GROUP="$1" MODE="$2"
case "$GROUP" in agents-lookup|agents-upgrade|ci-parse|maintenance-rule|wiki-eol|lf-pins) ;; *) usage "unknown group '$GROUP'" ;; esac
case "$MODE" in --check|--plan|--apply|--revert) ;; *) usage "unknown mode '$MODE'" ;; esac

LIB="$(cd "$(dirname "$0")" && pwd)" && ROOT="$(cd "$LIB/../.." && pwd)" && cd "$ROOT" || exit 1
LIST="$LIB/sumela-refresh.list"
WIKI="${WIKI_PATH:-docs/second-brain/wiki}"; WIKI="${WIKI%/}"
case "$GROUP" in
  agents-*) FILE="AGENTS.md" ;;
  ci-parse) FILE=".github/workflows/sumela-validate.yml" ;;
  maintenance-rule) FILE=".sumela/rules/operational_excellence_maintenance.md" ;;
  wiki-eol|lf-pins) FILE=".gitattributes" ;;
esac

d="$(dirname "$FILE")"
while [ "$d" != . ]; do
  if [ -L "$d" ]; then err "$d is a symbolic link: edit $FILE where it leads by hand. Nothing was changed."; exit 3; fi
  d="$(dirname "$d")"
done
if [ -L "$FILE" ]; then err "$FILE is a symbolic link: edit the file it leads to by hand. Nothing was changed."; exit 3; fi
if [ -e "$FILE" ] && [ ! -f "$FILE" ]; then err "$FILE is not a regular file. Nothing was changed."; exit 3; fi
if [ -f "$FILE" ] && [ -n "$(tr -cd '\000' < "$FILE" | tr '\000' x)" ]; then err "$FILE holds NUL bytes (UTF-16?): save it as UTF-8 first. Nothing was changed."; exit 3; fi

TMP="" NEXT=""; trap 'rm -f ${TMP:+"$TMP" "$TMP.new"} ${NEXT:+"$NEXT"}' EXIT; trap 'exit 1' HUP INT TERM
TMP="$(mktemp "${TMPDIR:-/tmp}/sumela-refresh.XXXXXX")" && : > "$TMP.new" || { err "no temporary file"; exit 1; }

# replace_file <new content>: a rename beside FILE, its mode kept. A kill can leave only
# .<name>.sumela-tmp.*, which the managed ignore lines cover.
replace_file() {
  NEXT="$(mktemp "./$(dirname "$FILE")/.$(basename "$FILE").sumela-tmp.XXXXXX")" || { err "cannot write beside $FILE"; exit 1; }
  if [ -f "$FILE" ]; then cp -p "$FILE" "$NEXT"; else chmod 644 "$NEXT"; fi &&
    cat "$1" > "$NEXT" && cmp -s "$1" "$NEXT" && mv -f "$NEXT" "$FILE" || { err "$FILE could not be written; it is as it was"; exit 1; }
}

committed() { echo "$GROUP: HEAD already holds the new text, so nothing was put back. If the upgrade is committed, undo that commit first (rollback upgrade-07), then run this again."; exit 3; }

# --- lf-pins: the framework's own command, with a --revert ----------------------
if [ "$GROUP" = lf-pins ]; then
  PINS="$LIB/sumela-gitattributes.list"
  [ -f "$PINS" ] && [ -f "$LIB/sumela-eol.sh" ] || { err "sumela-gitattributes.list or sumela-eol.sh is missing beside this script"; exit 1; }
  eol() { bash -c "$(tr -d '\r' < "$LIB/sumela-eol.sh")" sumela-eol "$1"; }
  if [ "$MODE" != --revert ]; then
    if out="$(eol --pins)"; then echo "lf-pins ok"; exit 0; fi
    n="$(printf '%s\n' "$out" | grep -c '^missing from ')"
    [ "$n" -gt 0 ] || { err "cannot read the pins: $out"; exit 1; }
    case "$MODE" in
      --apply) out="$(eol --add-pins)" || { printf '%s\n' "$out" >&2; exit 3; }
               printf '%s\n' "$out" | grep -v '^pins ok$'; echo "lf-pins ok"; exit 0 ;;
      --plan) printf '%s\n' "$out"; echo "lf-pins pending=$n edited=0"; exit 0 ;;
      *) echo "lf-pins pending=$n edited=0"; exit 1 ;;
    esac
  fi
  [ -f "$FILE" ] || { echo "lf-pins: nothing to put back"; exit 0; }
  # an upgrade from 0.19 adds the pins in step 0.20.0-02, not in 0.20.1-10: they are that step's to undo
  for f in .sumela/migrations-applied/0.20.0-02@*; do
    if [ -f "$f" ] && tr -d '\r' < "$f" | grep -qx 'status: done' && ! git cat-file -e "HEAD:./$f" 2>/dev/null; then
      echo "lf-pins: step 0.20.0-02 of this upgrade added the lines: roll that step back instead. Nothing was changed."; exit 3
    fi
  done
  # f=1 HEAD's copy, f=2 the list, f=3 the file: a listed line HEAD's copy lacks goes
  git show "HEAD:./$FILE" 2>/dev/null | awk -v BINMODE=3 -v out="$TMP" '
    { k = $0; sub(/\r$/, "", k) }
    f == 1 { h[k] = 1; next }
    f == 2 { if (k != "" && k !~ /^[ \t]*#/) p[k] = 1; next }
    (k in p) && !(k in h) { n++; next }
    # the marker line --add-pins wrote goes too, with the blank line it wrote above it
    k ~ /^# SumelaOS .*LF line ends for framework files: / && !(k in h) { held = 0; next }
    held { print blank > out; held = 0 }
    k == "" { blank = $0; held = 1; next }
    { print > out }
    END { if (held) print blank > out; exit !n }' f=1 - f=2 "$PINS" f=3 "$FILE"
  case $? in
    0) ;;
    1) if eol --pins > /dev/null; then committed; fi; echo "lf-pins: nothing to put back"; exit 0 ;;
    *) err "cannot read $FILE"; exit 1 ;;
  esac
  replace_file "$TMP"; echo "lf-pins: the added lines were taken out"; exit 0
fi

# --- wiki-eol: one line, judged by what git makes of it. It goes first in the file: git takes the
# last rule that matches, so each rule the project wrote (*.pdf binary, *.md eol=crlf) still wins.
if [ "$GROUP" = wiki-eol ]; then
  LINE="$WIKI/** text=auto eol=lf"
  # git splits a pattern at blanks, and reads a quote, a "!" or a glob in it.
  case "$WIKI" in ''|/*|*[!A-Za-z0-9._/@+-]*) err "the wiki path '$WIKI' needs a pattern written by hand. Nothing was changed."; exit 3 ;; esac
  git rev-parse --is-inside-work-tree > /dev/null 2>&1 || { err "not a git work tree. Nothing was changed."; exit 3; }
  eol_is() { git check-attr eol -- "$WIKI/_LOG.md" | sed 's/.*: //'; }
  eol_ok() { [ "$(eol_is)" = lf ]; }
  own_rule() {  # the project's own rule decides the wiki's line ends: it stays
    [ "$(eol_is)" != unspecified ] || return 1
    echo "a rule of this project says eol=$(eol_is) for $WIKI/_LOG.md (.gitattributes here or under the wiki, or .git/info/attributes): left as it is"
    echo "wiki-eol pending=0 edited=1"
  }
  BOM="$(printf '\357\273\277')"
  has_line() { tr -d '\r' | sed "1s/^$BOM//" | grep -qxF -- "$LINE"; }
  case "$MODE" in
    --check|--plan)
      if eol_ok; then echo "wiki-eol ok"; exit 0; fi
      if own_rule; then [ "$MODE" = --plan ]; exit; fi
      [ "$MODE" = --check ] || printf 'add as the first line of .gitattributes, so every rule below it still wins: %s\n' "$LINE"
      echo "wiki-eol pending=1 edited=0"; [ "$MODE" = --plan ]; exit ;;
    --apply)
      if eol_ok; then echo "wiki-eol ok"; exit 0; fi
      if own_rule; then exit 3; fi
      cr="" skip=1
      if [ -f "$FILE" ]; then
        [ -z "$(tr -cd '\r' < "$FILE")" ] || cr="$(printf '\r')"
        # git reads a UTF-8 byte order mark only at the start: it stays there
        if [ "$(head -c 3 "$FILE")" = "$(printf '\357\273\277')" ]; then printf '\357\273\277' > "$TMP"; skip=4; fi
      fi
      { printf '%s%s\n' "$LINE" "$cr"; [ ! -f "$FILE" ] || tail -c "+$skip" "$FILE"; } >> "$TMP"
      replace_file "$TMP"
      eol_ok || { err "the line is in .gitattributes, but git does not follow it"; exit 1; }
      printf 'added to .gitattributes: %s\nwiki-eol ok\n' "$LINE"; exit 0 ;;
    --revert)
      if [ ! -f "$FILE" ] || ! has_line < "$FILE"; then echo "wiki-eol: nothing to put back"; exit 0; fi
      if git show "HEAD:./$FILE" 2>/dev/null | has_line; then committed; fi
      # a byte order mark before the line stays the file's first bytes
      L="$LINE" B="$BOM" awk -v BINMODE=3 'NR == 1 && index($0, ENVIRON["B"]) == 1 { b = ENVIRON["B"]; $0 = substr($0, length(b) + 1) }
        { l = $0; sub(/\r$/, "", l) } l != ENVIRON["L"] { printf "%s%s\n", b, $0; b = "" } END { printf "%s", b }' "$FILE" > "$TMP"
      if [ ! -s "$TMP" ] && ! git cat-file -e "HEAD:./$FILE" 2>/dev/null; then rm -f "$FILE"; else replace_file "$TMP"; fi
      echo "wiki-eol: the line was taken out"; exit 0 ;;
  esac
fi

# --- the other groups: blocks of sumela-refresh.list ----------------------------
[ -f "$LIST" ] || { err "$LIST is missing"; exit 1; }
if [ ! -f "$FILE" ]; then echo "$GROUP absent: no $FILE"; [ "$MODE" != --check ]; exit; fi
HEADF=/dev/null HEADARG=""
if [ "$MODE" = --revert ]; then
  git show "HEAD:./$FILE" > "$TMP" 2>/dev/null || { err "HEAD has no $FILE to compare with. Nothing was changed."; exit 3; }
  HEADF="$TMP" HEADARG="$TMP"
fi
REPORT="$(awk -v BINMODE=3 -v group="$GROUP" -v mode="$MODE" -v out="$TMP.new" -v headf="$HEADF" '
  # n lines of block b starting at line i of the array a (of length m)?
  function at(a, m, i, b, n,   j) { if (i + n - 1 > m) return 0; for (j = 1; j <= n; j++) if (a[i + j - 1] != T[b, j]) return 0; return 1 }
  function count(a, m, b, n,   i, c) { for (i = 1; i <= m; i++) if (at(a, m, i, b, n)) { c++; i += n - 1 } return c + 0 }
  function mention(s,   i) { for (i = 1; i <= m; i++) if (index(L[i], s)) return 1; return 0 }
  function show(word, b,   j) { for (j = 1; j <= N[b]; j++) print "  " word ": " T[b, j] }
  FILENAME == ARGV[1] {
    sub(/\r$/, "")
    if ($1 == "@@group") { on = ($2 == group); next }
    if (!on || /^#/ && blk == "") next
    if ($1 == "@@item") { k++; name[k] = $2; blk = ""; next }
    if ($1 == "@@about" || $1 == "@@key") { v = $0; sub(/^@@[a-z]+ /, "", v); if ($1 == "@@key") key[k] = v; else about[k] = v; next }
    if ($1 == "@@old" || $1 == "@@new") { blk = k substr($1, 3); next }
    if ($1 == "@@end") { blk = ""; next }
    if (blk != "") T[blk, ++N[blk]] = $0
    next
  }
  FILENAME == headf { sub(/\r$/, ""); H[++h] = $0; next }
  { R[++m] = $0; l = $0; cr[m] = sub(/\r$/, "", l); L[m] = l }
  END {
    if (!k) { print "bad list"; exit 1 }
    for (i = 1; i <= k; i++) {
      o = i "old"; n = i "new"
      if (mode == "--revert") { if (count(L, m, n, N[n]) && count(H, h, o, N[o])) { from[++c] = n; to[c] = o; print name[i] ": put back" } else if (count(L, m, n, N[n]) && count(H, h, n, N[n])) held++; continue }
      if (count(L, m, o, N[o])) { p++; from[++c] = o; to[c] = n; if (mode != "--check") { print name[i] ":"; show("old", o); show("new", n) } }
      else if (!mention(key[i]) && mention(about[i])) { e++; print name[i] ": edited in this project, left as it is"; if (mode != "--check") show("new", n) }
    }
    if ((mode == "--apply" || mode == "--revert") && c) {
      for (i = 1; i <= m; i++) {
        hit = 0
        for (j = 1; j <= c; j++) if (at(L, m, i, from[j], N[from[j]])) { hit = j; break }
        if (!hit) { printf "%s\n", R[i] > out; continue }
        for (j = 1; j <= N[to[hit]]; j++) printf "%s%s\n", T[to[hit], j], (cr[i] ? "\r" : "") > out
        i += N[from[hit]] - 1
      }
      close(out); print "changed"
    }
    if (mode == "--revert") { if (!c && held) print "held"; exit 0 }
    if (mode == "--apply") p = 0
    if (p + e) print group " pending=" p + 0 " edited=" e + 0; else print group " ok"
  }' "$LIST" ${HEADARG:+"$HEADARG"} "$FILE")" || { err "cannot read $LIST and $FILE"; exit 1; }

[ "$REPORT" != held ] || committed
case "$REPORT" in
  *changed*)
    if printf '%s\n' "$REPORT" | grep -qx changed; then
      # awk ends every line; a file without a final newline keeps none
      if [ -n "$(tail -c 1 "$FILE")" ]; then s="$(wc -c < "$TMP.new")"; head -c "$((s - 1))" "$TMP.new" > "$TMP"; else cat "$TMP.new" > "$TMP"; fi
      replace_file "$TMP"
    fi ;;
esac
printf '%s\n' "$REPORT" | grep -vx changed
[ "$MODE" != --revert ] || { [ -n "$REPORT" ] || echo "$GROUP: nothing to put back"; exit 0; }
last="$(printf '%s\n' "$REPORT" | tail -1)"
case "$MODE $last" in
  "--plan "*|*" ok") exit 0 ;;
  "--check "*) exit 1 ;;
  *) exit 3 ;;
esac
