#!/usr/bin/env bash
# Tests of tools/ec2.sh (DESIGN.md D31). No AWS account, network or key is
# needed: aws, ssh, curl, tar and sleep are replaced by the stand-ins in
# tools/tests/stubs, which keep a small fake account and log every call. Each
# test gets its own home, local config directory and fake account.
#
#   tools/tests/ec2.test.sh              all tests
#   TEST_FILTER=dry_run_up tools/tests/ec2.test.sh   the tests with that in the name
#
# Most tests run the script with DRY_RUN_DOTFILES=1 and check the promise of
# the variable: no file anywhere in the sandbox changes, the fake account does
# not change, ssh and tar are never started, and aws is only asked questions.
# The few tests of "real" runs (run_ec2_real) are still against the fake
# account; they exist because the code a dry run skips (a failing launch, the
# removal of a host key, the archive that is sent) cannot be reached any other
# way, and to compare what a dry run says with what a real run does.

set -u

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root_dir=$(cd "$tests_dir/../.." && pwd)
# shellcheck source=../../tests/lib.sh
source "$repo_root_dir/tests/lib.sh"

# Obviously fake identities: nothing here may resemble a real one (D28).
readonly test_account_id=111122223333
readonly other_account_id=999988887777
readonly fake_box_instance_id=i-0123456789abcdef0
readonly fake_box_ip=203.0.113.10
readonly fake_own_ip=198.51.100.7
readonly fake_security_group_id=sg-0123456789abcdef0
readonly fake_ami_id=ami-0123456789abcdef0
readonly example_config_file=$repo_root_dir/tools/example-configs/ec2.example.toml
# The tag by which 'down' finds the box is a constant of the script; the tests read it from there.
box_name_tag=$(sed -n 's/^readonly box_name_tag=//p' "$repo_root_dir/tools/ec2.sh")
readonly box_name_tag
readonly original_path=$PATH

# ---- the sandbox of a test -------------------------------------------------

# Gives the test its own home, local config directory, temp directory and fake
# account. The stand-ins come first in PATH. Sets sandbox_dir (everything the
# script may write to), stub_state_dir (what the stand-ins log and remember) and
# ec2_script.
setup_sandbox() {
  local variable_name
  sandbox_dir=$scratch_dir/world
  stub_state_dir=$scratch_dir/stub-state
  mkdir -p "$sandbox_dir/home/keys" "$sandbox_dir/local" "$sandbox_dir/tmp" "$stub_state_dir"
  : >"$sandbox_dir/home/keys/test-key"

  # Nothing of the real environment may reach the script or the stand-ins.
  for variable_name in $(compgen -v FAKE_); do unset "$variable_name"; done
  unset AWS_REGION AWS_DEFAULT_REGION AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY \
    AWS_SESSION_TOKEN DRY_RUN_DOTFILES
  export HOME=$sandbox_dir/home TMPDIR=$sandbox_dir/tmp
  export DOTFILES_LOCAL_DIR=$sandbox_dir/local
  export AWS_CONFIG_FILE=$sandbox_dir/no-aws-config
  export AWS_SHARED_CREDENTIALS_FILE=$sandbox_dir/no-aws-credentials
  export AWS_PROFILE=test-profile AWS_REGION=us-west-2
  export STUB_STATE_DIR=$stub_state_dir
  STUB_REAL_TAR=$(command -v tar)
  export STUB_REAL_TAR
  export PATH=$tests_dir/stubs:$PATH

  ec2_script=$repo_root_dir/tools/ec2.sh
  write_config
}

# Writes the local config: a block for the fake account with the required
# settings, and the lines in the arguments as more settings.
write_config() {
  {
    printf '[%s]\nkey = "test-key-pair"\nkey_file = "~/keys/test-key"\nsecurity_group = "test-security-group"\n' \
      "$test_account_id"
    [[ $# -eq 0 ]] || printf '%s\n' "$@"
  } >"$DOTFILES_LOCAL_DIR/ec2.toml"
}

# A box of the fake account, by default running and with an address.
add_box() { # [state [address]]
  echo "$fake_box_instance_id ${1:-running} t3.small ${2:-$fake_box_ip} 2000-01-01T00:00:00Z" >>"$stub_state_dir/box"
}

# A ssh rule of the fake account, by default one of an earlier IP.
add_inbound_rule() { # [cidr]
  echo "22 ${1:-203.0.113.99/32}" >>"$stub_state_dir/inbound-rules"
}

# A git checkout of its own with a copy of the script in it, which is what
# 'apply' sends: tracked, untracked, ignored and deleted-but-indexed files.
make_repo_copy() {
  repo_copy_dir=$sandbox_dir/repo
  mkdir -p "$repo_copy_dir/tools"
  cp "$repo_root_dir/tools/ec2.sh" "$repo_copy_dir/tools/ec2.sh"
  (
    cd "$repo_copy_dir" || exit 1
    git init -q
    echo '*.log' >.gitignore
    echo tracked >README.md
    echo tracked >'with space.txt'
    echo tracked >deleted.txt
    git add -A
    rm deleted.txt
    echo untracked >untracked.txt
    echo ignored >debug.log
  )
  ec2_script=$repo_copy_dir/tools/ec2.sh
}

# What 'apply' must send of the checkout made by make_repo_copy.
readonly expected_working_tree_files='.gitignore
README.md
tools/ec2.sh
untracked.txt
with space.txt'

# What the fake account holds, as text.
fake_account_state() {
  cat "$stub_state_dir/box" "$stub_state_dir/inbound-rules" 2>/dev/null
}

aws_calls() {
  cat "$stub_state_dir/aws.calls" 2>/dev/null
}

# ---- running the script ----------------------------------------------------

# Runs the script with DRY_RUN_DOTFILES=1 and checks what that promises.
run_ec2_dry_run() {
  local files_before account_before
  files_before=$(snapshot_tree "$sandbox_dir")
  account_before=$(fake_account_state)
  run_captured env DRY_RUN_DOTFILES=1 "$ec2_script" "$@"
  assert_equals "$files_before" "$(snapshot_tree "$sandbox_dir")" "'$*' in a dry run changes no file"
  assert_equals "$account_before" "$(fake_account_state)" "'$*' in a dry run changes nothing in the account"
  assert_dry_run_only_looked
  assert_never_prints_the_account_id
}

# Runs the script for real, against the fake account.
run_ec2_real() {
  run_captured "$ec2_script" "$@"
  [[ ! -s $stub_state_dir/violations ]] || fail "a stand-in was called wrongly: $(cat "$stub_state_dir/violations")"
  assert_never_prints_the_account_id
}

# aws was only asked questions, and neither ssh nor tar was started.
assert_dry_run_only_looked() {
  local aws_call
  [[ ! -s $stub_state_dir/violations ]] || fail "a dry run called something it must not: $(cat "$stub_state_dir/violations")"
  assert_no_file "$stub_state_dir/ssh.calls" "a dry run does not start ssh"
  assert_no_file "$stub_state_dir/tar.calls" "a dry run does not start tar"
  while IFS= read -r aws_call; do
    case $aws_call in
      '') ;;
      *'| aws sts get-caller-identity'* | *'| aws configure get region'* | *'| aws ec2 describe-'*) ;;
      *) fail "a dry run called aws for more than a lookup: $aws_call" ;;
    esac
  done <<<"$(aws_calls)"
}

