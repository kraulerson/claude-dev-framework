#!/usr/bin/env bash
# _helpers.sh — Shared utility functions for all framework hooks.
# Sourced by other hooks via: source "$(dirname "$0")/_helpers.sh"

check_jq() { command -v jq &>/dev/null; }

_get_manifest_json() {
  local manifest; manifest="$(get_manifest_path)"
  [ -f "$manifest" ] && cat "$manifest" || echo "{}"
}

get_manifest_path() { echo "${CLAUDE_PROJECT_DIR:-.}/.claude/manifest.json"; }
get_framework_dir() { echo "${CLAUDE_PROJECT_DIR:-.}/.claude/framework"; }
get_project_hash() { echo -n "${CLAUDE_PROJECT_DIR:-$PWD}" | shasum -a 256 | cut -c1-12; }

get_manifest_value() {
  ! check_jq && { echo ""; return 0; }
  local json; json=$(_get_manifest_json)
  [ "$json" = "{}" ] && { echo ""; return 0; }
  echo "$json" | jq -r "$1 // empty" 2>/dev/null || echo ""
}

get_manifest_array() {
  ! check_jq && return 0
  local json; json=$(_get_manifest_json)
  [ "$json" = "{}" ] && return 0
  echo "$json" | jq -r "$1 // empty" 2>/dev/null || true
}

get_branch() { git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown"; }

# cdf_now_line — "Now: Thu 17 Sep 2026, 17:46 BST." in local time with English names, so
# a resumed or compacted session knows today (#30). CDF_NOW (epoch seconds) overrides the
# clock for tests. Prints nothing if date fails: no time beats a wrong one.
cdf_now_line() {
  local now t
  now="${CDF_NOW:-$(date +%s 2>/dev/null)}" || now=""
  # All digits only: BSD date reads "123abc" as 123 and "garbage" as 0 instead of failing.
  case "$now" in ''|*[!0-9]*) return 0 ;; esac
  t=$(LC_ALL=C date -j -f %s "$now" '+%a %d %b %Y, %H:%M %Z' 2>/dev/null \
      || LC_ALL=C date -d "@$now" '+%a %d %b %Y, %H:%M %Z' 2>/dev/null) || t=""
  [ -z "$t" ] || printf 'Now: %s.\n' "$t"
}

get_branch_config_value() {
  local jq_path="$1" branch base_val branch_val
  branch="$(get_branch)"
  ! check_jq && { echo ""; return 0; }
  local json; json=$(_get_manifest_json)
  [ "$json" = "{}" ] && { echo ""; return 0; }
  base_val=$(echo "$json" | jq -r ".projectConfig._base${jq_path} // empty" 2>/dev/null || echo "")
  branch_val=$(echo "$json" | jq -r --arg b "$branch" '.projectConfig.branches[] | select(.match == $b) | .config'"${jq_path}"' // empty' 2>/dev/null || echo "")
  if [ -z "$branch_val" ]; then
    local patterns; patterns=$(echo "$json" | jq -r '.projectConfig.branches[].match // empty' 2>/dev/null || true)
    while IFS= read -r pattern; do
      [ -z "$pattern" ] && continue
      if [[ "$branch" == $pattern ]]; then
        local inherits; inherits=$(echo "$json" | jq -r --arg p "$pattern" '.projectConfig.branches[] | select(.match == $p) | .inherits // empty' 2>/dev/null || echo "")
        [ -n "$inherits" ] && branch_val=$(echo "$json" | jq -r --arg b "$inherits" '.projectConfig.branches[] | select(.match == $b) | .config'"${jq_path}"' // empty' 2>/dev/null || echo "")
        local overlay; overlay=$(echo "$json" | jq -r --arg p "$pattern" '.projectConfig.branches[] | select(.match == $p) | .config'"${jq_path}"' // empty' 2>/dev/null || echo "")
        [ -n "$overlay" ] && branch_val="$overlay"
        break
      fi
    done <<< "$patterns"
  fi
  if [ -n "$branch_val" ]; then echo "$branch_val"; elif [ -n "$base_val" ]; then echo "$base_val"; else echo ""; fi
}

get_branch_config_array() {
  local jq_path="$1" branch result
  branch="$(get_branch)"
  ! check_jq && return 0
  local json; json=$(_get_manifest_json)
  [ "$json" = "{}" ] && return 0
  result=$(echo "$json" | jq -r --arg b "$branch" '(.projectConfig.branches[] | select(.match == $b) | .config'"${jq_path}"'[]?) // empty' 2>/dev/null || true)
  [ -z "$result" ] && result=$(echo "$json" | jq -r ".projectConfig._base${jq_path}[]? // empty" 2>/dev/null || true)
  echo "$result"
}

_SOURCE_EXTS_CACHE=""
is_source_file() {
  local ext=".${1##*.}"

  # 1. Deny known generated compound extensions (before allowlist — .min.js is not .js)
  case "$1" in
    *.min.js|*.min.css|*.d.ts) return 1 ;;
  esac

  # 2. Explicit allowlist from manifest (or fallback) — user override
  if [ -z "$_SOURCE_EXTS_CACHE" ]; then
    _SOURCE_EXTS_CACHE=$(get_branch_config_array '.sourceExtensions')
    if [ -z "$_SOURCE_EXTS_CACHE" ]; then
      _SOURCE_EXTS_CACHE=".html .css .scss .less .sass .jsx .tsx .vue .svelte"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .js .ts .mjs .cjs"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .py .ipynb"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .java .kt .kts .scala .groovy"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .cs .fs .vb"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .swift .m .mm"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .c .cpp .h .hpp .rs .go .zig .asm .s"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .rb .erb"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .php"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .sh .bash .zsh"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .bat .cmd .ps1 .psm1 .vbs"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .dart"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .ex .exs .erl"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .hs"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .clj .cljs"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .lua"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .r .R"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .pl .pm"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .sql .graphql .proto"
      _SOURCE_EXTS_CACHE="$_SOURCE_EXTS_CACHE .tf .hcl"
    fi
  fi
  for e in $_SOURCE_EXTS_CACHE; do [ "$ext" = "$e" ] && return 0; done

  # 3. Doc/config files are not source
  is_doc_or_config "$1" && return 1

  # 4. Denylist: binary, generated, and data formats
  case "$ext" in
    # Images
    .png|.jpg|.jpeg|.gif|.svg|.ico|.webp|.bmp) return 1 ;;
    # Audio/video
    .mp3|.mp4|.wav|.mov|.avi|.ogg|.flac|.mkv) return 1 ;;
    # Documents/archives
    .pdf|.zip|.tar|.gz|.7z|.rar|.bz2|.xz) return 1 ;;
    # Fonts
    .woff|.woff2|.ttf|.eot|.otf) return 1 ;;
    # Compiled/binary
    .jar|.dll|.exe|.so|.dylib|.o|.pyc|.class|.wasm) return 1 ;;
    # Lock/database
    .lock|.sqlite|.db) return 1 ;;
    # Generated
    .map) return 1 ;;
    # Data formats. JSON Lines covers the framework's audit logs, which stay tracked:
    # .claude/approvals.jsonl (record-approval, marker-tracker) and Solo's
    # .claude/tdd-warn-ledger.jsonl (owner ruling, 2026-10-07).
    .csv|.tsv|.parquet|.avro|.jsonl|.ndjson) return 1 ;;
    # Logs and command output (#39): `make 2>&1 | tee build.log`, `npm run build > build.out`.
    .log|.out) return 1 ;;
  esac

  # 5. Default: treat unknown extensions as source
  return 0
}

# Files the framework's sync puts in the project (#43): .claude/framework/ (hooks, rules,
# gates). The project's commit checks (stop-checklist, pre-commit-checks) do not count
# them as its source: their tests live in the framework's repository. The edit gates
# still do, through is_source_file, beside config-guard, which refuses every write
# there (#45).
is_framework_managed() {
  case "$1" in .claude/framework/*|*/.claude/framework/*) return 0 ;; esac
  return 1
}

is_test_file() {
  local basename; basename="$(basename "$1")"
  case "$basename" in *Test*|*test*|*Spec*|*spec*|*_test.*) return 0 ;; esac
  case "$1" in */tests/*|*/test/*|*/Tests/*|*/__tests__/*|*/spec/*) return 0 ;; esac
  return 1
}

is_doc_or_config() {
  case ".${1##*.}" in .md|.txt|.json|.yml|.yaml|.xml|.toml|.ini|.cfg|.conf) return 0 ;; esac
  # git's ignore and attribute files and .editorconfig: named by a leading dot, so the
  # extension test reads the whole name (dogfood-3 row 7). Other unknown names stay
  # source (fail strict).
  case "${1##*/}" in .gitignore|.gitattributes|.dockerignore|.editorconfig) return 0 ;; esac
  return 1
}

check_context7() {
  # Three valid install paths: direct MCP in the user settings.json, direct MCP in the
  # user .claude.json (what `claude mcp add -s user` writes), or a plugin entry in the
  # user settings.json under .enabledPlugins. The user files live in $CLAUDE_CONFIG_DIR
  # when it is set (both settings.json and .claude.json), else ~/.claude and ~/.claude.json.
  check_jq || return 1
  local user_settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
  local user_json="$HOME/.claude.json"
  [ -n "${CLAUDE_CONFIG_DIR:-}" ] && user_json="$CLAUDE_CONFIG_DIR/.claude.json"
  [ -f "$user_settings" ] && jq -e '.mcpServers.context7 // .mcpServers["context7-mcp"] // empty' "$user_settings" >/dev/null 2>&1 && return 0
  [ -f "$user_json" ]     && jq -e '.mcpServers.context7 // .mcpServers["context7-mcp"] // empty' "$user_json"     >/dev/null 2>&1 && return 0
  [ -f "$user_settings" ] && jq -e '(.enabledPlugins // {}) | to_entries[] | select(.key | test("^context7(@|$)"; "i")) | select(.value == true)' "$user_settings" >/dev/null 2>&1 && return 0
  return 1
}

# The Claude Code settings files that can enable a plugin, highest precedence first:
# the project's local and shared settings, then the user's — under
# $CLAUDE_CONFIG_DIR when it is set, as `claude plugin install --scope user` writes
# there, else ~/.claude.
plugin_settings_files() {
  printf '%s\n' "${CLAUDE_PROJECT_DIR:-.}/.claude/settings.local.json" \
    "${CLAUDE_PROJECT_DIR:-.}/.claude/settings.json" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
}

# True when the Superpowers plugin is enabled: the first settings file that names a
# superpowers@<marketplace> entry decides.
superpowers_enabled() {
  local f v
  check_jq || return 1
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    v=$(jq -r '[(.enabledPlugins // {}) | to_entries[] | select(.key | test("^superpowers@")) | .value] | if length == 0 then "unset" else (map(. == true) | any | tostring) end' "$f" 2>/dev/null || echo unset)
    case "$v" in true) return 0 ;; false) return 1 ;; esac
  done <<< "$(plugin_settings_files)"
  return 1
}

# True when an absolute file path resolves outside the project (symlinks followed),
# e.g. a scratch file. A relative path, or one with a `.` or `..` segment, counts as
# inside: the check must not be talked out of enforcing.
path_outside_project() {
  local r proj
  r=$(resolve_path_physical "$1") || return 1
  proj=$(cd "${CLAUDE_PROJECT_DIR:-$PWD}" 2>/dev/null && pwd -P) || return 1
  r=$(tr '[:upper:]' '[:lower:]' <<< "$r/"); proj=$(tr '[:upper:]' '[:lower:]' <<< "$proj/")
  case "$r" in "$proj"*) return 1 ;; esac
  return 0
}

# ---- Approval via a pending question (approval design B) ----
# Spec: docs/superpowers/specs/2026-10-05-approval-via-pending-question-design.md

# The schema-2 shape of .claude/pending-approval.json, as the block and stop messages
# show it to the agent.
PENDING_APPROVAL_SHAPE='{"schema": 2, "question": "<what you ask the user>", "options": [{"id": "A1", "text": "<what picking it does>", "approves": "commit"}, {"id": "A2", "text": "Hold - do not commit", "approves": "none"}], "recommendation": "A1", "offered_at": "<UTC time, e.g. 2026-10-05T12:00:00Z>"}'

# Print a JSON summary of a pending-approval sentinel: {schema, question, opts:[{id,
# text, approves}], rec, problems:[…]}. problems is empty only for a schema-2 sentinel
# that can be answered: a non-empty question, two or more options whose ids are a
# letter and one or two digits (A1 … Z99) and unique ignoring case, and at least one
# option that approves nothing. `approves` is "commit" or else "none".
pending_approval_info() {
  jq -c '
    def idok: type == "string" and test("^[A-Za-z][0-9]{1,2}$");
    if type == "object" and .schema == 2 then
      { schema: 2,
        question: (if (.question | type) == "string" then .question else "" end),
        opts: [ (.options // [])[]? | { id: (.id // "" | tostring),
                                         text: (if (.text | type) == "string" then .text else "" end),
                                         approves: (if .approves == "commit" then "commit" else "none" end) } ],
        rec: (.recommendation // "" | tostring) }
      | .problems = [ (if .question == "" then "the question is empty" else empty end),
                      (if (.opts | length) < 2 then "it has fewer than two options" else empty end),
                      (if any(.opts[]; (.id | idok) | not) then "an option id is not a letter and one or two digits (A1)" else empty end),
                      (if ([.opts[].id | ascii_upcase] | unique | length) != (.opts | length) then "option ids repeat" else empty end),
                      (if any(.opts[]; .approves == "none") | not then "no option approves nothing" else empty end) ]
    else { schema: (if type == "object" then (.schema // 1) else 0 end), opts: [], problems: ["it is not schema 2"] } end
  ' "$1" 2>/dev/null || echo '{"schema":0,"opts":[],"problems":["it is not valid JSON"]}'
}

# Print why a Bash command is not a commit an approval may cover, or nothing when it is.
# Under an approval the command must be exactly `git commit <options>`: one simple
# command (fd duplication and /dev/null redirections aside), first word `git` in any
# letter case with no path, no assignment words, no env/exec/command prefix, no git
# global options, then `commit` with message and metadata options only: -m/--message,
# -F/--file, --author, --date, --cleanup, --trailer (each with a value, attached or
# separate), -s/--signoff, -q/--quiet, -v/--verbose, -S/--gpg-sign[=…], --no-gpg-sign,
# --no-edit. Everything else (-a, -i, -o, -p, --amend, --fixup, --allow-empty, a
# pathspec, any other option) commits something other than the index the user saw.
commit_shape_problem() {
  local cmd="$1" prev="" out line n i w c l
  while [ "$cmd" != "$prev" ]; do
    prev="$cmd"
    cmd=$(sed -E 's#(^|[[:space:]])[0-9]?(>&[0-9]|>>?[[:space:]]*/dev/null)([[:space:];&|)]|$)#\1\3#g' <<< "$cmd")
  done
  out=$(shell_segments "$cmd")
  if grep -q $'^\001' <<< "$out" || [ "$(grep -c . <<< "$out")" != 1 ]; then
    echo "it is not a lone git commit (no chaining, pipes, redirection or substitution)"; return 0
  fi
  line="$out"
  local -a W
  IFS=$'\037' read -r -a W <<< "$line"
  n=${#W[@]}
  if [ "$(tr '[:upper:]' '[:lower:]' <<< "${W[0]}")" != git ]; then
    echo "the command must start with a bare git (found ${W[0]})"; return 0
  fi
  [ "$n" -ge 2 ] && [ "${W[1]}" = commit ] || { echo "git options before commit are not allowed (found ${W[1]:-nothing})"; return 0; }
  i=2
  while [ "$i" -lt "$n" ]; do
    w="${W[$i]}"
    case "$w" in
      -m|-F|--message|--file|--author|--date|--cleanup|--trailer)
        i=$((i + 1)); [ "$i" -lt "$n" ] || { echo "$w needs a value"; return 0; } ;;
      --message=*|--file=*|--author=*|--date=*|--cleanup=*|--trailer=*|--gpg-sign|--gpg-sign=*|--no-gpg-sign|--no-edit|--signoff|--quiet|--verbose) ;;
      --amend) echo "--amend rewrites a commit the user did not approve"; return 0 ;;
      --*) echo "option $w is not allowed under an approval"; return 0 ;;
      -?*)
        c="${w#-}"
        while [ -n "$c" ]; do
          l="${c:0:1}"; c="${c:1}"
          case "$l" in
            s|q|v) ;;
            m|F) [ -n "$c" ] || { i=$((i + 1)); [ "$i" -lt "$n" ] || { echo "-$l needs a value"; return 0; }; }; c="" ;;
            S) c="" ;;
            *) echo "option -$l is not allowed under an approval"; return 0 ;;
          esac
        done ;;
      *) echo "a pathspec ($w) commits something other than the approved stage"; return 0 ;;
    esac
    i=$((i + 1))
  done
  return 0
}

