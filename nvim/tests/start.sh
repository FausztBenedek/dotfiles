#!/usr/bin/env bash
# Starts Neovim headless the way a user's first start goes, in a scratch home
# for data, state and cache, and checks the result (DESIGN.md D15, D35).
#
#   nvim/tests/start.sh full [--checkout]    the nix package; NVIM=path/to/bin/nvim
#   nvim/tests/start.sh core [--checkout]    after bootstrap/unix.sh; also checks the tools
#
# --checkout uses configs/nvim of this checkout instead of what the Neovim
# finds by itself (the nix package brings its own copy; a bootstrapped machine
# has ~/.config/nvim linked to the checkout).
#
# Steps: first start (plugins are cloned, nothing may fail), parsers of the core
# profile installed synchronously (a subset; the config installs them all in the
# background), second start (no errors; with the full profile, no output at all),
# then nvim/tests/check.lua.
# Java is switched off through the machine options file: the plugin downloads a
# server of hundreds of megabytes at startup.
set -eu

expected_profile=${1:?usage: start.sh core|full [--checkout]}
use_checkout=no
[ "${2:-}" = --checkout ] && use_checkout=yes
nvim_command=${NVIM:-nvim}

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_dir=$(cd "$tests_dir/../.." && pwd)
parsers_to_check="json xml yaml toml markdown markdown_inline bash lua"

scratch_dir=$(mktemp -d)
trap 'rm -rf "$scratch_dir"' EXIT
export XDG_DATA_HOME=$scratch_dir/data
export XDG_STATE_HOME=$scratch_dir/state
export XDG_CACHE_HOME=$scratch_dir/cache
export DOTFILES_LOCAL_DIR=$scratch_dir/local
mkdir -p "$DOTFILES_LOCAL_DIR"
echo 'return { java = false }' >"$DOTFILES_LOCAL_DIR/nvim.lua"
if [ "$use_checkout" = yes ]; then
  mkdir -p "$scratch_dir/config"
  ln -s "$repo_dir/configs/nvim" "$scratch_dir/config/nvim"
  export XDG_CONFIG_HOME=$scratch_dir/config
fi
export NVIM_LOG_FILE=$scratch_dir/nvim.log

if [ "$expected_profile" = core ]; then
  # The nix packages set these; a stray one would turn the core start into a full one.
  unset DOTFILES_NVIM_PROFILE TREESITTER_PARSERS NIX_MANAGED_NEOVIM_PLUGINS
  unset BLINK_CMP_PATH MARKDOWN_PREVIEW_PATH DEBUGPY_PYTHON
fi

failed() {
  echo "start.sh: $*" >&2
  exit 1
}

# Runs Neovim headless with the arguments; the output is in $output_file.
output_file=$scratch_dir/output
run_nvim() {
  "$nvim_command" --headless "$@" >"$output_file" 2>&1 </dev/null || {
    status=$?
    tail -n 40 "$output_file" >&2
    failed "nvim $* ended with status $status"
  }
}

# Plugin installation prints a lot; only Lua errors matter there.
fail_on_errors_in_output() {
  if grep -aE '^Error|^E[0-9]+:|Error in ' "$output_file" >&2; then
    failed "$1: errors in the output (above)"
  fi
}

echo "first start"
run_nvim '+qa!'
fail_on_errors_in_output "first start"

if [ "$expected_profile" = core ]; then
  echo "installing parsers: $parsers_to_check"
  # shellcheck disable=SC2086 # one word for each parser
  parser_list=$(printf '"%s",' $parsers_to_check)
  run_nvim "+lua local task = require('nvim-treesitter').install({${parser_list}}); assert(task:wait(600000))" '+qa!'
  fail_on_errors_in_output "parser installation"
fi

echo "second start"
run_nvim '+qa!'
if [ "$expected_profile" = core ]; then
  # The parsers that were not installed above are installed in the background
  # now, and say so; how far they get before Neovim ends is not up to the test.
  fail_on_errors_in_output "second start"
elif [ -s "$output_file" ]; then
  cat "$output_file" >&2
  failed "the second start printed something (above)"
fi

echo "check.lua"
expected_parsers=$parsers_to_check
if [ "$expected_profile" = full ]; then
  expected_parsers=$(tr -d '[]", ' <"$repo_dir/configs/nvim/treesitter-languages.json" | tr '\n' ' ')
fi
EXPECTED_PROFILE=$expected_profile EXPECTED_PARSERS=$expected_parsers \
  run_nvim "+luafile $tests_dir/check.lua"

if [ "$expected_profile" = core ]; then
  echo "tools"
  # shellcheck source=../../bootstrap/unix.sh
  . "$repo_dir/bootstrap/unix.sh"
  case $(uname -s) in
    Darwin) package_manager=brew ;;
    *) package_manager=none ;;
  esac
  missing_tools=
  tab=$(printf '\t')
  while IFS=$tab read -r tool_name exe_names package_name npm_package_name check_only; do
    # A tool without a package for this manager is not expected.
    if [ "$package_name" = - ] && [ "$npm_package_name" = - ] && [ "$check_only" != true ]; then
      echo "skipped (no package): $tool_name"
      continue
    fi
    _bootstrap_has_any_command "$exe_names" || missing_tools="$missing_tools $tool_name"
  done < <(_bootstrap_nvim_core_tools "$package_manager" "$([ "$(uname -s)" = Linux ] && echo yes || echo no)")
  [ -z "$missing_tools" ] || failed "not on PATH:$missing_tools"
fi
echo "start.sh: $expected_profile profile ok"