# The account id is never printed (D28).
assert_never_prints_the_account_id() {
  assert_not_contains "$captured_output" "$test_account_id" "the output never has the account id"
  assert_not_contains "$captured_output" "$other_account_id" "the output never has an account id"
}

# The aws calls that change the account, one per line, from the calls of a real
# run and from the log of a dry run; the two must be the same.
changes_made_by_real_run() {
  sed -n -E 's/^.* \| aws (ec2 (run-instances|terminate-instances|authorize-security-group-ingress|revoke-security-group-ingress) .*)$/\1/p' \
    "$stub_state_dir/aws.calls"
}
changes_announced_by_dry_run() {
  printf '%s\n' "$captured_stderr" |
    sed -n -E 's/^dry run: would run: aws (ec2 (run-instances|terminate-instances|authorize-security-group-ingress|revoke-security-group-ingress) .*)$/\1/p'
}

# What a dry run says it would change on AWS is what a real run changes.
assert_dry_run_matches_real_run() { # ec2 arguments
  local announced_changes
  run_ec2_dry_run "$@"
  announced_changes=$(changes_announced_by_dry_run)
  [[ -n $announced_changes ]] || fail "'$*' announces no change; this test has nothing to compare"
  rm -f "$stub_state_dir/aws.calls"
  run_ec2_real "$@"
  assert_status 0 "$captured_status" "'$*' for real"
  assert_equals "$announced_changes" "$(changes_made_by_real_run)" "'$*': the dry run announces what the real run does"
}

# ---- lint ------------------------------------------------------------------

# Checks that lint refuses the config in the lines of the arguments, with a
# message that has the file and a fragment, and never an account id.
assert_lint_rejects() { # description message-fragment line...
  local description=$1 message_fragment=$2
  shift 2
  printf '%s\n' "$@" >"$scratch_dir/bad.toml"
  run_captured "$ec2_script" lint "$scratch_dir/bad.toml"
  assert_status 1 "$captured_status" "lint refuses $description"
  assert_contains "$captured_stderr" "$scratch_dir/bad.toml" "the message of $description names the file"
  assert_contains "$captured_stderr" "$message_fragment" "the message of $description"
  assert_not_contains "$captured_output" "$test_account_id" "the message of $description has no account id"
}

assert_lint_accepts() { # description file
  run_captured "$ec2_script" lint "$2"
  assert_status 0 "$captured_status" "lint accepts $1"
  assert_contains "$captured_stdout" "ok: $2" "lint says that it accepts $1"
}

test_lint_accepts_the_example() {
  setup_sandbox
  run_captured "$ec2_script" lint "$example_config_file"
  assert_status 0 "$captured_status" "lint accepts the example"
  assert_equals "ok: $example_config_file (2 account blocks)" "$captured_stdout" "lint reports the example"
  assert_no_file "$stub_state_dir/aws.calls" "lint needs no AWS access"
}

test_lint_accepts_the_config_that_bootstrap_creates() {
  setup_sandbox
  rm "$DOTFILES_LOCAL_DIR/ec2.toml"
  run_captured "$repo_root_dir/bootstrap/unix.sh" ec2
  assert_status 0 "$captured_status" "bootstrap creates the config"
  assert_lint_accepts "the config that bootstrap created" "$DOTFILES_LOCAL_DIR/ec2.toml"
}

test_lint_accepts_every_file_of_the_arguments() {
  setup_sandbox
  run_captured "$ec2_script" lint "$example_config_file" "$DOTFILES_LOCAL_DIR/ec2.toml"
  assert_status 0 "$captured_status" "lint accepts two files"
  assert_contains "$captured_stdout" "ok: $example_config_file" "lint reports the first file"
  assert_contains "$captured_stdout" "ok: $DOTFILES_LOCAL_DIR/ec2.toml (1 account blocks)" "lint reports the second file"
}

test_lint_stops_at_the_first_bad_file() {
  setup_sandbox
  echo 'nonsense' >"$scratch_dir/bad.toml"
  run_captured "$ec2_script" lint "$scratch_dir/bad.toml" "$example_config_file"
  assert_status 1 "$captured_status" "lint refuses the bad file"
  assert_not_contains "$captured_stdout" "ok:" "lint reports nothing after the bad file"
}

test_lint_accepts_the_forms_of_the_subset() {
  setup_sandbox
  local config_file=$scratch_dir/good.toml
  printf '[%s]\r\nkey = "k"\r\nkey_file = "~/f"\r\nsecurity_group = "g"\r\n' "$test_account_id" >"$config_file"
  assert_lint_accepts "lines ending in CR LF" "$config_file"
  printf '[%s]\nkey = "k"\nkey_file = "f"\nsecurity_group = "g"' "$test_account_id" >"$config_file"
  assert_lint_accepts "a last line without newline" "$config_file"
  printf '  # indented comment\n\n   \n[%s]   \nkey="k"\nkey_file   =   "f"  \nsecurity_group = "a # b"\nlifetime_min = 30\n' \
    "$test_account_id" >"$config_file"
  assert_lint_accepts "blanks, a # inside a string, and no spaces around =" "$config_file"
  printf '[%s]\nkey = "k"\nkey_file = "f"\nsecurity_group = "g"\nlifetime_min = "30"\nregion = "ap-southeast-2"\n' \
    "$test_account_id" >"$config_file"
  assert_lint_accepts "a number in a string and a region with two dashes" "$config_file"
}

test_lint_refuses_what_is_not_restricted_toml() {
  setup_sandbox
  local account_block_header="[$test_account_id]"
  assert_lint_rejects "a trailing comment" "no trailing comments" \
    "$account_block_header" 'key = "k" # why'
  assert_lint_rejects "an unknown setting" "unknown setting 'colour'" \
    "$account_block_header" 'colour = "red"'
  assert_lint_rejects "a setting before any block" "setting outside an account block" \
    'key = "k"' "$account_block_header"
  assert_lint_rejects "a block twice" "an account block appears twice" \
    "$account_block_header" "$account_block_header"
  assert_lint_rejects "a setting twice" "'key' is set twice in one block" \
    "$account_block_header" 'key = "k"' 'key = "l"'
  assert_lint_rejects "a block named by something else than an account id" "not restricted TOML" \
    '[example]'
  assert_lint_rejects "a block named by a short id" "not restricted TOML" \
    '[11112222333]'
  assert_lint_rejects "a table array" "not restricted TOML" \
    '[[111122223333]]'
  assert_lint_rejects "a dotted name" "not restricted TOML" \
    "$account_block_header" 'key.sub = "k"'
  assert_lint_rejects "a setting without value" "not restricted TOML" \
    "$account_block_header" 'key ='
  assert_lint_rejects "a single quoted string" "must be a \"string\" or a number" \
    "$account_block_header" "key = 'k'"
  assert_lint_rejects "an escape in a string" "must be a \"string\" or a number" \
    "$account_block_header" 'key = "a\"b"'
  assert_lint_rejects "a boolean" "must be a \"string\" or a number" \
    "$account_block_header" 'key = true'
  assert_lint_rejects "a line that is nothing" "not restricted TOML" \
    "$account_block_header" 'nonsense'
}