# One line per entry of a hooks directory: name, symlink target, executable bit and
# content hash, so the digest changes when a hook is added, removed, replaced or made
# executable.
_hooks_listing() {
  local d="$1" f
  [ -d "$d" ] || return 0
  for f in "$d"/* "$d"/.[!.]*; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    printf '%s|%s|%s|%s\n' "${f##*/}" "$(readlink "$f" 2>/dev/null)" "$([ -x "$f" ] && echo x)" \
      "$([ -f "$f" ] && shasum -a 256 < "$f" | cut -c1-64)"
  done
}

# The hooks directory git uses for the repository at $1 (honours core.hooksPath).
git_hooks_dir() {
  local d="${1:-.}" h
  h=$(git -C "$d" rev-parse --git-path hooks 2>/dev/null) || return 1
  case "$h" in /*) ;; *) h="$d/$h" ;; esac
  printf '%s\n' "$h"
}

# The state an approval is bound to, for the repository at $1, as JSON: head (or
# "none"), the index tree (`git write-tree`, which writes tree objects only), a digest
# of the effective hooks directory and of `git config --list --show-origin
# --show-scope` (every scope). Fails when write-tree fails (an unmerged index).
git_stage_state() {
  local d="${1:-.}" head tree hdir hd cd
  head=$(git -C "$d" rev-parse -q --verify HEAD 2>/dev/null) || head=none
  tree=$(git -C "$d" write-tree 2>/dev/null) || return 1
  hdir=$(git_hooks_dir "$d") || return 1
  hd=$(_hooks_listing "$hdir" | shasum -a 256 | cut -c1-64)
  cd=$(git -C "$d" config --list --show-origin --show-scope 2>/dev/null | shasum -a 256 | cut -c1-64)
  jq -nc --arg h "$head" --arg t "$tree" --arg hd "$hd" --arg cd "$cd" \
    '{head: $h, tree: $t, hooks_digest: $hd, config_digest: $cd}'
}

# True when nothing is staged in the repository at $1 relative to HEAD.
git_nothing_staged() {
  local d="${1:-.}" tree base
  tree=$(git -C "$d" write-tree 2>/dev/null) || return 1
  base=$(git -C "$d" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null) || base=4b825dc642cb6eb9a060e54bf8d69288fbee4904
  [ "$tree" = "$base" ]
}

# Names of the hooks that run at commit for the repository at $1: executable files in
# the effective hooks directory (not *.sample) and hook.<name> config entries.
git_hook_names() {
  local d="${1:-.}" hdir f names=""
  hdir=$(git_hooks_dir "$d") || return 0
  for f in "$hdir"/*; do
    [ -f "$f" ] && [ -x "$f" ] || continue
    case "$f" in *.sample) continue ;; esac
    names="$names ${f##*/}"
  done
  names="$names $(git -C "$d" config --get-regexp '^hook\..*\.(command|event)$' 2>/dev/null | awk '{split($1, a, "."); print "hook." a[2]}' | sort -u | tr '\n' ' ')"
  names=$(printf '%s' "$names" | tr -s ' ' | sed -e 's/^ //' -e 's/ $//')
  printf '%s\n' "${names:-none}"
}

# ---- Guard path helpers (marker-guard.sh, config-guard.sh; #11) ----

# Normalize a path lexically (no disk access): collapse `//`, drop `/.` segments,
# and resolve `/..` so non-canonical forms like `/tmp/./.claude_x`, `/tmp//.claude_x`,
# and `/tmp/foo/../.claude_x` cannot slip past the marker-path glob (R-07).
_normalize_path() {
  local input="$1" lead="" seg oldIFS out noglob=""
  case "$input" in /*) lead="/";; esac
  # Split on `/` without glob expansion: a `*` segment must stay literal.
  case "$-" in *f*) noglob=1 ;; esac
  set -f
  oldIFS="$IFS"; IFS='/'
  # shellcheck disable=SC2086
  set -- $input
  IFS="$oldIFS"
  [ -n "$noglob" ] || set +f
  local stack
  stack=()
  for seg in "$@"; do
    case "$seg" in
      ''|.) : ;;
      ..)
        # Popping the highest index keeps the array contiguous; rebuilding it with
        # "${stack[@]}" failed on an empty array under set -u in bash 3.2 (#11 review).
        if [ "${#stack[@]}" -gt 0 ]; then
          unset "stack[$(( ${#stack[@]} - 1 ))]"
        fi
        ;;
      *) stack[${#stack[@]}]="$seg" ;;
    esac
  done
  oldIFS="$IFS"; IFS='/'
  if [ "${#stack[@]}" -gt 0 ]; then out="${stack[*]}"; else out=""; fi
  IFS="$oldIFS"
  printf '%s%s\n' "$lead" "$out"
}

# The command text with every path's `//`, `/./`, `<segment>/../` (a segment may
# contain spaces) and a trailing `/.` or `/<segment>/..` collapsed, so a
# non-canonical spelling such as `.claude/framework/./hooks/` still names the
# protected path. Lexical and
# approximate: it only ever adds matches, so the guards check it alongside the
# original text.
normalize_command_paths() {
  local c="$1" prev=""
  while [ "$c" != "$prev" ]; do
    prev="$c"
    c=$(sed -e 's#//*#/#g' -e 's#/\./#/#g' -e 's#/[^/]*/\.\./#/#g' \
            -e 's#/\.$#/#' -e "s#/\\.\\([[:space:]'\"]\\)#/\\1#g" \
            -e 's#/[^/]*/\.\.$#/#' -e "s#/[^/]*/\\.\\.\\([[:space:]'\"]\\)#/\\1#g" <<< "$c")
  done
  printf '%s\n' "$c"
}

# The framework config paths config-guard protects, as an ERE matched case-insensitively
# (a case-insensitive disk, macOS's default, treats .Claude/Settings.json as the same
# file): settings.json, settings.local.json, manifest.json, anything under framework/
# (#45: its gates/ and rules/ too, not only hooks/), and the bare .claude/framework
# directory, which a copy or move can target as a destination. The bare .claude
# directory is not: the word appears in commit messages and everyday commands, and a
# copy into it needs a source file already named settings.json — no cheaper than the
# write-a-script-then-run-it residual (R-23).
# Also the approval audit .claude/approvals.jsonl, the watchdog ledger
# .claude/watchdog.jsonl (run-limited.sh, #54), and git's hooks, config and info
# files: a hook planted there runs inside `git commit` and can change what an approved
# commit contains (approval design B, D7). `.gitignore` and `.github/` do not match.
CONFIG_GUARD_PROTECTED_RE='\.claude/(settings\.json|settings\.local\.json|manifest\.json|framework/|approvals\.jsonl|watchdog\.jsonl)|\.claude/framework([^[:alnum:]_./-]|$)|\.git/(hooks|info|config)([^[:alnum:]_.-]|$)'

# A lone command: no chaining, piping, redirection, substitution or newline.
is_lone_command() {
  ! [[ "$1" =~ [\;\&\|\`\>\<] || "$1" == *'$('* || "$1" == *$'\n'* ]]
}

# Split a Bash command the way the shell does, for the guards to judge each simple
# command on its own. Prints one line per simple command, its words (quotes and
# escapes removed) separated by \037, split at an unquoted ; & | ( ) or newline. Then
# one \001-prefixed line per construct the split cannot follow: subst (`...`, $(...),
# <(...), also inside double quotes), redirect (an unquoted < or >), comment, ansi
# ($'...'), backslash (outside quotes), unterminated (an open quote at the end) and
# pipe (an unquoted | that is not ||: a split, not a construct, for git_commit_text).
# A here-document's body is printed after the command line it belongs to, one line per
# body line, each prefixed with a word of \002 and the number of simple commands on the
# line that opened it, and split at blanks and ; & | ( ) < > with quotes and
# backslashes removed, so a caller can treat it as data (git_commit_text, when only
# data readers took it) or as commands (the others). A body
# line with $(...) or a backtick under an unquoted delimiter is flagged subst: the shell
# runs it. A here-string's word (<<< word) is printed the same way, as a one-line body:
# it is stdin, not an argument. A << inside arithmetic ($((…)), ((…)), $[…]) is a shift.
# With a second argument `targets` (bash_write_targets, #39): the word an output
# redirection (>, >>, >|, N>, >&file; &> splits at the & first) writes is prefixed
# \003, and a word the shell expands (a $ or backtick outside single quotes) or cut
# short by an unquoted $( or backtick \005; the digits of an N> and the fd of a
# duplication (2>&1, >&2, <&-) are dropped, >| does not split, a > inside arithmetic
# or [[ ]] marks nothing, and each here-document body line and here-string word is also
# printed raw as \004<count>\037<line>.
# With `pipes` (git_commit_text, #44): a line \007 before the first simple command of
# each pipeline, and \007| where an unquoted | joins two of its commands. A pipeline
# runs to the next unquoted ; & && || or newline, but not one right after a | (|&, a |
# at the end of a line), outside a compound command: ( ), { }, if/fi, while, until,
# for, select and case count whole, their inner separators included, as the pipe feeds
# the whole compound.
shell_segments() {
  printf '%s' "$1" | awk -v mode="${2:-}" '
    BEGIN { tg = (mode == "targets"); pp = (mode == "pipes"); nb = 1; cp = 1 }
    function flag(f) { flags[f] = 1 }
    function endword(   p) {
      if (hw && hsw) { hn++; hd[hn] = ""; ht[hn] = 1; hs[hn] = w; hsw = 0 }
      else if (hw) {
        gsub(/[\n\t]/, " ", w); p = (wbad || wdyn) ? "\005" : ((pm == 1 || (pm == 2 && w ~ /[\/.]/)) ? "\003" : "")
        line = line (nw ? "\037" : "") p w; nw++; pm = 0
        if (pp && cp) reserved(w)
      }
      w = ""; hw = 0; wbad = 0; wdyn = 0; wq = 0
    }
    function endseg() { if (tg && hw && cut) wbad = 1; endword(); hsw = 0; if (nw) { if (pp && nb) { print "\007"; nb = 0 } pj = 0; print line; ls++ } line = ""; nw = 0; pm = 0; cut = 0; cp = 1 }
    # pipes: a word in command position. An unquoted reserved word opens (kd++) or closes
    # a compound command; a quoted one ("fi") is a command name like any other.
    function reserved(x) {
      cp = 0
      if (fname) { fname = 0; cp = 1; return }
      if (wq) return
      if (x == "function") { fname = 1; cp = 1 }
      else if (x ~ /^(\{|if|while|until)$/) { kd++; cp = 1 }
      else if (x ~ /^(for|select|case)$/) kd++
      else if (x ~ /^(\}|fi|done|esac)$/) { if (kd) kd--; cp = 1 }
      else if (x ~ /^(then|do|else|elif|!|time|coproc)$/) cp = 1
    }
    # pipes: an unquoted ; & && || or newline ends the pipeline outside a compound.
    function sep() { if (pp && !pj && !pd && !kd) nb = 1 }
    # One body line: its words, split at blanks and ; & | ( ) < >, quotes and
    # backslashes removed, each after a \037.
    function bodyline(ln,    m, parts, x, out) {
      m = split(ln, parts, /[ \t\n;&|()<>]+/); out = ""
      for (x = 1; x <= m; x++) { gsub(/["\047\\]/, "", parts[x]); if (parts[x] != "") out = out "\037" parts[x] }
      return out
    }
    # The bodies of the here-documents and here-strings opened on the line just ended,
    # from pos; returns the position after the last delimiter line. A body whose
    # delimiter line never comes runs to the end of the input; its lines carry a u after
    # the count, for git_commit_text to read them as commands (a << the split misread
    # swallows the lines after it).
    function bodies(pos,    k, e, ln, cl, x, out, bl, nb, shut) {
      for (k = hi + 1; k <= hn; k++) {
        if (ht[k]) { if (tg) print "\004" ls "\037" hs[k]; out = bodyline(hs[k]); if (out != "") print "\002" ls out; continue }
        nb = 0; shut = 0
        while (pos <= n) {
          e = index(substr(s, pos), "\n")
          ln = e ? substr(s, pos, e - 1) : substr(s, pos)
          pos += e ? e : length(ln) + 1
          cl = ln; if (hx[k]) sub(/^\t+/, "", cl)
          if (cl == hd[k]) { shut = 1; break }
          if (tg) print "\004" ls "\037" ln
          if (!hq[k] && (index(ln, "$(") || index(ln, "`"))) flag("subst")
          out = bodyline(ln)
          if (out != "") bl[++nb] = out
        }
        for (x = 1; x <= nb; x++) print "\002" ls (shut ? "" : "u") bl[x]
      }
      hi = hn
      return pos
    }
    { s = s (NR > 1 ? "\n" : "") $0 }
    END {
      n = length(s); q = ""; w = ""; hw = 0; line = ""; nw = 0; hn = 0; hi = 0; ls = 0; ad = 0; ab = 0
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1); nx = substr(s, i + 1, 1)
        if (q == "\047") { if (c == "\047") q = ""; else w = w c; continue }
        if (q == "\"") {
          if (c == "\"") { q = ""; continue }
          if (c == "`" || (c == "$" && nx == "(")) flag("subst")
          if (c == "\\" && (nx == "$" || nx == "`" || nx == "\"" || nx == "\\")) { w = w nx; i++; continue }
          if (c == "\\" && nx == "\n") { i++; continue }
          if (tg && (c == "$" || c == "`")) wdyn = 1
          w = w c; continue
        }
        if (c == "\\") { flag("backslash"); i++; wq = 1; if (nx != "\n") { w = w nx; hw = 1 } continue }
        if (c == "\047" || c == "\"") { if (c == "\047" && substr(s, i - 1, 1) == "$") flag("ansi"); q = c; hw = 1; wq = 1; continue }
        if (c == "`") { flag("subst"); cut = 1; endseg(); continue }
        if (c == "(") pd++
        if (c == ")" && pd) pd--
        # Arithmetic ($((…)), ((…)), $[…]) is followed by its open parentheses (ad) and
        # brackets (ab): a << inside it is a shift, not a here-document.
        if (c == "$" && nx == "(") { flag("subst"); cut = 1; endseg(); pd++; if (ad) ad++; else if (substr(s, i + 2, 1) == "(") ad = 1; i++; continue }
        if (c == "#" && !hw) { flag("comment"); while (i < n && substr(s, i + 1, 1) != "\n") i++; continue }
        if (c == " " || c == "\t") { endword(); continue }
        if (c == "\n") { endseg(); sep(); if (hn > hi) i = bodies(i + 1) - 1; ls = 0; continue }
        if (c == "|") {
          endseg()
          if (nx == "|") { i++; sep() } else { flag("pipe"); if (pp) { print "\007|"; pj = 1 } }
          continue
        }
        if (c == "(") { if (ad) ad++; else if (nx == "(") ad = 1 }
        if (c == ")" && ad) ad--
        if (c == ";" || c == "&" || c == "(" || c == ")") { endseg(); if (c == ";" || c == "&") sep(); continue }
        # A here-string (<<<) is a redirection: the word after it is its body.
        if (c == "<" && nx == "<" && substr(s, i + 2, 1) == "<") { flag("redirect"); endword(); hsw = 1; i += 2; continue }
        # A here-document (<< or <<-) outside arithmetic: read its delimiter; the body
        # follows the end of this line.
        if (c == "<" && nx == "<" && !ad && !ab) {
          flag("redirect"); endword()
          j = i + 2; dash = 0
          if (substr(s, j, 1) == "-") { dash = 1; j++ }
          while (j <= n && (substr(s, j, 1) == " " || substr(s, j, 1) == "\t")) j++
          d = ""; dq = 0
          while (j <= n) {
            ch = substr(s, j, 1)
            if (ch ~ /[ \t\n;&|<>()]/) break
            if (ch == "\047" || ch == "\"") {
              dq = 1; k = index(substr(s, j + 1), ch)
              if (!k) { d = d substr(s, j + 1); j = n + 1; break }
              d = d substr(s, j + 1, k - 1); j += k + 1; continue
            }
            if (ch == "\\") { dq = 1; d = d substr(s, j + 1, 1); j += 2; continue }
            d = d ch; j++
          }
          hn++; hd[hn] = d; hq[hn] = dq; hx[hn] = dash
          i = j - 1; continue
        }
        # A redirection to or from a file descriptor (2>&1, <&3, &>file) does not end the
        # simple command.
        if (c == "&" && nx == ">") { flag("redirect"); endword(); i++; continue }
        if (c == "<" || c == ">") {
          flag("redirect")
          # In targets mode a > inside [[ ]] (after if, while, ...) compares: no file. Inside
          # (( )) it shifts or compares, unless a nested subshell writes, so only a word
          # with a / or . is marked there (pm 2).
          ar = ad || ab || (line ~ /^((if|then|elif|else|while|until|do|!|\{)\037)*\[\[(\037|$)/ && line !~ /\037\]\]$/ && w != "]]")
          if (tg && c == ">" && !ar && w ~ /^[0-9]+$/) { w = ""; hw = 0 }
          endword(); pm = 0
          if (tg && nx == "&" && substr(s, i + 2, 1) ~ /[0-9-]/) { i += 2; while (i < n && substr(s, i + 1, 1) ~ /[0-9]/) i++; continue }
          if (tg && c == ">" && nx != "(" && (!ar || ad)) { pm = ar ? 2 : 1; if (nx == "|") i++ }
          if (nx == "(") flag("subst"); else if (nx == "&") i++
          continue
        }
        if (c == "[" && (ab || substr(s, i - 1, 1) == "$")) ab++
        if (c == "]" && ab) ab--
        if (tg && c == "$") wdyn = 1
        w = w c; hw = 1
      }
      if (q != "") flag("unterminated")
      endseg()
      if (hn > hi) bodies(n + 1)
      for (f in flags) print "\001" f
    }'
}

