# shellcheck shell=bash
# Helpers shared by the *.test.sh scripts (DESIGN.md D31). Source it; it only
# defines functions and a few variables, and sets one EXIT trap that removes the
# scratch directory. Works with bash 3.2 (macOS).
#
# A test script defines functions test_<what>, runs them with run_test and ends
# with finish_tests:
#
#   test_something() { run_captured some-command; assert_status 0 "$captured_status" "it works"; }
#   run_test test_something
#   finish_tests
#
# Every test runs in a subshell, in its own empty scratch directory (the
# working directory, $scratch_dir), so tests cannot leak into each other.
# TEST_FILTER=text runs only the tests whose name contains the text.

tests_root_dir=$(mktemp -d)
trap 'rm -rf "$tests_root_dir"' EXIT
# One line per failed assertion; a file because assertions run in subshells.
failure_log_file=$tests_root_dir/failures
: >"$failure_log_file"
test_count=0

# ---- running ---------------------------------------------------------------

# Runs the test function $1 in a subshell inside a fresh scratch directory.
# Sets scratch_dir (the working directory) and capture_dir for the test.
run_test() {
  local test_function=$1 failures_before failures_after
  if [[ -n ${TEST_FILTER:-} && $test_function != *"$TEST_FILTER"* ]]; then
    return 0
  fi
  test_count=$((test_count + 1))
  current_test_name=$test_function
  scratch_dir=$tests_root_dir/$test_count/work
  capture_dir=$tests_root_dir/$test_count/capture
  mkdir -p "$scratch_dir" "$capture_dir"

  failures_before=$(wc -l <"$failure_log_file")
  # set -u: a typo in a test is an error, not an empty string. 'exit 0' so that
  # the status of the last command of the test is not taken for the result.
  (
    set -u
    cd "$scratch_dir" || exit 1
    "$test_function"
    exit 0
  ) || fail "the test stopped early, with status $?"
  failures_after=$(wc -l <"$failure_log_file")

  if [[ $failures_before -eq $failures_after ]]; then
    echo "ok   $test_function"
  else
    echo "FAIL $test_function"
  fi
}

# Exit status of the test script: 0 only if every assertion held.
finish_tests() {
  local failure_count
  failure_count=$(wc -l <"$failure_log_file" | tr -d '[:space:]')
  if [[ $test_count -eq 0 ]]; then
    echo "no test matches '${TEST_FILTER:-}'" >&2
    return 1
  fi
  echo "$test_count tests, $failure_count failed assertions"
  [[ $failure_count -eq 0 ]]
}

# Runs the command with no input, and leaves in captured_status,
# captured_stdout, captured_stderr and captured_output (both, stdout first) what
# it did. Trailing newlines are dropped.
# shellcheck disable=SC2034 # the tests read what it sets
run_captured() {
  captured_status=0
  "$@" >"$capture_dir/stdout" 2>"$capture_dir/stderr" </dev/null || captured_status=$?
  captured_stdout=$(<"$capture_dir/stdout")
  captured_stderr=$(<"$capture_dir/stderr")
  captured_output=$captured_stdout$'\n'$captured_stderr
}

# ---- assertions ------------------------------------------------------------
# The last argument of each is what the assertion checks, in words; it is
# printed when the assertion fails.

fail() {
  printf 'FAIL %s: %s\n' "$current_test_name" "$*" >&2
  echo "$current_test_name" >>"$failure_log_file"
}

assert_equals() { # expected actual description
  [[ $1 == "$2" ]] || fail "$3: expected [$1], got [$2]"
}

assert_status() { # expected actual description
  assert_equals "$1" "$2" "$3 (exit status; output: ${captured_output:-none})"
}

assert_contains() { # text needle description
  [[ $1 == *"$2"* ]] || fail "$3: [$2] is not in:"$'\n'"$1"
}

assert_not_contains() { # text needle description
  [[ $1 != *"$2"* ]] || fail "$3: [$2] is in:"$'\n'"$1"
}

# Succeeds if the first needle comes before the second in the text.
assert_before() { # text first_needle second_needle description
  local text_before_second=${1%%"$3"*}
  if [[ $1 != *"$2"* || $1 != *"$3"* ]]; then
    fail "$4: both [$2] and [$3] must be in:"$'\n'"$1"
  elif [[ $text_before_second != *"$2"* ]]; then
    fail "$4: [$2] must come before [$3] in:"$'\n'"$1"
  fi
}

assert_file_exists() { # path description
  [[ -e $1 || -L $1 ]] || fail "$2: $1 does not exist"
}

assert_no_file() { # path description
  [[ ! -e $1 && ! -L $1 ]] || fail "$2: $1 exists"
}

assert_files_equal() { # expected_file actual_file description
  cmp -s "$1" "$2" || fail "$3: $2 differs from $1:"$'\n'"$(diff "$1" "$2")"
}

assert_file_mode() { # path mode description
  assert_equals "$2" "$(file_mode "$1")" "$3 (mode of $1)"
}

# ---- files -----------------------------------------------------------------

# Mode of the file $1, in octal, with GNU or BSD stat.
file_mode() {
  stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"
}

# One line per file, directory and link below $1: path, mode and a content_checksum of
# the content (or the target of a link). Equal snapshots mean that nothing was
# created, removed or changed.
snapshot_tree() {
  local tree_dir=$1 tree_entry content_checksum
  (
    cd "$tree_dir" || exit 1
    find . | LC_ALL=C sort | while IFS= read -r tree_entry; do
      if [[ -L $tree_entry ]]; then
        content_checksum="-> $(readlink "$tree_entry")"
      elif [[ -f $tree_entry ]]; then
        content_checksum=$(cksum <"$tree_entry")
      else
        content_checksum=-
      fi
      printf '%s %s %s\n' "$tree_entry" "$(file_mode "$tree_entry")" "$content_checksum"
    done
  )
}
