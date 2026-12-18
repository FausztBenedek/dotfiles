# dotfiles

Personal configuration for macOS, NixOS and Windows, in one repository.

Design decisions live in [DESIGN.md](DESIGN.md). Status: skeleton plus CI that evaluates the default options on Linux, macOS
and Windows.

## Layout

- `defaults/`: tracked default options, every option present and switched off
- `configs/<tool>/`: native config files
- `specs/`: markdown specs for agent-generated configs
- `nix/`: flake pieces (options, modules, checks)
- `bootstrap/`: delivery without nix (`unix.sh`, `windows.ps1`)
- `tools/`: helper scripts
- `.github/workflows/`: CI

Per-machine overrides are kept outside this repository, in
`~/.config/dotfiles-local/`.