# ---- Bash writes to source files (#39) ----

# True when a Bash command could write a file in a form bash_write_targets reads: a
# `>` anywhere, or one of the writing commands (or its GNU g-prefixed name on macOS) as
# a word. A cheap test, so the gates
# leave a plain command (`git status`) without splitting it.
bash_may_write() {
  local re='(^|[^[:alnum:]_.-])g?(tee|sed|perl|cp|mv|install|ln|python[0-9.]*|dd|truncate)([^[:alnum:]_.-]|$)'
  case "$1" in *'>'*) return 0 ;; esac
  [[ "$1" =~ $re ]]
}

# Print each literal file path a Bash command writes, one per line, for the source-edit
# gates (#39): an output redirection's target (>, >>, >|, &>, N>, also with a
# here-document); tee's files; the files of sed -i (GNU -i[SUFFIX], BSD -i '' and
# -i .bak) and perl -i; the destination of cp, mv, install and ln (the last operand, or
# -t DIR; a directory destination takes the source's name; install -d writes no file);
# python code from -c or a here-document that makes a write call (open() with a w, a, x
# or + mode or a non-literal mode=, .write_text/.write_bytes, shutil.copy*/move,
# os.replace/rename): then every string literal in it that looks like a path (has a
# `/`, or ends in a source extension) is printed, over-reporting on purpose; dd
# of=PATH; and truncate's files. g-prefixed GNU names count too. A relative target is
# printed joined to $2 (the agent's working directory) when given, and to a literal
# `cd` before it in the command, with `.` and `..` segments resolved lexically;
# otherwise as written. A glob or brace is printed as written (it fails closed).
# Not printed: a target the shell expands ($ or backtick outside single quotes), a
# substitution or a `~`, a relative target after a `cd` that is not literal, a source
# that is a directory (a whole tree copied), and anything in a script the command runs
# or a command longer than 65536 characters. Those are the R-23 residual, left to the
# OS sandbox.
bash_write_targets() {
  local cmd="$1" t src dest how exts=""
  [ "${#cmd}" -le 65536 ] || return 0
  bash_may_write "$cmd" || return 0
  # The source extensions (manifest or default), for python's path-like literals.
  case "$cmd" in *python*) is_source_file x.x >/dev/null 2>&1 || true; exts=$(tr '\n' ' ' <<< "$_SOURCE_EXTS_CACHE") ;; esac
  shell_segments "$cmd" targets | awk -F'\037' -v base="${2:-}" -v exts="$exts" '
    BEGIN { ne = split(exts, ea, " "); for (j = 1; j <= ne; j++) kext[ea[j]] = 1 }
    function lit(p) { return p != "" && p != "-" && p !~ /^\005/ && p !~ /^~/ }
    # Resolve . and .. segments lexically; a trailing / is kept.
    function norm(p,   lead, np, parts, st, k, x, r) {
      lead = (p ~ /^\//) ? "/" : ""; np = split(p, parts, "/"); k = 0
      for (x = 1; x <= np; x++) {
        if (parts[x] == "" || parts[x] == ".") continue
        if (parts[x] == "..") { if (k > 0 && st[k] != "..") k--; else if (lead == "") st[++k] = ".."; continue }
        st[++k] = parts[x]
      }
      r = ""; for (x = 1; x <= k; x++) r = r (x > 1 ? "/" : "") st[x]
      r = lead r; if (r == "") return lead == "" ? "." : "/"
      return (p ~ /\/$/ && r != "/") ? r "/" : r
    }
    function at(p) { if (p ~ /^\//) return norm(p); if (base == "?") return ""; return norm(base == "" ? p : base "/" p) }
    function out(p) { if (lit(p)) { p = at(p); if (p != "") print p } }
    function bn(p) { sub(/\/+$/, "", p); sub(/.*\//, "", p); return p }
    # A copy the shell finishes (it can test for a directory): source, destination, and
    # whether the destination is a directory (into), may be one (maybe) or is a file.
    function copy(s, d, how) { if (lit(s) && lit(d)) { s = at(s); d = at(d); if (s != "" && d != "") print "\006" s "\037" d "\037" how } }
    function known(x) { return match(x, /\.[^.\/]+$/) && (substr(x, RSTART) in kext) }
    # Python code that writes: every path-like string literal in it is a target (an
    # absolute path, one whose last segment has an extension, or a source file name).
    function pyscan(code,   qm, oa, m, t) {
      # oa: the arguments of the open( call, one level of nested parentheses deep.
      sub(/^\005/, "", code); qm = "[\"\047]"; oa = "open[ \t]*\\(([^()]|\\([^()]*\\))*"
      if (code !~ (oa "(,[ \t]*|mode[ \t]*=[ \t]*)" qm "[rbt]*[wax+][rbt]*" qm) \
          && code !~ ("\\.open[ \t]*\\([ \t]*" qm "[rbt]*[wax+][rbt]*" qm) && code !~ /\.rename[ \t]*\(/ \
          && code !~ (oa "mode[ \t]*=[ \t]*[^\"\047 \t]") \
          && code !~ /\.write_(text|bytes)[ \t]*\(/ && code !~ /shutil\.(copy[a-z0-9]*|move)[ \t]*\(/ \
          && code !~ /os\.(replace|rename)[ \t]*\(/) return
      m = code
      while (match(m, "\"[^\"\n]*\"|\047[^\047\n]*\047")) {
        t = substr(m, RSTART + 1, RLENGTH - 2); m = substr(m, RSTART + RLENGTH)
        if (t !~ /:\/\// && (t ~ /^\// || t ~ /\/[^\/]*\.[^\/]+$/ || known(t))) out(t)
      }
    }
    /^\001/ || /^\002/ { next }
    # A here-document body line: python code when a python reading stdin opened it,
    # scanned whole at the end.
    /^\004/ {
      k = substr($1, 2) + 0
      for (j = nseg - k + 1; j <= nseg; j++) if (j > 0 && py[j]) { t = $0; sub(/^[^\037]*\037/, "", t); pyc[j] = pyc[j] t "\n"; break }
      next
    }
    {
      nseg++; py[nseg] = 0; pb[nseg] = base; na = 0
      for (j = 1; j <= NF; j++) { if ($j ~ /^\003/) out(substr($j, 2)); else a[++na] = $j }
      k = 1
      while (k <= na && a[k] ~ /^(if|then|else|elif|fi|do|done|while|until|!|\{|\})$/) k++
      while (k <= na && a[k] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) k++
      if (k > na) next
      c = a[k]; sub(/.*\//, "", c)
      n = 0; for (j = k + 1; j <= na; j++) v[++n] = a[j]
      dd = 0; nf = 0; ip = 0; sc = 0; got = 0
      if (c == "cd") {
        t = (n == 1 && lit(v[1])) ? at(v[1]) : ""
        base = (t == "") ? "?" : t
      }
      else if (c ~ /^g?tee$/) {
        for (j = 1; j <= n; j++) { if (!dd && v[j] == "--") { dd = 1; continue }; if (!dd && v[j] ~ /^-./) continue; out(v[j]) }
      }
      else if (c == "sed" || c == "gsed") {
        for (j = 1; j <= n; j++) {
          w = v[j]
          if (!dd && w == "--") { dd = 1; continue }
          if (!dd && w ~ /^--in-place/) { ip = 1; continue }
          if (!dd && w ~ /^--(expression|file)=/) { sc = 1; continue }
          if (!dd && w ~ /^--(expression|file)$/) { sc = 1; j++; continue }
          if (!dd && w ~ /^--/) continue
          if (!dd && w ~ /^-./) {
            for (x = 2; x <= length(w); x++) {
              ch = substr(w, x, 1)
              # BSD sed takes the suffix as the next word: an empty one, or one like .bak.
              if (ch == "i") { ip = 1; if (x == length(w) && j < n && (v[j + 1] == "" || v[j + 1] ~ /^\.[^\/ ]*$/)) j++; break }
              if (ch == "e" || ch == "f") { sc = 1; if (x == length(w)) j++; break }
              if (ch == "l") { if (x == length(w)) j++; break }
            }
            continue
          }
          if (!sc && !got) { got = 1; continue }
          f[++nf] = w
        }
        if (ip) for (j = 1; j <= nf; j++) out(f[j])
      }
      else if (c == "perl") {
        for (j = 1; j <= n; j++) {
          w = v[j]
          if (!dd && w == "--") { dd = 1; continue }
          if (!dd && w ~ /^-./) {
            for (x = 2; x <= length(w); x++) {
              ch = substr(w, x, 1)
              if (ch == "i") { ip = 1; break }
              if (ch == "e" || ch == "E") { sc = 1; if (x == length(w)) j++; break }
              if (ch ~ /[MmIxdDFCl0-9]/) break
            }
            continue
          }
          dd = 1
          if (!sc && !got) { got = 1; continue }
          f[++nf] = w
        }
        if (ip) for (j = 1; j <= nf; j++) out(f[j])
      }
      else if (c ~ /^g?(cp|mv|install|ln)$/) {
        td = ""; ft = 0; donly = 0
        for (j = 1; j <= n; j++) {
          w = v[j]
          if (!dd && w == "--") { dd = 1; continue }
          if (!dd && w ~ /^--target-directory=/) { td = substr(w, 20); if (td == "") td = "-"; continue }
          if (!dd && w == "--target-directory") { td = (j < n) ? v[++j] : "-"; continue }
          if (!dd && w == "--no-target-directory") { ft = 1; continue }
          if (!dd && w == "--directory" && c ~ /install$/) { donly = 1; continue }
          if (!dd && w ~ /^--(suffix|mode|owner|group|strip-program)$/) { j++; continue }
          if (!dd && w ~ /^--/) continue
          if (!dd && w ~ /^-./) {
            for (x = 2; x <= length(w); x++) {
              ch = substr(w, x, 1)
              if (ch == "t") { td = (x < length(w)) ? substr(w, x + 1) : ((j < n) ? v[++j] : "-"); break }
              if (ch == "T") { ft = 1; continue }
              if (ch == "d" && c ~ /install$/) { donly = 1; continue }
              if (ch == "S" || (c ~ /install$/ && ch ~ /[mogB]/)) { if (x == length(w)) j++; break }
            }
            continue
          }
          o[++nf] = w
        }
        if (donly) next
        if (td != "") { for (j = 1; j <= nf; j++) copy(o[j], td, "into"); next }
        if (nf == 1 && c ~ /ln$/) { if (lit(o[1])) out(bn(o[1])); next }
        for (j = 1; j < nf; j++) copy(o[j], o[nf], ft ? "file" : (nf > 2 ? "into" : "maybe"))
      }
      else if (c ~ /^python[0-9.]*$/) {
        # Code from -c, or from stdin (a here-document) when no script or module is named.
        py[nseg] = 1
        for (j = 1; j <= n; j++) {
          w = v[j]
          if (w == "-c") { py[nseg] = 0; if (j < n) pyscan(v[j + 1]); break }
          if (w == "-") break
          if (w ~ /^-[WX]$/) { j++; continue }
          if (w ~ /^-/ && w != "-m") continue
          py[nseg] = 0; break
        }
      }
      else if (c ~ /^g?dd$/) { for (j = 1; j <= n; j++) if (v[j] ~ /^of=/) out(substr(v[j], 4)) }
      else if (c == "truncate" || c == "gtruncate") {
        for (j = 1; j <= n; j++) {
          w = v[j]
          if (!dd && w == "--") { dd = 1; continue }
          if (!dd && (w ~ /^-[sr]$/ || w ~ /^--(size|reference)$/)) { j++; continue }
          if (!dd && w ~ /^-/) continue
          out(w)
        }
      }
    }
    END { for (j = 1; j <= nseg; j++) if (pyc[j] != "") { base = pb[j]; pyscan(pyc[j]) } }' | while IFS= read -r t; do
    case "$t" in
      $'\006'*)
        IFS=$'\037' read -r src dest how <<< "${t#?}"
        # A directory copied whole is not a literal file (R-23).
        case "$src" in */) continue ;; esac
        [ -d "$src" ] && continue
        case "$how" in
          into) printf '%s/%s\n' "${dest%/}" "${src##*/}" ;;
          maybe)
            if [ -d "$dest" ] || [ "${dest%/}" != "$dest" ]; then printf '%s/%s\n' "${dest%/}" "${src##*/}"
            else printf '%s\n' "$dest"; fi ;;
          *) printf '%s\n' "$dest" ;;
        esac ;;
      *) printf '%s\n' "$t" ;;
    esac
  done
}

# Print the bodies of a Bash command's here-documents, line by line as written: the
# content a `cat > FILE <<EOF` writes, for enforce-context7 (#39).
bash_heredoc_text() {
  [ "${#1}" -le 65536 ] || return 0
  case "$1" in *'<<'*) ;; *) return 0 ;; esac
  shell_segments "$1" targets | awk '/^\004/ { sub(/^[^\037]*\037/, ""); print }'
}

# True when a Bash command runs `git commit`, and prints the commit as the shell runs
# it (the commit's simple commands, quotes removed, words joined by spaces; the whole
# command where the text rule decides), for checks on the commit's flags. A simple
# command with a word `git` (any path, any position, so `env git commit` and
# `git -C dir commit` count) and a later word naming commit (`commit`,
# `alias.ci=commit`) is a commit. Words are taken after quote removal, so prose that
# only mentions a commit inside a quoted argument (`printf '...git status... commit'`,
# `--question "...git commit..."`) is not. Config given with the command can make a
# subcommand that is not a long-standing git builtin an alias for commit
# (git_name_can_alias). It counts as a commit when git runs such a subcommand
# and the config either defines an alias whose value names commit or starts with `!`
# (`git -c alias.ci='commit -am x' ci`, GIT_CONFIG_PARAMETERS) or hides the value
# (--config-env=alias.*, GIT_CONFIG_GLOBAL/SYSTEM/COUNT/KEY_n/VALUE_n, GIT_CONFIG,
# a value in a $variable or $'...'), in the same simple command or an earlier
# `export`. So `GIT_CONFIG_GLOBAL=x git log` is not a commit. `git` is matched in
# any letter case: a case-insensitive disk runs `GIT commit`. Setting such an alias
# for later (`git config alias.ci 'commit -m x'`, or a `!` value) counts as a commit
# too; an alias already in a config file does not. Where the text can run more
# than it shows, the plain-text rule decides instead (any `git` followed later by
# `commit`): a command substitution, a variable as the command word,
# eval/xargs/source/watch/parallel, an interpreter given code with -c/-e, read from
# stdin, or given something that is not a file path. Any other command that does not
# only read data (csh, expect, sqlite3, vim, Rscript, sudo, ...) runs what it is given:
# a word of it naming a git commit (`csh -c "git commit"`) is a commit, and so is a
# here-document it reads that runs one, or, when it is in a pipeline (#44: the commands
# joined by | around it, a compound command among them read whole), a `git` followed by
# `commit` anywhere in that pipeline, with quotes removed (`echo 'git commit' | csh`).
# git given its subcommand by xargs or parallel, or a {} one, is a commit; a
# subcommand in a $variable is assembled at run time and is not seen (R-23). A real
# git commit beside a construct that falls back is a commit whatever the text rule says.
git_commit_text() {
  local cmd="$1" out verdict
  if [ "${#cmd}" -le 65536 ]; then
    out=$(shell_segments "$cmd" pipes | awk -F'\037' '
      function base(x) { sub(/.*\//, "", x); return x }
      # The text rule (at the end) on one line of text.
      function text_commits(x) { return x ~ /(^|[^A-Za-z0-9_]|\\[ntr])[Gg][Ii][Tt]([^-.\/A-Za-z0-9_]|[^A-Za-z0-9_].*[^-.\/A-Za-z0-9_])commit([^A-Za-z0-9_]|$)/ }
      function names_commit(x) { return x ~ /(^|[^A-Za-z0-9_])commit([^A-Za-z0-9_]|$)/ }
      # The value of an alias.NAME=VALUE word runs a commit (or anything, with `!`).
      function alias_commits(x,  v) { v = x; sub(/^.*[Aa][Ll][Ii][Aa][Ss]\.[^=]*=/, "", v); return names_commit(v) || v ~ /^!/ }
      /^\001subst$/ { fb = 1; next }
      # $'...' can spell an alias value the text does not show.
      /^\001ansi$/ { opaque = 1; next }
      # A new pipeline (np), and a | inside it (#44).
      /^\007$/ { np++; next }
      /^\007\|$/ { pipe[np] = 1; next }
      /^\001/ { next }
      # A here-document body is data when every simple command on the line that opened
      # it only reads data or is git, which judges its own subcommand (commit -F -,
      # tag -F -). Otherwise its lines are read as commands; a shell or interpreter on
      # stdin, source and awk -f - also fall back below. A body whose delimiter line never
      # comes (count ending in u) is read as commands whatever reads it.
      /^\002/ {
        d = ($1 !~ /u$/)
        for (x = nseg - substr($1, 2) + 1; x <= nseg; x++) if (!data[x]) d = 0
        if (d) next
        body = 1; $0 = substr($0, index($0, "\037") + 1)
      }
      {
        k = 1
        while (k < NF && $k ~ /^(if|then|else|elif|fi|do|done|while|until|!|\{|\})$/) k++
        while (k < NF && $k ~ /^[A-Za-z_][A-Za-z0-9_]*=/) k++
        if ($k ~ /\$/ || $k == ".") fb = 1
        # Commands that never run their arguments or stdin as code (not sed, which has
        # `e`, nor sort, which has --compress-program). gh alias and gh extension define
        # what gh runs; any other gh runs an alias or extension only after a step that
        # wrote its config (residual, R-23).
        cb = base($k)
        dr = (cb ~ /^(echo|printf|cat|tee|grep|egrep|fgrep|rg|head|tail|wc|uniq|cut|tr|jq|diff|cmp|test|\[|true|:|ls|cd|gh)$/) && !(cb == "gh" && $(k + 1) ~ /^(alias|extension|extensions|ext)$/)
        kn = dr || tolower(cb) == "git" || cb ~ /^(bash|sh|zsh|dash|ksh|fish|python[0-9.]*|perl|ruby|node|php|lua|osascript|pwsh|tclsh|deno|bun|awk|gawk|nawk|mawk)$/
        # A script file of the project run by path (scripts/pending-approval.sh) is like
        # `bash scripts/x.sh`: its arguments are text (an approval question about a
        # commit). It counts only when the path is relative to the session folder, which
        # Claude Code keeps in the project: no leading / or ~, no .. and no cd, pushd or
        # popd in the command (moved, at the end); and only with a script extension, so
        # a copied runner (cp /bin/csh ./c) or node_modules/.bin/tsx stays a code runner.
        # A script the agent wrote can commit without showing it (R-23).
        sp = !kn && $k ~ /\// && $k !~ /^[\/~]/ && $k !~ /(^|\/)\.\.(\/|$)/ && cb ~ /\.(sh|bash|zsh|py|rb|pl|js|mjs|cjs|ts|php)$/
        isb = body; body = 0
        if (!isb) { data[++nseg] = dr || tolower(cb) == "git"; if (!kn) { if (sp) spunk[np] = 1; else unk[np] = 1 } }
        # Any other command runs a code string it is given (csh -c, expect -c, sqlite3
        # .shell, vim -c, Rscript -e, sudo csh -c): a word that names a git commit by the
        # text rule is one.
        if (!kn) for (j = k + 1; j <= NF; j++) if (text_commits($j)) { if (sp) spcode = 1; else code = 1 }
        g = 0; seghit = 0; line = ""; runner = 0
        for (j = 1; j <= NF; j++) {
          b = base($j); line = line (j > 1 ? " " : "") $j
          if (b ~ /^(cd|pushd|popd)$/) moved = 1
          if (b ~ /^(eval|xargs|source|watch|parallel)$/) fb = 1
          if (b ~ /^(bash|sh|zsh|dash|ksh|fish|python[0-9.]*|perl|ruby|node|php|lua|osascript|pwsh|tclsh|deno|bun)$/) {
            arg = ""
            for (m = j + 1; m <= NF; m++) {
              if ($m == "-" || $m ~ /^-[A-Za-z]*[ceE][A-Za-z]*$/ || $m ~ /^--(command|eval|exec)/) fb = 1
              if (arg == "" && $m !~ /^-/) arg = $m
            }
            # stdin by another name is not a file the agent wrote.
            if (arg == "" || arg !~ /[\/.]/ || arg ~ /^\/(dev\/(stdin|fd\/)|proc\/self\/fd\/)/) fb = 1
          }
          # awk runs commands through system(), print | "cmd" and "cmd" | getline, and
          # reads its program from stdin with -f -; env -S splits a string into a command.
          if (b ~ /^(awk|gawk|nawk|mawk)$/) {
            for (m = j + 1; m <= NF; m++) {
              if ($m ~ /system|\|/) fb = 1
              if (($m == "-f" && $(m + 1) ~ /^(-|\/dev\/(stdin|fd\/)|\/proc\/self\/fd\/)/) || $m ~ /^-f(-|\/dev\/(stdin|fd\/))/) fb = 1
            }
          }
          if (b == "env") for (m = j + 1; m <= NF; m++) if ($m ~ /^-[A-Za-z]*S/ || $m ~ /^--split-string/) fb = 1
          # Config in a variable, here or in an earlier export.
          if ($j ~ /^GIT_CONFIG(_GLOBAL|_SYSTEM|_COUNT|_KEY_[0-9]+|_VALUE_[0-9]+)?=/) opaque = 1
          if ($j ~ /^GIT_CONFIG_PARAMETERS=/ && $j ~ /\$/) opaque = 1
          if ($j ~ /^GIT_CONFIG_PARAMETERS=/ && tolower($j) ~ /alias\./) { if (alias_commits($j)) cfgc = 1; else opaque = 1 }
          # GIT, Git, /usr/bin/GIT: a case-insensitive disk runs git for each. Every git
          # word counts (sudo -u git git commit, find -name git -exec git commit), and for
          # each the commit is its subcommand, the first word after its global options:
          # a file name (pre-commit-checks.sh) or a pathspec naming commit is not one.
          if (tolower(b) == "git") {
            if (!g) { g = 1; gi = j }
            m = j + 1
            while (m <= NF && $m ~ /^-/) { if ($m ~ /^(-C|-c|--git-dir|--work-tree|--namespace|--config-env|--super-prefix|--attr-source)$/) m++; m++ }
            if (m <= NF && names_commit($m)) seghit = 1
            # A subcommand xargs or parallel supplies from input (xargs git), or a {} one
            # (xargs -I{} git {}, find -exec git {}).
            if ((runner && m > NF) || (m <= NF && $m ~ /\{\}/)) code = 1
          }
          if (b ~ /^(xargs|parallel)$/) runner = 1
        }
        if (g) {
          # The subcommand: the first word after git and its global options.
          m = gi + 1
          while (m <= NF && $m ~ /^-/) { if ($m ~ /^(-C|-c|--git-dir|--work-tree|--namespace|--config-env|--super-prefix|--attr-source)$/) m++; m++ }
          sc = (m <= NF ? $m : "")
          # Each (git, subcommand) pair once: a long chain asks git once per pair.
          if (sc != "" && !((gw = $gi "\037" sc) in seen)) { seen[gw] = 1; scs = scs (scs == "" ? "" : "\036") gw }
          for (m = gi + 1; m <= NF; m++) {
            lw = tolower($m)
            if (lw ~ /^--config-env=alias\./ || (lw == "--config-env" && tolower($(m + 1)) ~ /^alias\./)) opaque = 1
            # A value in a variable: -c "$KV", alias.x="$V", --config-env=$X.
            if (($m == "-c" || $m == "--config-env") && $(m + 1) ~ /\$/) opaque = 1
            if ((lw ~ /^alias\.[^=]*=/ || lw ~ /^--config-env=/) && $m ~ /\$/) opaque = 1
            if (lw ~ /^alias\.[^=]*=/ && alias_commits($m)) cfgc = 1
            # git config [opts] alias.NAME VALUE: an alias for later that commits.
            if (sc == "config" && lw ~ /^alias\.[^=]*$/ && m < NF && (names_commit($(m + 1)) || $(m + 1) ~ /^!/)) seghit = 1
          }
        }
        if (seghit) { hit = 1; text = text line "\n" }
        if (g) gtext = gtext line "\n"
        if (!isb) words[np] = words[np] " " line
      }
      END {
        # After a cd a script path may name any file: judge it as a code runner.
        if (moved) { if (spcode) code = 1; for (x in spunk) unk[x] = 1 }
        # A pipe into a command that is not a known reader: the text rule on that
        # pipeline with quotes removed (#44), not on the rest of the line.
        for (x in unk) if (pipe[x] && text_commits(words[x])) code = 1
        if (code || (fb && hit)) print "code"
        else if (fb) print "fallback"
        else if (hit) printf "commit\n%s", text
        else if ((cfgc || opaque) && scs != "") printf "cfg\n%s\n%s", scs, gtext
        else print "none"
      }')
    verdict="${out%%$'\n'*}"
  else
    verdict=fallback
  fi
  case "$verdict" in
    commit) printf '%s\n' "${out#*$'\n'}"; return 0 ;;
    code) printf '%s\n' "$cmd"; return 0 ;;
    none) return 1 ;;
    cfg)
      # Config that can define an alias: a commit when git runs a subcommand that
      # an alias could be (git_name_can_alias).
      local rest scs text pair
      rest="${out#*$'\n'}"; scs="${rest%%$'\n'*}"; text="${rest#*$'\n'}"
      while IFS= read -r pair; do
        git_name_can_alias "${pair#*$'\037'}" "${pair%%$'\037'*}" && { printf '%s\n' "$text"; return 0; }
      done <<< "$(printf '%s' "$scs" | tr '\036' '\n')"
      return 1 ;;
    # The text rule: a git and, later on the same line, commit as a word of its own
    # (not pre-commit, hooks/commit-msg or .commit). A \n, \t or \r escape before git
    # is a boundary too: printf turns it into a newline or a blank (printf '\tgit commit').
    *) grep -qE '(^|[^[:alnum:]_]|\\[ntr])[Gg][Ii][Tt]\b.*(^|[^-./[:alnum:]_])commit\b' <<< "$cmd" && printf '%s\n' "$cmd" ;;
  esac
}

# Builtins that every git in use is assumed to have: every name is a builtin in git
# 2.25.0 and later (checked against git.c's command table at v2.25.0 and v2.30.0).
# A newer builtin (backfill, diagnose, diff-pairs, for-each-repo, history, hook,
# last-modified, maintenance, refs, replay, repo, ...) and one that was a script or
# a separate program until recently (bisect, fast-import, credential-cache,
# credential-store, upload-pack, upload-archive, ...) is left out, so an older git
# the agent runs by path cannot turn it into an alias.
GIT_BASELINE_BUILTINS="add am annotate apply archive blame branch bundle cat-file check-attr check-ignore check-mailmap check-ref-format checkout checkout-index cherry cherry-pick clean clone column commit commit-graph commit-tree config count-objects credential describe diff diff-files diff-index diff-tree difftool fast-export fetch fetch-pack fmt-merge-msg for-each-ref format-patch fsck fsck-objects gc grep hash-object help index-pack init init-db interpret-trailers log ls-files ls-remote ls-tree mailinfo mailsplit merge merge-base merge-file merge-index merge-ours merge-recursive merge-subtree merge-tree mktag mktree multi-pack-index mv name-rev notes pack-objects pack-redundant pack-refs patch-id prune prune-packed pull push range-diff read-tree rebase receive-pack reflog remote repack replace rerere reset restore rev-list rev-parse revert rm send-pack shortlog show show-branch show-index show-ref sparse-checkout stage stash status stripspace switch symbolic-ref tag unpack-file unpack-objects update-index update-ref update-server-info var verify-commit verify-pack verify-tag version whatchanged worktree write-tree"

# Load into _GB the builtins of a git, $1 being the command's git word: an absolute
# path to an executable is asked itself; a relative path (./git, sub/git, ~/bin/git)
# names a binary the hook does not resolve, so _GB is left empty (every subcommand
# aliasable); a bare name asks the git on the hook's PATH. Each is asked once per
# hook run (no subshell, so the cache holds). _GB is empty when that git runs but
# cannot list them, "nogit" when no git runs at all.
_git_builtins_load() {
  local g="$1"
  case "$g" in
    /*) [ -x "$g" ] || g=git ;;
    */*) _GB=""; return 0 ;;
    *) g=git ;;
  esac
  if [ "$g" = git ] && [ -n "${_GB_PATH+x}" ]; then _GB="$_GB_PATH"; return 0; fi
  if [ "$g" != git ] && [ "${_GB_ABS_FOR:-}" = "$g" ]; then _GB="$_GB_ABS"; return 0; fi
  if _GB=$("$g" --list-cmds=builtins 2>/dev/null) && [ -n "$_GB" ]; then
    :
  elif "$g" --version >/dev/null 2>&1; then
    _GB=""
  else
    _GB=nogit
  fi
  if [ "$g" = git ]; then _GB_PATH="$_GB"; else _GB_ABS_FOR="$g"; _GB_ABS="$_GB"; fi
  return 0
}

