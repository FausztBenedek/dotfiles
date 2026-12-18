#!/usr/bin/env bash
# Tests of bootstrap/unix.sh (DESIGN.md D30, D31), run, and sourced into bash and
# zsh. Everything happens in a scratch directory: the home and the local config
# directory of a test are its own, so nothing of the machine is read or changed.
# The zsh and dash tests are skipped on a machine that has no such shell.
#
#   bootstrap/tests/unix.test.sh
#   TEST_FILTER=dry_run bootstrap/tests/unix.test.sh   the tests with that in the name
#
# DRY_RUN_DOTFILES=1 must create nothing and say what it would create; the
# tests of it compare a snapshot of the whole sandbox before and after.

# The snippets given to "bash -c" and "zsh -c" below are single quoted on
# purpose: they expand in that shell, not here.
# shellcheck disable=SC2016
set -u

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root_dir=$(cd "$tests_dir/../.." && pwd)
# shellcheck source=../../tests/lib.sh
source "$repo_root_dir/tests/lib.sh"

# The PATH of the machine, before a test replaces it.
readonly original_path=$PATH
readonly example_config_file=$repo_root_dir/tools/example-configs/ec2.example.toml
readonly options_example_file=$repo_root_dir/tools/example-configs/options.example.toml

# ---- the sandbox of a test -------------------------------------------------

# Gives the test its own home and local config directory (not created yet), and
# a PATH of its own, see make_stub_path. Sets sandbox_dir (everything the script
# may write to), local_config_dir, local_config_file, stub_log_file and
# bootstrap_script.
setup_sandbox() {
  sandbox_dir=$scratch_dir/world
  mkdir -p "$sandbox_dir/home"
  unset DRY_RUN_DOTFILES CDPATH XDG_CONFIG_HOME STUB_UNAME STUB_BREW_FAILS
  export HOME=$sandbox_dir/home
  export DOTFILES_LOCAL_DIR=$sandbox_dir/local
  local_config_dir=$DOTFILES_LOCAL_DIR
  local_config_file=$local_config_dir/ec2.toml
  bootstrap_script=$repo_root_dir/bootstrap/unix.sh
  # Outside the sandbox, so that a stub that logs does not change a snapshot of it.
  stub_log_file=$scratch_dir/stub.log
  : >"$stub_log_file"
  export STUB_LOG_FILE=$stub_log_file
  make_stub_path "$sandbox_dir/bin"
  export PATH=$sandbox_dir/bin
}

# Makes a directory that is the whole PATH of a test: the basic tools the script
# and the tests use (links to the real ones), and stand-ins for everything the
# Neovim bootstrap looks for or runs, so that the machine's own tools, and
# Homebrew, are never seen or used. A tool is missing from a test by removing
# its stand-in. The stand-ins:
#   uname           says Darwin (STUB_UNAME=Linux for Linux)
#   brew, npm       log what they were asked to $STUB_LOG_FILE, and "install" by
#                   making a stand-in for what the package provides
#                   (STUB_BREW_FAILS=1: brew install fails)
#   tree-sitter, nvim  report versions 0.27.3 and 0.12.2
#   every other tool of the core profile: succeed and do nothing
make_stub_path() { # directory
  local bin_dir=$1 utility utility_path tool_exe
  mkdir -p "$bin_dir"
  hash -r # a program found earlier may be one of the links of a previous call
  for utility in bash zsh dash sh env awk sed cat mkdir ln readlink dirname basename rm cp mv tr sort head \
    tail grep wc cksum find stat mktemp cmp diff touch chmod date sleep ls tee cut comm uniq; do
    utility_path=$(PATH=$original_path command -v "$utility") || continue
    ln -sf "$utility_path" "$bin_dir/$utility"
  done
  printf '%s\n' '#!/bin/sh' 'printf "%s\n" "${STUB_UNAME:-Darwin}"' >"$bin_dir/uname"
  printf '%s\n' '#!/bin/sh' 'exit 0' >"$bin_dir/stub-tool"
  printf '%s\n' '#!/bin/sh' 'echo "tree-sitter 0.27.3 (stub)"' >"$bin_dir/tree-sitter.template"
  printf '%s\n' '#!/bin/sh' 'echo "NVIM v0.12.2"' >"$bin_dir/nvim.template"
  cp "$bin_dir/tree-sitter.template" "$bin_dir/tree-sitter"
  cp "$bin_dir/nvim.template" "$bin_dir/nvim"
  # brew install X makes a stand-in for the program of X; npm for node.
  cat >"$bin_dir/brew" <<'BREW'
#!/bin/sh
cat >/dev/null # like the real one, which reads its standard input
echo "brew $*" >>"$STUB_LOG_FILE"
[ "$1" = install ] || exit 0
[ -z "${STUB_BREW_FAILS:-}" ] || exit 1
bin_dir=$(dirname "$0")
for package in "$@"; do
  case $package in
    install) continue ;;
    tree-sitter-cli) program=tree-sitter ;;
    neovim) program=nvim ;;
    node) program=npm ;;
    *) program=$package ;;
  esac
  case $program in
    tree-sitter | nvim | npm) cp "$bin_dir/$program.template" "$bin_dir/$program" ;;
    *) cp "$bin_dir/stub-tool" "$bin_dir/$program" ;;
  esac
done
BREW
  cat >"$bin_dir/npm.template" <<'NPM'
