# Working in this repository

Design decisions, and the rules about what may and may not enter this public
repository, are in `DESIGN.md`. Read it before changing anything.

## CI

- A check runs on the runner of the platform it is about. macOS-specific checks
  run on the macOS runner, Windows-specific checks on the Windows runner.
- Platform-independent checks, such as linting scripts and config files, run on
  the Linux runner only. Do not repeat them on the macOS or Windows runner.

## Bootstrap

- `bootstrap/unix.sh` has one `bootstrap_<tool>` function per tool, and
  `bootstrap_all` calls them all. A new tool gets its function there.
- The file is meant to be sourced into an interactive bash or zsh. At the top
  level it may only define functions and variables: no `set`, `umask`, `cd` or
  `exit` that would reach the user's shell.

## Shell scripts

- Variable names say what they hold, even when that makes them long:
  `regex_for_aws_account`, not `re_account`; `lifetime_minutes`, not `lifetime`.
  Paths end in `_file` or `_dir`, and a local that shadows nothing still gets a
  name that is clear without its function.