# True when `git NAME` could run an alias, $2 being the command's git word. NAME is
# taken as a builtin, which no alias can shadow, only when it is both in
# GIT_BASELINE_BUILTINS and a builtin of that git. Whether an installed git-NAME
# shadows an alias depends on PATH, GIT_EXEC_PATH and --exec-path when the command
# runs, which the command can change, so externals never count. A git that runs
# but cannot list its builtins makes every name aliasable (fail strict); with no
# working git the baseline alone decides.
git_name_can_alias() {
  local sc="$1"
  [ -n "$sc" ] || return 1
  case " $GIT_BASELINE_BUILTINS " in *" $sc "*) ;; *) return 0 ;; esac
  _git_builtins_load "${2:-git}"
  [ "$_GB" = nogit ] && return 1
  grep -qxF -- "$sc" <<< "$_GB" && return 1
  return 0
}

# True when a Bash command runs `git commit` (git_commit_text, without the text).
command_runs_git_commit() { git_commit_text "$1" >/dev/null; }

# Print the git config key a Bash command SETS that runs code inside git, and return 0;
# return 1 when it sets none (approval design B, D4). Only config-setting positions
# count, so reads, messages, --grep and pathspecs that mention a key pass:
#   - the value of `-c` and of `--config-env[=]` on a git word;
#   - GIT_CONFIG_PARAMETERS=… (each key= inside it) and GIT_CONFIG_KEY_<n>=… as
#     assignment words in any segment (also after env / export);
#   - the key of a setting `git config`: KEY VALUE, --add, --replace-all, --unset(-all),
#     --rename-section, --remove-section, `set` / `unset`; --edit / -e / `edit` always.
# Refused keys: core.hooksPath, hook.*, core.fsmonitor, core.sshCommand, core.askPass,
# core.editor, sequence.editor, gpg.program, gpg.*.program, filter.*.clean|smudge|process,
# diff.external, diff.*.command, merge.*.driver, credential.helper,
# credential.*.helper, include.path, includeIf.*, and alias.* whose value starts with
# `!` or is hidden (--config-env, GIT_CONFIG_KEY_<n>, a $variable). A key itself hidden
# in a $variable counts as refused. A command the split cannot follow (substitution)
# falls back to a text match of the refused keys.
GIT_CODE_CONFIG_RE='core\.hookspath|(^|[^[:alnum:]_.])hook\.|core\.fsmonitor|core\.sshcommand|core\.askpass|core\.editor|sequence\.editor|gpg\.([^[:space:]=]*\.)?program|filter\.[^[:space:]=]*\.(clean|smudge|process)|diff\.external|diff\.[^[:space:]=]*\.command|merge\.[^[:space:]=]*\.driver|credential\.([^[:space:]=]*\.)?helper|include\.path|includeif\.'
git_sets_code_config() {
  local cmd="$1" out
  if [ "${#cmd}" -le 65536 ]; then
    out=$(shell_segments "$cmd" | awk -F'\037' '
      function base(x) { sub(/.*\//, "", x); return x }
      function refused(k,   l) {
        l = tolower(k)
        if (l ~ /\$/) return 1
        return (l == "core.hookspath" || l ~ /^hook\./ || l == "core.fsmonitor" || \
                l == "core.sshcommand" || l == "core.askpass" || l == "core.editor" || \
                l == "sequence.editor" || l == "gpg.program" || l ~ /^gpg\..*\.program$/ || \
                l ~ /^filter\..*\.(clean|smudge|process)$/ || l == "diff.external" || \
                l ~ /^diff\..*\.command$/ || l ~ /^merge\..*\.driver$/ || \
                l == "credential.helper" || l ~ /^credential\..*\.helper$/ || \
                l == "include.path" || l ~ /^includeif\./)
      }
      function checkkv(kv, hidden,   i, k, v) {
        i = index(kv, "=")
        if (i) { k = substr(kv, 1, i - 1); v = substr(kv, i + 1) } else { k = kv; v = "" }
        if (v ~ /\$/) hidden = 1
        if (hit == "" && refused(k)) hit = k
        if (hit == "" && tolower(k) ~ /^alias\./ && (hidden || v ~ /^!/)) hit = k
      }
      function section_refused(sec,   l) {
        l = tolower(sec)
        return (l ~ /^(hook|includeif|include|filter|diff|merge|gpg|credential|core|sequence|alias)(\.|$)/)
      }
      /^\001subst$/ { subst = 1; next }
      /^\001/ { next }
      {
        g = 0
        for (j = 1; j <= NF && !g; j++) if (tolower(base($j)) == "git") { g = 1; gi = j }
        # Config passed through the environment, as an assignment word anywhere in the
        # segment (X=… git …, env X=… git …, export X=…).
        for (j = 1; j <= NF; j++) {
          w = $j
          if (w ~ /^GIT_CONFIG_PARAMETERS=/) {
            val = substr(w, index(w, "=") + 1)
            if (val ~ /\$/ && hit == "") hit = "GIT_CONFIG_PARAMETERS"
            n = split(val, parts, /[ \t]+/)
            for (q = 1; q <= n; q++) { p = parts[q]; gsub(/\047/, "", p); if (p ~ /=/) checkkv(p, 0) }
          } else if (w ~ /^GIT_CONFIG_KEY_[0-9]+=/) checkkv(substr(w, index(w, "=") + 1), 1)
        }
        if (!g) next
        m = gi + 1
        while (m <= NF && $m ~ /^-/) {
          if ($m == "-c" && m < NF) { checkkv($(m + 1), 0); m += 2; continue }
          if ($m ~ /^--config-env=/) { checkkv(substr($m, 14), 1); m++; continue }
          if ($m == "--config-env" && m < NF) { checkkv($(m + 1), 1); m += 2; continue }
          if ($m ~ /^(-C|--git-dir|--work-tree|--namespace|--super-prefix|--attr-source|--exec-path)$/) m++
          m++
        }
        if (m > NF || $m != "config") next
        setting = 0; reading = 0; pos = 0; split("", posw)
        for (r = m + 1; r <= NF; r++) {
          w = $r
          if (w == "--edit" || w == "-e") { if (hit == "") hit = "config --edit"; break }
          if (w ~ /^--(add|replace-all|unset|unset-all|rename-section|remove-section)$/) { setting = 1; if (w ~ /section$/) sect = 1; continue }
          if (w ~ /^--(get|get-all|get-regexp|get-urlmatch|get-color|get-colorbool|list|show-origin|show-scope|name-only)$/ || w == "-l") { reading = 1; continue }
          if (w ~ /^(-f|--file|--blob|--type|--default|--comment|--value|--file=.*)$/) { if (w !~ /=/) r++; continue }
          if (w ~ /^-/) continue
          pos++; posw[pos] = w
        }
        if (posw[1] == "edit") { if (hit == "") hit = "config edit"; next }
        if (posw[1] == "get" || posw[1] == "list") next
        if (posw[1] == "set") { checkkv(posw[2] "=" posw[3], 0); next }
        if (posw[1] == "unset") { checkkv(posw[2], 0); next }
        if (posw[1] == "rename-section" || posw[1] == "remove-section" || sect) {
          for (q = 1; q <= pos; q++) if (posw[q] != "rename-section" && posw[q] != "remove-section" && section_refused(posw[q]) && hit == "") hit = posw[q]
          next
        }
        if (reading && !setting) next
        if (pos >= 2 || setting) checkkv(posw[1] "=" posw[2], 0)
      }
      END { if (hit != "") print hit; else if (subst) print "?subst" }')
  else
    out="?subst"
  fi
  case "$out" in
    '') return 1 ;;
    '?subst') grep -qiE "$GIT_CODE_CONFIG_RE" <<< "$cmd" && grep -qiE '(^|[^[:alnum:]_])git([^[:alnum:]_]|$)' <<< "$cmd" && { echo "(config inside a substitution)"; return 0; }; return 1 ;;
    *) printf '%s\n' "$out"; return 0 ;;
  esac
}