#!/bin/sh
cat >/dev/null
echo "npm $*" >>"$STUB_LOG_FILE"
[ "$1" = install ] || exit 0
bin_dir=$(dirname "$0")
cp "$bin_dir/stub-tool" "$bin_dir/$3"
NPM
  cp "$bin_dir/npm.template" "$bin_dir/npm"
  # Not "*": most of the directory is links to real programs.
  chmod +x "$bin_dir/uname" "$bin_dir/stub-tool" "$bin_dir/tree-sitter" "$bin_dir/nvim" "$bin_dir/brew" \
    "$bin_dir/tree-sitter.template" "$bin_dir/nvim.template" "$bin_dir/npm.template" "$bin_dir/npm"
  # One stand-in for each program of the core profile (the first of the names).
  while IFS=$'\t' read -r _ exe_names _; do
    tool_exe=${exe_names%% *}
    [[ -e $bin_dir/$tool_exe ]] || cp "$bin_dir/stub-tool" "$bin_dir/$tool_exe"
  done < <(PATH=$original_path bash -c '. "$1"; _bootstrap_nvim_core_tools brew yes' _ "$repo_root_dir/bootstrap/unix.sh")
}

# Takes the stand-in of the tool $1 off the PATH of the test.
remove_tool() { # program
  rm -f "$sandbox_dir/bin/$1"
}

# Copies the script and the examples to $1 (a checkout of its own); with
# --without-examples, leaves the examples out. The Neovim config and its tool list are
# there too, as the bootstrap of everything needs them.
make_checkout_copy() { # directory [--without-examples]
  mkdir -p "$1/bootstrap" "$1/tools/example-configs" "$1/nvim" "$1/configs/nvim"
  cp "$repo_root_dir/bootstrap/unix.sh" "$1/bootstrap/unix.sh"
  cp "$repo_root_dir/nvim/tools.toml" "$1/nvim/tools.toml"
  [[ ${2:-} == --without-examples ]] || cp "$example_config_file" "$options_example_file" "$1/tools/example-configs/"
}

# Runs the command in the arguments from the directory $1 (see run_captured).
run_captured_in() { # directory command arguments...
  local directory=$1
  shift
  run_captured bash -c 'cd "$1" && shift && exec "$@"' _ "$directory" "$@"
}

# Skips the rest of the test, which counts as passed, if a command is missing.
require_command() {
  command -v "$1" >/dev/null && return 0
  echo "skip $current_test_name: $1 is not installed"
  return 1
}

# Runs the script in a dry run and checks what that promises: nothing in the
# sandbox changed, and what would be done is said on stderr.
run_dry_run() { # script arguments
  local files_before
  files_before=$(snapshot_tree "$sandbox_dir")
  run_captured env DRY_RUN_DOTFILES=1 "$@"
  assert_equals "$files_before" "$(snapshot_tree "$sandbox_dir")" "a dry run of '$*' changes no file"
}

# ---- a dry run -------------------------------------------------------------

test_dry_run_says_what_it_would_create_and_creates_nothing() {
  setup_sandbox
  run_dry_run "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "dry run"
  assert_contains "$captured_stderr" "dry run: would create the directory $local_config_dir" "the directory"
  assert_contains "$captured_stderr" "dry run: would create $local_config_file from $example_config_file" "the file, and its source"
  assert_before "$captured_stderr" "the directory" "from $example_config_file" "the directory comes first"
  assert_equals "" "$captured_stdout" "nothing is reported as created"
  assert_no_file "$local_config_dir" "the directory is not created"
}

test_dry_run_does_not_announce_a_directory_that_exists() {
  setup_sandbox
  mkdir "$local_config_dir"
  run_dry_run "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "dry run"
  assert_not_contains "$captured_stderr" "the directory" "the directory is there"
  assert_contains "$captured_stderr" "dry run: would create $local_config_file from" "the file"
  assert_no_file "$local_config_file" "the file is not created"
}

test_dry_run_leaves_a_local_config_that_exists() {
  setup_sandbox
  mkdir "$local_config_dir"
  echo 'my edit' >"$local_config_file"
  run_dry_run "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "dry run"
  assert_equals "exists:  $local_config_file" "$captured_stdout" "an existing file is reported as always"
  assert_not_contains "$captured_stderr" "would" "nothing is announced"
  assert_equals "my edit" "$(cat "$local_config_file")" "the file is as it was"
}

test_dry_run_leaves_a_symlink_that_exists_even_a_dangling_one() {
  setup_sandbox
  mkdir "$local_config_dir"
  ln -s "$sandbox_dir/nowhere" "$local_config_file"
  run_dry_run "$bootstrap_script" ec2
  assert_equals "exists:  $local_config_file" "$captured_stdout" "a dangling link counts as existing"
  assert_not_contains "$captured_stderr" "would" "nothing is announced"
}

test_dry_run_uses_the_home_directory_by_default() {
  setup_sandbox
  unset DOTFILES_LOCAL_DIR
  run_dry_run "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "dry run"
  assert_contains "$captured_stderr" "would create $HOME/.config/dotfiles-local/ec2.toml from" "the default place"
  assert_no_file "$HOME/.config" "nothing below the home directory is created"
}

test_dry_run_is_the_same_for_every_way_to_name_the_tools() {
  setup_sandbox
  local tool_arguments
  for tool_arguments in '' all ec2 'ec2 all'; do
    # shellcheck disable=SC2086 # no argument at all is meant for ''
    run_dry_run "$bootstrap_script" $tool_arguments
    assert_status 0 "$captured_status" "dry run of '$tool_arguments'"
    assert_contains "$captured_stderr" "would create $local_config_file from" "dry run of '$tool_arguments'"
  done
}

test_dry_run_still_refuses_an_unknown_tool_and_a_missing_example() {
  setup_sandbox
  run_dry_run "$bootstrap_script" ec2 nonexistent
  assert_status 2 "$captured_status" "an unknown tool"
  assert_contains "$captured_stderr" "bootstrap: unknown tool 'nonexistent' (see --help)" "the message for an unknown tool"
  assert_not_contains "$captured_stderr" "dry run:" "nothing is announced before the names are checked"

  make_checkout_copy "$sandbox_dir/checkout" --without-examples
  run_dry_run "$sandbox_dir/checkout/bootstrap/unix.sh" ec2
  assert_status 1 "$captured_status" "a missing example"
  assert_contains "$captured_stderr" "bootstrap: no example at $sandbox_dir/checkout/tools/example-configs/ec2.example.toml" "the message for a missing example"
  assert_not_contains "$captured_stderr" "would create" "a missing example is not announced as work to do"
}

