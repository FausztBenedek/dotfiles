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
#   ec2      the local config of tools/ec2.sh (D28, D29)
#   options  the local options file, ~/.config/dotfiles-local/options.toml (D12)
#   nvim     Neovim: the tools of the core profile (nvim/tools.toml), installed
#            with Homebrew on macOS, and ~/.config/nvim as a link to
#            configs/nvim. Needs git, curl, tar, a C compiler, tree-sitter
#            0.26.1 or newer and Neovim 0.12 or newer, and says what is missing.
#            Without Homebrew (Linux) it only checks and links.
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
# DRY_RUN_DOTFILES=1 creates and installs nothing and only says on stderr, as
# "dry run: would ...", what would be done. Unset, empty or 0 means a real run; any other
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

# Succeeds if DRY_RUN_DOTFILES asks for a dry run, fails with 1 if not, and with
# 2 (and a message) if the value is neither 1 nor 0 nor empty.
_bootstrap_dry_run_is_on() {
  case ${DRY_RUN_DOTFILES:-} in
    '' | 0) return 1 ;;
    1) return 0 ;;
    *)
      _bootstrap_error "DRY_RUN_DOTFILES must be 1 (dry run) or 0 or unset (real run), not '$DRY_RUN_DOTFILES'"
      return 2
      ;;
  esac
}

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

  dry_run_is_on=no
  _bootstrap_dry_run_is_on
  case $? in
    0) dry_run_is_on=yes ;;
    1) ;;
    *) exit 1 ;;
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

# ---- neovim ----------------------------------------------------------------

# Prints a line for each tool of the core profile in nvim/tools.toml, with the
# fields separated by tabs and "-" for an empty one:
#   name  exe  package  npm_package  check_only
# `package` is the one of the package manager $1 (brew, or none); a tool that is
# for Linux only is left out where $2 is not "yes" (this machine is Linux).
# Reads the restricted TOML of D22.
_bootstrap_nvim_core_tools() {
  awk -v manager="$1" -v is_linux="$2" '
    function dash(value) { return value == "" ? "-" : value }
    function flush() {
      if (name != "" && profile == "core" && !(only == "linux" && is_linux != "yes")) {
        printf "%s\t%s\t%s\t%s\t%s\n", name, dash(exe == "" ? name : exe), dash(package), dash(npm), dash(check_only)
      }
      name = profile = exe = package = npm = check_only = only = ""
    }
    /^\[/ { flush(); name = $0; gsub(/[\[\]]/, "", name); next }
    /^[a-z_]+ = / {
      key = $1
      value = $0
      sub(/^[a-z_]+ = /, "", value)
      gsub(/"/, "", value)
      if (key == "profile") profile = value
      else if (key == "exe") exe = value
      else if (key == "npm") npm = value
      else if (key == "only") only = value
      else if (key == "check_only") check_only = value
      else if (key == manager) package = value
    }
    END { flush() }
  ' "$_bootstrap_repo_dir/nvim/tools.toml"
}

# Succeeds if any of the programs in the argument (names separated by spaces) is
# on PATH.
_bootstrap_has_any_command() {
  local command_name
  for command_name in $(printf '%s' "$1"); do
    command -v "$command_name" >/dev/null 2>&1 && return 0
  done
  return 1
}

# Succeeds if the version $1 (1.2.3) is at least $2.
_bootstrap_version_at_least() {
  awk -v have="$1" -v need="$2" 'BEGIN {
    split(have, have_parts, "."); split(need, need_parts, ".")
    for (i = 1; i <= 3; i++) {
      if (have_parts[i] + 0 > need_parts[i] + 0) exit 0
      if (have_parts[i] + 0 < need_parts[i] + 0) exit 1
    }
    exit 0
  }'
}

# What to do about the missing tool $1, in words.
_bootstrap_nvim_hint() {
  case $1 in
    c-compiler) echo "on macOS run: xcode-select --install" ;;
    tree-sitter) echo "install the tree-sitter CLI (0.26.1 or newer) with your package manager, not with npm" ;;
    neovim) echo "install Neovim 0.12 or newer" ;;
    *) echo "install it with your package manager" ;;
  esac
}

# Installs the core tools of nvim/tools.toml that are missing and checks the
# hard requirements. Says what it did for every tool, ok: / installed: / missing:
# / "not installed (no package)". Fails if a hard requirement is not met.
_bootstrap_nvim_tools() (
  # Without these the tree-sitter parsers cannot be built (nvim-treesitter, main
  # branch), lazy.nvim cannot clone, or the config does not start.
  hard_requirements=" git tree-sitter c-compiler curl tar neovim "
  minimum_neovim_version=0.12
  minimum_tree_sitter_version=0.26.1
  tab=$(printf '\t')
  dry_run_is_on=no
  _bootstrap_dry_run_is_on
  case $? in
    0) dry_run_is_on=yes ;;
    1) ;;
    *) exit 1 ;;
  esac

  operating_system=$(uname -s)
  is_linux=no
  [ "$operating_system" = Linux ] && is_linux=yes
  package_manager=none
  if [ "$operating_system" = Darwin ] && command -v brew >/dev/null 2>&1; then
    package_manager=brew
  fi

  tool_lines=$(_bootstrap_nvim_core_tools "$package_manager" "$is_linux") || exit 1
  if [ -z "$tool_lines" ]; then
    _bootstrap_error "no tools found in $_bootstrap_repo_dir/nvim/tools.toml"
    exit 1
  fi

  npm_packages=''
  while IFS=$tab read -r tool_name exe_names package_name npm_package_name check_only; do
    is_hard_requirement=no
    case $hard_requirements in *" $tool_name "*) is_hard_requirement=yes ;; esac
    if _bootstrap_has_any_command "$exe_names"; then
      printf '%s\n' "ok:      $tool_name"
    elif [ "$check_only" = true ] || { [ "$is_hard_requirement" = yes ] && [ "$package_name" = - ]; }; then
      : # reported below, with the hard requirements, and how to fix it
    elif [ "$package_name" != - ] && [ "$package_manager" = brew ]; then
      if [ "$dry_run_is_on" = yes ]; then
        _bootstrap_log_dry_run "run: brew install $package_name"
      # </dev/null: brew reads standard input, which here holds the rest of the list.
      elif brew install "$package_name" >&2 </dev/null; then
        printf '%s\n' "installed: $tool_name"
      else
        printf '%s\n' "failed:  $tool_name (brew install $package_name)"
      fi
    elif [ "$npm_package_name" != - ] && [ "$package_manager" = brew ]; then
      npm_packages="$npm_packages$npm_package_name
