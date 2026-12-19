# Design

Single public repository holding all personal configuration. This file records
decisions; it is updated after every round of discussion.

Status legend: **Decided** (you said so), **Proposed** (my suggestion, waiting
for your answer), **Open** (question).

> This file is public. It must never contain hostnames, employer or customer
> names, account IDs, or anything else that identifies a machine.

## Decisions

### Goals and constraints

- D1. One repository (`FausztBenedek/dotfiles`) replaces the previous separate
  repos for home-manager, nixos, neovim, keyboard, and pi. More later.
- D2. Targets: macOS (arm64), NixOS, Windows (maybe without WSL, maybe without
  admin rights).
- D3. The repo is public (free GitHub runners). The number and identity of the
  machines must not be derivable from it.
- D4. Nix is used where it fits, never required. No nix-darwin on macOS.
- D5. Prefer a tool's native config language (lua, `.conf`, `.kbd`, `.ahk`,
  `.toml`, ...) over the nix equivalent. Nix only wraps/delivers those files.
- D6. Tools whose config is highly tool-specific (tiling window managers) have
  a markdown spec as the source of truth. An AI agent produces the config for
  the concrete tool. The **generated config is committed** (round 1 answer).
  Tiling tools: yabai/skhd (mac), Hyprland (linux), **GlazeWM (windows)**,
  and **i3** (guest session on the EC2 test box, see D24).
- D24. The spec already exists: `modules/window-manager-spec.md` in the old
  home-manager working tree (785 lines, one portable spec for all tiling WMs:
  workspaces, capabilities C1-C12, key mapping, conformance checklist,
  nested sessions). It is copied **unchanged** into this repo as the single
  source `specs/window-manager.md` (one spec for all WMs, not one per tool;
  checked: it contains no identifying names). **i3's config is written from
  that spec**, as a guest implementation (§6: the only permitted difference
  to the host is mode entry `ctrl-n` instead of `ctrl-m`). The existing mac
  implementation (`modules/mac/wm/*`, `yabairc.sh`, its README) and the
  Hyprland config are reference material for the agent, copied over later.
- D7. Windows: **scoop** is acceptable as user-level package manager.
- D8. Workflow: conversation first, `DESIGN.md` updated after every round.

### History and migration

- D9. The new repo starts with a **fresh history**. Old repos are not imported.
  Nothing identifying is copied over. Verified: the new repo has no commits
  yet, and no draft containing employer/host names was ever committed, so its
  history is clean (employer-related names were removed from `DESIGN.md`
  before the first commit). Rule: before every push, grep the tree for
  identifying names.
- D9a. Old repos are **never changed**: not archived, not deleted, no history
  rewrite, no force-push, no commits (round 2 and 3 answers, "MUST not").
  They are read-only sources. Anything migrated is copied into this repo and
  checked for identifying names *here*.
- D10. This machine has the latest state of everything; GitHub is only a
  backup. Migration source is the working tree on this machine, not the
  remote.
- D11. Existing private repo for per-machine config is **retired** as a
  concept: no private repo imports the public one (see D12).

### Git workflow

- D19. First, work directly on `main`, CI on every push. A better git process
  (branches/PRs, protection) comes once things are going well.
- D20. The conversation files (`PROMPT.md`, `ANSWER*.md`) and personal scratch
  files (`aws.sh` contains a personal email address) are scratch and stay
  untracked (listed in `.gitignore`), never committed.

### Machine privacy

- D12. Per-machine data lives in **untracked local files** on each machine,
  layered on top of a tracked default config.
- D13. The tracked default config is a **sensible minimal config that can be
  edited**. It contains *every* option the repo supports, all switched off
  (or at a minimal value). A machine enables what it needs in its local file.
  The public repo therefore never names a machine, only options.
- D14. No flake output, file name, or CI job in the public repo is named after
  a real machine. CI uses generic names.

### Scope of the first milestone

- D15. **CI spin-up, with neovim as the only pilot config.** Neovim is the one
  concrete tool migrated in the first milestone; it exercises the whole chain
  (native config in `configs/`, nix delivery, bootstrap delivery, option in
  `defaults/options.toml` defaulting to off, CI on all three OSes, test on the
  EC2 box). Python, java and all other tools are *not* migrated yet; I want to
  understand how they get installed first, and they come later one by one.