test_a_dry_run_value_other_than_1_or_0_is_refused() {
  setup_sandbox
  local dry_run_value
  for dry_run_value in true yes 2 ' 1' '1 ' -1 on; do
    run_captured env DRY_RUN_DOTFILES="$dry_run_value" "$bootstrap_script" ec2
    assert_status 1 "$captured_status" "DRY_RUN_DOTFILES='$dry_run_value'"
    assert_contains "$captured_stderr" "DRY_RUN_DOTFILES must be 1 (dry run) or 0 or unset (real run), not '$dry_run_value'" "the message for '$dry_run_value'"
    assert_no_file "$local_config_dir" "'$dry_run_value' must not start a real run"
  done
}

test_a_refused_dry_run_value_also_stops_a_sourced_function() {
  setup_sandbox
  run_captured env DRY_RUN_DOTFILES=true bash -c '. "$1" && bootstrap_ec2; echo "alive $?"' _ "$bootstrap_script"
  assert_contains "$captured_stdout" "alive 1" "the function fails and the shell lives on"
  assert_contains "$captured_stderr" "DRY_RUN_DOTFILES must be 1" "the message"
  assert_no_file "$local_config_dir" "nothing is created"
}

test_unset_empty_and_0_are_a_real_run() {
  setup_sandbox
  local dry_run_value
  for dry_run_value in '' 0; do
    rm -rf "$local_config_dir"
    run_captured env DRY_RUN_DOTFILES="$dry_run_value" "$bootstrap_script" ec2
    assert_status 0 "$captured_status" "DRY_RUN_DOTFILES='$dry_run_value'"
    assert_equals "created: $local_config_file" "$captured_stdout" "DRY_RUN_DOTFILES='$dry_run_value' creates the file"
    assert_not_contains "$captured_stderr" "dry run" "DRY_RUN_DOTFILES='$dry_run_value' is no dry run"
  done
}

test_a_dry_run_works_when_the_functions_are_sourced() {
  setup_sandbox
  local shell_name
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    run_dry_run "$shell_name" -c '. "$1" && bootstrap_ec2 && bootstrap_all' _ "$bootstrap_script"
    assert_status 0 "$captured_status" "sourced into $shell_name, in a dry run"
    assert_contains "$captured_stderr" "would create $local_config_file from" "sourced into $shell_name, in a dry run"
  done
}

# ---- a real run ------------------------------------------------------------

test_it_creates_the_local_config_from_the_example() {
  setup_sandbox
  run_captured "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "bootstrap ec2"
  assert_equals "created: $local_config_file" "$captured_stdout" "it says what it created"
  assert_equals "# Created by bootstrap/unix.sh from the example at" "$(sed -n 1p "$local_config_file")" "line 1 of the copy"
  assert_equals "#   $example_config_file" "$(sed -n 2p "$local_config_file")" "line 2 of the copy is the absolute path of the example"
  assert_equals "# That file documents every setting and stays the reference." "$(sed -n 3p "$local_config_file")" "line 3 of the copy"
  assert_equals "" "$(sed -n 4p "$local_config_file")" "line 4 of the copy is empty"
  tail -n +5 "$local_config_file" >"$scratch_dir/rest-of-the-copy"
  assert_files_equal "$example_config_file" "$scratch_dir/rest-of-the-copy" "the example follows verbatim"
}

test_the_local_config_and_its_directory_are_private() {
  setup_sandbox
  umask 000
  run_captured "$bootstrap_script" ec2
  assert_file_mode "$local_config_dir" 700 "a new directory, whatever the umask of the caller"
  assert_file_mode "$local_config_file" 600 "a new file, whatever the umask of the caller"
}

test_an_existing_directory_keeps_its_mode() {
  setup_sandbox
  mkdir "$local_config_dir"
  chmod 755 "$local_config_dir"
  run_captured "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "bootstrap ec2"
  assert_file_mode "$local_config_dir" 755 "the directory was there before"
  assert_file_mode "$local_config_file" 600 "the file is private anyway"
}

test_running_it_again_changes_nothing() {
  setup_sandbox
  run_captured "$bootstrap_script" ec2
  local files_after_first_run
  files_after_first_run=$(snapshot_tree "$sandbox_dir")
  run_captured "$bootstrap_script" ec2
  assert_status 0 "$captured_status" "the second run"
  assert_equals "exists:  $local_config_file" "$captured_stdout" "the second run says that it exists"
  assert_equals "$files_after_first_run" "$(snapshot_tree "$sandbox_dir")" "the second run changes no file"
}

test_a_file_that_was_edited_is_never_touched() {
  setup_sandbox
  run_captured "$bootstrap_script" all
  echo '# edited' >>"$local_config_file"
  chmod 644 "$local_config_file"
  local files_before
  files_before=$(snapshot_tree "$sandbox_dir")
  run_captured "$bootstrap_script" ec2
  run_captured "$bootstrap_script" all
  run_captured "$bootstrap_script"
  assert_equals "$files_before" "$(snapshot_tree "$sandbox_dir")" "content and mode stay"
}

test_a_file_that_is_empty_counts_as_existing() {
  setup_sandbox
  mkdir "$local_config_dir"
  : >"$local_config_file"
  run_captured "$bootstrap_script" ec2
  assert_equals "exists:  $local_config_file" "$captured_stdout" "an empty file is somebody's choice"
  assert_equals "" "$(cat "$local_config_file")" "and stays empty"
}