# True when every simple command in a Bash command only reads, or stages files with a
# plain `git add` (staging copies what is on disk into the index; it changes no file
# in the working tree, so a framework-written .claude file can be staged for commit
# while writing it stays blocked). Allowed: cd with one argument; cat, head, tail,
# more, wc, file, stat, ls, grep, jq, echo, pwd, true, and tr and cut (#35: neither
# has an option that writes a file or runs a program; sort, with -o and
# --compress-program, and uniq, with its output-file argument, do and stay off); rg
# without --pre; sed -n with
# a line-range print script (`1,15p`); git diff/log/show/blame/status/ls-files/
# ls-tree/cat-file/rev-parse/reflog/describe/name-rev/grep/check-ignore without
# --output, --ext-diff or --textconv, which run configured drivers (and git grep
# without -O); git add with no option but `--`. Anything the
# split cannot follow refuses: substitution, a backslash, a comment, $'...', an open
# quote, and any redirection except fd duplication (2>&1) and /dev/null.
command_only_reads() { [ -z "$(command_read_problem "$1")" ]; }

# Print what keeps a Bash command from being read-only (command_only_reads): the first
# simple command that is not allowed, or the construct the split cannot follow; print
# nothing when every simple command only reads or stages. Besides the commands listed
# above: find without an action that runs or writes (-exec, -execdir, -ok, -okdir,
# -delete, -fprint*, -fls); cmp; diff; test and [; the shell keywords that only open
# or close a compound command (if, then, else, elif, fi, do, done, while, until, !,
# { and }), the command after them judged on its own; a `for NAME in WORDS` head; and
# a simple command made only of assignments, except to a name that changes what a
# later read runs or how (PATH, IFS, the GIT_*, LD_*, DYLD_* and pager variables, ...).
# An assignment in front of a command still refuses. With $2, an extended regex in
# lower case, a simple command that is not allowed counts only when its text matches
# it (any letter case); a construct always counts. config-guard uses this to tell
# whether the parts that are not read-only are all commands that do not name a hook.
command_read_problem() {
  local cmd="$1" prev=""
  [ "${#cmd}" -le 16384 ] || { echo "a command longer than 16384 characters"; return 0; }
  case "$cmd" in *\\*) echo "a backslash"; return 0 ;; esac
  while [ "$cmd" != "$prev" ]; do
    prev="$cmd"
    cmd=$(sed -E 's#(^|[[:space:]])[0-9]?(>&[0-9]|>>?[[:space:]]*/dev/null)([[:space:];&|)]|$)#\1\3#g' <<< "$cmd")
  done
  shell_segments "$cmd" | CRP_NEED_RE="${2:-}" awk -F'\037' '
    function show(   x, t) { t = ""; for (x = 1; x <= NF; x++) t = t (x > 1 ? " " : "") $x; return t }
    /^\001pipe$/ { next }
    /^\001/ {
      f = substr($0, 2)
      if (f == "subst") why = "a command substitution"
      else if (f == "redirect") why = "a redirection or here-document"
      else if (f == "ansi") why = "a $'\''...'\'' string"
      else if (f == "unterminated") why = "an open quote"
      else why = "a " f
      if (bad == "") bad = why
      next
    }
    /^\002/ { if (bad == "") bad = "a here-document or here-string"; next }
    {
      nseg++
      # Keywords that only open or close a compound command: judge what follows.
      while (NF > 0 && $1 ~ /^(if|then|else|elif|fi|do|done|while|until|!|\{|\})$/) { sub(/^[^\037]*\037?/, "") }
      if (NF == 0) next
      ok = 0; c = $1
      if (c == "for") ok = (NF == 2 || (NF >= 3 && $3 == "in"))
      else if (c ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
        ok = 1
        for (j = 1; j <= NF; j++) {
          if ($j !~ /^[A-Za-z_][A-Za-z0-9_]*=/) ok = 0
          nm = $j; sub(/=.*/, "", nm)
          if (nm ~ /^(PATH|HOME|IFS|CDPATH|ENV|BASH_ENV|SHELL|SHELLOPTS|BASHOPTS|PS4|PROMPT_COMMAND|EDITOR|VISUAL|PAGER|MANPAGER|MORE|TMPDIR|LESS.*|GIT_.*|LD_.*|DYLD_.*|XDG_.*|BASH_FUNC_.*|PYTHON.*|PERL.*|RUBY.*|NODE_.*|JQ_.*|GREP_.*|RIPGREP_CONFIG_PATH|BAT_.*|CLAUDE.*)$/) ok = 0
        }
      }
      else if (c == "cd") ok = (NF <= 2)
      else if (c ~ /^(cat|head|tail|more|wc|file|stat|ls|grep|jq|echo|pwd|true|tr|cut|cmp|diff|test|\[)$/) ok = 1
      else if (c == "find") { ok = 1; for (j = 2; j <= NF; j++) if ($j ~ /^-(exec|execdir|ok|okdir|delete|fprint|fprint0|fprintf|fls)$/) ok = 0 }
      else if (c == "rg") { ok = 1; for (j = 2; j <= NF; j++) if ($j ~ /^--pre(=|$)/) ok = 0 }
      else if (c == "sed") {
        ok = ($2 == "-n" && $3 ~ /^([0-9]+|\$)(,([0-9]+|\$))?p$/)
        for (j = 4; j <= NF; j++) if ($j ~ /^-/) ok = 0
      }
      else if (c == "git" && $2 ~ /^(diff|log|show|blame|status|ls-files|ls-tree|cat-file|rev-parse|reflog|describe|name-rev|grep|check-ignore)$/) {
        ok = 1
        for (j = 3; j <= NF; j++) {
          if ($j ~ /^--output/ || $j ~ /^--(ext-diff|textconv)$/) ok = 0
          if ($2 == "grep" && ($j ~ /^--open-files-in-pager/ || $j ~ /^-[A-Za-z0-9]*O/)) ok = 0
        }
      }
      else if (c == "git" && $2 == "add") { ok = 1; for (j = 3; j <= NF; j++) if ($j ~ /^-/ && $j != "--") ok = 0 }
      if (!ok && ENVIRON["CRP_NEED_RE"] != "" && tolower(show()) !~ ENVIRON["CRP_NEED_RE"]) ok = 1
      if (!ok && bad == "") bad = show()
    }
    END { if (bad == "" && nseg == 0) bad = "no command"; if (bad != "") print bad }'
}