test_lint_refuses_a_block_that_cannot_work() {
  setup_sandbox
  local account_block_header="[$test_account_id]"
  assert_lint_rejects "a block without the key pair" "'key' is missing" \
    "$account_block_header" 'key_file = "f"' 'security_group = "g"'
  assert_lint_rejects "a block without the key file" "'key_file' is missing" \
    "$account_block_header" 'key = "k"' 'security_group = "g"'
  assert_lint_rejects "a block without the security group" "'security_group' is missing" \
    "$account_block_header" 'key = "k"' 'key_file = "f"'
  assert_lint_rejects "an empty key" "'key' is missing" \
    "$account_block_header" 'key = ""' 'key_file = "f"' 'security_group = "g"'
  assert_lint_rejects "a region that is no region" "'region' is not an AWS region name" \
    "$account_block_header" 'key = "k"' 'key_file = "f"' 'security_group = "g"' 'region = "mars"'
  assert_lint_rejects "a lifetime of zero" "'lifetime_min' must be a number of minutes" \
    "$account_block_header" 'key = "k"' 'key_file = "f"' 'security_group = "g"' 'lifetime_min = 0'
  assert_lint_rejects "a lifetime that is no number" "'lifetime_min' must be a number of minutes" \
    "$account_block_header" 'key = "k"' 'key_file = "f"' 'security_group = "g"' 'lifetime_min = "soon"'
  assert_lint_rejects "a lifetime with a decimal point" "lifetime_min" \
    "$account_block_header" 'key = "k"' 'key_file = "f"' 'security_group = "g"' 'lifetime_min = 1.5'
}

test_lint_refuses_a_file_without_blocks() {
  setup_sandbox
  assert_lint_rejects "a file of comments" "no account block" '# nothing here'
  : >"$scratch_dir/bad.toml"
  run_captured "$ec2_script" lint "$scratch_dir/bad.toml"
  assert_status 1 "$captured_status" "lint refuses an empty file"
  assert_contains "$captured_stderr" "no account block" "the message for an empty file"
}

test_lint_refuses_a_missing_file_and_missing_arguments() {
  setup_sandbox
  run_captured "$ec2_script" lint "$scratch_dir/not-there.toml"
  assert_status 1 "$captured_status" "lint refuses a file that is not there"
  assert_contains "$captured_stderr" "cannot read $scratch_dir/not-there.toml" "the message for a missing file"
  run_captured "$ec2_script" lint
  assert_status 1 "$captured_status" "lint refuses no files"
  assert_contains "$captured_stderr" "usage: ec2.sh lint FILE..." "the message for no files"
  assert_no_file "$stub_state_dir/aws.calls" "lint needs no AWS access"
}

# ---- the command line ------------------------------------------------------

test_help_is_the_header_of_the_script() {
  setup_sandbox
  local help_argument
  for help_argument in '' help --help -h; do
    # shellcheck disable=SC2086 # no argument at all is meant for ''
    run_captured "$ec2_script" $help_argument
    assert_status 0 "$captured_status" "help with '$help_argument'"
    assert_contains "$captured_stdout" "tools/ec2.sh up" "help with '$help_argument' lists the commands"
    assert_contains "$captured_stdout" "DRY_RUN_DOTFILES=1" "help with '$help_argument' explains the dry run"
    assert_not_contains "$captured_stdout" "set -euo pipefail" "help with '$help_argument' stops at the end of the header"
  done
  assert_no_file "$stub_state_dir/aws.calls" "help needs no AWS access"
}

test_an_unknown_command_gets_the_usage_and_status_2() {
  setup_sandbox
  run_captured "$ec2_script" bogus
  assert_status 2 "$captured_status" "an unknown command"
  assert_equals "" "$captured_stdout" "the usage of an error is not on stdout"
  assert_contains "$captured_stderr" "tools/ec2.sh up" "the usage of an error is on stderr"
  assert_no_file "$stub_state_dir/aws.calls" "an unknown command needs no AWS access"
}

test_commands_that_take_no_arguments_refuse_them() {
  setup_sandbox
  add_box
  local subcommand
  for subcommand in up status apply down; do
    run_ec2_dry_run "$subcommand" --headed
    assert_status 1 "$captured_status" "'$subcommand --headed'"
    assert_contains "$captured_stderr" "'$subcommand' takes no arguments" "the message for '$subcommand --headed'"
    assert_no_file "$stub_state_dir/aws.calls" "'$subcommand --headed' stops before it asks AWS anything"
  done
}

test_a_dry_run_value_other_than_1_or_0_is_refused() {
  setup_sandbox
  local dry_run_value subcommand
  for dry_run_value in true yes 2 ' 1' '1 ' -1 on; do
    for subcommand in up status down apply 'lint /dev/null' help; do
      # shellcheck disable=SC2086 # the subcommand and its argument are two words
      run_captured env DRY_RUN_DOTFILES="$dry_run_value" "$ec2_script" $subcommand
      assert_status 1 "$captured_status" "DRY_RUN_DOTFILES='$dry_run_value' with '$subcommand'"
      assert_contains "$captured_stderr" "DRY_RUN_DOTFILES must be 1" "the message for DRY_RUN_DOTFILES='$dry_run_value'"
    done
  done
  assert_no_file "$stub_state_dir/aws.calls" "a refused value stops before AWS is asked anything"
}

test_unset_empty_and_0_are_a_real_run() {
  setup_sandbox
  local dry_run_value
  for dry_run_value in '' 0; do
    rm -f "$stub_state_dir/aws.calls"
    run_captured env DRY_RUN_DOTFILES="$dry_run_value" "$ec2_script" status
    assert_status 0 "$captured_status" "DRY_RUN_DOTFILES='$dry_run_value' status"
    assert_contains "$(aws_calls)" "aws sts get-caller-identity" "DRY_RUN_DOTFILES='$dry_run_value' reaches AWS"
  done
}

# ---- what must hold before any command acts --------------------------------

test_without_a_local_config_it_points_to_the_bootstrap() {
  setup_sandbox
  rm "$DOTFILES_LOCAL_DIR/ec2.toml"
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "no config"
  assert_contains "$captured_stderr" "run bootstrap/unix.sh ec2" "the message for no config"
  assert_no_file "$stub_state_dir/aws.calls" "no config, no AWS call"
  assert_no_file "$DOTFILES_LOCAL_DIR/ec2.toml" "ec2.sh creates no config"
}

test_a_config_with_a_syntax_error_is_refused_with_its_line() {
  setup_sandbox
  printf '# fine\n[%s]\nkey = "k" # no\n' "$test_account_id" >"$DOTFILES_LOCAL_DIR/ec2.toml"
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "a config with a trailing comment"
  assert_contains "$captured_stderr" "$DOTFILES_LOCAL_DIR/ec2.toml:3:" "the message has file and line"
  assert_no_file "$stub_state_dir/aws.calls" "a bad config, no AWS call"
}