test_a_symlink_is_never_followed_or_replaced() {
  setup_sandbox
  mkdir "$local_config_dir" "$sandbox_dir/elsewhere"
  echo 'the real file' >"$sandbox_dir/elsewhere/ec2.toml"
  ln -s "$sandbox_dir/elsewhere/ec2.toml" "$local_config_file"
  run_captured "$bootstrap_script" ec2
  assert_equals "exists:  $local_config_file" "$captured_stdout" "a link to a file"
  assert_equals "the real file" "$(cat "$sandbox_dir/elsewhere/ec2.toml")" "the target is as it was"
  [[ -L $local_config_file ]] || fail "the link is still a link"

  rm "$local_config_file"
  ln -s "$sandbox_dir/elsewhere/not-yet.toml" "$local_config_file"
  run_captured "$bootstrap_script" ec2
  assert_equals "exists:  $local_config_file" "$captured_stdout" "a dangling link"
  assert_no_file "$sandbox_dir/elsewhere/not-yet.toml" "nothing is created through a dangling link"
}

test_it_creates_the_file_again_after_it_was_deleted() {
  setup_sandbox
  run_captured "$bootstrap_script" ec2
  rm "$local_config_file"
  run_captured "$bootstrap_script" ec2
  assert_equals "created: $local_config_file" "$captured_stdout" "the file is back"
}

test_no_arguments_all_and_ec2_are_the_same() {
  setup_sandbox
  local tool_arguments
  for tool_arguments in '' all ec2; do
    rm -rf "$local_config_dir"
    # shellcheck disable=SC2086 # no argument at all is meant for ''
    run_captured "$bootstrap_script" $tool_arguments
    assert_status 0 "$captured_status" "bootstrap '$tool_arguments'"
    assert_contains "$captured_stdout" "created: $local_config_file" "bootstrap '$tool_arguments'"
  done
}

test_every_name_is_checked_before_anything_runs() {
  setup_sandbox
  run_captured "$bootstrap_script" ec2 nonexistent
  assert_status 2 "$captured_status" "an unknown tool after a known one"
  assert_contains "$captured_stderr" "unknown tool 'nonexistent' (see --help)" "the message"
  assert_no_file "$local_config_dir" "nothing was done for the known tool"
  run_captured "$bootstrap_script" ec2 --help
  assert_status 2 "$captured_status" "--help is not a tool name after the first argument"
  assert_no_file "$local_config_dir" "nothing was done"
}

test_internal_functions_are_not_tools() {
  setup_sandbox
  local internal_function_name
  for internal_function_name in main usage error local_config print_local_config executed _main 'ec2;true' 'ec2 --help'; do
    run_captured "$bootstrap_script" "$internal_function_name"
    assert_status 2 "$captured_status" "'$internal_function_name' is not a tool"
  done
  assert_no_file "$local_config_dir" "nothing was done"
}

test_it_fails_with_a_status_and_no_half_written_file() {
  setup_sandbox
  # the directory cannot be made: its parent is a file
  : >"$sandbox_dir/a-file"
  run_captured env DOTFILES_LOCAL_DIR="$sandbox_dir/a-file/sub" "$bootstrap_script" ec2
  assert_status 1 "$captured_status" "a directory that cannot be made"
  assert_not_contains "$captured_stdout" "created" "it does not claim to have created anything"

  if [[ $(id -u) -ne 0 ]]; then # root writes anywhere
    mkdir "$local_config_dir"
    chmod 500 "$local_config_dir"
    run_captured "$bootstrap_script" ec2
    chmod 700 "$local_config_dir"
    assert_status 1 "$captured_status" "a directory that cannot be written to"
    assert_not_contains "$captured_stdout" "created" "it does not claim to have created anything"
    assert_equals "" "$(ls -A "$local_config_dir")" "no half written file is left"
  fi
}

test_it_fails_without_the_example() {
  setup_sandbox
  make_checkout_copy "$sandbox_dir/checkout" --without-examples
  run_captured "$sandbox_dir/checkout/bootstrap/unix.sh" ec2
  assert_status 1 "$captured_status" "a missing example"
  assert_contains "$captured_stderr" "bootstrap: no example at $sandbox_dir/checkout/tools/example-configs/ec2.example.toml" "the message"
  assert_no_file "$local_config_dir" "no directory for nothing"
}

# ---- help ------------------------------------------------------------------

test_help_is_the_comment_at_the_top_of_the_script() {
  setup_sandbox
  local tool_arguments expected_first_line expected_last_line
  expected_first_line=$(sed -n 2p "$bootstrap_script" | sed 's/^# \{0,1\}//')
  expected_last_line=$(awk '/^$/ { exit } { line = $0 } END { print line }' "$bootstrap_script" | sed 's/^# \{0,1\}//')
  for tool_arguments in help --help -h; do
    run_captured "$bootstrap_script" $tool_arguments
    assert_status 0 "$captured_status" "bootstrap $tool_arguments"
    assert_equals "$expected_first_line" "$(printf '%s\n' "$captured_stdout" | head -n 1)" "the first line of '$tool_arguments'"
    assert_equals "$expected_last_line" "$(printf '%s\n' "$captured_stdout" | tail -n 1)" "the last line of '$tool_arguments'"
    assert_contains "$captured_stdout" "DRY_RUN_DOTFILES=1" "'$tool_arguments' explains the dry run"
    assert_contains "$captured_stdout" "bootstrap_ec2" "'$tool_arguments' names the functions"
    assert_not_contains "$captured_stdout" "_bootstrap_repo_dir=" "'$tool_arguments' stops at the end of the comment"
  done
  assert_no_file "$local_config_dir" "help creates nothing"
}

# ---- where it is run from --------------------------------------------------

