#!/usr/bin/env bash
# test-branch-safety.sh — Tests for branch-safety hook
#
# Known residuals of the push-destination check (#18), not tested as refusals:
#   - A destination named only at run time (R-23): `B=main; git push origin $B`,
#     `git push origin ${BRANCH}`, `echo main | xargs git push origin`, a $(...) whose
#     text names no protected branch.
#   - An alias for push defined in a config file by an earlier call (`git p origin main`).
#   - A shell function defined in an earlier call or a startup file.
#   - `git -C <other clone> push` with no refspec: the hook reads the current branch of
#     its own repository, not of the other clone (its refspecs are still checked).
#   - Config changes hidden in a shell string beyond the keyword check (a script file,
#     an encoded string).
#   - HOME or XDG_CONFIG_HOME set earlier or in the environment, pointing at a prepared
#     gitconfig; an include.path in the config to a prepared file.
#   - branch.<b>.remote/merge set by an earlier call on a branch with no upstream (read
#     only for push.default upstream/tracking).
# By design: `cd "<repo>" && git push` is refused (the directory changes before the push).
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/helpers/assert.sh"
source "$SCRIPT_DIR/helpers/setup.sh"

HOOK="$HOOK_DIR/branch-safety.sh"

# --- Test: non-push command passes ---
test_non_push_passes() {
  setup_test_project
  INPUT='{"tool_input":{"command":"git status"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "0" "$EXIT" "non-push should pass"
  teardown_test_project
}

# --- Test: push from protected branch blocks ---
test_push_protected_blocks() {
  setup_test_project
  # Default test project is on main, which is in protectedBranches
  INPUT='{"tool_input":{"command":"git push origin main"}}'
  RESULT=$(run_hook "$HOOK" "$INPUT")
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "push from protected branch should block"
  assert_contains "$RESULT" "PUSH BLOCKED" "should say push blocked"
  teardown_test_project
}

# --- Test: push from non-protected branch passes ---
test_push_dev_branch_passes() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push origin feature/test"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "0" "$EXIT" "push from dev branch should pass"
  teardown_test_project
}

# --- Test: force push blocked on any branch ---
test_force_push_blocked() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push --force origin feature/test"}}'
  RESULT=$(run_hook "$HOOK" "$INPUT")
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "force push should block"
  assert_contains "$RESULT" "BLOCKED" "should say blocked"
  teardown_test_project
}

# --- Test: force push with -f flag blocked ---
test_force_push_short_flag_blocked() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push -f origin feature/test"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "force push with -f should block"
  teardown_test_project
}

# --- Test: force-with-lease blocked ---
test_force_with_lease_blocked() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push --force-with-lease origin feature/test"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "force-with-lease should block"
  teardown_test_project
}

# --- Test: chained git push from protected branch blocks ---
test_chained_push_protected_blocks() {
  setup_test_project
  INPUT='{"tool_input":{"command":"echo ok && git push origin main"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "chained push from protected branch should block"
  teardown_test_project
}

# --- Test: refspec force syntax (+branch) blocked ---
test_refspec_force_blocked() {
  setup_test_project
  INPUT='{"tool_input":{"command":"git push origin +main"}}'
  RESULT=$(run_hook "$HOOK" "$INPUT")
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "refspec force push should block"
  assert_contains "$RESULT" "Refspec force syntax" "should mention refspec force syntax"
  teardown_test_project
}

# --- Test: refspec force syntax blocked even on a dev branch ---
test_refspec_force_dev_branch_blocked() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push origin +feature/test"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "refspec force push should block on dev branch too"
  teardown_test_project
}

# --- Test: normal push to non-protected branch still passes (no false positive) ---
test_normal_push_dev_branch_passes() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push origin feature/test"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "0" "$EXIT" "normal push to dev branch should pass"
  teardown_test_project
}

# --- Test: a `+` after a shell separator is not a force refspec ---
# Regression: the detector must not reach across && ; || into a later command.
test_chained_plus_after_push_passes() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git push origin feature/test && chmod +x deploy.sh"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "0" "$EXIT" "chmod +x after && should not read as force push"
  INPUT='{"tool_input":{"command":"git push origin feature/test; echo \"+1 deployed\""}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "0" "$EXIT" "quoted +1 after ; should not read as force push"
  teardown_test_project
}

