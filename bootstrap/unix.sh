#!/usr/bin/env bash
# Delivery for macOS and Linux without nix (DESIGN.md P1, P2, D30).
#
# One function per tool, bootstrap_<tool>, so that what to bootstrap on a
# machine can be mixed and matched. Source the file in bash or zsh:
#
#   source bootstrap/unix.sh
#   bootstrap_ec2              just that tool
#   bootstrap_all              every tool
#
# or run it, with the tools to bootstrap (none means all):
#
#   bootstrap/unix.sh [tool...]
#
# Tools:
#   ec2   the local config of tools/ec2.sh (D28, D29)
#
# Each function does everything its tool needs on this machine and can be run
# again at any time. Sourcing only defines functions (bootstrap_*, _bootstrap_*)
# and one variable (_bootstrap_repo_dir): it sets no shell option, no umask and
# never exits the shell. Keep it that way, and keep the syntax common to bash
# and zsh.
#
# What is created is the local config (D12): ~/.config/dotfiles-local/<tool>.toml
# from tools/example-configs/<tool>.example.toml, unless that file exists. An
# existing file is never touched. The copy starts with a comment that says where
# the example is, which documents every setting, so the reference is found from
# the file being edited. DOTFILES_LOCAL_DIR replaces the directory, for tests.
#
# DRY_RUN_DOTFILES=1 creates nothing and only says on stderr, as "dry run: would
# ...", what would be created. Unset, empty or 0 means a real run; any other
# value is refused, so that a typo cannot start a real run.

# ---- the shell and the checkout --------------------------------------------
# Plain POSIX up to the end of this section: it runs in whatever shell sourced
# the file, and only then can it say that the shell is not supported.

_bootstrap_error() {
  printf '%s\n' "bootstrap: $*" >&2
}

# What a dry run (DRY_RUN_DOTFILES=1) says instead of changing something.
_bootstrap_log_dry_run() {
  printf '%s\n' "dry run: would $*" >&2
}

# The path as the shell was given it, which may be relative to a directory the
# user leaves later; hence the checkout is resolved now, once. CDPATH is emptied
# so that it cannot redirect the relative path, and the output of cd is dropped
# because an interactive zsh prints the directory when CDPATH is set, even to
# empty, and that would end up in the captured path.
if [ -n "${BASH_VERSION:-}" ]; then
  _bootstrap_sourced_path=${BASH_SOURCE[0]}
elif [ -n "${ZSH_VERSION:-}" ]; then
  # eval: bash and shellcheck cannot read zsh's expansion flags.
  eval '_bootstrap_sourced_path=${(%):-%x}'
else
  _bootstrap_error "needs bash or zsh"
  # shellcheck disable=SC2317 # 'return' fails when the file is run, not sourced
  return 2 2>/dev/null || exit 2
fi
_bootstrap_repo_dir=$(CDPATH='' cd -- "$(dirname -- "$_bootstrap_sourced_path")/.." >/dev/null && pwd)
unset _bootstrap_sourced_path

# ---- local config ----------------------------------------------------------

# Prints the content of a new local config: a comment that says where the
# example $1 is, then the example itself.
_bootstrap_print_local_config() {
  printf '%s\n' \
    "# Created by bootstrap/unix.sh from the example at" \
    "#   $1" \
    "# That file documents every setting and stays the reference." \
    ""
  cat "$1"
}

# Creates the local config of the tool $1 from its example, unless there is one.
# A subshell, so that the umask and the variables stay out of the shell that
# sourced this file; its `exit` leaves only the subshell.
_bootstrap_local_config() (
  umask 077 # the directory and the file are private to the user
  tool_name=$1
  example_config_file=$_bootstrap_repo_dir/tools/example-configs/$tool_name.example.toml
  local_config_dir=${DOTFILES_LOCAL_DIR:-$HOME/.config/dotfiles-local}
  local_config_file=$local_config_dir/$tool_name.toml

  case ${DRY_RUN_DOTFILES:-} in
    '' | 0) dry_run_is_on=no ;;
    1) dry_run_is_on=yes ;;
    *)
      _bootstrap_error "DRY_RUN_DOTFILES must be 1 (dry run) or 0 or unset (real run), not '$DRY_RUN_DOTFILES'"
      exit 1
      ;;
  esac

  if [ ! -f "$example_config_file" ]; then
    _bootstrap_error "no example at $example_config_file"
    exit 1
  fi
  # -L as well: a dangling symlink is somebody's choice, not a missing file.
  if [ -e "$local_config_file" ] || [ -L "$local_config_file" ]; then
    printf '%s\n' "exists:  $local_config_file"
    exit 0
  fi

  if [ "$dry_run_is_on" = yes ]; then
    [ -d "$local_config_dir" ] || _bootstrap_log_dry_run "create the directory $local_config_dir"
    _bootstrap_log_dry_run "create $local_config_file from $example_config_file"
    exit 0
  fi

  mkdir -p "$local_config_dir" || exit 1
  # A half-written file would pass for the user's own on the next run.
  if ! _bootstrap_print_local_config "$example_config_file" >"$local_config_file"; then
    rm -f "$local_config_file"
    exit 1
  fi
  printf '%s\n' "created: $local_config_file"
)

# ---- tools -----------------------------------------------------------------
# One function per tool. A new tool is added here, to bootstrap_all, and to the
# list of tools at the top.

bootstrap_ec2() {
  _bootstrap_local_config ec2
}

bootstrap_all() {
  bootstrap_ec2 || return
}

# ---- running it ------------------------------------------------------------

# The comment at the top of this file.
_bootstrap_usage() {
  sed -n -e '/^$/q' -e '2,$s/^# \{0,1\}//p' "$_bootstrap_repo_dir/bootstrap/unix.sh"
}

# Bootstraps the tools named in the arguments, all of them if there are none.
_bootstrap_main() {
  local tool_name
  case ${1:-} in
    -h | --help | help)
      _bootstrap_usage
      return
      ;;
  esac
  [ $# -gt 0 ] || set -- all

  # Every name is checked before anything runs, so that a typo does not leave
  # the other tools half done.
  for tool_name in "$@"; do
    if ! typeset -f "bootstrap_$tool_name" >/dev/null 2>&1; then
      _bootstrap_error "unknown tool '$tool_name' (see --help)"
      return 2
    fi
  done
  for tool_name in "$@"; do
    "bootstrap_$tool_name" || return
  done
}

# Succeeds when the file is run, fails when it is sourced.
_bootstrap_executed() {
  if [ -n "${BASH_VERSION:-}" ]; then
    [ "${BASH_SOURCE[0]}" = "$0" ]
  else # zsh: the check at the top refused every other shell
    case $ZSH_EVAL_CONTEXT in
      *:file*) return 1 ;;
      *) return 0 ;;
    esac
  fi
}

if _bootstrap_executed; then
  _bootstrap_main "$@"
  exit $?
fi