test_it_finds_its_checkout_from_wherever_it_is_run() {
  setup_sandbox
  local way_to_run
  for way_to_run in absolute relative-from-root relative-from-bootstrap relative-from-elsewhere bash-absolute zsh-absolute; do
    rm -rf "$local_config_dir"
    case $way_to_run in
      absolute) run_captured "$bootstrap_script" ec2 ;;
      relative-from-root) run_captured_in "$repo_root_dir" bootstrap/unix.sh ec2 ;;
      relative-from-bootstrap) run_captured_in "$repo_root_dir/bootstrap" ./unix.sh ec2 ;;
      relative-from-elsewhere) run_captured_in "$repo_root_dir/tools" ../bootstrap/unix.sh ec2 ;;
      bash-absolute) run_captured bash "$bootstrap_script" ec2 ;;
      zsh-absolute)
        command -v zsh >/dev/null || { echo "skip $current_test_name: zsh is not installed"; continue; }
        run_captured zsh "$bootstrap_script" ec2
        ;;
    esac
    assert_status 0 "$captured_status" "run $way_to_run"
    assert_equals "created: $local_config_file" "$captured_stdout" "run $way_to_run"
  done
}

test_it_works_in_a_checkout_whose_path_has_spaces() {
  setup_sandbox
  make_checkout_copy "$sandbox_dir/a checkout with spaces"
  run_captured "$sandbox_dir/a checkout with spaces/bootstrap/unix.sh" ec2
  assert_status 0 "$captured_status" "bootstrap ec2"
  assert_equals "#   $sandbox_dir/a checkout with spaces/tools/example-configs/ec2.example.toml" "$(sed -n 2p "$local_config_file")" "the path in the copy"
}

test_it_refuses_a_shell_that_is_not_bash_or_zsh() {
  setup_sandbox
  require_command dash || return 0
  run_captured dash "$bootstrap_script" ec2
  assert_status 2 "$captured_status" "run by dash"
  assert_contains "$captured_stderr" "bootstrap: needs bash or zsh" "the message"
  assert_no_file "$local_config_dir" "nothing is created"
  # sourced: the shell stays alive, and the file says so with the status 2
  run_captured dash -c '. "$1"; echo "alive $?"' _ "$bootstrap_script"
  assert_contains "$captured_stdout" "alive 2" "sourced into dash"
  assert_contains "$captured_stderr" "bootstrap: needs bash or zsh" "the message when sourced"
}

# ---- sourcing it -----------------------------------------------------------
# Sourcing must leave the shell as it was: no option, no umask, no directory, no
# trap, no alias, and only functions bootstrap_* and _bootstrap_* and the
# variable _bootstrap_repo_dir (the comment at the top of the script).

# The names in the file $2 that are not in the file $1, one per line.
new_names() {
  comm -13 <(LC_ALL=C sort "$1") <(LC_ALL=C sort "$2")
}

# Checks the report of one of the probes, written to $1.
assert_sourcing_left_the_shell_alone() { # report_dir shell_name
  local report_dir=$1 shell_name=$2 function_name
  assert_equals "sourced and called" "$(cat "$report_dir/progress")" "$shell_name: the probe got to the end"
  assert_files_equal "$report_dir/state.before" "$report_dir/state.sourced" "$shell_name: sourcing changed the state of the shell"
  assert_files_equal "$report_dir/state.before" "$report_dir/state.called" "$shell_name: calling the functions changed the state of the shell"
  assert_equals "_bootstrap_repo_dir" "$(new_names "$report_dir/variables.before" "$report_dir/variables.sourced")" "$shell_name: the only new variable"
  assert_equals "_bootstrap_repo_dir" "$(new_names "$report_dir/variables.before" "$report_dir/variables.called")" "$shell_name: the only new variable, after the calls"
  assert_equals "$(new_names "$report_dir/functions.before" "$report_dir/functions.sourced")" "$(new_names "$report_dir/functions.before" "$report_dir/functions.called")" "$shell_name: the functions do not define more when called"
  for function_name in $(new_names "$report_dir/functions.before" "$report_dir/functions.sourced"); do
    [[ $function_name == bootstrap_* || $function_name == _bootstrap_* ]] || fail "$shell_name: sourcing defined a function with another name: $function_name"
  done
  assert_contains "$(new_names "$report_dir/functions.before" "$report_dir/functions.sourced")" "bootstrap_ec2" "$shell_name: the function of the tool"
  assert_contains "$(new_names "$report_dir/functions.before" "$report_dir/functions.sourced")" "bootstrap_all" "$shell_name: the function for all"
}

write_bash_probe() {
  cat >"$1" <<'EOF'
# Sources the script, calls its functions, and records the state of the shell
# before, after sourcing and after the calls.
checkout_dir=$1
report_dir=$2
state() { set +o; shopt -p; umask; trap; pwd; alias; printf 'IFS=%q\n' "$IFS"; }
record() {
  compgen -A function >"$report_dir/functions.$1"
  compgen -v >"$report_dir/variables.$1"
  state >"$report_dir/state.$1" 2>&1
}
cd "$checkout_dir" || exit 1
umask 027 # not the usual one, so that a umask set by the script shows
record before
. bootstrap/unix.sh || exit 3
record sourced
bootstrap_all >/dev/null || exit 4
record called
echo 'sourced and called' >"$report_dir/progress"
EOF
}

write_zsh_probe() {
  cat >"$1" <<'EOF'
# Same as the probe for bash, with the means of zsh.
checkout_dir=$1
report_dir=$2
state() { setopt; print -r -- "umask $(umask)"; trap; print -r -- "$PWD"; alias; print -r -- "IFS=${(q)IFS}"; }
record() {
  print -l -- ${(k)functions} >"$report_dir/functions.$1"
  print -l -- ${(k)parameters} >"$report_dir/variables.$1"
  state >"$report_dir/state.$1" 2>&1
}
cd "$checkout_dir" || exit 1
umask 027 # not the usual one, so that a umask set by the script shows
record before
. bootstrap/unix.sh || exit 3
record sourced
bootstrap_all >/dev/null || exit 4
record called
echo 'sourced and called' >"$report_dir/progress"
EOF
}

