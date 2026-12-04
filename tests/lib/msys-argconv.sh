# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/msys-argconv.sh — a git that receives its arguments as Git for Windows' git.exe does.
# Sourced, never run.
#
# Git Bash starts a native program (git.exe) through MSYS2, which converts each argument that looks
# like a POSIX path (msys2-runtime, winsup/cygwin/msys2_path_conv.cc). One of its rules: an argument
# with a '/' before a ':' that a '.', '/' or ':' follows is a path LIST, so git.exe receives
# refs/tags/v1.2.3:.sumela as refs\tags\v1.2.3;.sumela and origin/HEAD:.sumela/VERSION as
# origin\HEAD;.sumela\VERSION. Left alone: git's <rev>:./<path> and <rev>:../<path>, an argument
# holding '::', a quote, a backtick or a glob character, an option and a rooted path (MSYS2
# converts the last two by other rules, which this stand-in does not model).
#
#   msys_git_shim <dir> <log>
#       Writes <dir>/git: it applies that rule, appends "<argument> -> <converted>" to <log> for
#       each argument it changes, and runs the git that PATH named when the shim was written.
#       <log> starts empty. With <dir> first on PATH, a run that hands git such an argument reads
#       the wrong object, as on Windows, and <log> names the argument.
# -----------------------------------------------------------------------------

msys_git_shim() {  # <dir> <log>
  local real
  real="$(command -v git)" || return 1
  mkdir -p "$1" && : > "$2" || return 1
  {
    printf '#!/usr/bin/env bash\n'
    printf 'real=%q log=%q\n' "$real" "$2"
    cat <<'EOF'
a=()
for x in "$@"; do
  case "$x" in
    -*|/*|*:./*|*:../*|*::*|*"'"*|*'`'*|*'*'*|*'?'*|*'['*|*']'*) ;;
    */*:[./:]*) y="${x//:/;}"; y="${y//\//\\}"; printf '%s -> %s\n' "$x" "$y" >> "$log"; x="$y" ;;
  esac
  a+=("$x")
done
exec "$real" "${a[@]}"
EOF
  } > "$1/git" && chmod 755 "$1/git"
}