- D16. Pi will get its **own sub-flake** (like neovim's, D15), so it can
  be consumed and updated on its own. Independent updates otherwise via
  multiple pinned nixpkgs inputs in one root `flake.lock` (round 1 answer:
  "enough").

### AWS test box

- D17. AWS: account/profile `private`, region `eu-central-1`, verified working
  from this machine (credentials are not in the repo, the profile name is
  local config).
- D18. Budget: **$5 per month**. Machines are spun down when not in use.
- D21. The instance is launched only for experiments. You ran the one-time
  setup yourself; verified read-only: an ed25519 key pair (private key on this
  machine), a security group without inbound rules, budget `dotfiles-5usd`
  ($5/month). Their names, and the key's file name, are local config (D28).
- D22. Format of defaults and local override file: **restricted TOML** (P2a).
- D23. Design phase is over ("proceed with phase 1"): P6 step 1 (skeleton) is
  done. Later steps start one at a time on request.
- D25. The repo was first created with git's `sha256` object format, which
  nix's libgit2 cannot read (`nix flake check .` failed). It was converted to
  `sha1` (history preserved, GitHub repo recreated), so flakes work from the
  working tree and from `github:` alike.
- D26. CI, first version ("implement phase 2" = P6 step 2): one workflow,
  `.github/workflows/ci.yml`, on push to `main`, on pull requests and on
  manual dispatch. One job per operating system, with generic names
  (D14): `linux`, `macos`, `windows`. Third-party actions are pinned to an
  exact version tag and the token is `contents: read` only.
  The linux and macos jobs run `nix flake check --all-systems` (evaluates every system,
  builds the runner's own) and evaluate the default options. Windows has no
  nix, so it reads the same `defaults/options.toml` with
  `tools/check-defaults.ps1` under Windows PowerShell 5.1 and PowerShell 7.
  That script is the P2a lint and the seed of the reader in
  `bootstrap/windows.ps1`: it accepts only `[section]` headers, one-line
  `key = value` entries inside a section, and whole-line `#` comments (no
  trailing comments, no dotted names), and fails on any `enable` that is not
  `false` (D13).
  Each check runs on the runner of the platform it is about; linting and other
  platform-independent checks run on the linux job only (`AGENTS.md`).
- D27. EC2 test box, first version ("implement phase 3" = P6 step 3):
  `tools/ec2.sh` with `up`, `status`, `ssh`, `apply`, `down`, and `lint` for the
  config files. The one-time setup of D21 (key pair, security group, budget) is
  used as is, not created.
  - Instance: newest official NixOS AMI of release 26.05, `t3.small`, 20 GB
    gp3 root volume deleted on termination, IMDSv2 only, CPU credits in
    `standard` mode (so they can never be billed), shutdown behaviour
    `terminate`. User data runs `shutdown -h +240`, so a forgotten box ends
    itself; checked with a 2-minute box (D18). Release, type and lifetime can
    be overridden per account (D29). Tagged `Name=fauszt-benedek-dotfiles-box`,
    a constant of the script (not a setting), by which `down` finds the box
    and its volume.
  - Access: the security group stays **without inbound rules** at rest. `up`,
    `ssh` and `apply` open tcp/22 for the current public IP (`/32`), replacing
    the rule of an earlier IP; `down` removes every rule. 3389 is never opened (P5). Login is `root` with the
    key pair. The host key is trusted on first use and remembered under the
    instance id (not the address, which other boxes reuse), in plain text and
    with exact entries only: `down` removes the lines of that id and nothing
    else, without making backup files, so the known hosts file may be the
    shared one (the default). Checked with a file holding an unrelated entry.
  - `apply` copies the **working tree** (D10; tracked plus untracked-not-ignored
    files, no `.git`) to the box with `tar` over ssh and runs the CI checks
    there (`nix flake check --all-systems`, which also evaluates the default options).
    That is all "applying the default config" means while the flake has no
    modules; activation of modules joins `apply` with the first tool (step 4).
  - `up` checks that the key pair exists in the account before it opens
    anything, so a wrong name or region leaves no rule and no instance behind.
  - Budget: `dotfiles-5usd` already mails an alert at 80 % of actual spend
    (checked read-only); nothing changed there.
  - Checked end to end from this machine: `up` (~45 s to a working ssh),
    `apply` (~15 s, "all checks passed", 2 GB of RAM is enough), `down`
    (~35 s), then no instance, no volume, no inbound rule left. Total cost of
    the tests: a few cents.
  - Not done yet: `up --headed` (needs the i3 config, D24) and spot instances.
  - Activation of modules joined `apply` with the first tool (D39).
- D28. Which AWS account `tools/ec2.sh` may act in, and what stays out of the
  repo. The profile is selected by the user before every run (`AWS_PROFILE`,
  set by the `awsprofile` function); the script refuses to run without it. The
  guard is an **allowlist of account ids**: every command first asks STS which
  account the credentials resolve to and stops unless the local config (D29)
  has a block for it, whatever profile, key or SSO session produced the
  credentials (a profile name proves nothing). Without a config, the script
  does nothing. The id is never printed. The existence of the security group is
  a second, sanity-level check.
  **Account ids are not committed.** AWS does not treat an id as a secret, but
  it is identifying (it ties this public repo to a billing identity, and makes
  targeted phishing and enumeration of roles and resources easier), it is
  exactly what the header of this file forbids, and it cannot be taken back
  from a public history. It buys nothing either: the local file does the same
  job. A hash of the id in the repo does not help, because 10^12 candidates
  are brute-forced in minutes.
  **Nobody should be able to tell from this repo what the key, its file, the
  known hosts file or the setup resources are called**, or which region they
  are in ("all machine specific stuff" answer). The script hardcodes none of
  it, no document names it, and the examples use obviously fake names. (The
  original version of this file, commit `5515cb4`, already named the key pair
  and its file in D21; that is history of the pushed branch and cannot be
  changed without rewriting it.)
- D29. Format of the EC2 config: restricted TOML (D22), in
  `~/.config/dotfiles-local/ec2.toml` (outside the tree, D12). **One block per
  account, named by the account id; the set of blocks is the allowlist of D28.**
  Required in a block, because the AWS config cannot know them: `key` (key pair
  name), `key_file` (private key file, a leading `~` is expanded),
  `security_group` (name). Everything that has a default somewhere else is
  optional and overridable per block:
  - `region`: block, then `AWS_REGION`, then `AWS_DEFAULT_REGION`, then the
    region of the selected AWS profile (the AWS CLI's own order; `aws
    configure get` only reads the files, so the script applies it itself).
    Everything else the AWS config provides (SSO, endpoints, ...) is inherited
    by simply calling the CLI with the profile.
  - `known_hosts` (default `~/.ssh/known_hosts`), `instance_type` (`t3.small`),
    `lifetime_min` (240), `nixos_release` (26.05): defaults of the script.
  The account lookup runs without the ambient region variables (STS needs
  none, and a stray one breaks the call), which stay in effect for the region
  order above. The parser accepts only the restricted subset and rejects
  unknown settings, duplicate blocks or keys, and trailing comments, with the
  file and line number (never the id). One tracked example,
  `tools/example-configs/ec2.example.toml`, with two placeholder accounts: `111122223333` has
  only the required settings, `444455556666` has every supported setting, each
  with a comment. The bootstrap (D30) creates the local file from it; `ec2.sh`
  creates nothing and without the file tells to run the bootstrap. An unedited
  copy permits nothing, because its ids are not real accounts.
  `ec2.sh lint FILE...` applies the parser without AWS access. CI runs it on
  the example on the linux job only: it does not depend on the platform, and
  platform-independent checks run once, on Linux (`AGENTS.md`). nix's
  `fromTOML` was checked to read the example as well.

- D30. `bootstrap/unix.sh`, first version: a library of one function per tool,
  `bootstrap_<tool>`, plus `bootstrap_all`, so that what to bootstrap on a
  machine can be mixed and matched. **Source it** in bash or zsh (the maintainer's
  shell is zsh) and call the functions, or **run it** with tool names (none
  means all). Sourcing must leave the shell as it was: the file sets no shell
  option and no umask (the functions use subshells), never `exit`s, and finds its
  own location in both shells at the moment it is read. Only bash and zsh are
  supported; any other shell is refused. So far there is one tool, `ec2`, and
  its function creates the local config (D12): `tools/example-configs/<tool>.
  example.toml` becomes `~/.config/dotfiles-local/<tool>.toml` unless that file
  exists; an existing file (or symlink) is never touched, so the functions are
  safe to run again. The copy gets a comment on top with the absolute path of the
  example (the file is outside the repo, so the path of this checkout may be in
  it) and then the example verbatim; mode 600 in a directory of mode 700.
  `ec2.sh` used to copy the example on its first run; that moved here, so one
  place creates local files. The design (P1) lets the same file later link
  `configs/` on machines without nix, as more functions. The Windows counterpart
  does not exist yet. CI runs its tests (D31) on the linux and macos jobs (P4);
  the macos job also sources it in zsh, the default shell there.

- D31. `DRY_RUN_DOTFILES` and the tests of the two scripts ("add a test script"
  answer). Scope: `bootstrap/unix.sh` and `tools/ec2.sh`, the scripts that
  change something; `tools/check-defaults.ps1` only reads, so it has no dry run.
  - `DRY_RUN_DOTFILES=1` makes the script change nothing, on this machine, on
    AWS and on the box, and say on stderr, as `dry run: would ...`, what it
    would have done. Lookups still run (the config, the account, the AMI, the
    box, the public IP), so a dry run says what a real run would do *now*, and
    stops where a real run would stop. Unset, empty or `0` is a real run; **any
    other value is refused**, so that a typo such as `true` cannot start the real
    run that was meant to be a dry one. In `ec2.sh` every change goes through
    `perform` (a command: run, or logged in the form it would run), `log_dry_run`
    or `is_dry_run`; waits are logged, not run, as there is nothing to wait for.
  - Tests: `bootstrap/tests/unix.test.sh` and `tools/tests/ec2.test.sh`, with
    shared helpers in `tests/lib.sh` and, for `ec2.sh`, stand-ins for `aws`,
    `ssh`, `curl`, `tar` and `sleep` in `tools/tests/stubs`. No account, key or
    network is needed; each test has its own home, local config directory and
    fake AWS account (a box and inbound rules, kept in files), and every call
    of a stand-in is logged. Fake names, ids, regions and IPs only (D28).
  - What a dry run test asserts: no file in the sandbox changed (a snapshot of
    names, modes and checksums before and after), the fake account is the same,
    `ssh` and `tar` were never started, `aws` was only asked questions (and the
    stand-ins themselves refuse a change in a dry run), and the account id is
    never printed. A few tests run for real against the fake account, because a
    dry run cannot reach what they check (a refused launch, the removal of a
    host key, the archive that is sent), and four compare what a dry run
    announces on AWS with what the real run does. The `unix.sh` tests also hold
    it to what its header promises about sourcing: bash and zsh, with `-eu`,
    leave their options, umask, directory, traps and aliases as they were, and
    the only new names are `bootstrap_*`, `_bootstrap_*` and `_bootstrap_repo_dir`.
    `TEST_FILTER=text` runs the tests with that text in the name.
  - CI: the `unix.sh` tests run on the linux and macos jobs (they replace the
    inline steps of D30; zsh cases need zsh, so they run on macos), the `ec2.sh`
    tests on the linux job only (`AGENTS.md`). Checked locally with bash 3.2 and
    5.3, with GNU and with BSD tools, and by breaking the scripts on purpose
    (every guard of a dry run, every fix below, and each promise about sourcing
    made at least one test fail).
  - Bugs the tests found in `ec2.sh`, fixed:
    1. Every command, `status` too, created the directory of the known hosts
       file, and as 755 (ssh wants 700). It is made only when ssh is about to
       run, as 700.
    2. `ssh` and `apply` opened tcp/22 before looking for a box; without one the
       rule stayed (D27: no inbound rules at rest). The box is looked up first.
    3. A launch that AWS refuses (capacity, quota, instance type) left the rule
       that `up` had opened. `up` closes it again.
    4. While the instance was not listed yet, the "no running box" of the wait
       for ssh ended `up`, with the box running and the rule open. It is one more
       try now.
    5. `down` rewrote a known hosts file without a trailing newline although it
       held no line of the box (D27: only exact lines of the id are touched). It
       now rewrites only if there is such a line.
    6. `up --headed` (not built yet, D27) and any other argument of `up`,
       `status`, `apply` and `down` were silently ignored; they are refused.

- D32. `ec2.sh up` ends with the ssh command to log in with ("print the exact
  ssh command" answer): one line, last in the output, quoted (`%q`) so that it
  can be pasted into a terminal as it is, also with spaces in the paths. It is
  what the script's own ssh calls use (key file, `IdentitiesOnly`, the known
  hosts file, trust on first use, the host key kept under the instance id,
  D27), minus what only a script wants: `BatchMode` (a person may be asked for
  a passphrase) and `ConnectTimeout`. It works right after `up`, as ssh is open
  for this machine's IP, and the host key was already accepted while `up` waited
  for ssh. When the IP changes later, `ec2.sh ssh` opens ssh for the new one
  again; the line says so. A dry run of `up` launches nothing, so it prints none.
  The "launched" line above it names the region the box is in (the one the
  script resolved, D29), as the box is only to be found there.

### Pilot: Neovim (D15, P6 step 4)

- D33. Layout and wiring ("copy first, refactor later", answers of the
  Neovim round). `configs/nvim/` is the native Lua config, copied from the old
  working tree (D10) with only the changes delivery needs: gating by profile,
  guards for the nix-only environment variables, the treesitter bootstrap, the
  lockfile place (D35), and `treesitter-languages.json` (the list of languages,
  so nix and Lua share one; it was a Lua table). Dropped on the way: the
  node2nix `node-packages/`, `nvim-pack-lock.json`, agent settings, the dev
  wrapper with a path of the old machine, `install.sh`, `LICENSE` (a licence is
  decided separately) and the compiled spell files (9.6 MB: unreferenced,
  downloaded by Neovim on demand, with licences of their own). Two files
  were not `stylua`-clean in the old repo; they were formatted (whitespace
  only), so CI can check the style. `rg-ignore` is copied but no Lua code
  refers to it (its comment is stale). Nothing else was cleaned up.
  `nvim/` is a sub-flake (D16) with `package.nix` (a function of `pkgs`, used
  by the sub-flake, which has its own nixpkgs pin and lock) and
  `palantir-java-format.nix`. **Spike result:** a flake in a subdirectory may
  read `../configs/nvim` (checked with `git+file://...?dir=nvim` and
  `path:...?dir=nvim`), and a root input `nvim.url = "path:./nvim"` with
  `inputs.nixpkgs.follows` works with `../` too and puts no hash in
  `flake.lock`; so the root flake takes the sub-flake as an input, with one
  nixpkgs.
- D34. Package and module. `packages.<system>.nvim` is the wrapper without
  the config: the tools on PATH, the nix-managed plugins (nvim-treesitter with
  all parsers, blink.cmp, markdown-preview) through environment variables, and
  `DOTFILES_NVIM_PROFILE=full`. The home-manager module installs it and links
  `~/.config/nvim` to `configs/nvim` of the checkout (`~/.config/dotfiles`,
  D40) with `mkOutOfStoreSymlink`, so the config stays editable ("not an
  immutable config"). There is no store copy of the config. There is no NixOS
  module: it is not needed. The root flake has no `packages` output: the
  package is the `neovim` check (`nix build .#checks.<system>.neovim`), and the
  sub-flake (`nix run ./nvim`, only in a git checkout: without `.git` the
  sub-flake is its own root and cannot read `../configs/nvim`, use
  `nix run 'path:.?dir=nvim'`) starts the wrapper; it has no
  config of its own and uses `~/.config/nvim`. Option in
  `defaults/options.toml`: `[neovim] enable = false`, mapped to
  `dotfiles.neovim.enable` (`lib.settingsFromOptions`). Outputs of the root
  flake: `lib.mkOptions`, `lib.settingsFromOptions` and `homeModules.default`,
  which the local flake uses (P2), and the checks. The configuration for the EC2
  test box (named after the role, not after a machine; D14; for `root` on
  Linux, the user of the box) is the `home-test` check, not a
  `homeConfigurations` output. Its options are those of
  `tools/example-configs/options.example.toml`, never a local file. Checks on
  every system: `defaults-all-off` (the defaults evaluate completely), the
  package, `home-test`; on `x86_64-linux` only (platform independent): `stylua`.
- D35. Profiles. **core** (no nix): the options and keymaps, the lazy plugins
  that need no server (oil, mini.pick, git, formatters, overseer, pi-nvim,
  theme, ...) **and tree-sitter**: without `TREESITTER_PARSERS`, lazy installs
  nvim-treesitter (`main` branch, `build = ":TSUpdate"`) and the config
  installs the same languages in the background; the `FileType` autocmd starts
  highlighting and folding only for a parser that loads (also with nix), so a
  missing compiler or parser is no error. **full** (the nix packages) adds LSP,
  blink.cmp, DAP, neotest, markdown preview and Java/Kotlin
  (`intellij-lsp.nvim`). Neovim older than 0.12 gets a warning and an
  unconfigured editor (the config uses `vim.lsp.config`, `diffopt` `inline:word`
  and nvim-treesitter `main` needs 0.12). Neovim-only options are in
  `configs/nvim/lua/dotfiles/options.lua`, outside D13's "everything off":
  `java = true` and `hungarian_keys = true`, overridable in
  `~/.config/dotfiles-local/nvim.lua` (a Lua table, D5, D12), the profile
  only comes from the environment. Each profile has its own lockfile
  (`lazy-lock.json`, `lazy-lock-core.json`), because lazy drops the plugins a
  profile does not use from its lockfile.
- D36. `nvim/tools.toml`: the tools of the config in restricted TOML (D22), one
  section per tool, read by nix (`fromTOML`), `bootstrap/unix.sh` (awk) and
  `bootstrap/windows.ps1`. Keys: `profile` (`core` everywhere, `full` nix
  only), `exe`, `nix`, `brew`, `scoop`, `npm` (when the manager has no
  package), `only = "linux"`, `check_only` (never installed, only checked).
  **Core:** ripgrep and fd (mini.pick), git, the tree-sitter chain
  (tree-sitter CLI 0.26.1 or newer, from a package manager, not npm; a C
  compiler; curl; tar), every non-LSP formatter the config calls (xmllint,
  fixjson, prettier, stylua, shfmt, taplo, mdformat, ruff, nixpkgs-fmt,
  typstyle), python3 (URL maps), nodejs (npm, for `fixjson` and `prettier`
  where there is no package), and Neovim itself. **Full only:** the language
  servers, typst, google-java-format, lldb (Linux), fzf (unused by the config,
  kept), and kept explicit in `nvim/package.nix`: palantir-java-format (own
  derivation), the debugpy Python, blink.cmp. Checked against Homebrew and the
  scoop buckets: no brew package for `fixjson` and `nixpkgs-fmt`; none in scoop
  for `prettier`, `fixjson`, `mdformat`, `nixpkgs-fmt`; brew's `libxml2` is
  keg-only (macOS has its own `xmllint`); the brew CLI is `tree-sitter-cli`.
  A tool without a package for a manager is reported ("not installed (no
  package)") and the run goes on; only git, curl, tar, the compiler, the
  tree-sitter CLI and Neovim (0.12) are hard requirements: the bootstrap says how
  to fix each and fails.
- D37. Bootstraps. `bootstrap/unix.sh` gets `bootstrap_nvim`,
  `bootstrap_options` (the local `options.toml` from
  `tools/example-configs/options.example.toml`, D30) and calls both from
  `bootstrap_all`. `bootstrap_nvim` installs the missing core tools with
  Homebrew (macOS only; on Linux it only checks and links), npm after node,
  checks the requirements and links `~/.config/nvim` (or `$XDG_CONFIG_HOME/nvim`)
  to `configs/nvim`; something else at that place is reported and never
  replaced. `bootstrap/windows.ps1` (new; Windows PowerShell 5.1 and 7, user
  level, scoop must exist) does the same, with a junction (no administrator
  rights) and a copy where a junction fails, and shares the TOML reader with
  `tools/check-defaults.ps1` (`tools/Read-RestrictedToml.ps1`). Both honour
  `DRY_RUN_DOTFILES` (D31). The tests of `unix.sh` now run with a PATH of their
  own (links to basic tools, and stand-ins for everything the Neovim bootstrap
  looks for or runs, `brew` and `npm` included), so the machine's tools and
  Homebrew are never touched; 18 tests for Neovim and the options file.
- D38. CI (D26 extended; generic names, D14, platform rule of `AGENTS.md`).
  `linux`: also starts the nix package; `macos`: also starts the nix package;
  `macos-no-nix` (new): `bootstrap/unix.sh nvim`, then the core start;
  `windows`: installs scoop, `bootstrap/windows.ps1 -Tool nvim` under Windows
  PowerShell 5.1, then `nvim/tests/start.ps1` under PowerShell 7. The start tests
  (`nvim/tests/start.sh`, `.ps1`, `check.lua`) run in a scratch home: first start
  (plugins are cloned, no Lua error), the parsers of a subset (json xml yaml
  toml markdown markdown_inline bash lua) installed synchronously for core,
  second start (silent with full, no error with core: the other parsers
  install in the background), the profile and the parsers load, highlighting
  starts for json, a file without parser opens quietly, and for core every tool
  that has a package is on PATH. Java is off in them (the plugin downloads a
  server of hundreds of MB at startup). They need the network, so they are
  CI steps after the flake check, not flake checks. Neovim end-to-end tests
  are later work in `nvim/`.
- D39. `ec2.sh apply` ("do not send local options" answer): sends only the
  working tree. Nothing from the local directory (D12) goes to the box; the
  flake's test configuration uses the example options (D34). On the box it
  runs the flake checks, and because the example enables Neovim: the start of
  the nix package with the config of the checkout
  (`nvim/tests/start.sh full --checkout`) and the activation of
  `checks.x86_64-linux.home-test` (for `root`).
- D40. Neovim config is only ever a symlink ("simpler" answers): the home
  module links `~/.config/nvim` to `configs/nvim` of the checkout and has no
  option for it, neither a store copy nor a path (`config_dir` and
  `dotfiles.neovim.configDir` are gone). The checkout is expected at
  `~/.config/dotfiles`, a convention of the repo; `ec2.sh apply` unpacks the
  working tree there on the box. The `home-test-linked` check and the lockfile
  seeding into the state directory (only needed for a read-only config) are
  gone. The package still reads `treesitter-languages.json` from the repo at
  build time.

## Current plan (proposals, adjusted to answers)

### P1. Layout

```
dotfiles/
  DESIGN.md
  defaults/              # tracked default config: every option, all off (D13)
  configs/<tool>/        # native config files, incl. generated ones (empty at first, D15)
  specs/window-manager.md  # markdown spec(s) for agent-generated configs (D6, D24)
  nix/                   # flake pieces: options, modules, checks
  nvim/                  # pilot (D15); sub-flake (D16): package.nix, tools.toml, tests/
  pi/                    # sub-flake (D16), later
  bootstrap/
    unix.sh              # macOS/Linux without nix
    windows.ps1          # user-level only, scoop, no admin
    tests/               # unix.test.sh (D31)
  tools/
    ec2.sh               # up / ssh / down for the test box
    example-configs/     # examples of the local config files; bootstrap copies them (D30)
    tests/               # ec2.test.sh and its stand-ins for aws, ssh, curl (D31)
  tests/lib.sh           # helpers shared by the test scripts (D31)
  .github/workflows/
```

Nix modules point at `configs/<tool>`; `bootstrap/*` symlinks the same folder
on machines without nix (D33-D37). One native config, two delivery mechanisms.

### P2. Local override mechanism (implements D12/D13)

- Tracked: `defaults/` with all options off.
- Untracked, per machine: a local file (location `~/.config/dotfiles-local/`,
  outside the repo working tree, so it can never be committed by accident),
  containing only the options that differ from the defaults.
- Nix: a tiny local flake in that directory takes the public flake as input
  and adds the local override file (flakes cannot see untracked files inside
  the repo, hence outside). Non-nix (`bootstrap/*`): reads the same local
  file. Format: restricted TOML (see P2a).
- CI evaluates only `defaults/` (plus a few generic example overrides that
  turn everything on, to prove every option evaluates).

### P2a. Format of defaults and local file (answers "keep it simple, with comments")

Comparison on the three readers:

| Format | nix                      | PowerShell 5.1/7            | bash                  | comments |
| ------ | ------------------------ | --------------------------- | --------------------- | -------- |
| JSON   | `fromJSON`               | `ConvertFrom-Json`          | needs `jq`            | no       |
| JSONC  | needs a comment stripper | 7.x only, not 5.1           | needs `jq` + stripper | yes      |
| YAML   | no parser (needs `yq`)   | no parser                   | needs `yq`            | yes      |
| TOML   | `fromTOML` (builtin)     | none, ~20 lines of parsing  | ~10 lines of sed      | yes      |

Proposal: **restricted TOML**, i.e. only `[section]` headers and one-line
`key = true | false | "string" | number` entries, with `#` comments. It is the
only format with comments that nix reads natively; the two scripts need a
tiny line parser, which is the simplest thing that works everywhere (no
`jq`, no modules). CI lints that the files stay within the restricted subset.

```toml
# defaults/options.toml
[neovim]
enable = false
[pi]
enable = false
```

### P3. Windows (no admin, maybe no WSL)

`bootstrap/windows.ps1`: user-scope only, idempotent, scoop for packages.
Symlinks need Developer Mode/admin, so the script falls back to copying and
offers a `sync`. CI runs it on `windows-latest` as a non-elevated user.

### P4. CI on free public runners

- `ubuntu-latest` (KVM on public repos): `nix flake check`, NixOS VM tests,
  home-manager activation of the default profile, `bootstrap/unix.sh`.
- `macos-latest` (arm64): home-manager activation, `bootstrap/unix.sh`.
- `windows-latest`: `bootstrap/windows.ps1` as non-admin.
- Scheduled daily: vulnerability scan of the closure, `gitleaks`, and one
  update PR per flake input.
- CI never receives AWS credentials. CI does **not** start EC2 instances: a
  public repo with cloud credentials is a risk (and logs are public).
  EC2 is launched only from this machine.

### P5. EC2 test box (implements D7/D17/D18)

Cost facts (eu-central-1, list prices read from the AWS pricing API in
December 2026, D27):

| Item                        | Price                                     |
| --------------------------- | ----------------------------------------- |
| `t3.small` on demand        | $0.024/h                                  |
| public IPv4 address         | $0.005/h while the instance runs          |
| 20 GB gp3 volume            | $0.0952/GB-month, i.e. ~$1.90/month, and it also bills when the instance is *stopped* |
| all of the above, running   | ~$0.032/h, i.e. ~155 h for $5             |
| `t3.small` spot             | ~$0.0085/h (seen), about 65% less         |

Therefore:
- **Terminate instead of stop**; volume is deleted on termination, so idle cost
  is $0. State is rebuilt from the flake (that is the point of the test).
- Launch from the official NixOS AMI with `tools/ec2.sh up`; the instance
  shuts itself down (`instance-initiated-shutdown-behavior=terminate`) after a
  maximum lifetime (default 4 h) to protect against forgetting it.
- An AWS Budget with a $5 alert as second safety net.
- Access over SSH with a throw-away key pair, security group limited to the
  current public IP.
- Headed variant (answer to "can it be headed with RDP?"): yes. Notes:
  - NixOS `xrdp` + a minimal X11 window manager; connect with "Windows App"
    (Microsoft's free RDP client on macOS). GNOME Remote Desktop also speaks
    RDP on Wayland but is heavy.
  - **Minimal WM through RDP (answer to round 3 question): `i3`.** It is X11,
    works with xrdp out of the box
    (`services.xrdp.defaultWindowManager = "${pkgs.i3}/bin/i3"`), idles at a
    few tens of MB, and it is a tiling WM like the ones in D6, so it exercises
    the same workflow as Hyprland/yabai. Alternatives if tiling is unwanted:
    `openbox` (floating, tiny), `icewm`, `fluxbox`; all work the same way
    through xrdp. Heavier choices (XFCE, GNOME) are not needed.
  - Caveats: the spec binds on `super` (§5) and forbids deviations for
    convenience; the only deviation allowed is where the platform reserves a
    key and it cannot be disabled. The macOS RDP client intercepts Cmd. I will
    check at build time whether the client can send Cmd as Super/Win; only if
    not, a documented single-binding substitution per §5 applies. (My earlier
    suggestion of Alt as modifier was wrong: `alt-h/j/k/l` is the reserved
    resize binding.) The host (yabai) must not intercept the guest's `ctrl-n`
    while the RDP window has focus (§6), which is the host config's concern.
  - No GPU, so software rendering only (fine for i3 + terminal + editor).
  - Hyprland (Wayland) does not work through xrdp. For Hyprland experiments
    the best EC2 option is its headless backend + `wayvnc` (VNC, not RDP), no
    GPU so software rendering only. Treat as experimental.
  - Sizing: with i3 `t3.small` is probably enough; with XFCE/GNOME it would
    need `t3.medium` ($0.048/h, ~90 h for $5 with the extras above, spot
    cheaper).
  - RDP port 3389 is **never** opened to the internet: connect through an SSH
    tunnel (`ssh -L 3389:localhost:3389`), so the security group stays
    SSH-only from the current IP.
  - `tools/ec2.sh up --headed` selects the headed profile (i3 + xrdp); default
    stays the cheap headless `t3.small`. i3 is light enough that `t3.small` may
    suffice even headed; decide when measured, not now.

### P6. Next steps (milestone 1: CI spin-up)

1. **Done.** Push skeleton (README, DESIGN.md, flake with defaults, empty module set,
   `.gitignore` that also ignores scratch conversation files and local
   override files), directly to `main`.
2. **Done** (D26). Workflows: `ubuntu`, `macos`, `windows` jobs from P4 (first
   only run "evaluate default config"). Not yet seen green on GitHub runners;
   checked locally with `nix flake check --all-systems`, `actionlint`, and the
   PowerShell script under PowerShell 7 against valid and invalid fixtures.
3. **Done** (D27-D29). `tools/ec2.sh` + budget alarm, tested by launching the box,
   applying the default config and terminating it, from this machine. The
   budget alarm was already in place (D21). Not seen from CI, by design (P4);
   CI only lints the example configs.
4. Pilot: neovim (D15), as its own sub-flake with the config copied from the
   old working tree (D33-D39). Done when CI is green on all three OSes with the
   `neovim` option turned on in an example override, and the EC2 box applies
   the example options (D39). **Implemented.** Checked locally: flake checks
   of every system, `bootstrap/tests/unix.test.sh`, `tools/tests/ec2.test.sh`,
   the start of both profiles on macOS, `bootstrap/windows.ps1` and `start.ps1`
   under PowerShell 7 on macOS. **CI is green** on all four jobs (linux, macos,
   macos-no-nix, windows), including the Homebrew and scoop installs, the
   Windows junction and Windows PowerShell 5.1; the first run found that
   `brew` in the install loop of `bootstrap_nvim` read the rest of the tool
   list from standard input (only the first missing tool was installed), fixed
   with a test. **Not yet done:** the EC2 box.

5. Only then, tool by tool: keyboard, pi (own sub-flake), home-manager
   modules, nixos, tiling specs.

## Open questions

- Licence of this repository (the old Neovim repo had one that was not copied, D33).
- Whether core should install all 28 parsers in the background (as now) or a
  smaller list.
- Windows: `mdformat` and `nixpkgs-fmt` have no scoop package, so they stay
  missing there (D36).
