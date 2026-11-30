# Home Manager Configuration — Agent Instructions

Nix flake-based home-manager configuration for multiple machines, managed from a
single repository.

---

## Repository Structure

```
flake.nix                          # mkHome helper and homeConfigurations outputs
machines/
  oryp6.nix                        # Metadata: system, username, homeDir, flags (x86_64-linux)
  m1.nix                           # Metadata: system, username, homeDir, flags (aarch64-darwin)
  m5.nix                           # Metadata: system, username, homeDir, flags (aarch64-darwin)
  parallels-ubuntu.nix             # Metadata: system, username, homeDir, flags (aarch64-linux)
modules/
  common.nix                       # Universal: programs, fonts, nvim symlinks, bootstrapNvim; imports opencode.nix + grammars.nix + sccache.nix
  opencode.nix                     # OpenCode: auto-discovery, activation, session vars (AI_CODING_MONOREPO, OPENCODE_ZEN_MODEL)
  grammars.nix                     # Fetches tree-sitter .wasm grammars (ts/js/rust/c/cpp/python) from npm → ~/.local/share/ai-coding/grammars/ for @ai-coding/codebase ParserPool
  sccache.nix                      # Local-only sccache compiler cache: RUSTC_WRAPPER + CARGO_INCREMENTAL=0
  athenaeum.nix                    # Resolves store-built athenaeum-mcp binary; exposes dataDir option; registers MCP server + agent scoping (oryp6/M1/M5)
  pavo.nix                         # Deploys (copies) the pinned pavo Rails dashboard from inputs.pavo into ~/.local/share/pavo; installs an auto-bootstrapping ~/.local/bin/pavo launcher; no options (pure config module); oryp6/M1/M5
  cerebrum.nix                     # Resolves store-built cerebrum-mcp binary; registers MCP server + tools (oryp6/M1/M5)
  ariadne.nix                      # Installs the ariadne-mcp wrapper (env single-sourced in ariadneEnv, refresh disabled); programs.ariadne.wrapperPath + OpenCode mcp.ariadne overlay (oryp6/M1/M5/parallels-ubuntu)
  choragos.nix                     # Resolves store-built choragos-mcp binary; registers choragos_run_plan MCP tool + `choragos` CLI wrapper; programs.choragos.defaultProfile option (per-machine model profile) (oryp6/M1/M5)
  claude.nix                       # Deploys ~/.claude/CLAUDE.md + skills from agora flake input (Claude Code config; M1/M5 only)
  claude-mcp.nix                   # Registers cerebrum/athenaeum/choragos MCP servers with Claude Code via write-once `claude mcp add-json` in activation; claude calls get a /usr/local/bin:/usr/bin:/bin PATH prefix (corporate policyHelper needs python3); soft-fail, never aborts switch; M1/M5 only
  dev-tools.nix                    # Shared gh (programs.gh) + apm-cli (pinned GitHub Release binary); imported by oryp6 + M1 + M5 only
  ollama-imagegen.nix              # Frozen Ollama 0.32.5 image-generation instance (ollama-imagegen wrapper, 127.0.0.1:11436); aarch64-darwin only; M1/M5
  ollama-imagegen/ollama-imagegen.sh # Wrapper logic (start/stop/status/logs/help; everything else passes through to the frozen binary)
  linux.nix                        # Linux-only: nixGL wrapper (opt-in), .desktop file
  darwin.nix                       # macOS-only: placeholder for Darwin-specific config
  machines/
    oryp6.nix                      # oryp6-only: rootless Docker, systemd service; choragos.defaultProfile + AI_CODING_MODEL_PROFILE = opencode-free
    m1.nix                         # M1-only: launchd corpus watcher; AI_CODING_MODEL_PROFILE = bedrock-sonnet; imports ollama-imagegen.nix
    m5.nix                         # M5-only: Ollama provider config, local agent override; AI_CODING_MODEL_PROFILE = bedrock-sonnet; imports ollama-imagegen.nix
    parallels-ubuntu.nix           # parallels-ubuntu-only: colleague guest-VM baseline; imports choragos/cerebrum/athenaeum/argus/pavo; gh enabled directly (no dev-tools.nix, apm is broken on aarch64-linux); AI_CODING_MODEL_PROFILE = opencode-free
opencode/AGENTS.md                 # Machine-wide OpenCode agent instructions
opencode/skills/*/SKILL.md         # OpenCode skills deployed to ~/.config/opencode/skills/
opencode/agents/*.md               # OpenCode agents deployed to ~/.config/opencode/agents/
opencode/commands/*.md             # OpenCode commands deployed to ~/.config/opencode/commands/
opencode/tools/*.ts                # Tool implementations — auto-discovered; shell out to ai-coding monorepo at runtime
opencode/bin/*                     # Shell wrapper scripts deployed to ~/.local/bin/
nvim/                              # Neovim plugin files (symlinked via mkOutOfStoreSymlink)
flake.lock                         # Pinned dependency revisions (do not hand-edit)
.gitignore                         # Ignores: result, result-*, .direnv
```