"
    elif [ "$package_manager" = none ]; then
      printf '%s\n' "missing:  $tool_name (nothing here installs it)"
    else
      printf '%s\n' "not installed (no package): $tool_name"
    fi
  done <<<"$tool_lines"

  # After the loop: the npm packages need npm, which may have been installed in it.
  while IFS= read -r npm_package_name; do
    [ -n "$npm_package_name" ] || continue
    if [ "$dry_run_is_on" = yes ]; then
      _bootstrap_log_dry_run "run: npm install --global $npm_package_name"
    elif command -v npm >/dev/null 2>&1 && npm install --global "$npm_package_name" >&2 </dev/null; then
      printf '%s\n' "installed: $npm_package_name (npm)"
    else
      printf '%s\n' "not installed (npm failed): $npm_package_name"
    fi
  done <<<"$npm_packages"

  # What cannot work without: say how to fix each, then fail. A dry run does not
  # install, so a tool it would install is not missing.
  requirements_are_met=yes
  while IFS=$tab read -r tool_name exe_names package_name npm_package_name check_only; do
    case $hard_requirements in *" $tool_name "*) ;; *) continue ;; esac
    if ! _bootstrap_has_any_command "$exe_names"; then
      if [ "$dry_run_is_on" = yes ] && [ "$check_only" != true ] && [ "$package_name" != - ]; then
        continue
      fi
      _bootstrap_error "missing: $tool_name; $(_bootstrap_nvim_hint "$tool_name")"
      requirements_are_met=no
    elif [ "$tool_name" = tree-sitter ]; then
      tree_sitter_version=$(tree-sitter --version 2>/dev/null | awk '{ print $2; exit }')
      if ! _bootstrap_version_at_least "${tree_sitter_version:-0}" "$minimum_tree_sitter_version"; then
        _bootstrap_error "tree-sitter ${tree_sitter_version:-?} is too old, 0.26.1 or newer is needed; $(_bootstrap_nvim_hint tree-sitter)"
        requirements_are_met=no
      fi
    elif [ "$tool_name" = neovim ]; then
      neovim_version=$(NVIM_LOG_FILE=/dev/null nvim --version 2>/dev/null | sed -n '1s/^NVIM v\([0-9.]*\).*/\1/p')
      if ! _bootstrap_version_at_least "${neovim_version:-0}" "$minimum_neovim_version"; then
        _bootstrap_error "Neovim ${neovim_version:-?} is too old, 0.12 or newer is needed; $(_bootstrap_nvim_hint neovim)"
        requirements_are_met=no
      fi
    fi
  done <<<"$tool_lines"
  [ "$requirements_are_met" = yes ]
)

# Links ~/.config/nvim (or $XDG_CONFIG_HOME/nvim) to configs/nvim, so that the
# config stays the checkout's own files and can be edited. Anything else at that
# place is somebody's choice and is never replaced.
_bootstrap_nvim_link_config() (
  dry_run_is_on=no
  _bootstrap_dry_run_is_on
  case $? in
    0) dry_run_is_on=yes ;;
    1) ;;
    *) exit 1 ;;
  esac
  config_link_file=${XDG_CONFIG_HOME:-$HOME/.config}/nvim
  config_source_dir=$_bootstrap_repo_dir/configs/nvim

  if [ ! -d "$config_source_dir" ]; then
    _bootstrap_error "no config at $config_source_dir"
    exit 1
  fi
  if [ -L "$config_link_file" ] && [ "$(readlink "$config_link_file")" = "$config_source_dir" ]; then
    printf '%s\n' "ok:      $config_link_file -> $config_source_dir"
    exit 0
  fi
  if [ -e "$config_link_file" ] || [ -L "$config_link_file" ]; then
    printf '%s\n' "exists:  $config_link_file (not a link to $config_source_dir, so it is left alone)"
    exit 0
  fi

  if [ "$dry_run_is_on" = yes ]; then
    _bootstrap_log_dry_run "link $config_link_file to $config_source_dir"
    exit 0
  fi
  mkdir -p "$(dirname "$config_link_file")" || exit 1
  ln -s "$config_source_dir" "$config_link_file" || exit 1
  printf '%s\n' "linked:  $config_link_file -> $config_source_dir"
)

# ---- tools -----------------------------------------------------------------
# One function per tool. A new tool is added here, to bootstrap_all, and to the
# list of tools at the top.

bootstrap_ec2() {
  _bootstrap_local_config ec2
}

bootstrap_options() {
  _bootstrap_local_config options
}

bootstrap_nvim() {
  local tools_status link_status
  _bootstrap_nvim_tools
  tools_status=$?
  _bootstrap_nvim_link_config
  link_status=$?
  [ "$tools_status" -eq 0 ] && [ "$link_status" -eq 0 ]
}

bootstrap_all() {
  bootstrap_ec2 || return
  bootstrap_options || return
  bootstrap_nvim || return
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
