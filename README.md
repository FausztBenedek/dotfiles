# dotfiles

Personal configuration for macOS, NixOS and Windows, in one repository.

Design decisions live in [DESIGN.md](DESIGN.md). Status: skeleton, CI that
evaluates the default options on Linux, macOS and Windows, and a script for a
throw-away EC2 test box.

## Layout

- `defaults/`: tracked default options, every option present and switched off
- `configs/<tool>/`: native config files
- `specs/`: markdown specs for agent-generated configs
- `nix/`: flake pieces (options, modules, checks)
- `bootstrap/`: delivery without nix (`unix.sh`, `windows.ps1`); source `unix.sh` and run
  `bootstrap_<tool>` for what you need, e.g. `bootstrap_ec2` creates the local config
  from the example in `tools/example-configs/`
- `tools/`: helper scripts (`ec2.sh`: test box on EC2, see the header of the script)
- `tests/`, `bootstrap/tests/`, `tools/tests/`: tests of the scripts, run by CI; no
  account or network needed. `DRY_RUN_DOTFILES=1` makes `bootstrap/unix.sh` and
  `tools/ec2.sh` only log what they would do
- `.github/workflows/`: CI

Per-machine overrides are kept outside this repository, in
`~/.config/dotfiles-local/`.
