# dotfiles

## Try the Neovim config on a machine with nix

```sh
nix run --refresh github:FausztBenedek/dotfiles?dir=nvim
```

That is the standalone package: Neovim, the tools and plugins its config needs,
and a copy of `configs/nvim`. It works once the commit is pushed. From an
unpushed checkout, for example on the test box after `tools/ec2.sh apply`:
`nix run path:$PWD?dir=nvim` in the checkout. The first start clones the
plugins, so it needs the network. Without nix, `bootstrap/unix.sh nvim` (macOS)
and `bootstrap/windows.ps1 -Tool nvim` install a smaller set of tools, the core
profile, and link the config (see `nvim/tools.toml`).

Personal configuration for macOS, NixOS and Windows, in one repository.

Design decisions live in [DESIGN.md](DESIGN.md). Status: skeleton, the
Neovim config as the pilot tool (milestone 1), CI on Linux, macOS (with and
without nix) and Windows, and a script for a throw-away EC2 test box.

## Layout

- `defaults/`: tracked default options, every option present and switched off
- `configs/<tool>/`: native config files (`configs/nvim`)
- `nvim/`: sub-flake that builds Neovim with its tools and plugins, the list of
  tools (`tools.toml`, read by nix and by both bootstraps) and the start tests
- `specs/`: markdown specs for agent-generated configs
- `nix/`: flake pieces (options, modules: `homeModules.default`, `nixosModules.default`)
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