# True when COMMAND is a lone invocation of the project's own mark-plan-closed.sh or
# mark-plan-active.sh (#38). mark-evaluated.sh is not sanctioned for the agent:
# approval comes from the user's pick of a recorded question (record-approval.sh),
# and the script is the user's own override, run in a separate terminal (approval design B, D5). The first word must be a plain path, and that path — taken
# relative to $2, the agent's working directory from the hook input — must resolve
# to <project>/.claude/framework/hooks/. A script of the same name anywhere else
# does not count.
is_sanctioned_mark_command() {
  local cmd="$1" base="${2:-${CLAUDE_PROJECT_DIR:-$PWD}}" path name dir hooks
  is_lone_command "$cmd" || return 1
  [[ "$cmd" =~ ^[[:space:]]*(bash[[:space:]]+)?([[:alnum:]_./+@,:%-]*mark-plan-(closed|active)\.sh)([[:space:]]|$) ]] || return 1
  path="${BASH_REMATCH[2]}"
  case "$path" in /*) ;; *) path="$base/$path" ;; esac
  name="${path##*/}"
  case "$name" in mark-plan-closed.sh|mark-plan-active.sh) ;; *) return 1 ;; esac
  dir=$(cd "${path%/*}/" 2>/dev/null && pwd -P) || return 1
  hooks=$(cd "${CLAUDE_PROJECT_DIR:-$PWD}/.claude/framework/hooks" 2>/dev/null && pwd -P) || return 1
  [ "$dir" = "$hooks" ]
}

# Print an absolute path with its nearest existing ancestor resolved (symlinks
# followed) and the not-yet-existing remainder appended. Refuses a relative path
# and any `.` or `..` segment.
resolve_path_physical() {
  local p="$1" head tail=""
  case "$p" in /*) ;; *) return 1 ;; esac
  case "$p/" in */./*|*/../*) return 1 ;; esac
  head="$p"
  while [ ! -d "$head" ]; do
    tail="/${head##*/}$tail"
    head="${head%/*}"
    [ -n "$head" ] || head="/"
  done
  head=$(cd "$head" 2>/dev/null && pwd -P) || return 1
  printf '%s%s\n' "${head%/}" "$tail"
}

# True when an absolute path resolves into a system temp folder and outside the
# project — a throwaway fixture, not the project's own configuration.
path_is_foreign_temp() {
  local r proj root
  r=$(resolve_path_physical "$1") || return 1
  proj=$(cd "${CLAUDE_PROJECT_DIR:-$PWD}" 2>/dev/null && pwd -P) || return 1
  case "$r/" in "$proj"/*) return 1 ;; esac
  for root in /tmp /private/tmp /var/folders /private/var/folders; do
    root=$(cd "$root" 2>/dev/null && pwd -P) || continue
    case "$r/" in "$root"/*) return 0 ;; esac
  done
  return 1
}

# True when every .claude path in a Bash command is a literal absolute path into a temp
# fixture (path_is_foreign_temp). The command must be a single command — no `;`, `&`,
# `|` or newline — because a chained command could first point a temp path at the
# project (`ln -s <project> /tmp/x && cp f /tmp/x/.claude/settings.json`); fixture
# content goes through the Write tool. Anything the text alone cannot pin down counts
# as the project's own path: a backslash, `#`, backtick or `$` quoting/substitution
# anywhere; a path glued to a variable, glob, brace or `~`; or one inside a quoted
# string that starts earlier.
all_protected_paths_foreign() {
  local cmd="$1" rest m c tok pre prev q="" quotes i found=0
  local re='(^|[^[:alnum:]_./+@,:%-])([[:alnum:]_./+@,:%-]*\.([cC][lL][aA][uU][dD][eE]|[gG][iI][tT]/)[[:alnum:]_./+@,:%-]*)'
  [ "${#cmd}" -le 16384 ] || return 1
  case "$cmd" in *\\*|*\#*|*\`*|*\;*|*\&*|*\|*|*$'\n'*|*'$('*|*'${'*|*"\$'"*|*'$"'*) return 1 ;; esac
  rest="$cmd"; prev=""
  while [[ "$rest" =~ $re ]]; do
    m="${BASH_REMATCH[0]}"; c="${BASH_REMATCH[1]}"; tok="${BASH_REMATCH[2]}"
    pre="${rest%%"$m"*}"
    # Quote state up to the boundary character: only the quote characters matter, so
    # scan just those (a per-character loop over the text was quadratic on bash 3.2).
    quotes=$(tr -cd "\"'" <<< "$pre")
    for ((i = 0; i < ${#quotes}; i++)); do
      case "$q" in
        "") q="${quotes:i:1}" ;;
        *) [ "${quotes:i:1}" = "$q" ] && q="" ;;
      esac
    done
    [ -n "$pre" ] && prev="${pre:${#pre}-1:1}"
    case "$c" in
      ''|' '|$'\t'|'>'|'<') [ -z "$q" ] || return 1 ;;
      "'"|'"')
        [ -z "$q" ] || return 1
        case "$prev" in ''|' '|$'\t'|'>'|'<') ;; *) return 1 ;; esac
        q="$c" ;;
      *) return 1 ;;
    esac
    path_is_foreign_temp "$tok" || return 1
    found=1; prev="${tok:${#tok}-1:1}"
    rest="${rest#*"$m"}"
  done
  [ "$found" = 1 ]
}

# ---- Push destinations (branch-safety, #18) ----

# The text with each backslash-newline removed (one not itself escaped), so a continued
# line reads as the shell reads it. awk, not ${x//pattern/}: bash 3.2's replacement slows with every match (a
# 1,000-line message took minutes).
join_continued_lines() {
  printf '%s' "$1" | awk '{
    # An odd run of trailing backslashes ends in a continuation; an even run is escaped.
    c = (match($0, /\\+$/) && RLENGTH % 2)
    if (c) $0 = substr($0, 1, length($0) - 1)
    printf "%s%s", $0, (c ? "" : "\n") }'
}

# Shared awk functions for git_push_destinations: the push or send-pack invocation at a
# word of a simple command. git_push_at(j, W, n) returns the index of the first word
# after the subcommand when word j is a git (any letter case, any path) whose first
# word after its global options is push or send-pack (any letter case), or a word
# git-push / git-send-pack; otherwise 0. It sets PD (push.default from -c), CPV[1..NCP]
# (-c remote.*.push values), MIR (-c remote.*.mirror true), HID (-c alias.* or
# help.autocorrect*: git may run push under another name), SP (send-pack), SC (the
# subcommand, lower case) and SCI (its word index). With help.autocorrect any subcommand
# counts as a push.
_PD_AWK_LIB='
# The last /-separated part. split, not sub(/.*\//): the BSD awk macOS ships retries
# that regex from every position, so a 50 KB word without a / took seconds.
function base(x,   p, k) { k = split(x, p, "/"); return k ? p[k] : "" }
function git_push_at(j, W, n,   m, kv, key, val, b, ac) {
  PD = ""; NCP = 0; MIR = 0; SP = 0; SC = ""; SCI = 0; INC = 0; ac = 0
  b = tolower(base(W[j]))
  if (b == "git-push" || b == "git-send-pack") { SP = (b == "git-send-pack"); SC = substr(b, 5); return j + 1 }
  if (b != "git") return 0
  m = j + 1
  while (m <= n && W[m] ~ /^-/) {
    if (W[m] == "-c" && m < n) {
      kv = W[m + 1]; key = tolower(kv); sub(/=.*/, "", key)
      val = index(kv, "=") ? substr(kv, index(kv, "=") + 1) : "true"
      if (key == "push.default") PD = val
      if (key ~ /^remote\..*\.push$/) CPV[++NCP] = val
      if (key ~ /^remote\..*\.mirror$/ && tolower(val) !~ /^(false|no|off|0)$/) MIR = 1
      if (key ~ /^alias\./) HID = 1
      if (key ~ /^help\.autocorrect/) { HID = 1; ac = 1 }
      # Config the hook does not read: an included file, or the remote and merge of a branch.
      if (key ~ /^(include\.|includeif\.|branch\.)/) INC = 1
      m += 2; continue
    }
    if (W[m] ~ /^(-C|--git-dir|--work-tree|--namespace|--config-env|--super-prefix|--attr-source|--shallow-file)$/) m++
    m++
  }
  if (m > n) return 0
  SC = tolower(W[m]); SCI = m
  if (SC == "push" || SC == "send-pack" || ac) { SP = (SC == "send-pack"); return m + 1 }
  return 0
}
# True when w (an option word without =value) is a prefix, at least min characters
# long, of one of the space-separated options in list: git takes `--al` for --all.
function is_prefix(w, list, min,   o, k, x) {
  if (length(w) < min) return 0
  k = split(list, o, " ")
  for (x = 1; x <= k; x++) if (index(o[x], w) == 1) return 1
  return 0
}
# True when every word from k to j - 1 only prefixes the command at j: a wrapper that
# runs it (command, env, sudo, nohup, time, exec, nice, xargs, stdbuf), an option or an
# assignment. `echo git push origin main` has git as an argument, not as the command.
function cmdpos(j, W, k,   x) {
  for (x = k; x < j; x++)
    if (W[x] !~ /^(command|builtin|env|sudo|nohup|time|exec|nice|xargs|stdbuf|caffeinate|doas)$/ && W[x] !~ /^-/ && W[x] !~ /^[A-Za-z_][A-Za-z0-9_]*=/) return 0
  return 1
}
# RNR: the refspecs after push (from word i); RHD: one of them is HEAD or @.
function refinfo(i, W, n,   w, pos, endopt, c, o) {
  RNR = 0; RHD = 0
  for (; i <= n; i++) {
    w = W[i]
    if (!endopt && w == "--") { endopt = 1; continue }
    if (!endopt && w ~ /^--/) { if (w !~ /=/ && is_prefix(w, "--repo --receive-pack --exec --push-option --recurse-submodules", 3)) i++; continue }
    if (!endopt && w ~ /^-./) { c = substr(w, 2); o = index(c, "o"); if (o && o == length(c)) i++; continue }
    if (++pos == 1) continue
    RNR++; sub(/^\+/, "", w)
    if (w == "HEAD" || w == "@") RHD = 1
  }
}
# A git subcommand that is not a push: a builtin other than push and send-pack.
function known_sc(sc) { return sc == "" || (sc != "push" && sc != "send-pack" && index(" " ENVIRON["PD_BUILTINS"] " ", " " sc " ") > 0) }
function text_push(x) { return tolower(x) ~ /(^|[^a-z0-9_])git[^a-z0-9_](.*[^a-z0-9_])?(push|send-pack)([^a-z0-9_]|$)/ }
'

