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
  setup yourself; verified read-only: key pair `dotfiles-ec2` (ed25519, local
  private key in `~/.ssh/dotfiles-ec2`), security group `dotfiles-ec2` (no
  inbound rules yet), budget `dotfiles-5usd` ($5/month).
- D22. Format of defaults and local override file: **restricted TOML** (P2a).
- D23. Design phase is over ("proceed with phase 1"): P6 step 1 (skeleton) is
  done. Later steps start one at a time on request.
- D25. The repo was first created with git's `sha256` object format, which
  nix's libgit2 cannot read (`nix flake check .` failed). It was converted to
  `sha1` (history preserved, GitHub repo recreated), so flakes work from the
  working tree and from `github:` alike.
- D26. CI, first version ("implement phase 2" = P6 step 2): one workflow,
  `.github/workflows/ci.yml`, on push to `main`, on pull requests and on
  manual dispatch. Jobs have generic names (D14): `nix (ubuntu-latest)`,
  `nix (macos-latest)`, `windows`. Third-party actions are pinned to a commit
  SHA (public repo, supply chain) and the token is `contents: read` only.
  The nix jobs run `nix flake check --all-systems` (evaluates every system,
  builds the runner's own) and evaluate the default options. Windows has no
  nix, so it reads the same `defaults/options.toml` with
  `tools/check-defaults.ps1` under Windows PowerShell 5.1 and PowerShell 7.
  That script is the P2a lint and the seed of the reader in
  `bootstrap/windows.ps1`: it accepts only `[section]` headers, one-line
  `key = value` entries inside a section, and whole-line `#` comments (no
  trailing comments, no dotted names), and fails on any `enable` that is not
  `false` (D13).

## Current plan (proposals, adjusted to answers)

### P1. Layout

```
dotfiles/
  DESIGN.md
  defaults/              # tracked default config: every option, all off (D13)
  configs/<tool>/        # native config files, incl. generated ones (empty at first, D15)
  specs/window-manager.md  # markdown spec(s) for agent-generated configs (D6, D24)
  nix/                   # flake pieces: options, modules, checks
  nvim/                  # pilot (D15); sub-flake (D16)
  pi/                    # sub-flake (D16), later
  bootstrap/
    unix.sh              # macOS/Linux without nix
    windows.ps1          # user-level only, scoop, no admin
  tools/
    ec2.sh               # up / ssh / down for the test box
  .github/workflows/
```

Nix modules point at `configs/<tool>`; `bootstrap/*` symlinks the same folder
on machines without nix. One native config, two delivery mechanisms.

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

Cost facts (eu-central-1, approximate, to be verified at build time):

| Item                        | Price                                     |
| --------------------------- | ----------------------------------------- |
| `t3.small` on demand        | ~$0.021/h, i.e. ~240 h for $5             |
| spot                        | usually 60-70% less                       |
| 20 GB gp3 volume (running)  | ~$1.8/month, and it also bills when the instance is *stopped* |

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
    need `t3.medium` (~$0.042/h, ~120 h for $5, spot cheaper).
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
3. `tools/ec2.sh` + budget alarm, test by launching the box once, applying the
   default config, terminating it.
4. Pilot: neovim (D15), as its own sub-flake with the config copied from the
   old working tree. Done when CI is green on all three OSes with the
   `neovim` option turned on in an example override, and the EC2 box applies
   it from the local override.
5. Only then, tool by tool: keyboard, pi (own sub-flake), home-manager
   modules, nixos, tiling specs.

## Open questions

None.