test_sourcing_into_bash_leaves_the_shell_alone() {
  setup_sandbox
  local shell_option_words
  write_bash_probe "$scratch_dir/probe.bash"
  # plain, as a script that sets everything strict would be, and with a umask
  for shell_option_words in '' '-eu' '-euo pipefail'; do
    rm -rf "$local_config_dir" "$scratch_dir/report"
    mkdir "$scratch_dir/report"
    # shellcheck disable=SC2086 # the options are words
    run_captured bash $shell_option_words "$scratch_dir/probe.bash" "$repo_root_dir" "$scratch_dir/report"
    assert_status 0 "$captured_status" "the probe in bash $shell_option_words"
    assert_sourcing_left_the_shell_alone "$scratch_dir/report" "bash $shell_option_words"
    assert_file_exists "$local_config_file" "bash $shell_option_words: the function created the file"
  done
}

test_sourcing_into_zsh_leaves_the_shell_alone() {
  setup_sandbox
  require_command zsh || return 0
  local shell_option_words
  write_zsh_probe "$scratch_dir/probe.zsh"
  for shell_option_words in '' '-eu'; do
    rm -rf "$local_config_dir" "$scratch_dir/report"
    mkdir "$scratch_dir/report"
    # shellcheck disable=SC2086 # the options are words
    run_captured zsh $shell_option_words "$scratch_dir/probe.zsh" "$repo_root_dir" "$scratch_dir/report"
    assert_status 0 "$captured_status" "the probe in zsh $shell_option_words"
    assert_sourcing_left_the_shell_alone "$scratch_dir/report" "zsh $shell_option_words"
    assert_file_exists "$local_config_file" "zsh $shell_option_words: the function created the file"
  done
}

# The checkout is found when the file is read, in both shells, even if the path
# is relative to a directory that the user leaves later, and whatever CDPATH is.
test_a_sourced_script_remembers_where_it_was_when_it_was_read() {
  setup_sandbox
  local shell_name path_to_source
  mkdir -p "$sandbox_dir/decoy/bootstrap"
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    for path_to_source in bootstrap/unix.sh ./bootstrap/unix.sh "$repo_root_dir/bootstrap/unix.sh"; do
      rm -rf "$local_config_dir"
      # the decoy has a bootstrap directory, which a CDPATH would find first
      run_captured env CDPATH="$sandbox_dir/decoy:$sandbox_dir" "$shell_name" -c \
        'cd "$1" && . "$2" && cd / && bootstrap_ec2; echo "status $?"' _ "$repo_root_dir" "$path_to_source"
      assert_contains "$captured_stdout" "created: $local_config_file" "$shell_name sourcing $path_to_source"
      assert_contains "$captured_stdout" "status 0" "$shell_name sourcing $path_to_source"
      assert_equals "" "$captured_stderr" "$shell_name sourcing $path_to_source prints nothing else"
    done
  done
}

test_a_sourced_function_that_fails_does_not_end_the_shell() {
  setup_sandbox
  local shell_name
  make_checkout_copy "$sandbox_dir/checkout" --without-examples
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    run_captured "$shell_name" -c '. "$1"; bootstrap_ec2; echo "alive $?"; bootstrap_all; echo "alive $?"' _ "$sandbox_dir/checkout/bootstrap/unix.sh"
    assert_contains "$captured_stdout" "alive 1" "$shell_name: the function fails and the shell lives on"
    assert_equals "alive 1
alive 1" "$captured_stdout" "$shell_name: both calls fail and the shell lives on"
    assert_contains "$captured_stderr" "bootstrap: no example at" "$shell_name: the message"
  done
}

test_sourcing_twice_is_harmless() {
  setup_sandbox
  local shell_name
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    rm -rf "$local_config_dir"
    run_captured "$shell_name" -c '. "$1"; . "$1"; bootstrap_ec2; bootstrap_ec2' _ "$bootstrap_script"
    assert_status 0 "$captured_status" "$shell_name sourcing twice"
    assert_equals "created: $local_config_file
exists:  $local_config_file" "$captured_stdout" "$shell_name: created once, then exists"
  done
}

test_sourced_into_a_shell_it_is_not_run() {
  setup_sandbox
  local shell_name
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    # If sourcing ran the main function, the arguments of the shell would be tool names.
    run_captured "$shell_name" -c '. "$1"; echo sourced' _ "$bootstrap_script" nonexistent
    assert_equals "sourced" "$captured_stdout" "$shell_name: sourcing only defines"
    assert_equals "" "$captured_stderr" "$shell_name: sourcing says nothing"
    assert_no_file "$local_config_dir" "$shell_name: sourcing creates nothing"
  done
}

test_it_runs_when_given_to_zsh_and_to_bash_directly() {
  setup_sandbox
  local shell_name
  for shell_name in bash zsh; do
    command -v "$shell_name" >/dev/null || { echo "skip $current_test_name: $shell_name is not installed"; continue; }
    rm -rf "$local_config_dir"
    run_captured "$shell_name" "$bootstrap_script" ec2
    assert_status 0 "$captured_status" "$shell_name script"
    assert_equals "created: $local_config_file" "$captured_stdout" "$shell_name script"
    run_captured "$shell_name" "$bootstrap_script" nonexistent
    assert_status 2 "$captured_status" "$shell_name script with an unknown tool"
  done
}

# ---- the options file ------------------------------------------------------

test_options_creates_the_local_options_file_from_its_example() {
  setup_sandbox
  run_captured "$bootstrap_script" options
  assert_status 0 "$captured_status" "options"
  assert_equals "created: $local_config_dir/options.toml" "$captured_stdout" "reported"
  assert_contains "$(cat "$local_config_dir/options.toml")" "[neovim]" "the example is in it"
  assert_file_mode "$local_config_dir/options.toml" 600 "private"
}