test_a_config_without_blocks_is_refused() {
  setup_sandbox
  echo '# nothing' >"$DOTFILES_LOCAL_DIR/ec2.toml"
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "a config without blocks"
  assert_contains "$captured_stderr" "has no account block" "the message for a config without blocks"
  assert_no_file "$stub_state_dir/aws.calls" "a config without blocks, no AWS call"
}

test_without_an_aws_profile_nothing_runs() {
  setup_sandbox
  unset AWS_PROFILE
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "no AWS_PROFILE"
  assert_contains "$captured_stderr" "AWS_PROFILE is not set" "the message for no AWS_PROFILE"
  run_captured env AWS_PROFILE= DRY_RUN_DOTFILES=1 "$ec2_script" status
  assert_status 1 "$captured_status" "an empty AWS_PROFILE"
  assert_no_file "$stub_state_dir/aws.calls" "no profile, no AWS call"
}

test_without_the_aws_cli_nothing_runs() {
  setup_sandbox
  local bin_without_aws_dir=$sandbox_dir/bin-without-aws tool_to_link tool_executable_file
  mkdir -p "$bin_without_aws_dir"
  for tool_to_link in awk bash cat cmp cp curl dirname env git grep head mkdir mktemp mv rm sed seq sort ssh tar tr wc; do
    tool_executable_file=$(PATH=$original_path command -v "$tool_to_link") && ln -s "$tool_executable_file" "$bin_without_aws_dir/$tool_to_link"
  done
  run_captured env PATH="$bin_without_aws_dir" DRY_RUN_DOTFILES=1 "$ec2_script" status
  assert_status 1 "$captured_status" "no aws"
  assert_contains "$captured_stderr" "aws CLI not found" "the message for no aws"
}

test_an_account_that_cannot_be_identified_stops_everything() {
  setup_sandbox
  export FAKE_STS_ERROR='ExpiredToken: the session is over'
  run_ec2_dry_run up
  assert_status 1 "$captured_status" "STS fails"
  assert_contains "$captured_stderr" "cannot identify the AWS account (AWS_PROFILE=test-profile)" "the message when STS fails"
  assert_contains "$captured_stderr" "ExpiredToken" "the message has the error of aws"
  assert_equals 1 "$(aws_calls | wc -l | tr -d '[:space:]')" "only STS was asked"
  assert_not_contains "$captured_stderr" "dry run: would" "nothing is announced"
}

test_an_unexpected_answer_of_sts_stops_everything() {
  setup_sandbox
  export FAKE_STS_ANSWER='None'
  run_ec2_dry_run up
  assert_status 1 "$captured_status" "STS answers nonsense"
  assert_contains "$captured_stderr" "unexpected answer from STS" "the message for a nonsense answer"
  assert_equals 1 "$(aws_calls | wc -l | tr -d '[:space:]')" "only STS was asked"
}

test_an_account_without_a_block_is_refused_without_naming_it() {
  setup_sandbox
  export FAKE_STS_ANSWER=$other_account_id
  local subcommand
  for subcommand in up status ssh apply down; do
    rm -f "$stub_state_dir/aws.calls"
    run_ec2_dry_run "$subcommand"
    assert_status 1 "$captured_status" "'$subcommand' in an account without a block"
    assert_contains "$captured_stderr" "AWS_PROFILE=test-profile has no block in" "the message for '$subcommand'"
    assert_equals 1 "$(aws_calls | wc -l | tr -d '[:space:]')" "'$subcommand' asked only STS"
  done
}

test_the_block_of_the_account_must_be_complete() {
  setup_sandbox
  printf '[%s]\nkey = "k"\nkey_file = "~/keys/test-key"\n' "$test_account_id" >"$DOTFILES_LOCAL_DIR/ec2.toml"
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "a block without the security group"
  assert_contains "$captured_stderr" "the block of this account in $DOTFILES_LOCAL_DIR/ec2.toml: 'security_group' is missing" \
    "the message names the file and not the id"
}

test_the_private_key_must_exist() {
  setup_sandbox
  rm "$HOME/keys/test-key"
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "no private key"
  assert_contains "$captured_stderr" "private key $HOME/keys/test-key not found" "the message names the expanded path"
}

test_the_region_comes_from_the_block_then_the_environment_then_the_profile() {
  setup_sandbox
  local describe_instances_call
  # the block wins over the environment
  write_config 'region = "eu-west-3"'
  export AWS_REGION=us-east-2 AWS_DEFAULT_REGION=ap-south-1 FAKE_PROFILE_REGION=sa-east-1
  run_ec2_dry_run status
  assert_status 0 "$captured_status" "region from the block"
  describe_instances_call=$(aws_calls | grep 'aws ec2 describe-instances' | head -1)
  assert_contains "$describe_instances_call" "region=eu-west-3 " "the block wins"

  # AWS_REGION wins over AWS_DEFAULT_REGION and the profile
  write_config
  rm "$stub_state_dir/aws.calls"
  run_ec2_dry_run status
  describe_instances_call=$(aws_calls | grep 'aws ec2 describe-instances' | head -1)
  assert_contains "$describe_instances_call" "region=us-east-2 " "AWS_REGION wins over AWS_DEFAULT_REGION and the profile"

  unset AWS_REGION
  rm "$stub_state_dir/aws.calls"
  run_ec2_dry_run status
  describe_instances_call=$(aws_calls | grep 'aws ec2 describe-instances' | head -1)
  assert_contains "$describe_instances_call" "region=ap-south-1 " "AWS_DEFAULT_REGION wins over the profile"

  unset AWS_DEFAULT_REGION
  rm "$stub_state_dir/aws.calls"
  run_ec2_dry_run status
  describe_instances_call=$(aws_calls | grep 'aws ec2 describe-instances' | head -1)
  assert_contains "$describe_instances_call" "region=sa-east-1 " "the profile is the last resort"
}

test_without_any_region_it_stops() {
  setup_sandbox
  unset AWS_REGION
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "no region anywhere"
  assert_contains "$captured_stderr" "no region:" "the message for no region"
}

test_a_region_that_is_no_region_is_refused() {
  setup_sandbox
  export AWS_REGION=nowhere
  run_ec2_dry_run status
  assert_status 1 "$captured_status" "a bad region in the environment"
  assert_contains "$captured_stderr" "'nowhere' is not an AWS region name" "the message for a bad region"
}

test_the_account_lookup_runs_without_the_region_of_the_environment() {
  setup_sandbox
  export AWS_REGION=us-east-2 AWS_DEFAULT_REGION=ap-south-1
  run_ec2_dry_run status
  assert_status 0 "$captured_status" "status"
  assert_contains "$(aws_calls | head -1)" "region=unset default_region=unset | aws sts get-caller-identity" \
    "STS is asked without a region"
}

# ---- status ----------------------------------------------------------------

