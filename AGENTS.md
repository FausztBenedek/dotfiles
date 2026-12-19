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

## Neovim

- A change to `configs/nvim`, `nvim/` or the bootstraps is checked by starting
  Neovim, not only by reading the code: `nvim/tests/start.sh full` with the nix
  package (`NVIM=result/bin/nvim`), `nvim/tests/start.sh core --checkout` for the
  profile without nix. Do not report a start as passing without running it.
- `stylua --check configs/nvim` must pass (a flake check, Linux only).
- Each profile has its own lockfile (`lazy-lock.json` for full,
  `lazy-lock-core.json` for core); a start of the other profile rewrites its
  own, so look at `git status` afterwards.
- Never link `~/.config/nvim` on the maintainer's machine from a test or an
  experiment: tests run with their own `HOME`, `XDG_*` and `DOTFILES_LOCAL_DIR`.