# ---- neovim ----------------------------------------------------------------

nvim_config_link=
setup_nvim_sandbox() {
  setup_sandbox
  nvim_config_link=$HOME/.config/nvim
}

test_nvim_links_the_config_and_changes_nothing_else_when_the_tools_are_there() {
  setup_nvim_sandbox
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "nvim"
  assert_equals "$repo_root_dir/configs/nvim" "$(readlink "$nvim_config_link")" "the link"
  assert_contains "$captured_stdout" "linked:  $nvim_config_link -> $repo_root_dir/configs/nvim" "reported"
  assert_contains "$captured_stdout" "ok:      ripgrep" "a tool that is there"
  assert_equals "" "$(grep -c . "$stub_log_file" | tr -d ' ' | sed 's/^0$//')" "neither brew nor npm was asked for anything"
}

test_nvim_run_again_changes_nothing() {
  setup_nvim_sandbox
  run_captured "$bootstrap_script" nvim
  local files_before
  files_before=$(snapshot_tree "$sandbox_dir")
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "second run"
  assert_equals "$files_before" "$(snapshot_tree "$sandbox_dir")" "nothing changed"
  assert_contains "$captured_stdout" "ok:      $nvim_config_link -> " "the link is reported as there"
}

test_nvim_never_replaces_what_is_at_the_place_of_the_link() {
  setup_nvim_sandbox
  mkdir -p "$nvim_config_link"
  echo mine >"$nvim_config_link/init.lua"
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "a config that is somebody's own"
  assert_contains "$captured_stdout" "exists:  $nvim_config_link" "said"
  assert_equals "mine" "$(cat "$nvim_config_link/init.lua")" "untouched"
  rm -rf "$nvim_config_link"
  ln -s "$sandbox_dir/elsewhere" "$nvim_config_link"
  run_captured "$bootstrap_script" nvim
  assert_contains "$captured_stdout" "exists:  $nvim_config_link" "a link elsewhere, even a dangling one, is said too"
  assert_equals "$sandbox_dir/elsewhere" "$(readlink "$nvim_config_link")" "and not replaced"
}

test_nvim_uses_xdg_config_home_when_set() {
  setup_nvim_sandbox
  export XDG_CONFIG_HOME=$sandbox_dir/xdg
  run_captured "$bootstrap_script" nvim
  assert_equals "$repo_root_dir/configs/nvim" "$(readlink "$sandbox_dir/xdg/nvim")" "the link"
  assert_no_file "$HOME/.config" "nothing in the default place"
}

test_nvim_installs_missing_tools_with_brew_and_npm() {
  setup_nvim_sandbox
  remove_tool stylua
  remove_tool fixjson
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "nvim"
  assert_contains "$(cat "$stub_log_file")" "brew install stylua" "stylua with brew"
  assert_contains "$(cat "$stub_log_file")" "npm install --global fixjson" "fixjson, which brew has not, with npm"
  assert_contains "$captured_stdout" "installed: stylua" "reported"
  assert_contains "$captured_stdout" "installed: fixjson (npm)" "reported"
  assert_not_contains "$(cat "$stub_log_file")" "brew install fixjson" "not with brew"
}

test_nvim_installs_every_missing_tool_not_only_the_first() {
  setup_nvim_sandbox
  remove_tool stylua
  remove_tool shfmt
  remove_tool ruff
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "nvim"
  assert_contains "$(cat "$stub_log_file")" "brew install stylua" "the first"
  assert_contains "$(cat "$stub_log_file")" "brew install shfmt" "the second: brew reads standard input, which must not be the list"
  assert_contains "$(cat "$stub_log_file")" "brew install ruff" "the third"
}

test_nvim_uses_the_package_names_of_brew_not_the_tool_names() {
  setup_nvim_sandbox
  remove_tool tree-sitter
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "nvim"
  assert_contains "$(cat "$stub_log_file")" "brew install tree-sitter-cli" "the CLI is tree-sitter-cli in brew"
}

test_nvim_installs_node_before_it_uses_npm() {
  setup_nvim_sandbox
  remove_tool npm
  remove_tool fixjson
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "nvim"
  assert_before "$(cat "$stub_log_file")" "brew install node" "npm install --global fixjson" "node comes first"
}

test_nvim_says_so_when_there_is_no_package_and_goes_on() {
  setup_nvim_sandbox
  remove_tool mdformat
  remove_tool nixpkgs-fmt
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "a formatter without a package is no failure"
  assert_contains "$captured_stdout" "not installed (no package): nixpkgs-fmt" "brew has no nixpkgs-fmt"
  assert_contains "$captured_stdout" "installed: mdformat" "the others are installed"
}

test_nvim_fails_when_a_tool_is_missing_that_cannot_be_installed_by_it() {
  local tool_name
  for tool_name in git curl tar cc; do
    # A sandbox of its own for each: a subshell, as the tests are.
    (
      setup_nvim_sandbox
      remove_tool "$tool_name"
      run_captured "$bootstrap_script" nvim
      assert_status 1 "$captured_status" "$tool_name is missing"
      case $tool_name in
        cc) assert_contains "$captured_stderr" "missing: c-compiler; on macOS run: xcode-select --install" "the message for cc" ;;
        *) assert_contains "$captured_stderr" "missing: $tool_name" "the message for $tool_name" ;;
      esac
      assert_equals "$repo_root_dir/configs/nvim" "$(readlink "$nvim_config_link")" "the config is linked all the same ($tool_name)"
      assert_not_contains "$(cat "$stub_log_file")" "brew install $tool_name" "$tool_name is not installed by it"
    )
  done
}

