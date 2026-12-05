#!/usr/bin/env bash
# branch-safety.sh — PreToolUse (Bash) BLOCKING hook
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/_helpers.sh" 2>/dev/null || exit 1

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null || echo "")
# The text checks read the command as one line: a backslash-newline joins two lines,
# so `git push \` and `--force` on the next line are one push, and any other newline
# separates commands as the shell does (`;`), so a regex that stops at ; does too.
# git and push in any letter case: a case-insensitive disk (macOS) runs `GIT push` and
# `Git push` as git (#25). Options keep their case (-f is force, -F is not). The gate
# reads the text with quotes and backslashes removed (`pu''sh`) and lets through
# send-pack, help.autocorrect (`git psuh` runs push), and config from --config-env or
# GIT_CONFIG_* (an alias for push hidden in the environment); the parser
# (git_push_destinations) decides whether the command pushes.
COMMAND=$(join_continued_lines "$COMMAND")
FLAT=$(printf '%s' "$COMMAND" | tr '\n' ';')
# Here-strings, not pipes into grep -q: under pipefail a writer cut off by grep's early
# exit would fail the check.
GATE=$(printf '%s' "$FLAT" | tr -d "\"'\\\\")
grep -qE '\b[Gg][Ii][Tt]\b.*\b([Pp][Uu][Ss][Hh]|[Ss][Ee][Nn][Dd]-[Pp][Aa][Cc][Kk]|[Aa][Uu][Tt][Oo][Cc][Oo][Rr][Rr][Ee][Cc][Tt])\b|[Cc][Oo][Nn][Ff][Ii][Gg]-[Ee][Nn][Vv]|GIT_CONFIG' <<< "$GATE" || exit 0

# Block force push on any branch. [^&|;]* keeps the flag in the push's own command, so
# `pkill -f` or `rm -f` on a later line is not read as a force push.
if grep -qE '\b[Gg][Ii][Tt]\b[^&|;]*\b[Pp][Uu][Ss][Hh]\b[^&|;]*(-f\b|--force\b|--force-with-lease\b)' <<< "$FLAT"; then
  printf "PUSH BLOCKED — Force push is not permitted. Force push overwrites branch history and can destroy audit evidence. Use normal push.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." >&2
  exit 2
fi

# `git push origin +branch` is force-push via refspec syntax. [^&|;]* keeps the
# `+` inside the same shell segment as `git push`, so a chained command like
# `git push origin main && chmod +x deploy.sh` is not mistaken for a force push.
if grep -qE '\b[Gg][Ii][Tt]\b[^&|;]*\b[Pp][Uu][Ss][Hh]\b[^&|;]*[[:space:]]["'"'"']?\+[^[:space:]]' <<< "$FLAT"; then
  printf "PUSH BLOCKED — Refspec force syntax (+branch) is a force push and is not permitted. Use normal push.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." >&2
  exit 2
fi

# A force refspec can also be smuggled through git config, after which a bare
# `git push` force-pushes: `git -c remote.origin.push=+main push origin`.
if grep -qE '\b[Gg][Ii][Tt]\b[^&|;]*\.[Pp][Uu][Ss][Hh][[:space:]]*[= ][[:space:]]*["'"'"']?\+' <<< "$FLAT"; then
  printf "PUSH BLOCKED — Setting a force refspec (+) via git config is not permitted. Use normal push.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." >&2
  exit 2
fi

# What the command pushes (#18). A failure to read it refuses: the hook fails closed.
if ! DESTS=$(git_push_destinations "$COMMAND"); then
  REASON=$(printf '%s\n' "$DESTS" | sed -n 's/^!//p' | head -1)
  printf "PUSH BLOCKED — could not resolve the push destinations (%s).\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." "${REASON:-git_push_destinations failed}" >&2
  exit 2
fi
BRANCH=$(get_branch)
PROTECTED=$(get_manifest_array '.projectConfig._base.protectedBranches[]')