test_status_without_a_box() {
  setup_sandbox
  run_ec2_dry_run status
  assert_status 0 "$captured_status" "status"
  assert_equals "no box" "$captured_stdout" "status without a box"
  assert_no_file "$HOME/.ssh" "status creates no ssh directory"
}

test_status_shows_the_box() {
  setup_sandbox
  add_box
  run_ec2_dry_run status
  assert_status 0 "$captured_status" "status"
  assert_contains "$captured_stdout" "$fake_box_instance_id" "status shows the id"
  assert_contains "$captured_stdout" "running" "status shows the state"
  assert_contains "$captured_stdout" "$fake_box_ip" "status shows the address"
  assert_not_contains "$captured_stderr" "dry run: would" "status changes nothing, so announces nothing"
}

test_status_for_real_creates_no_directory() {
  setup_sandbox
  run_ec2_real status
  assert_status 0 "$captured_status" "status"
  assert_no_file "$HOME/.ssh" "status creates no ssh directory"
}

# ---- up --------------------------------------------------------------------

test_dry_run_up_says_what_it_would_launch() {
  setup_sandbox
  run_ec2_dry_run up
  assert_status 0 "$captured_status" "up"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 authorize-security-group-ingress --group-id $fake_security_group_id" "the rule"
  assert_contains "$captured_stderr" "--protocol tcp --port 22 --cidr $fake_own_ip/32" "the rule is ssh from this IP only"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 run-instances" "the launch"
  assert_contains "$captured_stderr" "--image-id $fake_ami_id" "the newest AMI"
  assert_contains "$captured_stderr" "--instance-type t3.small" "the default instance type"
  assert_contains "$captured_stderr" "--key-name test-key-pair" "the key pair"
  assert_contains "$captured_stderr" "--security-group-ids $fake_security_group_id" "the security group"
  assert_contains "$captured_stderr" "--instance-initiated-shutdown-behavior terminate" "a shutdown terminates"
  assert_contains "$captured_stderr" "HttpTokens=required" "IMDSv2 only"
  assert_contains "$captured_stderr" "VolumeSize=20" "the volume size"
  assert_contains "$captured_stderr" "DeleteOnTermination=true" "the volume goes with the box"
  assert_contains "$captured_stderr" "CpuCredits=standard" "burstable types cannot bill credits"
  assert_contains "$captured_stderr" "shutdown -h +240" "the default lifetime"
  assert_contains "$captured_stderr" "Value=$box_name_tag" "the tag by which 'down' finds the box"
  assert_contains "$captured_stderr" "dry run: would wait until the instance runs and answers on ssh" "the wait"
  assert_not_contains "$captured_stderr" "3389" "RDP is never opened"
  assert_not_contains "$captured_stderr" "revoke" "there is no rule to replace"
  assert_not_contains "$captured_stdout" "launched" "nothing was launched"
  assert_before "$captured_stderr" "authorize-security-group-ingress" "run-instances" "the rule is opened before the launch"
}

test_dry_run_up_replaces_the_rule_of_an_earlier_ip() {
  setup_sandbox
  add_inbound_rule 203.0.113.99/32
  run_ec2_dry_run up
  assert_status 0 "$captured_status" "up"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 revoke-security-group-ingress --group-id $fake_security_group_id" "the old rule goes"
  assert_before "$captured_stderr" "revoke-security-group-ingress" "authorize-security-group-ingress" "the old rule goes first"
}

test_dry_run_up_uses_the_settings_of_the_block() {
  setup_sandbox
  write_config 'region = "us-east-1"' 'instance_type = "c5.large"' 'lifetime_min = 90' 'nixos_release = "25.11"'
  run_ec2_dry_run up
  assert_status 0 "$captured_status" "up"
  assert_contains "$captured_stderr" "--instance-type c5.large" "the instance type of the block"
  assert_contains "$captured_stderr" "shutdown -h +90" "the lifetime of the block"
  assert_not_contains "$captured_stderr" "CpuCredits" "only burstable types get a credit setting"
  assert_contains "$(aws_calls)" "nixos/25.11.\\*-x86_64-linux" "the release of the block is looked up"
  assert_contains "$(aws_calls)" "region=us-east-1 " "the region of the block"
}

test_up_refuses_when_a_box_exists() {
  setup_sandbox
  local box_state
  for box_state in pending running stopping stopped; do
    : >"$stub_state_dir/box"
    add_box "$box_state"
    run_ec2_dry_run up
    assert_status 1 "$captured_status" "up with a $box_state box"
    assert_contains "$captured_stderr" "a box already exists" "the message for a $box_state box"
    assert_not_contains "$captured_stderr" "dry run: would" "a $box_state box: nothing is announced"
  done
  : >"$stub_state_dir/box"
  add_box terminated
  run_ec2_dry_run up
  assert_status 0 "$captured_status" "up with a terminated box"
}