# Print what a Bash command's `git push` would update on the remote, one line each, for
# branch-safety (#18):
#   NAME     a destination branch (_push_dst: one leading refs/heads/ or heads/ dropped;
#            one with a * is a pattern refspec, printed whole);
#   ?NAME    a word that may be a destination: the command cannot be followed (?* when
#            any name could be spelled);
#   #push    the command pushes, or may: a push invocation, or something that can hide one;
#   #force   a force push (-f in a short-flag cluster, --force* or a prefix of it, a
#            +refspec, a remote with mirror=true);
#   #moved   the branch or directory changes earlier in the command (git checkout,
#            git switch, cd, pushd, popd) and the destination depends on the current
#            branch: no refspec, HEAD or @, or push.default upstream/tracking;
#   #cfgmoved git configuration changes earlier in the command (git config, git remote
#            add/set-url/rename/set-branches/set-head, git branch -u/--set-upstream-to/
#            --unset-upstream, git symbolic-ref, a GIT_CONFIG* assignment or export): the
#            hook reads the configuration as it is before the command runs;
#   !REASON  printed with a non-zero return when a git read fails (not a repository).
# A push is a simple command with a git word (any letter case, any path, `command git`,
# #25) whose subcommand after git's global options (-C, -c, --git-dir, --shallow-file,
# ...) is push or send-pack, or a git-push / git-send-pack word. Options are skipped:
# -o, --push-option, --repo, --receive-pack, --exec and --recurse-submodules, or a
# prefix of them, take the next word. The first other word is the remote; the rest are
# refspecs. --all, --branches, --mirror or a prefix of them three characters or longer
# print every local branch, as does send-pack with no refspec; --tags alone prints
# nothing; otherwise no refspec prints the current branch. push.default (from -c, else
# the repository's config) is applied to every push: matching adds every local branch,
# upstream and tracking the current branch's upstream (@{u}, else branch.<b>.merge).
# The push refspecs of every remote (remote.*.push, from the config and from -c) are
# printed for every push: git maps even `git push origin topic` through them. A remote
# with mirror=true (config or -c) is every local branch and a force push. --dry-run
# counts as a push. A here-document is data when every command on the line that opened
# it reads data or is git, as in git_commit_text.
# The text rule, per segment (a simple command between ; & && || | and newlines, with
# quotes and $(...) and here-document bodies kept whole): each word of a segment that
# holds a push and has a substitution or a backslash outside quotes, or of a segment
# that may hide one (a $ in the command word, -c alias.* or help.autocorrect, a command
# given a `git … push` string, as `sh -c "…"`), and of the whole pipeline into a shell
# or interpreter reading stdin, is printed as ?NAME. A push segment with $'...', ${...}
# or a brace expansion prints ?*: any name can be spelled. GIT_CONFIG_* assignments and
# --config-env print ?* on a git segment that pushes, names an alias or autocorrect,
# hides a value in $, or gives a config file to a subcommand that is not a builtin
# (GIT_BASELINE_BUILTINS): they can set push refspecs, push.default or an alias.
# A commit message or pull-request body that only mentions `git push origin main` is
# data in another segment and is not a push.
git_push_destinations() {
  local cmd="" out="" raw="" line="" pd="" first=1 v="" k=""
  cmd=$(join_continued_lines "$1")
  if [ "${#cmd}" -gt 65536 ]; then
    printf '%s\n' '#push' '?*'
    return 0
  fi
  out=$(shell_segments "$cmd" | PD_BUILTINS="$GIT_BASELINE_BUILTINS" awk -F'\037' "$_PD_AWK_LIB"'
    function cfg_text(x) { return tolower(x) ~ /(^|[^a-z0-9_])git[^a-z0-9_](.*[^a-z0-9_])?(config|remote|symbolic-ref|branch[^;&|]*[ \t]-[a-z]*u)([^a-z0-9_]|$)/ }
    # The words after the subcommand (from word i): print each refspec, or what stands for them.
    function push_args(i, W, n,   w, lw, pos, nr, all, tags, endopt, c, o, f, hd, q, sp, pd) {
      pushes = 1; sp = SP; pd = PD
      print "P\037" (sp ? "send-pack" : pd)
      for (q = 1; q <= NCP; q++) print "r\037" CPV[q]
      if (MIR) print "#mirror"
      for (; i <= n; i++) {
        w = W[i]
        if (!endopt && w == "--") { endopt = 1; continue }
        if (!endopt && w ~ /^--/) {
          lw = w; sub(/=.*/, "", lw)
          if (w !~ /=/ && is_prefix(w, "--repo --receive-pack --exec --push-option --recurse-submodules", 3)) { i++; continue }
          if (w !~ /=/ && is_prefix(w, "--all --branches --mirror", 3)) all = 1
          if (is_prefix(lw, "--force --force-with-lease --force-if-includes", 5)) print "#force"
          if (w == "--tags") tags = 1
          if (w == "--stdin") print "?*"
          continue
        }
        if (!endopt && w ~ /^-./) {
          c = substr(w, 2); o = index(c, "o"); f = index(c, "f")
          if (f && (!o || f < o)) print "#force"
          if (o && o == length(c)) i++
          continue
        }
        if (++pos == 1) continue
        if (w ~ /^\+/) print "#force"
        print "r\037" w; nr++
        sub(/^\+/, "", w)
        if (w == "HEAD" || w == "@") hd = 1
      }
      if (cfgmoved) print "#cfgmoved"
      if (moved && (!nr || hd || tolower(pd) ~ /^(upstream|tracking)$/)) print "#moved"
      else if (moved) print "#movedpd"
      if (!nr && (all || sp)) print "all"
      else if (!nr && !tags) print "cur"
    }
    /^\001/ { next }
    /^\002/ {
      d = ($1 !~ /u$/)
      for (x = nseg - substr($1, 2) + 1; x <= nseg; x++) if (!data[x]) d = 0
      if (d) next
      body = 1; $0 = substr($0, index($0, "\037") + 1)
    }
    {
      n = NF; for (x = 1; x <= n; x++) W[x] = $x
      k = 1
      while (k < n && W[k] ~ /^(if|then|else|elif|fi|do|done|while|until|!|\{|\})$/) k++
      while (k < n && W[k] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) k++
      cb = base(W[k])
      dr = (cb ~ /^(echo|printf|cat|tee|grep|egrep|fgrep|rg|head|tail|wc|uniq|cut|tr|jq|diff|cmp|test|\[|true|:|ls|cd|gh)$/)
      if (!body) data[++nseg] = dr || tolower(cb) == "git"
      body = 0; segmoved = 0; segcfg = 0
      # GIT_CONFIG* exported, or assigned in a segment of assignments only, reaches later
      # commands; as a prefix (GIT_CONFIG_GLOBAL=x git status) it reaches only its own.
      if (W[1] == "export" || W[n] ~ /^[A-Za-z_][A-Za-z0-9_]*=/)
        for (j = 1; j <= n; j++) if (W[j] ~ /^GIT_CONFIG[A-Za-z0-9_]*=/) segcfg = 1
      # A shell, eval or other runner given a string that changes git configuration.
      if (!dr && tolower(cb) != "git")
        for (j = k + 1; j <= n; j++) if (cfg_text(W[j])) segcfg = 1
      for (j = k; j <= n; j++) {
        i = git_push_at(j, W, n)
        # A push only where git is the command (after wrappers such as command or env);
        # git as an argument (echo git push ...) is left to the text rule.
        if (i && cmdpos(j, W, k)) { push_args(i, W, n); break }
        if (i) continue
        # The branch changes for the rest of the command (a directory change is judged
        # by the text reader, which sees subshells).
        if (SC == "checkout" || SC == "switch") segmoved = 1
        # Git configuration a later push reads: git config (not a read), git remote add/
        # set-url/rename/set-branches/set-head, git branch -u (also -uX)/--set-upstream-to/
        # --unset-upstream, git symbolic-ref, and a -c value that runs one.
        if (SC == "config") {
          rd = 0
          for (x = SCI + 1; x <= n; x++) if (W[x] ~ /^(--get|--get-all|--get-regexp|--get-urlmatch|--get-color|--get-colorbool|--list|-l|get|list)$/) rd = 1
          if (!rd) segcfg = 1
        }
        if (SC == "symbolic-ref") segcfg = 1
        if (SC == "remote") {
          for (x = SCI + 1; x <= n && W[x] ~ /^-/; x++) ;
          if (x <= n && tolower(W[x]) ~ /^(add|set-url|rename|set-branches|set-head)$/) segcfg = 1
        }
        if (SC == "branch") for (x = SCI + 1; x <= n; x++) if (W[x] ~ /^(-[A-Za-z]*u|--set-upstream-to(=.*)?|--unset-upstream)/) segcfg = 1
        if (tolower(base(W[j])) == "git") for (x = j + 1; x < SCI; x++) if (W[x - 1] == "-c" && cfg_text(W[x])) segcfg = 1
      }
      if (segmoved) moved = 1
      if (segcfg) cfgmoved = 1
    }
    END { if (pushes) print "#push" }') || { printf '!%s\n' "the command could not be split"; return 1; }
  raw=$(PD_CMD="$cmd" PD_BUILTINS="$GIT_BASELINE_BUILTINS" awk "$_PD_AWK_LIB"'
    function pop() { st = substr(st, 1, length(st) - 1) }
    # A character inside quotes: part of the word when the quote is at the top level.
    # Text grows through short buffers (tb, wb): appending one character at a time to a
    # long string copies it each time, which made a 12 KB message take seconds.
    function aT(x) { tb = tb x; if (length(tb) >= 256) { T = T tb; tb = "" } }
    function aW(x) { wb = wb x; if (length(wb) >= 256) { Wd = Wd wb; wb = "" } }
    # IP: the unquoted text of substitutions, which the shell runs as commands.
    function aI(x) { ib = ib x; if (length(ib) >= 256) { IP = IP ib; ib = "" } }
    function addq(ch) { aT(ch); if (st == "S" || st == "D" || st == "A") { aW(ch); inw = 1 } }
    function addw(ch) { aT(ch); aW(ch); UB = UB ch; inw = 1 }
    # A substitution opened at the top level marks its word with $.
    function mark() { if (st == "P" || st == "B" || st == "DP" || st == "DB") { aW("$"); inw = 1 } }
    function endword() {
      Wd = Wd wb; wb = ""
      if (inw) {
        H = H (nh++ ? "\037" : "") Wd
        if (UB ~ /\{[^}]*(,|\.\.)[^}]*\}/) FL = FL "B"
      }
      # A redirection target is a file, not a destination: its flags do not count.
      if (rt && inw) { FL = rtfl; rt = 0 }
      Wd = ""; UB = ""; inw = 0; aT(" ")
    }
    # A segment ends. A cd, pushd or popd changes the directory for what follows in the
    # same subshell (CDF[depth]); SCD is whether one came before this segment.
    function endseg(pipe,   hw, k2) {
      endword(); T = T tb; tb = ""; IP = IP ib; ib = ""
      if (nh || T ~ /[^ ]/) {
        ns++; HW[ns] = H; TT[ns] = T; FLG[ns] = FL; PJ[ns + 1] = pipe; IPS[ns] = IP; SCD[ns] = CDF[sd]
        split(H, hw, "\037"); k2 = 1
        while (hw[k2] ~ /^(if|then|else|elif|fi|do|done|while|until|!|\{|\}|builtin|command)$/) k2++
        if (hw[k2] ~ /^(cd|pushd|popd)$/) CDF[sd] = 1
      }
      H = ""; nh = 0; T = ""; FL = ""; IP = ""
    }
    # ${NAME}, ${1} and ${#NAME} are plain names; any other ${...} (an operator) can
    # spell any branch.
    function param_op(   j) {
      j = i + 2
      if (C[j] == "#") j++
      while (C[j] ~ /[A-Za-z0-9_]/) j++
      return !(j > i + 2 && C[j] == "}")
    }
    # Here-document bodies start after the line that opened them: skip them (data).
    function skipbodies(   h, rest, e, ln, dl) {
      for (h = 1; h <= NHD; h++) {
        while (i < n) {
          # Look for the line end in a window first: copying the rest of a long command
          # for every body line is quadratic.
          rest = substr(s, i + 1, 4096); e = index(rest, "\n")
          if (!e) { rest = substr(s, i + 1); e = index(rest, "\n") }
          ln = e ? substr(rest, 1, e - 1) : rest
          i += e ? e : length(rest)
          dl = ln; if (HDT[h]) sub(/^\t+/, "", dl)
          if (dl == HD[h]) break
        }
      }
      NHD = 0
    }
    function heredoc(   dash, dlm, ch) {
      i += 2
      if (C[i] == "-") { dash = 1; i++ }
      while (C[i] ~ /[ \t]/) i++
      dlm = ""
      while (i <= n) {
        ch = C[i]
        if (ch ~ /[ \t\n;&|()<>]/) break
        if (ch != "\047" && ch != "\"" && ch != "\\") dlm = dlm ch
        i++
      }
      i--
      HD[++NHD] = dlm; HDT[NHD] = dash
    }
    function tokens(t,   k, x, tk, lt) {
      k = split(t, tk, /[^A-Za-z0-9_.\/@*-]+/)
      for (x = 1; x <= k; x++) {
        if (tk[x] == "") continue
        lt = tolower(tk[x])
        if (tk[x] !~ /\*/) { if (lt ~ /^refs\/heads\//) tk[x] = substr(tk[x], 12); else if (lt ~ /^heads\//) tk[x] = substr(tk[x], 7) }
        print "?" tk[x]
      }
    }
    BEGIN {
      # One array element per character: substr(s, i, 1) measures all of s on each call
      # in the BSD awk macOS ships, which made a long command quadratic.
      s = ENVIRON["PD_CMD"]; n = split(s, C, ""); st = ""; sd = 0
      # Shell functions defined in the command (name() or function name): a call to one
      # may push.
      rest = s
      while (match(rest, /(^|[^A-Za-z0-9_.:-])[A-Za-z_][A-Za-z0-9_.:-]*[ \t]*\([ \t]*\)/)) {
        f = substr(rest, RSTART, RLENGTH); sub(/^[^A-Za-z_]/, "", f); sub(/[ \t]*\([ \t]*\)$/, "", f)
        FN[f] = 1; rest = substr(rest, RSTART + RLENGTH)
      }
      rest = s
      while (match(rest, /(^|[^A-Za-z0-9_])function[ \t]+[A-Za-z_][A-Za-z0-9_.:-]*/)) {
        f = substr(rest, RSTART, RLENGTH); sub(/.*function[ \t]+/, "", f)
        FN[f] = 1; rest = substr(rest, RSTART + RLENGTH)
      }
      for (i = 1; i <= n; i++) {
        c = C[i]; top = substr(st, length(st), 1)
        if (top == "S") { if (c == "\047") pop(); else addq(c); continue }
        if (top == "A") { if (c == "\\") { i++; addq(C[i]); continue } if (c == "\047") pop(); else addq(c); continue }
        if (c == "\\") {
          i++; c = C[i]
          if (st == "") { FL = FL "X"; addw(c) } else addq(c)
          continue
        }
        if (top == "D") {
          if (c == "\"") { pop(); continue }
          if (c == "$" && C[i + 1] == "(") { i++; st = st "P"; FL = FL "P"; mark(); continue }
          if (c == "`") { st = st "B"; FL = FL "P"; mark(); continue }
          if (c == "$" && C[i + 1] == "{" && param_op()) FL = FL "V"
          addq(c); continue
        }
        if (top == "B" && c == "`") { pop(); continue }
        if (c == "\047") { st = st "S"; inw = (st == "S") ? 1 : inw; continue }
        if (c == "\"") { st = st "D"; inw = (st == "D") ? 1 : inw; continue }
        if (c == "`") { st = st "B"; FL = FL "P"; mark(); continue }
        if (c == "$" && C[i + 1] == "(") { i++; st = st "P"; FL = FL "P"; mark(); continue }
        if (c == "$" && C[i + 1] == "\047") { i++; st = st "A"; FL = FL "A"; inw = (st == "A") ? 1 : inw; continue }
        if (c == "$" && C[i + 1] == "{" && param_op()) FL = FL "V"
        if ((c == "<" || c == ">") && C[i + 1] == "(") { i++; st = st "P"; FL = FL "P"; mark(); continue }
        if (c == "<" && C[i + 1] == "<" && C[i + 2] != "" && C[i + 2] != "<") { heredoc(); continue }
        if (c == "\n") {
          if (NHD) skipbodies()
          if (st == "") endseg(0); else { aT(" "); aI(" ") }
          continue
        }
        if (st != "") {
          if (top != "B" && c == "(") { st = st "p"; aT(c); aI(c); continue }
          if (top != "B" && c == ")") { pop(); aI(" "); continue }
          aT(c); aI(c); continue
        }
        if (c == " " || c == "\t") { endword(); continue }
        if (c == ";") { endseg(0); continue }
        if (c == "(") { endseg(0); sd++; CDF[sd] = CDF[sd - 1]; continue }
        if (c == ")") { endseg(0); if (sd > 0) sd--; continue }
        # A redirection: the next word is its target (2>&1 and >&2 name no file).
        if ((c == ">" || c == "<") && !rt) {
          endword()
          while (C[i + 1] ~ /[>&|]/) i++
          if (C[i + 1] !~ /[0-9-]/ || C[i] != "&") { rt = 1; rtfl = FL }
          continue
        }
        if (c == "&") {
          if (C[i + 1] == ">") continue
          if (C[i + 1] == "&") i++
          endseg(0); continue
        }
        if (c == "|") {
          if (C[i + 1] == "|") { i++; endseg(0); continue }
          if (C[i + 1] == "&") i++
          endseg(1); continue
        }
        if (c == "#" && !inw) { while (i < n && C[i + 1] != "\n") i++; continue }
        addw(c)
      }
      endseg(0)
      for (g = 1; g <= ns; g++) {
        # Anything here that git or a shell may run as a push we cannot read makes the
        # protected-branch rule apply (UNS).
        nw = split(HW[g], Hw, "\037")
        envw = ""
        for (x = 1; x <= nw; x++) if (Hw[x] ~ /^GIT_CONFIG(_[A-Z0-9_]*)?=/ || Hw[x] ~ /^--config-env/) envw = envw " " Hw[x]
        if (Hw[1] == "export") expenv = expenv envw
        k = 1
        while (k < nw && Hw[k] ~ /^(if|then|else|elif|fi|do|done|while|until|!|\{|\}|time|command|exec|nohup|sudo|env)$/) k++
        while (k < nw && Hw[k] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) k++
        cb = tolower(base(Hw[k]))
        holder = 0; HID = 0; hide = 0; stdin = 0; hasgit = 0; gsc = ""; argpush = 0; redir = 0
        for (j = k; j <= nw; j++) {
          pi = git_push_at(j, Hw, nw)
          if (pi) {
            holder = 1
            if (!cmdpos(j, Hw, k)) argpush = 1
            # Config redirected for this push: an included file, a branch key, or a
            # HOME, XDG_CONFIG_HOME or GIT_DIR that points git at other config.
            if (INC) redir = 1
            for (x = 1; x < j; x++) if (Hw[x] ~ /^(HOME|XDG_CONFIG_HOME|GIT_DIR)=/) redir = 1
            # A directory change earlier in this subshell: the push may be in another
            # repository, on another branch.
            if (SCD[g] && cmdpos(j, Hw, k)) {
              refinfo(pi, Hw, nw)
              if (!RNR || RHD || tolower(PD) ~ /^(upstream|tracking)$/) print "#moved"
              else print "#movedpd"
            }
          }
          if (tolower(base(Hw[j])) == "git") {
            hasgit = 1; if (gsc == "") gsc = SC
            if (!pi && !known_sc(SC)) UNS = 1
            if (SC == "config") for (x = SCI + 1; x <= nw; x++) if (tolower(Hw[x]) ~ /^alias\./) aldef = 1
          }
        }
        # After git config alias.*, a git subcommand that is not a builtin may be a push.
        if (aldefp && hasgit && !known_sc(gsc) && !holder) hide = 1
        if (aldef) aldefp = 1
        if (Hw[k] in FN) { hide = 1; UNS = 1 }
        if (cb ~ /^(eval|source|\.|xargs|parallel)$/) UNS = 1
        # The unquoted text of a substitution is a command: $(git push origin main).
        if (text_push(IPS[g])) hide = 1
        # Config from the environment (here or exported earlier) or --config-env can set
        # push refspecs, push.default or an alias for push: it counts on a push, when it
        # names an alias or autocorrect or hides a value in $, and when a config file
        # given this way can define the alias a non-builtin subcommand runs.
        allenv = envw expenv
        if (allenv != "" && hasgit && (holder || tolower(allenv) ~ /alias|autocorrect|\$/ || \
            (allenv ~ /GIT_CONFIG(_GLOBAL|_SYSTEM)?=/ && index(" " ENVIRON["PD_BUILTINS"] " ", " " gsc " ") == 0))) envcfg = 1
        if (HID || Hw[k] ~ /\$/) { hide = 1; UNS = 1 }
        # Any other command given a string, with its substitutions: eval "$(...)",
        # bash -c "...", ssh host "git push ...".
        if (cb !~ /^(echo|printf|cat|tee|grep|egrep|fgrep|rg|head|tail|wc|uniq|cut|tr|jq|diff|cmp|test|\[|true|:|ls|cd|gh|git)$/ && text_push(TT[g])) { hide = 1; UNS = 1 }
        for (j = k; j <= nw; j++) {
          if (tolower(base(Hw[j])) !~ /^(bash|sh|zsh|dash|ksh|fish|python[0-9.]*|perl|ruby|node|osascript)$/) continue
          arg = ""
          for (m = j + 1; m <= nw; m++) {
            if (Hw[m] == "-s") stdin = 1
            if (arg == "" && Hw[m] !~ /^-/) arg = Hw[m]
          }
          if (arg == "" || arg == "-" || arg ~ /^\/dev\//) stdin = 1
          if (stdin) UNS = 1
          for (m = j + 1; m <= nw; m++) if (Hw[m] ~ /^-[A-Za-z]*[ceE]/) UNS = 1
          break
        }
        if (holder || hide || stdin) pushany = 1
        if ((holder && FLG[g] ~ /[ABV]/) || redir) print "?*"
        else if ((holder && FLG[g] ~ /[PX]/) || hide || argpush) tokens(TT[g])
        if (stdin) {
          p = g; while (p > 1 && PJ[p]) p--
          e = g; while (e < ns && PJ[e + 1]) e++
          for (x = p; x <= e; x++) tokens(TT[x])
        }
      }
      if (envcfg) { print "?*"; pushany = 1 }
      if (pushany) print "#push"
      if (UNS) print "#unsure"
    }') || { printf '!%s\n' "the command could not be read"; return 1; }
  printf '%s\n' "$raw"
  # From the text reader: a directory change before a push whose destination follows
  # push.default from the config.
  case $'\n'"$raw"$'\n' in *$'\n#movedpd\n'*) _pd_moved_default || return 1 ;; esac
  # A write to git configuration in the command (a redirect, tee, sed -i, cp, mv into
  # .git/, a .../config or a .gitconfig): the push reads config the hook has not seen.
  case $'\n'"$out"$'\n'"$raw"$'\n' in
    *$'\n#push\n'*)
      # bash_write_targets leaves out a ~ or $HOME path: the user's git config by name.
      # The targets go into a variable first: under pipefail a writer cut off by grep -q
      # would fail the test.
      if bash_may_write "$cmd" && { v=$(bash_write_targets "$cmd"); grep -qE '(^|/)\.git/|(^|/)config$|\.gitconfig$' <<< "$v" \
          || grep -qE '(~|\$HOME|\$\{HOME\})/(\.gitconfig|\.config/git/config)' <<< "$cmd"; }; then
        printf '%s\n' '#cfgmoved'
      fi ;;
  esac
  while IFS= read -r line; do
    case "$line" in
      P$'\037'*)
        pd="${line#*$'\037'}"
        if [ "$pd" != send-pack ]; then
          if [ -z "$pd" ]; then
            pd=$(git config --get push.default 2>/dev/null) || { [ $? -eq 1 ] || { printf '!%s\n' "git config --get push.default failed"; return 1; }; pd=""; }
          fi
          case "$pd" in
            matching) _pd_local_branches || return 1 ;;
            upstream|tracking) _pd_upstream ;;
          esac
        fi
        if [ "$first" = 1 ]; then
          first=0
          # Every remote's push refspecs and mirror setting (exit 1: none set).
          v=$(git config --get-regexp '^remote\..*\.push$' 2>/dev/null) || { [ $? -eq 1 ] || { printf '!%s\n' "git config --get-regexp remote.*.push failed"; return 1; }; v=""; }
          while IFS= read -r k; do
            [ -z "$k" ] || _push_dst "${k#* }" || return 1
          done <<< "$v"
          v=$(git config --get-regexp '^remote\..*\.mirror$' 2>/dev/null) || { [ $? -eq 1 ] || { printf '!%s\n' "git config --get-regexp remote.*.mirror failed"; return 1; }; v=""; }
          while IFS= read -r k; do
            case "$(printf '%s' "${k#* }" | tr '[:upper:]' '[:lower:]')" in
              ''|false|no|off|0) ;;
              *) printf '%s\n' '#force'; _pd_local_branches || return 1 ;;
            esac
          done <<< "$v"
        fi ;;
      r$'\037'*) _push_dst "${line#*$'\037'}" || return 1 ;;
      all) _pd_local_branches || return 1 ;;
      cur) case "$pd" in matching|upstream|tracking|nothing) ;; *) get_branch ;; esac ;;
      '#movedpd') _pd_moved_default || return 1 ;;
      '#mirror') printf '%s\n' '#force'; _pd_local_branches || return 1 ;;
      '#'*) printf '%s\n' "$line" ;;
      '?'*) printf '%s\n' "$line" ;;
    esac
  done <<< "$out"
  return 0
}