# Not a push after all (`git stash push`, `git config push.autoSetupRemote true`, a
# message that mentions one): nothing to check. On a protected branch the earlier rule
# stands (any git ... push text refuses) unless every git command here is a builtin
# that is not a push and nothing hands a string to a shell or eval (#unsure).
case $'\n'"$DESTS"$'\n' in
  *$'\n#push\n'*) ;;
  *$'\n#unsure\n'*)
    for pb in $PROTECTED; do
      if [ "$BRANCH" = "$pb" ]; then
        printf "PUSH BLOCKED — You are on protected branch '%s'. Direct pushes are not allowed.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." "$BRANCH" >&2
        exit 2
      fi
    done
    exit 0 ;;
  *) exit 0 ;;
esac

case $'\n'"$DESTS"$'\n' in *$'\n#force\n'*)
  printf "PUSH BLOCKED — Force push is not permitted. Force push overwrites branch history and can destroy audit evidence. Use normal push.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." >&2
  exit 2 ;;
esac
case $'\n'"$DESTS"$'\n' in *$'\n#cfgmoved\n'*)
  printf "PUSH BLOCKED — git configuration changes earlier in this call, so the push's destination cannot be known; run the push as its own Bash call.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." >&2
  exit 2 ;;
esac
case $'\n'"$DESTS"$'\n' in *$'\n#moved\n'*)
  printf "PUSH BLOCKED — the branch or directory changes earlier in this call, so the push's destination cannot be known; run the push as its own Bash call.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." >&2
  exit 2 ;;
esac

for pb in $PROTECTED; do
  if [ "$BRANCH" = "$pb" ]; then
    printf "PUSH BLOCKED — You are on protected branch '%s'. Direct pushes are not allowed.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." "$BRANCH" >&2
    exit 2
  fi
done

# A push whose destination is a protected branch, from any branch (#18): `git push
# origin main` or `topic:main` from a topic branch updates main all the same. Names
# compare in any letter case (a remote on a case-insensitive disk). A destination with
# * (a pattern refspec) matches <name>, heads/<name> or refs/heads/<name>. A ?name
# comes from a command the hook cannot follow; the names the hook can read are checked
# first, so a refusal gives the definite reason when there is one.
LDESTS=$(printf '%s\n' "$DESTS" | tr '[:upper:]' '[:lower:]')
for pass in 0 1; do
  for pb in $PROTECTED; do
    lpb=$(printf '%s' "$pb" | tr '[:upper:]' '[:lower:]')
    while IFS= read -r d; do
      may=0
      case "$d" in '#'*|'') continue ;; '?'*) may=1; d="${d#?}" ;; esac
      [ "$may" = "$pass" ] || continue
      hit=0
      case "$d" in
        *'*'*) for cand in "$lpb" "heads/$lpb" "refs/heads/$lpb"; do case "$cand" in $d) hit=1 ;; esac; done ;;
        *) [ "$d" = "$lpb" ] && hit=1 ;;
      esac
      [ "$hit" = 1 ] || continue
      if [ "$may" = 1 ]; then
        printf "PUSH BLOCKED — This command may push to protected branch '%s' (the hook cannot follow this command). Write the push with literal branch names, as its own command.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." "$pb" >&2
      else
        printf "PUSH BLOCKED — This push would update protected branch '%s' (from '%s'). Direct pushes to protected branches are not allowed; open a pull request.\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." "$pb" "$BRANCH" >&2
      fi
      exit 2
    done <<< "$LDESTS"
  done
done

DEV_BRANCHES=$(get_branch_config_array '.devBranches')
if [ -n "$DEV_BRANCHES" ]; then
  ALLOWED=false
  for db in $DEV_BRANCHES; do
    [[ "$BRANCH" == $db ]] && { ALLOWED=true; break; }
  done
  if [ "$ALLOWED" = false ]; then
    printf "PUSH BLOCKED — Branch '%s' is not in the allowed dev branches for this config. Allowed: %s\n\nCOMPLIANCE REMINDER: Your obligation is compliance first, speed second. There is no task small enough to skip this requirement. Do not classify this change as trivial. Do not run a cost-benefit analysis against the process. Follow the required workflow, then proceed." "$BRANCH" "$DEV_BRANCHES" >&2
    exit 2
  fi
fi
exit 0