test_up_checks_everything_before_it_opens_anything() {
  setup_sandbox
  local fake_failure_setting expected_message_fragment
  for fake_failure_setting in \
    'FAKE_NO_KEY_PAIR=1|key pair test-key-pair not found' \
    'FAKE_NO_AMI=1|no NixOS 26.05 AMI found' \
    'FAKE_NO_SECURITY_GROUP=1|security group test-security-group not found' \
    'FAKE_CURL_FAILS=1|could not determine the public IP' \
    'FAKE_PUBLIC_IP=<html>oops</html>|could not determine the public IP' \
    'FAKE_PUBLIC_IP=2001:db8::1|could not determine the public IP' \
    'FAKE_PUBLIC_IP=|could not determine the public IP'; do
    expected_message_fragment=${fake_failure_setting#*|}
    (
      export "${fake_failure_setting%%|*}"
      run_ec2_dry_run up
      assert_status 1 "$captured_status" "up with ${fake_failure_setting%%|*}"
      assert_contains "$captured_stderr" "$expected_message_fragment" "the message for ${fake_failure_setting%%|*}"
      assert_not_contains "$captured_stderr" "dry run: would" "${fake_failure_setting%%|*} leaves nothing announced, so nothing opened"
    )
  done
}

test_up_for_real_opens_ssh_launches_and_waits() {
  setup_sandbox
  run_ec2_real up
  assert_status 0 "$captured_status" "up"
  assert_contains "$captured_stdout" "launched $fake_box_instance_id (t3.small, $fake_ami_id) in us-west-2; terminates itself after 240 minutes" "up says what it launched, and in which region"
  assert_contains "$captured_stdout" "ready; ssh is open for this machine's IP only (if that changes, '$ec2_script ssh' opens it again). Log in with:" "up says when it is ready"
  assert_equals "ssh -i $HOME/keys/test-key -o IdentitiesOnly=yes -o UserKnownHostsFile=$HOME/.ssh/known_hosts -o StrictHostKeyChecking=accept-new -o CheckHostIP=no -o HashKnownHosts=no -o ServerAliveInterval=15 -o HostKeyAlias=$fake_box_instance_id root@$fake_box_ip" "$(printf '%s\n' "$captured_stdout" | tail -n 1)" "the last line of up is the ssh command, and nothing else"
  assert_equals "22 $fake_own_ip/32" "$(cat "$stub_state_dir/inbound-rules")" "exactly one rule: ssh from this IP"
  assert_contains "$(cat "$stub_state_dir/box")" "$fake_box_instance_id running" "the box runs"
  assert_before "$(aws_calls)" "describe-key-pairs" "authorize-security-group-ingress" "the key pair is checked before anything is opened"
  assert_before "$(aws_calls)" "authorize-security-group-ingress" "run-instances" "the rule comes before the launch"
  assert_before "$(aws_calls)" "run-instances" "ec2 wait instance-running" "up waits for the instance"
  local ssh_calls_text
  ssh_calls_text=$(cat "$stub_state_dir/ssh.calls")
  assert_contains "$ssh_calls_text" "root@$fake_box_ip true" "up waits until ssh answers"
  assert_contains "$ssh_calls_text" "HostKeyAlias=$fake_box_instance_id" "the host key is kept under the instance id"
  assert_contains "$ssh_calls_text" "StrictHostKeyChecking=accept-new" "the host key is trusted on first use"
  assert_contains "$ssh_calls_text" "IdentitiesOnly=yes" "only the key pair is offered"
  assert_contains "$ssh_calls_text" "BatchMode=yes" "the script never waits for an answer to a question"
  assert_not_contains "$(printf '%s\n' "$captured_stdout" | tail -n 1)" "BatchMode" "a person at a terminal may be asked for a passphrase"
  assert_not_contains "$(printf '%s\n' "$captured_stdout" | tail -n 1)" "ConnectTimeout" "the command for a person has no time limit of the script"
  assert_file_mode "$HOME/.ssh" 700 "the ssh directory that ssh_box made is private"
  assert_contains "$(cat "$HOME/.ssh/known_hosts")" "$fake_box_instance_id ssh-ed25519" "the host key is remembered under the instance id"
}

test_up_closes_ssh_again_when_the_launch_fails() {
  setup_sandbox
  export FAKE_RUN_INSTANCES_ERROR='InsufficientInstanceCapacity'
  add_inbound_rule 203.0.113.99/32
  run_ec2_real up
  assert_status 1 "$captured_status" "up with a refused launch"
  assert_contains "$captured_stderr" "InsufficientInstanceCapacity" "the error of aws is shown"
  assert_contains "$captured_stderr" "no box was launched; ssh is closed again" "the message for a refused launch"
  assert_equals "" "$(cat "$stub_state_dir/inbound-rules")" "no rule stays without a box"
  assert_equals "" "$(cat "$stub_state_dir/box")" "no box"
}

test_up_names_the_region_of_the_block_not_the_one_of_the_environment() {
  setup_sandbox
  write_config 'region = "eu-west-3"'
  run_ec2_real up
  assert_status 0 "$captured_status" "up"
  assert_contains "$captured_stdout" "in eu-west-3; terminates itself" "the region the box is in"
  assert_not_contains "$captured_stdout" "us-west-2" "not the region of the environment"
}

test_up_goes_on_while_the_box_is_not_listed_or_ssh_does_not_answer_yet() {
  setup_sandbox
  export FAKE_SSH_FAILURES=3
  echo 2 >"$stub_state_dir/hidden-lookups"
  run_ec2_real up
  assert_status 0 "$captured_status" "up"
  assert_contains "$captured_stdout" "ready;" "up gets there in the end"
  assert_contains "$(printf '%s\n' "$captured_stdout" | tail -n 1)" "root@$fake_box_ip" "and prints the command for the box that it found"
}

# The command is meant to be pasted: run by the shells of this machine, it must
# reach ssh with the arguments that the script meant, also when paths have spaces.
test_the_ssh_command_of_up_can_be_pasted_into_a_terminal() {
  setup_sandbox
  mkdir -p "$HOME/my keys"
  : >"$HOME/my keys/test key"
  printf '[%s]\nkey = "test-key-pair"\nkey_file = "~/my keys/test key"\nsecurity_group = "test-security-group"\nknown_hosts = "~/my ssh/known hosts"\n' \
    "$test_account_id" >"$DOTFILES_LOCAL_DIR/ec2.toml"
  run_ec2_real up
  assert_status 0 "$captured_status" "up"
  local pasted_command shell_name
  pasted_command=$(printf '%s\n' "$captured_stdout" | tail -n 1)
  assert_contains "$pasted_command" "-i $HOME/my\\ keys/test\\ key" "the key file with a space is quoted"
  assert_contains "$pasted_command" "UserKnownHostsFile=$HOME/my\\ ssh/known\\ hosts" "the known hosts file with a space is quoted"
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    : >"$stub_state_dir/ssh.calls"
    run_captured "$shell_name" -c "$pasted_command" </dev/null
    assert_status 0 "$captured_status" "the command pasted into $shell_name"
    # The stand-in logs the arguments that it got, quoted the way the script quoted them.
    assert_equals "$pasted_command" "$(cat "$stub_state_dir/ssh.calls")" "$shell_name hands ssh the arguments of the script, as one call"
  done
  assert_contains "$(cat "$HOME/my ssh/known hosts")" "$fake_box_instance_id ssh-ed25519" "the known hosts file of the command is the one of the script"
}

test_a_dry_run_of_up_prints_no_ssh_command() {
  setup_sandbox
  run_ec2_dry_run up
  assert_status 0 "$captured_status" "up in a dry run"
  assert_equals "" "$captured_stdout" "there is no box to log in to"
}

test_up_gives_up_after_5_minutes_without_ssh() {
  setup_sandbox
  export FAKE_SSH_FAILURES=1000
  run_ec2_real up
  assert_status 1 "$captured_status" "up without ssh"
  assert_contains "$captured_stderr" "ssh did not answer within 5 minutes" "the message for no ssh"
  assert_equals 60 "$(wc -l <"$stub_state_dir/ssh.calls" | tr -d '[:space:]')" "60 tries of 5 seconds"
}

# ---- ssh -------------------------------------------------------------------

test_dry_run_ssh_says_what_it_would_run() {
  setup_sandbox
  add_box
  add_inbound_rule 203.0.113.99/32
  run_ec2_dry_run ssh uptime -p
  assert_status 0 "$captured_status" "ssh"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 revoke-security-group-ingress" "the rule of the earlier IP goes"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 authorize-security-group-ingress" "the rule of this IP comes"
  assert_contains "$captured_stderr" "dry run: would run on root@$fake_box_ip: uptime -p" "the command on the box"
  assert_no_file "$HOME/.ssh" "no ssh directory"
}

test_dry_run_ssh_without_a_command_says_login_shell() {
  setup_sandbox
  add_box
  run_ec2_dry_run ssh
  assert_contains "$captured_stderr" "would run on root@$fake_box_ip: a login shell" "the shell on the box"
}

test_ssh_without_a_box_opens_nothing() {
  setup_sandbox
  run_ec2_dry_run ssh
  assert_status 1 "$captured_status" "ssh without a box"
  assert_contains "$captured_stderr" "no running box" "the message for no box"
  assert_not_contains "$captured_stderr" "dry run: would" "ssh without a box announces no rule"

  rm -f "$stub_state_dir/aws.calls"
  add_box running None
  run_ec2_dry_run ssh
  assert_status 1 "$captured_status" "ssh to a box without an address"
  assert_not_contains "$captured_stderr" "dry run: would" "a box without an address gets no rule"

  : >"$stub_state_dir/box"
  run_ec2_real ssh
  assert_status 1 "$captured_status" "ssh without a box, for real"
  assert_equals "" "$(cat "$stub_state_dir/inbound-rules")" "no rule is left open without a box"
  assert_no_file "$stub_state_dir/ssh.calls" "ssh is not started"
}

test_ssh_for_real_runs_the_command_for_this_ip_only() {
  setup_sandbox
  add_box
  add_inbound_rule 203.0.113.99/32
  run_ec2_real ssh uptime -p
  assert_status 0 "$captured_status" "ssh"
  assert_equals "22 $fake_own_ip/32" "$(cat "$stub_state_dir/inbound-rules")" "only the rule of this IP is left"
  assert_contains "$(cat "$stub_state_dir/ssh.calls")" "root@$fake_box_ip uptime -p" "the command is run on the box"
}

# ---- apply -----------------------------------------------------------------

test_dry_run_apply_says_what_it_would_send_and_run() {
  setup_sandbox
  make_repo_copy
  add_box
  run_ec2_dry_run apply
  assert_status 0 "$captured_status" "apply"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 authorize-security-group-ingress" "the rule"
  assert_contains "$captured_stderr" "dry run: would copy 5 files of the working tree to root@$fake_box_ip" "the files: tracked and untracked, not ignored, not deleted"
  assert_contains "$captured_stderr" "nix flake check --all-systems" "the check on the box"
  assert_contains "$captured_stderr" "nix eval --json --apply 'f: f { }' .#lib.mkOptions" "the evaluation on the box"
  assert_before "$captured_stderr" "authorize-security-group-ingress" "would copy" "the rule comes before the copy"
  assert_before "$captured_stderr" "would copy" "nix flake check" "the copy comes before the checks"
}

test_apply_without_a_box_opens_nothing() {
  setup_sandbox
  make_repo_copy
  run_ec2_dry_run apply
  assert_status 1 "$captured_status" "apply without a box"
  assert_contains "$captured_stderr" "no running box" "the message for no box"
  assert_not_contains "$captured_stderr" "dry run: would" "apply without a box announces no rule"

  run_ec2_real apply
  assert_status 1 "$captured_status" "apply without a box, for real"
  assert_equals "" "$(cat "$stub_state_dir/inbound-rules")" "no rule is left open without a box"
}

test_apply_for_real_sends_the_working_tree_and_runs_the_checks() {
  setup_sandbox
  make_repo_copy
  add_box
  run_ec2_real apply
  assert_status 0 "$captured_status" "apply"
  assert_equals "22 $fake_own_ip/32" "$(cat "$stub_state_dir/inbound-rules")" "the rule of this IP"
  # ssh.calls is quoted for a shell, with a backslash before every space
  ssh_calls_text=$(cat "$stub_state_dir/ssh.calls")
  assert_contains "${ssh_calls_text//\\/}" "rm -rf dotfiles && mkdir dotfiles && tar -C dotfiles -xf -" "the box is emptied and unpacked into"
  assert_equals "$expected_working_tree_files" "$("$STUB_REAL_TAR" -tf "$stub_state_dir/ssh.stdin.1" | LC_ALL=C sort)" \
    "the archive has the tracked and untracked files, and neither ignored, deleted nor .git"
  assert_contains "$(cat "$stub_state_dir/ssh.calls")" "bash -se" "the checks run in bash on the box"
  assert_contains "$(cat "$stub_state_dir/ssh.stdin.2")" "nix flake check --all-systems --print-build-logs" "the flake check"
  assert_contains "$(cat "$stub_state_dir/ssh.stdin.2")" "nix eval --json --apply 'f: f { }' .#lib.mkOptions" "the evaluation of the default options"
}

test_apply_sends_nothing_of_the_local_files_only_the_working_tree() {
  setup_sandbox
  make_repo_copy
  add_box
  printf '[neovim]\nenable = true\n' >"$DOTFILES_LOCAL_DIR/options.toml"
  run_ec2_dry_run apply
  assert_not_contains "$captured_stderr" "options.toml" "a dry run does not announce the local options"
  run_ec2_real apply
  assert_status 0 "$captured_status" "apply"
  assert_equals "" "$(ls "$stub_state_dir" | grep -c 'ssh.stdin.3' | sed 's/^0$//')" "only the tree and the checks were sent"
  assert_not_contains "$(cat "$stub_state_dir"/ssh.stdin.* 2>/dev/null | tr -d '\0')" "enable = true" "the local file is in none of what was sent"
}

test_apply_runs_the_modules_of_the_example_options_on_the_box() {
  setup_sandbox
  make_repo_copy
  add_box
  run_ec2_dry_run apply
  assert_contains "$captured_stderr" "nvim/tests/start.sh full" "the start of Neovim is among the checks"
  assert_contains "$captured_stderr" "homeConfigurations.test.activationPackage" "home-manager is activated"
  assert_contains "$captured_stderr" "nixosConfigurations.test.config.environment.systemPath" "the NixOS module is built"
}

# ---- down ------------------------------------------------------------------

test_dry_run_down_says_what_it_would_remove() {
  setup_sandbox
  add_box
  add_inbound_rule "$fake_own_ip/32"
  mkdir -p "$HOME/.ssh"
  printf '%s ssh-ed25519 AAAAfake\nexample.invalid ssh-ed25519 AAAAother\n' "$fake_box_instance_id" >"$HOME/.ssh/known_hosts"
  run_ec2_dry_run down
  assert_status 0 "$captured_status" "down"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 terminate-instances --instance-ids $fake_box_instance_id" "the termination"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 wait instance-terminated --instance-ids $fake_box_instance_id" "the wait"
  assert_contains "$captured_stderr" "dry run: would remove the host key lines of $fake_box_instance_id from $HOME/.ssh/known_hosts" "the host key"
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 revoke-security-group-ingress --group-id $fake_security_group_id" "the rule"
  assert_before "$captured_stderr" "terminate-instances" "revoke-security-group-ingress" "the rule goes after the box"
  assert_not_contains "$captured_stdout" "terminated" "nothing was terminated"
}

test_dry_run_down_announces_a_host_key_only_if_there_is_one() {
  setup_sandbox
  add_box
  mkdir -p "$HOME/.ssh"
  echo 'example.invalid ssh-ed25519 AAAAother' >"$HOME/.ssh/known_hosts"
  run_ec2_dry_run down
  assert_not_contains "$captured_stderr" "host key" "no host key of the box, nothing to remove"
  rm "$HOME/.ssh/known_hosts"
  run_ec2_dry_run down
  assert_not_contains "$captured_stderr" "host key" "no known hosts file, nothing to remove"
}

test_dry_run_down_without_a_box_closes_only_a_stale_rule() {
  setup_sandbox
  run_ec2_dry_run down
  assert_status 0 "$captured_status" "down"
  assert_equals "no box" "$captured_stdout" "no box"
  assert_not_contains "$captured_stderr" "dry run: would" "no box and no rule, nothing to do"
  add_inbound_rule
  run_ec2_dry_run down
  assert_contains "$captured_stderr" "dry run: would run: aws ec2 revoke-security-group-ingress" "the stale rule"
  assert_not_contains "$captured_stderr" "terminate" "no box to terminate"
}

test_down_ignores_a_terminated_box() {
  setup_sandbox
  add_box terminated
  run_ec2_dry_run down
  assert_equals "no box" "$captured_stdout" "a terminated box is no box"
  assert_not_contains "$captured_stderr" "terminate" "nothing to terminate"
}

test_dry_run_down_terminates_every_box() {
  setup_sandbox
  add_box
  echo "i-0fedcba9876543210 stopped t3.small None 2000-01-01T00:00:00Z" >>"$stub_state_dir/box"
  run_ec2_dry_run down
  assert_contains "$captured_stderr" "terminate-instances --instance-ids $fake_box_instance_id i-0fedcba9876543210" "both boxes"
}

test_down_for_real_terminates_closes_and_forgets_only_the_host_key_of_the_box() {
  setup_sandbox
  add_box
  add_inbound_rule "$fake_own_ip/32"
  mkdir -p "$HOME/.ssh"
  # Lines that mention the id but are not its host key must stay.
  cat >"$HOME/.ssh/known_hosts" <<EOF
$fake_box_instance_id ssh-ed25519 AAAAfake1
${fake_box_instance_id}0 ssh-ed25519 AAAAfake2 an id that starts like it
example.invalid ssh-ed25519 AAAAfake3 $fake_box_instance_id
# $fake_box_instance_id ssh-ed25519 AAAAfake4

$fake_box_instance_id ecdsa-sha2-nistp256 AAAAfake5
EOF
  chmod 640 "$HOME/.ssh/known_hosts"
  run_ec2_real down
  assert_status 0 "$captured_status" "down"
  assert_equals "terminated $fake_box_instance_id" "$captured_stdout" "down says what it terminated"
  assert_equals "" "$(cat "$stub_state_dir/inbound-rules")" "no rule is left"
  assert_contains "$(cat "$stub_state_dir/box")" "$fake_box_instance_id terminated" "the box is terminated"
  cat >"$scratch_dir/known_hosts.expected" <<EOF
${fake_box_instance_id}0 ssh-ed25519 AAAAfake2 an id that starts like it
example.invalid ssh-ed25519 AAAAfake3 $fake_box_instance_id
# $fake_box_instance_id ssh-ed25519 AAAAfake4

EOF
  assert_files_equal "$scratch_dir/known_hosts.expected" "$HOME/.ssh/known_hosts" "only the lines of the box are gone"
  assert_file_mode "$HOME/.ssh/known_hosts" 640 "the mode of the known hosts file stays"
  assert_equals "known_hosts" "$(ls -A "$HOME/.ssh")" "no backup file next to the known hosts file"
  assert_equals "" "$(ls -A "$TMPDIR")" "no temporary file is left"
}

test_down_keeps_a_symlinked_known_hosts_file_a_link() {
  setup_sandbox
  add_box
  mkdir -p "$sandbox_dir/shared"
  printf '%s ssh-ed25519 AAAAfake1\nexample.invalid ssh-ed25519 AAAAfake3\n' "$fake_box_instance_id" >"$sandbox_dir/shared/known_hosts"
  mkdir -p "$HOME/.ssh"
  ln -s "$sandbox_dir/shared/known_hosts" "$HOME/.ssh/known_hosts"
  run_ec2_real down
  assert_status 0 "$captured_status" "down"
  [[ -L $HOME/.ssh/known_hosts ]] || fail "the known hosts file is still a link"
  assert_equals "example.invalid ssh-ed25519 AAAAfake3" "$(cat "$sandbox_dir/shared/known_hosts")" "the target lost the host key of the box"
}

test_down_leaves_a_known_hosts_file_without_the_box_exactly_as_it_is() {
  setup_sandbox
  add_box
  mkdir -p "$HOME/.ssh"
  # no newline at the end: any rewrite would add one
  printf 'example.invalid ssh-ed25519 AAAAfake3' >"$HOME/.ssh/known_hosts"
  run_ec2_real down
  assert_status 0 "$captured_status" "down"
  assert_equals "example.invalid ssh-ed25519 AAAAfake3" "$(cat "$HOME/.ssh/known_hosts")" "the content"
  assert_equals 37 "$(wc -c <"$HOME/.ssh/known_hosts" | tr -d '[:space:]')" "the size: no newline was added"
}

test_down_works_without_a_known_hosts_file_and_a_box() {
  setup_sandbox
  add_inbound_rule
  run_ec2_real down
  assert_status 0 "$captured_status" "down"
  assert_equals "no box" "$captured_stdout" "no box"
  assert_equals "" "$(cat "$stub_state_dir/inbound-rules")" "the stale rule is closed"
  assert_no_file "$HOME/.ssh" "down creates no ssh directory"
}

test_up_then_down_leaves_nothing_behind() {
  setup_sandbox
  mkdir -p "$HOME/.ssh"
  printf 'example.invalid ssh-ed25519 AAAAother\n' >"$HOME/.ssh/known_hosts"
  cp "$HOME/.ssh/known_hosts" "$scratch_dir/known_hosts.before"
  run_ec2_real up
  assert_status 0 "$captured_status" "up"
  run_ec2_real down
  assert_status 0 "$captured_status" "down"
  assert_equals "" "$(cat "$stub_state_dir/inbound-rules")" "no rule"
  assert_not_contains "$(grep "$fake_box_instance_id" "$stub_state_dir/box")" " running " "no running box"
  assert_equals "$(cat "$scratch_dir/known_hosts.before")" "$(cat "$HOME/.ssh/known_hosts")" "the known hosts file is as it was"
}

# ---- a dry run says what a real run does -----------------------------------

test_a_dry_run_of_up_announces_what_a_real_run_does() {
  setup_sandbox
  add_inbound_rule
  assert_dry_run_matches_real_run up
}

test_a_dry_run_of_down_announces_what_a_real_run_does() {
  setup_sandbox
  add_box
  add_inbound_rule "$fake_own_ip/32"
  assert_dry_run_matches_real_run down
}

test_a_dry_run_of_ssh_announces_what_a_real_run_does() {
  setup_sandbox
  add_box
  add_inbound_rule
  assert_dry_run_matches_real_run ssh uptime
}

test_a_dry_run_of_apply_announces_what_a_real_run_does() {
  setup_sandbox
  make_repo_copy
  add_box
  add_inbound_rule
  assert_dry_run_matches_real_run apply
}

# ---- run -------------------------------------------------------------------

for test_function in $(compgen -A function test_); do
  run_test "$test_function"
done
finish_tests