test_nvim_fails_when_the_tools_are_too_old_to_build_parsers_or_run_the_config() {
  setup_nvim_sandbox
  printf '%s\n' '#!/bin/sh' 'echo "tree-sitter 0.25.9"' >"$sandbox_dir/bin/tree-sitter"
  run_captured "$bootstrap_script" nvim
  assert_status 1 "$captured_status" "tree-sitter 0.25.9"
  assert_contains "$captured_stderr" "tree-sitter 0.25.9 is too old, 0.26.1 or newer is needed" "message"
  printf '%s\n' '#!/bin/sh' 'echo "tree-sitter 0.26.1"' >"$sandbox_dir/bin/tree-sitter"
  printf '%s\n' '#!/bin/sh' 'echo "NVIM v0.11.4"' >"$sandbox_dir/bin/nvim"
  run_captured "$bootstrap_script" nvim
  assert_status 1 "$captured_status" "Neovim 0.11.4"
  assert_contains "$captured_stderr" "Neovim 0.11.4 is too old, 0.12 or newer is needed" "message"
  assert_not_contains "$captured_stderr" "tree-sitter" "tree-sitter 0.26.1 is new enough"
  printf '%s\n' '#!/bin/sh' 'echo "NVIM v0.13.0-dev+gabc"' >"$sandbox_dir/bin/nvim"
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "a nightly of 0.13 is new enough"
}

test_nvim_a_failing_brew_install_is_reported_and_the_requirements_decide() {
  setup_nvim_sandbox
  remove_tool stylua
  remove_tool tree-sitter
  run_captured env STUB_BREW_FAILS=1 "$bootstrap_script" nvim
  assert_status 1 "$captured_status" "tree-sitter could not be installed"
  assert_contains "$captured_stdout" "failed:  stylua (brew install stylua)" "reported"
  assert_contains "$captured_stderr" "missing: tree-sitter" "the requirement"
}

test_nvim_without_brew_only_checks_and_links() {
  setup_nvim_sandbox
  remove_tool brew
  remove_tool stylua
  remove_tool fixjson
  run_captured "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "a missing formatter is no failure"
  assert_contains "$captured_stdout" "missing:  stylua (nothing here installs it)" "said"
  assert_contains "$captured_stdout" "missing:  fixjson (nothing here installs it)" "also what npm could install"
  assert_equals "" "$(sed -n '/^npm install/p' "$stub_log_file")" "npm was not used"
  assert_file_exists "$nvim_config_link" "linked"
  run_captured env STUB_UNAME=Linux "$bootstrap_script" nvim
  assert_equals "" "$(sed -n '/^brew/p' "$stub_log_file")" "brew is not used on Linux, even where there is one"
}

test_nvim_leaves_out_what_is_for_the_full_profile_only() {
  setup_nvim_sandbox
  run_captured "$bootstrap_script" nvim
  assert_not_contains "$captured_stdout" "basedpyright" "a language server"
  assert_not_contains "$captured_stdout" "lldb" "a debug adapter"
}

test_nvim_dry_run_installs_and_links_nothing_and_says_so() {
  setup_nvim_sandbox
  remove_tool stylua
  remove_tool fixjson
  remove_tool tree-sitter
  run_dry_run "$bootstrap_script" nvim
  assert_status 0 "$captured_status" "dry run; tools that it would install are not missing"
  assert_contains "$captured_stderr" "dry run: would run: brew install stylua" "brew"
  assert_contains "$captured_stderr" "dry run: would run: npm install --global fixjson" "npm"
  assert_contains "$captured_stderr" "dry run: would link $nvim_config_link to $repo_root_dir/configs/nvim" "the link"
  assert_equals "" "$(sed -n '/install/p' "$stub_log_file")" "brew and npm were not asked to install"
  assert_no_file "$nvim_config_link" "no link"
}

test_nvim_dry_run_still_fails_where_a_real_run_would() {
  setup_nvim_sandbox
  remove_tool git
  run_dry_run "$bootstrap_script" nvim
  assert_status 1 "$captured_status" "git cannot be installed by it"
  assert_contains "$captured_stderr" "missing: git" "the message"
}

test_nvim_needs_the_tool_list_and_the_config() {
  setup_nvim_sandbox
  make_checkout_copy "$sandbox_dir/checkout"
  rm "$sandbox_dir/checkout/nvim/tools.toml"
  run_captured "$sandbox_dir/checkout/bootstrap/unix.sh" nvim
  assert_status 1 "$captured_status" "no tool list"
  rm -rf "$sandbox_dir/checkout/configs"
  cp "$repo_root_dir/nvim/tools.toml" "$sandbox_dir/checkout/nvim/tools.toml"
  run_captured "$sandbox_dir/checkout/bootstrap/unix.sh" nvim
  assert_status 1 "$captured_status" "no config"
  assert_contains "$captured_stderr" "no config at $sandbox_dir/checkout/configs/nvim" "the message"
}

test_nvim_reads_the_tool_list_of_the_core_profile_for_the_package_manager() {
  setup_nvim_sandbox
  run_captured bash -c '. "$1"; _bootstrap_nvim_core_tools brew no' _ "$bootstrap_script"
  assert_contains "$captured_stdout" "tree-sitter	tree-sitter	tree-sitter-cli	-	-" "package of brew, no npm"
  assert_contains "$captured_stdout" "fixjson	fixjson	-	fixjson	-" "npm instead of a package"
  assert_contains "$captured_stdout" "c-compiler	cc gcc clang cl zig	-	-	-" "several programs, one is enough"
  assert_contains "$captured_stdout" "git	git	git	-	true" "only checked"
  assert_not_contains "$captured_stdout" "lldb" "not core"
  run_captured bash -c '. "$1"; _bootstrap_nvim_core_tools none no' _ "$bootstrap_script"
  assert_contains "$captured_stdout" "stylua	stylua	-	-	-" "no package without a package manager"
}

# ---- run -------------------------------------------------------------------

for test_function in $(compgen -A function test_); do
  run_test "$test_function"
done
finish_tests