There is no `devShell`, `checks`, `packages`, or `apps` output — this is a pure
home-manager configuration flake.

---

## Module Architecture

Each machine profile is composed from three layers:

```
common.nix          (all machines) — imports opencode.nix
    +
linux.nix           (x86_64-linux machines only)
  OR
darwin.nix          (aarch64-darwin machines only)
    +
modules/machines/<name>.nix   (that machine only)
```

`opencode.nix` is imported by `common.nix` and manages all OpenCode configuration:
agents, skills, commands, tools, session variables, and activation scripts.
It uses `builtins.readDir` to auto-discover files from the `opencode/` directory —
no manual `home.file` entries are needed when adding new agents, skills, or tools.

`sccache.nix` is also imported by `common.nix`. It installs `sccache` and sets
two session variables — `RUSTC_WRAPPER` (routes every `cargo build`, including
inside `nix develop` shells, through a local on-disk cache) and
`CARGO_INCREMENTAL=0` (so debug builds are cacheable, since sccache cannot cache
incremental compilation). Storage is local-disk only; no cloud backend is
configured. C/C++ launcher integration (`CMAKE_*_COMPILER_LAUNCHER`, autotools
`CC`/`CXX`) and future CUDA `nvcc` caching are left to per-project configuration.

`dev-tools.nix` is imported only by the three primary machines (oryp6, M1, M5) —
not the `parallels-ubuntu` guest profile. It enables `programs.gh` and installs `apm`
(Microsoft's Agent Package Manager) from a hash-pinned GitHub Release binary via
`fetchurl`. The binary is a prebuilt PyInstaller bundle with no `autoPatchelfHook`
step, because all three targets are FHS/macOS (oryp6 is Pop!_OS with glibc >= 2.35;
M1/M5 are macOS) and run it directly against the host dynamic loader; that hook
would only be needed if a target ever migrated to NixOS. `parallels-ubuntu`
enables `gh` directly in its own machine module instead — `apm`'s prebuilt
binary is broken on aarch64-linux, so `dev-tools.nix` is never imported there.

Fast-moving AI tools used daily (Ollama.app, OpenCode) are installed and updated by the user with their own updaters, not via home-manager/Nix/brew, because package managers lag several versions behind and that has caused problems before. That rule does not apply to a deliberately frozen, hash-pinned, single-purpose artifact: such an artifact (here Ollama 0.32.5 as `ollama-imagegen`) should be managed declaratively by home-manager, because automating its many manual steps is the point and staying behind is intentional. It must never shadow or interfere with the daily tool (separate command name, port and models dir). `ollama-imagegen` exists only on M1 and M5 (aarch64-darwin); oryp6 does not get the command and reaches the M5 instance only through `ollama-tunnel`. See [`docs/ollama-imagegen.md`](docs/ollama-imagegen.md).

### Optional-module matrix

| Module | oryp6 | M1 | M5 | parallels-ubuntu |
|---|---|---|---|---|
| `choragos.nix` | yes | yes | yes | yes |
| `cerebrum.nix` | yes | yes | yes | yes |
| `athenaeum.nix` | yes | yes | yes | yes |
| `argus.nix` | yes | yes | yes | yes |
| `pavo.nix` | yes | yes | yes | yes |
| `ariadne.nix` | yes | yes | yes | yes |
| `dev-tools.nix` (gh + apm) | yes | yes | yes | no (gh enabled directly) |
| `claude.nix` / `claude-mcp.nix` | no | yes | yes | no |
| `ollama-imagegen.nix` | no | yes | yes | no |
| `nvimCheckoutDir` (live-edit nvim symlinks) | yes | yes | yes | no |

Machine identity (`home.username`, `home.homeDirectory`, `home.stateVersion`) is
injected by the `mkHome` helper in `flake.nix` from the machine metadata file —
no module hardcodes these values.

### Adding a new machine

1. Create `machines/<name>.nix` with the plain metadata attrset:
   ```nix
   {
     system = "aarch64-darwin";   # or "x86_64-linux"
     username = "myuser";
     homeDirectory = "/Users/myuser";
     stateVersion = "25.11";
     cudaSupport = false;
   }
   ```
2. Create `modules/machines/<name>.nix` with the machine-specific home-manager module.
3. Add to `flake.nix`:
   ```nix
   homeConfigurations."<name>" = mkHome ./machines/<name>.nix ./modules/machines/<name>.nix;
   ```

---

## Commands

### Apply the configuration

```bash
# oryp6 (Linux)
home-manager switch --flake .#oryp6

# M1 MacBook
home-manager switch --flake .#M1
```

### Dry-run / build without activating

```bash
nix build .#homeConfigurations.oryp6.activationPackage
nix build .#homeConfigurations.M1.activationPackage
```

### Check the flake for evaluation errors

```bash
nix flake check
```

### Update all inputs

```bash
nix flake update
```

### Update a single input

```bash
nix flake update nixpkgs
```

### Format Nix files

```bash
nix fmt
```

> Note: `nix fmt` requires a `formatter` output in the flake. If none is defined,
> use `nixpkgs-fmt` or `alejandra` manually.

---

## No Tests

There are no unit tests in this repository. Validation is done by:

1. `nix flake check` — evaluates the flake without activating
2. `nix build .#homeConfigurations.oryp6.activationPackage` — full build (regression gate)
3. `home-manager switch --flake .#oryp6` — apply and verify at runtime

Always run step 1 and 2 before committing structural changes.

---

## Workflow

- Always work on a **feature branch** created from `main`, unless told otherwise.
- Commit messages must follow **Conventional Commits** format:
  - `feat: add bat configuration`
  - `fix: correct ghostty font name`
  - `chore: update flake inputs`
  - `refactor: extract ghostty wrapper into separate file`
- Never commit `flake.lock` changes alongside functional changes — keep them separate.
- The `result` and `result-*` symlinks produced by `nix build` are gitignored; never commit them.
- All new `.nix` files must be `git add`-ed before `nix build` — Nix flakes only
  see git-tracked files.

---

## Nix Code Style

### Indentation and formatting

- Use **2-space indentation** throughout all `.nix` files.
- Attribute sets: one attribute per line when the set has more than one entry.
- Closing `}` or `];` aligns with the opening statement, not indented further.

### Let bindings

- Use `let ... in` at the top of a module for local values (e.g. custom package
  wrappers). Keep the `let` block minimal — only values used in the module body.

```nix
let
  my-wrapper = pkgs.writeShellScriptBin "my-wrapper" ''
    exec ${pkgs.some-tool}/bin/some-tool "$@"
  '';
in
{
  home.packages = [ my-wrapper ];
}
```

### Package lists

- Use `with pkgs;` for `home.packages` lists to avoid repetitive `pkgs.` prefixes.
- One package per line; group related packages with a blank line and a comment.

```nix
home.packages = with pkgs; [
  # Fonts
  nerd-fonts.fira-code

  # Terminal
  ghostty-nixgl
];
```

### String interpolation

- Use `${ }` for Nix string interpolation (standard).
- Multi-line strings use `''...''` (indented string literals).

### Comments

- Use `#` for inline and block comments.
- Preserve the standard home-manager template comment blocks as documentation
  scaffolding — they explain options for future maintainers.
- Commented-out example snippets are acceptable; they document available patterns.

### Paths

- Use relative paths for local file references within the same module directory.
- Use `../` to reference sibling directories (e.g. `../opencode/AGENTS.md` from
  inside `modules/`).
- Never use absolute paths inside any module.

### Programs and services

- Configure programs via `programs.<name>` attributes, not by writing dotfiles
  manually unless `home.file` is necessary (e.g. for non-program-managed config).
- Configure background services via `services.<name>` (Linux) or `launchd` (Darwin).
- Never put `systemd` config in `common.nix` or `darwin.nix` — it only belongs in
  Linux machine modules.

---

## Key Packages and Services

| Name | Type | Module | Notes |
|---|---|---|---|
| `ghostty-nixgl` | Custom wrapper | `modules/linux.nix` | Runs `ghostty` via `nixGLIntel`; Linux only |
| `nixgl.nixGLIntel` | Package | `modules/linux.nix` | OpenGL wrapper; Linux only |
| `ghostty` | Program (`programs.ghostty`) | `modules/common.nix` | Font: FiraCode Nerd Font; Theme: Night Owl |
| `nerd-fonts.fira-code` | Package | `modules/common.nix` | FiraCode Nerd Font |
| `docker` | Package | `modules/machines/oryp6.nix` | Rootless Docker; oryp6 only |
| `neovim` | Program (`programs.neovim`) | `modules/common.nix` | Default editor; aliased as `vim` and `vi` |
| `bat` | Program (`programs.bat`) | `modules/common.nix` | Enabled with defaults |
| `git` | Program (`programs.git`) | `modules/common.nix` | User: Jan Van Sweevelt / vansweej@gmail.com |
| `systemd docker service` | `systemd.user.services` | `modules/machines/oryp6.nix` | Rootless Docker daemon; oryp6 only |
| `sccache` | Package + env (`RUSTC_WRAPPER`, `CARGO_INCREMENTAL`) | `modules/sccache.nix` | Local-only Rust/C++ compiler cache; all machines |
| `watchexec` | Package | `modules/athenaeum.nix` | Cross-platform file watcher; drives the corpus reingest; oryp6 + M1 + M5 |
| `athenaeum-watch` | `systemd.user.services` (Linux) / `launchd.agents` (Darwin) | `modules/machines/{oryp6,m1,m5}.nix` | Watches `~/Documents/corpus`; runs `athenaeum-ingest` on change |
| `pavo` | Launcher (`home.file`) + activation deploy | `modules/pavo.nix` | argus companion Rails dashboard; `~/.local/bin/pavo` runs `nix develop . --command bin/dev` in `~/.local/share/pavo` (dev mode, http://localhost:3000); auto-bootstraps gems on first run or after a pavo update; oryp6 + M1 + M5 |
| `cerebrum` | MCP server (bare binary via `programs.cerebrum.binPath`) | `modules/cerebrum.nix` | Two-tier agent memory (Synapse + Cortex); all machines; all agents; lazy Ollama startup |
| `ariadne` | MCP server via `ariadne-mcp` wrapper (`programs.ariadne.wrapperPath`) | `modules/ariadne.nix` (Claude registration in `modules/claude-mcp.nix`) | Semantic code search (`search`/`status`) over `~/.local/share/ai-coding/codebase.lance`; `ariadne.nix` installs the wrapper on all four machines and both OpenCode and Claude Code launch it; env single-sourced in `ariadneEnv`; refresh disabled (`ARIADNE_REFRESH_CMD` unset); Claude registration on M1/M5 only |
| `gh` | Program (`programs.gh`) | `modules/dev-tools.nix` | GitHub CLI; oryp6 + M1 + M5 |
| `apm` | Package (`apm-cli`) | `modules/dev-tools.nix` | Microsoft Agent Package Manager; prebuilt GitHub Release binary pinned to v0.26.0; oryp6 + M1 + M5 |
| `ollama-imagegen` | Wrapper (`home.packages`) + frozen derivation | `modules/ollama-imagegen.nix` | Frozen Ollama 0.32.5 image-generation instance on `127.0.0.1:11436`; own models/state dirs; clears inherited `OLLAMA_*`; M1 + M5 only (aarch64-darwin); oryp6 reaches it via `ollama-tunnel` |

---

## Flake Inputs

| Input | Source | Notes |
|---|---|---|
| `nixpkgs` | `github:nixos/nixpkgs/nixos-unstable` | `allowUnfree = true`; `cudaSupport` per machine |
| `home-manager` | `github:nix-community/home-manager` | Follows the same `nixpkgs` |
| `nixgl` | `github:guibou/nixGL` | Overlay applied on Linux only; never on Darwin |
| `ai-coding` | `github:vansweej/ai-coding` | Two-phase Nix derivation; `node_modules` baked in; pinned in `flake.lock` |
| `athenaeum` | `github:vansweej/athenaeum-mcp` | Built by Nix into a store binary (mirrors `ai-coding`); `inputs.nixpkgs.follows = "nixpkgs"`; updated via `nix flake update athenaeum` |
| `pavo` | `github:vansweej/pavo` | Ruby on Rails argus-companion dashboard; consumed as a plain source tree (`flake = false`); its devShell is resolved at runtime from the copied `flake.lock` in the deploy dir, so this repo never evaluates pavo's outputs; keeps its own `nixos-24.11` pin (NO `inputs.nixpkgs.follows` — Ruby 3.4 + native gems on unstable risks breakage); updated via `nix flake update pavo` |
| `cerebrum` | `github:vansweej/cerebrum-mcp` | Two-tier memory MCP server; `inputs.nixpkgs.follows = "nixpkgs"`; updated via `nix flake update cerebrum` |
| `ariadne` | `github:vansweej/ariadne` | Rust rmcp code-search MCP server; `inputs.nixpkgs.follows = "nixpkgs"`; updated via `nix flake update ariadne` |

The `nixgl.overlay` is conditionally applied in `mkHome` based on `isDarwin`,
making `pkgs.nixgl.*` available only on Linux builds.

The `ai-coding` input is updated with `nix flake update ai-coding`. Always commit
`flake.lock` after updating and run `home-manager switch` to apply.

The `athenaeum` input is updated with `nix flake update athenaeum`. The store-built
binary is launched with `cwd` set to `~/.local/share/athenaeum` (created by per-machine
`home.activation` scripts), so the server's relative `db_path` (`./data/athenaeum`)
resolves to a writable location outside the Nix store. Existing ingested data is not
migrated on switch — re-ingest after deploying.

The `cerebrum` input is updated with `nix flake update cerebrum`. The store-built
binary self-locates its LanceDB store in-binary (`XDG_DATA_HOME`, else
`~/.local/share`), so no activation script, dataDir option, or cwd pinning is
needed. Data persists as a LanceDB table at
`~/.local/share/cerebrum/data/cerebrum/memories_qwen3.lance`. The shipped binary uses
real Ollama embeddings (lazy-initialized on first `remember()`/`recall()` call) — Ollama
is contacted only when needed, avoiding cold-start hangs during MCP initialization.
The embedding model is `qwen3-embedding:0.6b`, producing 1024-dimensional vectors;
the store was migrated from the earlier `nomic-embed-text`/768-dim setup via
`cerebrum-reembed` per cerebrum-mcp ADR 0002.
Tools (`cerebrum_remember`, `cerebrum_recall`, `cerebrum_memorize`,
`cerebrum_forget`, `cerebrum_end_session`, `cerebrum_recall_by_scope`) are enabled
globally, so agents **without** a per-agent `tools` allowlist (e.g. `build` and the
subagents) get them by default. However, OpenCode treats a per-agent `tools` map as
an allowlist for MCP tools: any MCP tool not named in that map is dropped from that
agent. Because `athenaeum.nix` gives the six thinking agents (`coordinator`, `brainstorm`, `spar`,
`teach`, `plan`, `explore`) an `athenaeum*` allowlist, `cerebrum.nix` must re-assert
`cerebrum*` on those same agents or cerebrum silently disappears from them. This is
done via the `agent` block in `programs.cerebrum.opencodeOverlay`, which
`recursiveUpdate` deep-merges into the athenaeum `tools` maps (cerebrum applied after
athenaeum in every machine module). `ariadne.nix` re-asserts `ariadne*` on the same
six agents the same way (its overlay is folded after choragos). Per-agent memory
isolation via the `recall_by_scope` tool's
`agent:<id>` scope is supported by the server but not yet configured — all memories
currently land in the `global` scope.

### pavo dashboard

**Deployment, not checkout.** pavo is copied from the pinned `inputs.pavo` store
path into writable `~/.local/share/pavo` on every `home-manager switch` when the
source store path changed. It is **not** a git checkout — develop pavo separately
in a visible directory home-manager does not manage. Update it with
`nix flake update pavo && home-manager switch`. `nix flake lock` was used only to
add the initial lock node; use `nix flake update pavo` for subsequent bumps.

**Launcher + auto-bootstrap.** `~/.local/bin/pavo` runs
`cd ~/.local/share/pavo && nix develop . --command bin/dev` in development mode.
On first run, or after a pavo update, it first runs `bin/setup` to install gems.
Bootstrap belongs to the launcher, never activation, because Bundler needs network
and offline switches must not fail. The first run can take 5–15+ minutes to fetch
the nixos-24.11 toolchain and bundle gems.

**Toolchain source.** The Ruby toolchain comes from pavo's own devShell via runtime
`nix develop`; this repository does not rebuild the Ruby environment from its own
nixpkgs.

**Two stamps.** The activation stamp `~/.local/state/pavo/source-stamp` records
which source store path is deployed. The launcher stamp
`~/.local/share/pavo/.gem/.bootstrapped-src` records which source store path has
been bundled. They are independent and both required. The activation stamp lives
outside the deploy directory so `rsync --delete` cannot delete it; the launcher
stamp lives inside rsync-excluded `.gem/` so it survives re-syncs.

**State preservation.** Activation uses
`rsync -a --delete --chmod=Du+rwx,Fu+rw` with four excludes: `.gem/`,
`db/*.sqlite3`, `log/`, and `tmp/`. `--delete` does not remove receiver-side paths
matched by `--exclude` — that would require `--delete-excluded`, which must never
be added — so those state paths survive a re-sync. `vendor/` is tracked and syncs
normally.

**Recovery.** To recover from a failed or partial bootstrap, run
`rm -rf ~/.local/share/pavo/.gem`. This clears both the bundle and its sentinel
atomically. The launcher writes the stamp only after `bin/setup` succeeds, so an
interrupted setup has no stamp and the next `pavo` run correctly retries; a
partially populated `.gem` cannot wedge deployment.

**Ledger.** pavo reads the argus ledger through `ARGUS_LEDGER_DIR`, then
`$XDG_DATA_HOME/argus`, then `~/.local/share/argus`. argus writes the same default,
so configuration is normally unnecessary. If argus has never run, the dashboard is
empty; this is expected, not a bug. Its SQLite database is a disposable projection
that can be rebuilt from the JSONL ledger.

**Port collision.** `bin/dev` binds `:3000`; a second pavo process, or another
server already on that port, fails to bind. The v1 launcher deliberately takes no
lock.

**Future service-ification.** A future local systemd/launchd service should invoke
the launcher directly (`~/.local/bin/pavo` or `${pavoLauncher}/bin/pavo`): it is a
single flat argv token encapsulating `cd` plus `nix develop`. Do not pass a
`cd ... && exec ...` string as `ExecStart`. `systemd.*` must never appear in
`common.nix` or `darwin.nix`.

### Running bulk ingest

The `athenaeum-ingest` CLI is on `$PATH` (only this binary; the MCP server is not).
Both the CLI and the server resolve a relative `db_path` (`./data/athenaeum`)
against the current working directory, so the CLI must be run from the data dir to
write into the same database the MCP server reads:

```bash
cd ~/.local/share/athenaeum
athenaeum-ingest <directory> --recursive --verbose
```

`<directory>` is a folder of PDF/EPUB files. Omit `--recursive` to ingest only the
top level. The server picks up newly ingested content on its next `athenaeum_search`
(no restart needed). Existing data is not migrated on `home-manager switch` — re-run
this command to repopulate after a fresh deploy. Requires Ollama running at
`localhost:11434` with `nomic-embed-text`.

### Corpus directory watcher

A long-running watcher reingests the corpus automatically when files change.
`watchexec` is the only resident process; on each debounced change it invokes the
short-lived `athenaeum-ingest` CLI. Athenaeum itself is never a daemon.

- **Watched directory:** `~/Documents/corpus` (option `programs.athenaeum.watchDir`,
  default in `modules/athenaeum.nix`). Deliberately non-hidden so it is reachable
  from file-manager tools and the PDFs/EPUBs can be browsed directly. Separate from
  the LanceDB store under `~/.local/share/athenaeum/data`.
- **Trigger semantics:** any change triggers a *full recursive* reingest of the
  whole directory. Safe because `athenaeum-ingest` upserts per file (delete-then-add
  keyed on the canonical absolute path), so re-ingesting does not duplicate rows.
  Deleting a file does **not** remove its embeddings — there is no prune path yet.
- **Relative db_path:** the CLI's `db_path` is the relative `./data/athenaeum`, so
  it resolves against the working directory. The watcher pins cwd to
  `~/.local/share/athenaeum` in **two** ways — `watchexec --workdir` (the ingest
  subprocess) and the unit's working directory (`WorkingDirectory=` on Linux,
  `WorkingDirectory` key on macOS) — so it always writes the same store the MCP
  server reads. It must **not** be run from the corpus dir, or a stray DB would be
  created there.
- **No startup reingest:** runs with `--postpone`, so it does **not** reingest at
  boot or on `home-manager switch` — only on a genuine post-startup change. To
  ingest files added while the watcher was stopped, run the CLI manually:
  ```bash
  cd ~/.local/share/athenaeum
  athenaeum-ingest ~/Documents/corpus --recursive --verbose
  ```
- **Per-OS unit:** `systemd.user.services.athenaeum-watch` on Linux (logs to the
  journal: `journalctl --user -u athenaeum-watch`); `launchd.agents.athenaeum-watch`
  on macOS (logs to `~/.local/share/athenaeum/watch.log` and `watch.err.log`).
- **Requires** Ollama at `localhost:11434` with `nomic-embed-text`, same as manual
  ingest.
- **Runbook:** operational health checks, log locations, the smoke test, and
  troubleshooting are in [`docs/athenaeum-watcher.md`](docs/athenaeum-watcher.md).

---

## OpenCode Skills

The `opencode/` directory mirrors the XDG deployment target exactly:

| Repo path | Deployed to |
|---|---|
| `opencode/AGENTS.md` | `~/.config/opencode/AGENTS.md` |
| `opencode/skills/<name>/SKILL.md` | `~/.config/opencode/skills/<name>/SKILL.md` |
| `opencode/agents/<name>.md` | `~/.config/opencode/agents/<name>.md` |
| `opencode/commands/<name>.md` | `~/.config/opencode/commands/<name>.md` |
| `opencode/tools/<name>.ts` | `~/.config/opencode/tools/<name>.ts` → real-file copy via activation script (from pinned `agora` flake input) |
| `opencode/bin/<name>` | `~/.local/bin/<name>` (executable, nix-store copy) |

Agents, skills, commands, and bin wrappers are **auto-discovered** by
`modules/opencode.nix` using `builtins.readDir` and deployed via `home.file`.
Tools are also auto-discovered from agora's `tools/` directory, but deployed
via a dedicated `installOpencodeTools` activation script instead of
`home.file` — see below for why.

### Adding a new agent, skill, or command

Drop the file in the correct directory, `git add` it, and run `home-manager switch`.

```bash
# New agent
cp my-agent.md opencode/agents/my-agent.md
git add opencode/agents/my-agent.md

# New skill
mkdir -p opencode/skills/my-skill
cp SKILL.md opencode/skills/my-skill/SKILL.md
git add opencode/skills/my-skill/SKILL.md

# New command
cp my-command.md opencode/commands/my-command.md
git add opencode/commands/my-command.md
```

### Adding a new OpenCode tool

Tools are full TypeScript implementations that live in agora's `tools/`
directory (a separate repo, `github:vansweej/agora`, pinned as a flake input
here). They are deployed as **real file copies**, by the
`installOpencodeTools` activation script — deliberately not a symlink of any
kind (neither a plain store symlink nor `mkOutOfStoreSymlink`). Bun (like
Node) resolves symlinks to their realpath before doing `node_modules`
resolution for a file's own imports, so a tool file that is a symlink into
the read-only Nix store fails to resolve `@opencode-ai/plugin` (no
`node_modules` exists in the store). Only a real file living directly under
`~/.config/opencode/tools/` resolves correctly, walking up to
`~/.config/opencode/node_modules` (which OpenCode installs itself — `home.file`
cannot express a non-symlinked destination, hence the dedicated activation
script). At runtime, tools delegate to the ai-coding monorepo via subprocess
(`bun run --cwd $AI_CODING_MONOREPO <script>`).

**Developer workflow:**
1. Implement the tool in `tools/<name>.ts` in the `agora` repo
2. Commit and push in `agora`
3. In this repo: `nix flake update agora && home-manager switch`

There is no live edit-in-place for tools (unlike agora agents/skills, this
was previously possible via `mkOutOfStoreSymlink` into a dev checkout, but
that required agora to be checked out at `~/Projects/agora` on every machine
running `home-manager switch` — traded away for a checkout-free deployment).

**When the tool shells out to ai-coding:**
- Edit the underlying script in the ai-coding repo
- Push to a branch, `nix flake update ai-coding` in home-manager, `home-manager switch`
- Or point `AI_CODING_MONOREPO` at a local clone temporarily for fast iteration

---

### Adding a new CLI wrapper

Shell wrapper scripts in `opencode/bin/` are deployed to `~/.local/bin/` as
nix-store copies with the executable bit set. Auto-discovered by
`builtins.readDir` — no manual `home.file` entries needed. Convention: files
in `bin/` have no extension and are plain bash scripts.

1. Create the script in `opencode/bin/<name>` (no file extension)
2. `git add opencode/bin/<name>` and `home-manager switch`

Scripts use `$AI_CODING_MONOREPO` (set globally by Home Manager) to locate the
monorepo and delegate to `bun run --cwd "$monorepo" <script-name>`.

---

## Common Mistakes to Avoid

- Do **not** edit `flake.lock` by hand — use `nix flake update`.
- Do **not** set `home.stateVersion` in any module — it is set by `mkHome` from
  the machine metadata file.
- Do **not** set `home.username` or `home.homeDirectory` in any module — same reason.
- Do **not** use `pkgs.ghostty` directly in `home.packages` on Linux — use the
  `ghostty-nixgl` wrapper from `linux.nix`, or hardware acceleration will fail.
- Do **not** add `result` or `result-*` to git; they are gitignored build outputs.
- Do **not** put `systemd` configuration in `common.nix` or `darwin.nix` — the
  `systemd` module does not exist on Darwin and will cause evaluation failure.
- Do **not** forget to `git add` new `.nix` files before running `nix build` —
  Nix flakes only evaluate git-tracked files.
- Avoid `home.file` for programs that have a `programs.<name>` home-manager module —
  prefer the structured module so options are type-checked.