# --- Test: force refspec smuggled through git config is blocked ---
test_config_force_refspec_blocked() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b feature/test --quiet
  INPUT='{"tool_input":{"command":"git -c remote.origin.push=+main push origin"}}'
  RESULT=$(run_hook "$HOOK" "$INPUT")
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "-c force refspec should block"
  assert_contains "$RESULT" "BLOCKED" "should say blocked"
  INPUT='{"tool_input":{"command":"git config remote.origin.push +refs/heads/main"}}'
  EXIT=$(run_hook_exit_code "$HOOK" "$INPUT")
  assert_exit_code "2" "$EXIT" "git config force refspec should block"
  teardown_test_project
}

# Run the hook on CMD (any quoting: the JSON is built by jq) and set RESULT and EXIT.
run_push() {
  local input
  input=$(jq -nc --arg c "$1" '{tool_input:{command:$c}}')
  RESULT=$(run_hook "$HOOK" "$input")
  EXIT=$(run_hook_exit_code "$HOOK" "$input")
}

# --- #18: a push whose destination is a protected branch is refused from any branch ---
# Each form updates main on the remote though the current branch, topic, is not
# protected. main exists locally, so --all, --mirror and matching include it.
test_push_to_protected_from_topic_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git push origin main' 'git push origin topic:main' 'git push origin HEAD:main' \
      'git push origin HEAD:refs/heads/main' 'git push -u origin main' 'git push origin :main' \
      'git push origin --delete main' 'git push --all origin' 'git push --mirror origin' \
      'GIT push origin main' 'Git -C . push origin main' '/usr/bin/git push origin main' \
      'command git push origin main' 'git -c push.default=matching push origin' \
      'git push --dry-run origin main' 'git push origin :' "git push origin 'refs/heads/*:refs/heads/*'" \
      'git --git-dir=.git push origin main' 'git push origin topic && git push origin topic:main' \
      'git push origin topic:heads/main' 'git-push origin topic:main' '/usr/libexec/git-core/git-push origin main' \
      'git push --al origin' 'git push --mir origin' 'git push --bra origin' 'git push --del origin main'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "from topic, [$cmd] should block"
    assert_contains "$RESULT" "would update protected branch 'main' (from 'topic')" "from topic, [$cmd] should name main and topic"
  done
  teardown_test_project
}

# --- #18: push.default=matching from the repository's config: a bare push sends main ---
test_push_matching_config_from_topic_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  git -C "$TEST_DIR" config push.default matching
  run_push 'git push origin'
  assert_exit_code "2" "$EXIT" "bare push with push.default=matching in config should block"
  assert_contains "$RESULT" "protected branch 'main'" "should name main"
  teardown_test_project
}

# --- #18: a command the split cannot follow falls back to the text rule ---
# A protected name after `push` refuses: substitution, backslash, a variable as the
# command word, git run by a shell from a string or stdin, an inline alias.
test_push_to_protected_unfollowable_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git push origin $(echo main)' 'git push origin "$(echo main)"' 'git push origin `echo main`' \
      'G=git; $G push origin main' 'bash -c "git push origin main"' \
      "printf 'git push origin main' | bash" 'git -c alias.p=push p origin main'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "from topic, unfollowable [$cmd] should block"
    assert_contains "$RESULT" "may push to protected branch 'main'" "unfollowable [$cmd] should say may push"
  done
  teardown_test_project
}

# --- #18: pushes that do not update a protected branch still pass from a topic branch ---
test_push_unprotected_from_topic_passes() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git push origin topic' 'git push -u origin topic' 'git push origin HEAD' \
      'git push origin topic:feature/x' 'git push --tags origin' 'git push origin --delete topic' \
      'git fetch origin main' 'git push' 'git push origin' 'git push -o ci.skip origin topic' \
      'echo "git push origin main"' 'git log --oneline main..topic && git push origin topic' \
      'gh pr create --base main --body "after git push origin topic"' \
      'git push origin topic:refs/heads/main-fix' 'git push origin refs/tags/main' \
      'git push origin topic:refs/heads/heads/main' 'git push --del origin topic' 'git -c push.default=simple push' \
      "git commit -m \"\$(cat <<'EOF'
fix: refuse git push origin main from a topic branch
EOF
)\"" \
      "gh pr create --title x --body \"\$(cat <<'EOF'
Refuses git push origin main from a topic branch.
EOF
)\"" \
      "git commit -F - <<'MSG'
fix: refuse git push origin main from a topic branch
MSG"; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "from topic, [$cmd] should pass"
  done
  teardown_test_project
}

# --- On a protected branch every push is still refused (current-branch rule) ---
test_push_topic_from_protected_blocks() {
  setup_test_project
  git -C "$TEST_DIR" branch topic
  run_push 'git push origin topic'
  assert_exit_code "2" "$EXIT" "push of topic while on main should block"
  assert_contains "$RESULT" "You are on protected branch 'main'" "should give the current-branch reason"
  teardown_test_project
}

# --- #18: push.default upstream or tracking sends the branch to its upstream ---
# topic tracks origin/main, so a bare push under upstream/tracking updates main.
test_push_upstream_default_from_topic_blocks() {
  setup_test_project
  setup_remote
  git -C "$TEST_DIR" checkout -b topic --track origin/main --quiet
  local cmd
  for cmd in 'git -c push.default=upstream push' 'git -c push.default=tracking push' 'git -c push.default=upstream push origin' \
      'git -c push.default=upstream push origin topic'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] with topic tracking main should block"
    assert_contains "$RESULT" "would update protected branch 'main' (from 'topic')" "[$cmd] should name main"
  done
  git -C "$TEST_DIR" config push.default upstream
  run_push 'git push'
  assert_exit_code "2" "$EXIT" "bare push with push.default=upstream in config should block"
  assert_contains "$RESULT" "would update protected branch 'main' (from 'topic')" "config upstream should name main"
  teardown_test_project
}

# --- #18: remote.<name>.push refspecs are what a push sends, with or without a refspec ---
test_push_remote_push_config_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git -c remote.origin.push=topic:main push origin' 'git -c remote.origin.push=refs/heads/topic:refs/heads/main push'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "would update protected branch 'main' (from 'topic')" "[$cmd] should name main"
  done
  git -C "$TEST_DIR" config remote.origin.push refs/heads/topic:refs/heads/main
  for cmd in 'git push origin' 'git push' 'git push origin topic'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] with remote.origin.push topic:main in config should block"
    assert_contains "$RESULT" "would update protected branch 'main' (from 'topic')" "config [$cmd] should name main"
  done
  # Every remote's push refspecs count, whichever remote the push names.
  git -C "$TEST_DIR" config --unset remote.origin.push
  git -C "$TEST_DIR" config remote.upstream.push refs/heads/topic:refs/heads/main
  run_push 'git push origin topic'
  assert_exit_code "2" "$EXIT" "remote.upstream.push should be checked on a push to origin too"
  teardown_test_project
}

# --- #18: git -C <other clone>: its refspecs are checked; its current branch is not (a residual) ---
test_push_other_clone() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local other="${TEST_DIR}_remote.git"
  git clone --quiet "$TEST_DIR" "$other" 2>/dev/null
  git -C "$other" checkout --quiet main
  run_push "git -C $other push origin topic:main"
  assert_exit_code "2" "$EXIT" "-C other clone with a refspec to main should block"
  run_push "git -C $other push origin"
  assert_exit_code "0" "$EXIT" "-C other clone on main with no refspec passes (a residual)"
  teardown_test_project
}

# --- Round 3: the text rule reads only the segment that holds the push ---
# A PR body or message in a later segment that mentions `git push origin main` is data.
test_push_chained_message_passes() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in "git push -u origin topic && gh pr create --base main --body \"\$(cat <<'EOF'
Refuses git push origin main (#18); a ) paren.
EOF
)\"" \
      'git push origin HEAD && gh pr create --base main --head "$(git branch --show-current)" --fill' \
      'git push -u origin topic && \
gh pr create --base main --fill' \
      "git push origin topic && git commit -m \"\$(printf 'git push origin main')\"" \
      'git push origin topic
chmod +x deploy.sh' 'git push -u origin topic && tar -cf out.tar src' \
      'git push origin --push-o main topic' 'git push --repo=origin main'; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "from topic, [$cmd] should pass"
  done
  for cmd in 'git status && git push origin $(echo main)' 'git push origin topic && git push origin "$(echo main)"'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "from topic, disguised push in a later segment [$cmd] should block"
  done
  teardown_test_project
}

# --- Round 3: a branch or directory change earlier in the call hides the destination ---
test_push_after_branch_change_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git checkout main && git merge --ff-only topic && git push' 'git switch main && git push origin HEAD' \
      'cd ../other && git pull && git push' 'GIT Checkout main && git push origin' 'pushd ../x && git push origin @'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "the branch or directory changes earlier in this call" "[$cmd] should give the moved reason"
  done
  run_push 'git checkout main && git push origin topic:feature/x'
  assert_exit_code "0" "$EXIT" "explicit non-protected destination after a checkout should pass"
  teardown_test_project
}

# --- Round 3: remote.<r>.mirror=true makes a plain push a forced mirror push ---
test_push_mirror_remote_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  run_push 'git -c remote.origin.mirror=true push origin'
  assert_exit_code "2" "$EXIT" "-c remote.origin.mirror=true should block"
  assert_contains "$RESULT" "Force push is not permitted" "-c mirror should give the force reason"
  git -C "$TEST_DIR" remote add --mirror=push backup "${TEST_DIR}_remote.git"
  run_push 'git push backup'
  assert_exit_code "2" "$EXIT" "push to a remote added with --mirror=push should block"
  assert_contains "$RESULT" "Force push is not permitted" "mirror remote should give the force reason"
  teardown_test_project
}

# --- Round 3: newlines and backslash-newlines are folded before the text checks ---
test_push_continuation_lines_block() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  run_push 'git -C . \
push origin topic:main'
  assert_exit_code "2" "$EXIT" "continued -C push to main should block"
  assert_contains "$RESULT" "would update protected branch 'main'" "continued push should name main"
  run_push 'git push \
--force origin topic'
  assert_exit_code "2" "$EXIT" "continued --force should block"
  assert_contains "$RESULT" "Force push is not permitted" "continued --force should give the force reason"
  teardown_test_project
}

# --- Round 3: config given through the environment or --config-env cannot be followed ---
test_push_env_config_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git --config-env=alias.p=PUSHCMD p origin main' \
      'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=alias.p GIT_CONFIG_VALUE_0=push git p origin main' \
      "GIT_CONFIG_PARAMETERS=\"'remote.origin.push'='topic:main'\" git push origin" \
      'GIT_CONFIG_GLOBAL=/tmp/cfg git p origin main'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "may push to protected branch 'main'" "[$cmd] should say may push"
  done
  # A config file for a builtin that is not a push changes nothing the hook checks.
  run_push 'GIT_CONFIG_GLOBAL=/dev/null git status && git push origin topic'
  assert_exit_code "0" "$EXIT" "GIT_CONFIG_GLOBAL on git status beside a push of topic should pass"
  teardown_test_project
}

# --- Round 3: pattern refspecs, spellings the hook cannot read, other push commands ---
test_push_round3_forms_block() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in "git push origin 'refs/*:refs/*'" "git push origin 'refs/heads*:refs/heads*'" \
      'git --shallow-file /tmp/x push origin main' 'git send-pack ../r.git topic:main' \
      'git -c help.autocorrect=1 psuh origin main' "git pu''sh origin main" \
      'git push origin topic:Main' 'git push origin MAIN' 'git push origin ma\in'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "would update protected branch 'main'" "[$cmd] should name main"
  done
  for cmd in 'git push origin topic:{main,x}' 'git push origin ${X:-main}' "git push origin \$'m\\x61in'" \
      'sh -c "git-push origin main"' 'git-push origin $(echo main)'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "may push to protected branch 'main'" "[$cmd] should say may push"
  done
  for cmd in 'git push -uf origin topic' 'git push -fu origin topic' 'git push --forc origin topic'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "Force push is not permitted" "[$cmd] should give the force reason"
  done
  run_push 'git send-pack ../r.git topic'
  assert_exit_code "0" "$EXIT" "send-pack of topic should pass"
  teardown_test_project
}

# --- Round 3: the upstream comes from branch.<b>.merge when @{u} cannot resolve ---
test_push_upstream_from_merge_config_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  git -C "$TEST_DIR" config branch.topic.remote origin
  git -C "$TEST_DIR" config branch.topic.merge refs/heads/main
  run_push 'git -c push.default=upstream push'
  assert_exit_code "2" "$EXIT" "upstream from branch.topic.merge should block"
  assert_contains "$RESULT" "would update protected branch 'main'" "should name main"
  teardown_test_project
}

# --- Round 3: when the destinations cannot be read, the hook refuses ---
# The project folder is not a git repository, so git cannot list its branches for --all.
test_push_unresolvable_blocks() {
  setup_test_project
  local dir="${TEST_DIR}_remote.git" input
  mkdir -p "$dir/.claude"
  printf '%s\n' '{"projectConfig":{"_base":{"protectedBranches":["main"]},"branches":[]}}' > "$dir/.claude/manifest.json"
  input=$(jq -nc --arg c 'git push --all origin' '{tool_input:{command:$c}}')
  RESULT=$(cd "$dir" && printf '%s\n' "$input" | CLAUDE_PROJECT_DIR="$dir" bash "$HOOK" 2>&1)
  EXIT=$(cd "$dir" && printf '%s\n' "$input" | CLAUDE_PROJECT_DIR="$dir" bash "$HOOK" >/dev/null 2>&1; echo $?)
  assert_exit_code "2" "$EXIT" "--all outside a repository should block"
  assert_contains "$RESULT" "could not resolve the push destinations" "should say it could not resolve"
  teardown_test_project
}

# --- Round 3: commands that only name push are not pushes, even on a protected branch ---
test_not_a_push_on_protected_passes() {
  setup_test_project
  local cmd
  for cmd in 'git stash push' 'git stash push -m "before git push origin main"' \
      'git config push.autoSetupRemote true' 'echo "git push origin main"'; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "on main, [$cmd] is not a push and should pass"
  done
  teardown_test_project
}

# --- Round 3: a long message beside a push is read in time (the hook's timeout is 30 s) ---
# 1,000 body lines (58 KB): a quadratic step here took over 13 s before.
test_push_long_message_is_fast() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local body="" i=0 start
  while [ "$i" -lt 1000 ]; do body="${body}line of body text with (parens) and git push origin main
"; i=$((i + 1)); done
  start=$SECONDS
  run_push "git push -u origin topic && gh pr create --base main --body \"\$(cat <<'EOF'
${body}EOF
)\""
  assert_exit_code "0" "$EXIT" "push of topic beside a 58 KB PR body should pass"
  assert_equals "1" "$(( SECONDS - start < 10 ))" "hook runs on a 58 KB command should take under 10 s together (took $(( SECONDS - start )) s)"
  teardown_test_project
}

# --- Round 4: git configuration changed earlier in the call hides the destination ---
# The hook reads the configuration as it is before the command runs.
test_push_after_config_change_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in "git remote add --mirror=push b ${TEST_DIR}_remote.git && git push b" \
      'git config push.default matching && git push origin' \
      'git branch -u origin/main && git -c push.default=upstream push' \
      'git remote set-url origin ../x && git push origin topic' 'git symbolic-ref HEAD refs/heads/main && git push' \
      'export GIT_CONFIG_COUNT=1 && git push origin topic' 'GIT_CONFIG_GLOBAL=/tmp/c; git push origin topic' \
      'git branch --unset-upstream; git push'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "git configuration changes earlier in this call" "[$cmd] should give the configuration reason"
  done
  for cmd in 'git config user.name x' 'git remote -v && git push origin topic' "git remote add b ${TEST_DIR}_remote.git" \
      'git branch -v && git push origin topic'; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "[$cmd] should pass"
  done
  teardown_test_project
}

# --- Round 5 (N1): pushes the parser cannot see are refused on a protected branch, as before ---
test_hidden_push_on_protected_blocks() {
  setup_test_project
  local cmd
  for cmd in 'echo "$(git push origin main 2>&1)"' "eval \"\$(printf 'git push origin main')\"" \
      'g() { git "$@"; }; g push origin main' 'git config alias.p push; git p origin main' \
      'git p origin main; echo "push done"'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "on main, hidden push [$cmd] should block"
    assert_contains "$RESULT" "You are on protected branch 'main'" "on main, [$cmd] should give the current-branch reason"
  done
  for cmd in 'git stash push -m wip' 'git config push.autoSetupRemote true' 'echo "git push origin main"'; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "on main, [$cmd] is not a push and should pass"
  done
  teardown_test_project
}

# --- Round 5 (N1): from a topic branch the same hidden pushes are read by the text rule ---
test_hidden_push_from_topic_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in "eval \"\$(printf 'git push origin topic:main')\"" "bash -c \"\$(printf 'git push origin topic:main')\"" \
      'echo "$(git push origin topic:main 2>&1)"' 'g() { git "$@"; }; g push origin topic:main' \
      'function g { git "$@"; }; g push origin topic:main' 'git config alias.p push; git p origin topic:main' \
      'echo git push origin main'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "from topic, hidden push [$cmd] should block"
    assert_contains "$RESULT" "may push to protected branch 'main'" "from topic, [$cmd] should say may push"
  done
  teardown_test_project
}

# --- Round 5 (N2): a force flag of a later command is not a force push ---
test_force_flag_of_later_command_passes() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git push -u origin topic
rm -f /tmp/x.lock' 'git push -u origin topic
pip install --force-reinstall foo' 'git push -u origin topic
pkill -f "vite dev"'; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "from topic, [$cmd] should pass"
  done
  run_push 'git push -f origin topic'
  assert_exit_code "2" "$EXIT" "git push -f should still block"
  teardown_test_project
}

# --- Round 5 (N3/N4): more configuration changes, config redirected for the push ---
test_push_round5_config_blocks() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git branch -uorigin/main && git push' 'printf x > .git/config && git push origin topic' \
      'cp /tmp/g .git/config && git push origin topic' 'printf x >> ~/.gitconfig && git push origin topic' \
      'tee .git/config < /dev/null && git push origin topic' \
      "bash -c 'git config push.default matching' && git push origin"; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "git configuration changes earlier in this call" "[$cmd] should give the configuration reason"
  done
  for cmd in 'HOME=/tmp/h git push origin topic' 'XDG_CONFIG_HOME=/tmp/x git push origin topic' \
      'GIT_DIR=../o/.git git push origin topic' 'git -c include.path=/tmp/c push origin topic' \
      'git -c includeIf.onbranch:topic.path=/tmp/c push origin topic' \
      'git -c branch.topic.merge=refs/heads/main -c push.default=upstream push'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "may push to protected branch 'main'" "[$cmd] should say may push"
  done
  for cmd in 'git push origin topic:refs/HEADS/main' 'git push origin topic:HEADS/main'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "would update protected branch 'main'" "[$cmd] should name main"
  done
  teardown_test_project
}

# --- Round 5: plain names, redirect targets, config reads and subshell cd are not hidden pushes ---
test_push_round5_allowed() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'git push origin ${BRANCH}' 'git push origin "${BRANCH}"' 'git push origin topic > "${TMPDIR}/x.log"' \
      'git push origin topic > "$(echo main)"' 'git config --get user.name && git push origin topic' \
      'git config -l && git push origin topic' '(cd /tmp && ls) && git push' \
      'git push origin topic && git commit -m "$(printf '"'"'git push origin main'"'"')"'; do
    run_push "$cmd"
    assert_exit_code "0" "$EXIT" "from topic, [$cmd] should pass"
  done
  run_push '(cd ../other && git push)'
  assert_exit_code "2" "$EXIT" "a push after cd inside the same subshell should block"
  teardown_test_project
}

# --- #25: git and push in any letter case (a case-insensitive disk runs GIT) ---
test_force_push_any_case_blocked() {
  setup_test_project
  git -C "$TEST_DIR" checkout -b topic --quiet
  local cmd
  for cmd in 'GIT push --force origin topic' 'Git push -f origin topic' 'git PUSH --force origin topic' \
      'GIT push origin +topic'; do
    run_push "$cmd"
    assert_exit_code "2" "$EXIT" "[$cmd] should block"
    assert_contains "$RESULT" "[Ff]orce" "[$cmd] should give the force reason"
  done
  teardown_test_project
}

# --- Run all tests ---
echo "branch-safety.sh"
test_non_push_passes
test_push_protected_blocks
test_push_dev_branch_passes
test_force_push_blocked
test_force_push_short_flag_blocked
test_force_with_lease_blocked
test_chained_push_protected_blocks
test_refspec_force_blocked
test_refspec_force_dev_branch_blocked
test_chained_plus_after_push_passes
test_config_force_refspec_blocked
test_normal_push_dev_branch_passes
test_push_to_protected_from_topic_blocks
test_push_matching_config_from_topic_blocks
test_push_to_protected_unfollowable_blocks
test_push_unprotected_from_topic_passes
test_push_topic_from_protected_blocks
test_force_push_any_case_blocked
test_push_upstream_default_from_topic_blocks
test_push_remote_push_config_blocks
test_push_other_clone
test_push_chained_message_passes
test_push_after_branch_change_blocks
test_push_mirror_remote_blocks
test_push_continuation_lines_block
test_push_env_config_blocks
test_push_round3_forms_block
test_push_upstream_from_merge_config_blocks
test_push_unresolvable_blocks
test_not_a_push_on_protected_passes
test_push_long_message_is_fast
test_push_after_config_change_blocks
test_hidden_push_on_protected_blocks
test_hidden_push_from_topic_blocks
test_force_flag_of_later_command_passes
test_push_round5_config_blocks
test_push_round5_allowed
run_tests