# Every local branch, or !REASON and failure when git cannot list them.
# #moved when the repository's push.default is upstream or tracking: the destination is
# then the current branch's upstream, which a directory or branch change has moved.
_pd_moved_default() {
  local d=""
  d=$(git config --get push.default 2>/dev/null) || { [ $? -eq 1 ] || { printf '!%s\n' "git config --get push.default failed"; return 1; }; d=""; }
  case "$d" in upstream|tracking) printf '%s\n' '#moved' ;; esac
  return 0
}

_pd_local_branches() {
  local o=""
  o=$(git for-each-ref refs/heads --format='%(refname:short)' 2>&1) || { printf '!git for-each-ref: %s\n' "$(printf '%s' "$o" | head -1)"; return 1; }
  [ -z "$o" ] || printf '%s\n' "$o"
}

# The current branch's upstream branch on its remote: @{u} without the remote's name,
# else branch.<b>.merge without refs/heads/ (@{u} fails when the remote-tracking ref is
# missing, and git still pushes there). Nothing when neither is set.
_pd_upstream() {
  local u=""
  if u=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) && [ -n "$u" ]; then
    printf '%s\n' "${u#*/}"
  elif u=$(git config --get "branch.$(get_branch).merge" 2>/dev/null) && [ -n "$u" ]; then
    printf '%s\n' "${u#refs/heads/}"
  fi
  return 0
}

# The destination branch of one push refspec: `src:dst` and `:dst` (a delete) give dst,
# a bare name itself; a leading + is dropped, and then one leading refs/heads/ or heads/
# (git resolves `topic:heads/main` to main). `:` alone is the matching refspec: every
# local branch. A destination with * (a pattern refspec) is printed whole, for
# branch-safety to match against <name>, heads/<name> and refs/heads/<name>.
_push_dst() {
  local s="${1#+}" d=""
  case "$s" in
    :) _pd_local_branches; return ;;
    *:*) d="${s#*:}" ;;
    *) d="$s" ;;
  esac
  case "$d" in
    *'*'*) ;;
    [Rr][Ee][Ff][Ss]/[Hh][Ee][Aa][Dd][Ss]/*) d="${d#*/*/}" ;;
    [Hh][Ee][Aa][Dd][Ss]/*) d="${d#*/}" ;;
  esac
  printf '%s\n' "$d"
}
