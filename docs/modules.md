# Module reference

This page describes what each module manages and what belongs where.

## `modules/common.nix` — universal

Applied to **every machine** regardless of platform or hostname.
Imports `modules/opencode.nix` for all OpenCode configuration.

### Packages

| Package | Purpose |
|---|---|
| `nerd-fonts.fira-code` | FiraCode Nerd Font (used by Ghostty and terminal) |
| `htop` | Interactive process viewer |
| `tree` | Directory tree printer |
| `bun` | JavaScript runtime (used by the OpenCode pipeline and skill-retrieval tools) |

### Programs

| Program | Notes |
|---|---|
| `programs.bat` | `cat` replacement with syntax highlighting |
| `programs.bash` | Bash with session-vars reload fix |
| `programs.starship` | Cross-shell prompt; bash integration enabled |
| `programs.ghostty` | Terminal emulator; font: FiraCode Nerd Font; theme: Night Owl |
| `programs.git` | Enabled without an identity; real-machine identities live in their machine modules |
| `programs.neovim` | Default editor; aliased as `vim` and `vi` |
| `programs.home-manager` | Lets Home Manager manage itself |

### Dotfiles (`home.file`)

| Destination | Source | Method |
|---|---|---|
| `~/.config/nvim/lua/plugins/opencode.lua` | `${homeDirectory}/${nvimCheckoutDir}/nvim/plugins/opencode.lua` | Live symlink when `nvimCheckoutDir` is set |
| `~/.config/nvim/lua/plugins/rust.lua` | `${homeDirectory}/${nvimCheckoutDir}/nvim/plugins/rust.lua` | Live symlink when `nvimCheckoutDir` is set |
| `~/.config/nvim/lazyvim.json` | `${homeDirectory}/${nvimCheckoutDir}/nvim/lazyvim.json` | Live symlink when `nvimCheckoutDir` is set |

`common.nix` emits these three live-edit symlinks with
`lib.optionalAttrs (meta ? nvimCheckoutDir)`. oryp6, M1, and M5 set
`nvimCheckoutDir = "Projects/home-manager"`; distributable guest images such
as `parallels-ubuntu` omit it, so they receive no dangling symlinks to a
checkout they do not have.

Git is intentionally identity-free in `common.nix`. The real-machine modules
(oryp6, M1, and M5) each set `programs.git.settings.user` with Jan's identity;
`parallels-ubuntu` sets none so a colleague supplies their own identity.

### Activation scripts

| Script | Trigger | Action |
|---|---|---|
| `bootstrapNvim` | Before `writeBoundary` | Clones LazyVim starter into `~/.config/nvim` on first run; strips `.git` |

---

## `modules/opencode.nix` — OpenCode configuration

Imported by `common.nix`. Manages all OpenCode configuration for every machine.

### Auto-discovery

`builtins.readDir` scans the `opencode/` directory at Nix evaluation time to
generate `home.file` entries automatically. **No manual entries are needed** when
adding new agents, skills, commands, or tools — just drop the file, `git add` it,
and run `home-manager switch`.

| Category | Source directory | Filter | Deployment method |
|---|---|---|---|
| Agents | `opencode/agents/` | `*.md` files | Nix store copy |
| Skills | `opencode/skills/` | Subdirectories (each must contain `SKILL.md`) | Nix store copy |
| Commands | `opencode/commands/` | `*.md` files | Nix store copy |
| Tools | `opencode/tools/` | `*.ts` files | Real-file copy, via activation script (from pinned `agora` flake input) |
| Bin wrappers | `opencode/bin/` | All files | Nix store copy, executable bit set |

**Tool deployment:** Files in `opencode/tools/` are full TypeScript implementations
copied as **real files** (not symlinks) into `~/.config/opencode/tools/` by the
`installOpencodeTools` activation script. Bun (like Node) resolves symlinks to
their realpath before doing `node_modules` resolution for a file's own
imports, so a tool file that is any kind of symlink into the read-only Nix
store fails to resolve `@opencode-ai/plugin`. Only a real file living
directly under `~/.config/opencode/tools/` resolves correctly, walking up to
`~/.config/opencode/node_modules` (which OpenCode auto-installs itself).
`home.file` cannot express a non-symlinked destination, hence the dedicated
activation script rather than an auto-discovered `home.file` entry like the
other categories. The tools delegate to the ai-coding monorepo at runtime via
subprocess — they do not import code from it.

### Dotfiles (`home.file`)

| Destination | Source | Method |
|---|---|---|
| `~/.config/opencode/AGENTS.md` | `opencode/AGENTS.md` | Store copy |
| `~/.config/opencode/skills/*/SKILL.md` | `opencode/skills/*/SKILL.md` | Store copy (auto-discovered) |
| `~/.config/opencode/agents/*.md` | `opencode/agents/*.md` | Store copy (auto-discovered) |
| `~/.config/opencode/commands/*.md` | `opencode/commands/*.md` | Store copy (auto-discovered) |
| `~/.config/opencode/opencode.json` | ai-coding Nix store path (`opencode.json`) | Store copy |
| `~/.local/bin/codebase-retrieval` | `opencode/bin/codebase-retrieval` | Store copy, executable (auto-discovered) |
| `~/.local/bin/index-codebase` | `opencode/bin/index-codebase` | Store copy, executable (auto-discovered) |

Tools are **not** `home.file` entries — see the activation scripts section
below, since `home.file` cannot express a non-symlinked destination and tools
must be real files (see "Tool deployment" above).

| Destination | Source | Method |
|---|---|---|
| `~/.config/opencode/tools/pipeline.ts` | agora `tools/pipeline.ts` | Real-file copy (activation script) |
| `~/.config/opencode/tools/skill-retrieval.ts` | agora `tools/skill-retrieval.ts` | Real-file copy (activation script) |
| `~/.config/opencode/tools/codebase-retrieval.ts` | agora `tools/codebase-retrieval.ts` | Real-file copy (activation script) |

### Session variables

| Variable | Value |
|---|---|
| `AI_CODING_MONOREPO` | Nix store path of the ai-coding package (set from `inputs.ai-coding.packages.${system}.default`) |
| `OPENCODE_ZEN_MODEL` | Concrete free model for the `opencode-free` profile's OpenCode Zen endpoint (`deepseek-v4-flash-free`). Not a secret; env-driven so swapping the free model when it rotates out is a one-line change. `OPENCODE_ZEN_API_KEY` is **not** set here and is **optional** — OpenCode Zen's free-tier models accept unauthenticated requests (verified: `POST /v1/chat/completions` with no `Authorization` header returns 200 for `deepseek-v4-flash-free`, 401 for a paid model). Only needed if you point `OPENCODE_ZEN_MODEL` at a paid Zen model — export it from your own shell like `ANTHROPIC_API_KEY` (no secret manager in this repo). |
| `GITHUB_COPILOT_TOKEN` | **Managed, not a plain `home.sessionVariables` entry.** Exported dynamically at interactive-shell startup (bash via `common.nix`'s `programs.bash.initExtra`, zsh via `darwin.nix`'s `programs.zsh.initContent`) by reading `~/.local/share/opencode/auth.json` with `${pkgs.jq}/bin/jq` and extracting `.["github-copilot"].access`. Guarded: on a missing/unreadable `auth.json` or an absent/empty `access` key (e.g. before the first `opencode auth login`), the block silently does nothing — no export, no stderr noise. The token value itself is never Nix-evaluated or store-baked; only the `jq` binary's store path is. `ANTHROPIC_API_KEY` / `OPENCODE_ZEN_API_KEY` and other secrets remain the user's own out-of-band responsibility — that policy is unchanged. |

### Session path

- `$HOME/.opencode/bin`
- `$HOME/.local/bin`

### Activation scripts

| Script | Trigger | Action |
|---|---|---|
| `installOpencodeTools` | After `writeBoundary` | Copies agora's `tools/*.ts` into `~/.config/opencode/tools/` as real files; removes stale copies |

#### `installOpencodeTools` — real-file copy, not a symlink

Tools must be real files under `~/.config/opencode/tools/` — see "Tool
deployment" above for why. The script `cp -f`s each `agora/tools/*.ts` into
place and `chmod u+w`s it (the source is a read-only Nix store file); it also
removes any previously-copied tool whose source file no longer exists in
agora, since these are real files outside `home.file` and home-manager's own
generation cleanup never reaches them. It is idempotent and cheap (plain text
file copies, no dependency install).

OpenCode auto-installs its own `@opencode-ai/plugin` dependency into
`~/.config/opencode/node_modules` on first launch (see its own
dependency-resolution logic), so home-manager runs no `bun install` step for
it.

The ai-coding monorepo itself is a Nix package — `node_modules` are baked into the
store at build time. No `bun install` is needed for it at activation.

---

## `modules/athenaeum.nix` — athenaeum-mcp server overlay

Imported by **oryp6, M5, M1, parallels-ubuntu**. Does not write any
files — it is a data-only module that declares and assigns the
`programs.athenaeum.opencodeOverlay` option, which machine modules consume.

### What the overlay contains

| Key | Value | Description |
|---|---|---|
| `mcp.athenaeum` | MCP server block | Registers the store-built `athenaeum-mcp-server` binary (from the `athenaeum` flake input) as a `type: "local"` server, with `cwd` pinned to the data dir (`~/.local/share/athenaeum`) so the relative `./data/athenaeum` db_path resolves to a writable store outside the Nix store. |
| `tools."athenaeum*"` | `false` | Disables the server's tools globally |
| `agent.coordinator.tools."athenaeum*"` | `true` | Enables for coordinator |
| `agent.brainstorm.tools."athenaeum*"` | `true` | Enables for brainstorm |
| `agent.spar.tools."athenaeum*"` | `true` | Enables for spar |
| `agent.teach.tools."athenaeum*"` | `true` | Enables for teach |
| `agent.plan.tools."athenaeum*"` | `true` | Enables for plan |
| `agent.explore.tools."athenaeum*"` | `true` | Enables for explore |

The server's `command` is the absolute store path of the store-built binary
(`${athenaeumPkg}/bin/athenaeum-mcp-server`). The `cwd` field resolves from
`config.home.homeDirectory` via `dataDir` so the relative `./data/athenaeum`
db_path works on both Linux (`/home/vansweej`) and macOS (`/Users/janvansweevelt`).

### Design invariant

This module does **not** set `home.file` for `opencode.json`. Each consuming
machine performs exactly one `lib.recursiveUpdate` + one `lib.mkForce` write,
which allows M5 to fold the athenaeum overlay into the **same merge** as its
existing Ollama provider without a conflicting second definition.

### Corpus watcher options

| Option | Type | Description |
|---|---|---|
| `programs.athenaeum.watchDir` | str (default `~/Documents/corpus`) | Non-hidden corpus directory watched for PDF/EPUB changes |
| `programs.athenaeum.watchCommand` | str (read-only) | Resolved `watchexec` command; consumed by per-machine service units |

`watchCommand` runs `watchexec` with `--watch <watchDir>`, `--workdir <dataDir>`
(so the CLI's relative `./data/athenaeum` db_path resolves to the shared store),
`--postpone` (no reingest at startup), `--debounce 5s`, and `--on-busy-update queue`.
`watchexec` is added to `home.packages` here. The actual service unit is registered
per-machine (systemd on oryp6 and parallels-ubuntu, launchd on M1/M5), each
pinning its working directory to `dataDir` as a second cwd guarantee.

For operational checks (verifying the unit is running, reading logs, the smoke test,
and troubleshooting), see the [corpus watcher runbook](athenaeum-watcher.md).

---

## `modules/cerebrum.nix` — cerebrum-mcp server overlay {#cerebrum-options}

Imported by **oryp6, M5, M1, and parallels-ubuntu** (via each machine's
`imports`, not `common.nix`). Manages the cerebrum-mcp MCP server registration
for those machines.

### What the overlay contains

| Key | Value | Description |
|---|---|---|
| `mcp.cerebrum` | MCP server block | Registers the store-built `cerebrum` binary (from the `cerebrum` flake input) as a `type: "local"` server. The binary self-locates its store absolutely under `~/.local/share/cerebrum/data/cerebrum`, so no cwd pinning is required. |

The server's `command` is the absolute store path of the store-built binary
(`${cerebrumPkg}/bin/cerebrum`). No `cwd` pinning is needed — the binary self-locates
its store.

### Lazy Ollama Startup

The cerebrum server initializes instantly without contacting Ollama. The embedder is
constructed but does not probe or warm up the model. Ollama is contacted lazily on
the first `remember()` or `recall()` call. This avoids blocking the MCP stdio handshake
during cold-start (e.g., when Ollama is warming up a model).

### Tools

The following tools are registered. They are enabled globally; agents without a
per-agent `tools` allowlist get them by default, while the six athenaeum-scoped
thinking agents (`coordinator`, `brainstorm`, `spar`, `teach`, `plan`, `explore`) have `cerebrum*`
re-asserted in `cerebrum.nix` because OpenCode treats a per-agent `tools` map as an
allowlist for MCP tools:

| Tool | Purpose |
|---|---|
| `cerebrum_remember` | Store a memory in Synapse with optional salience score |
| `cerebrum_recall` | Search both tiers for memories matching a query |
| `cerebrum_recall_by_scope` | Search with scope filtering (global, user, agent, session) |
| `cerebrum_memorize` | Promote a memory from Synapse to Cortex |
| `cerebrum_forget` | Delete a memory from both tiers |
| `cerebrum_end_session` | Clear Synapse and auto-promote high-salience memories to Cortex |

### Data Location

- **Data Directory:** `~/.local/share/cerebrum/`
- **LanceDB Store:** `~/.local/share/cerebrum/data/cerebrum/memories_qwen3.lance`
- **Embedding Model:** `qwen3-embedding:0.6b`, producing 1024-dimensional vectors
- **Created on first run:** The binary creates the directory automatically

For operational checks (verifying tools are registered, health checks, smoke test,
and troubleshooting), see the [cerebrum operational runbook](cerebrum.md).

---

## `modules/choragos.nix` — choragos plan-cycle orchestrator {#choragos-options}

Imported by **oryp6, M5, M1, and parallels-ubuntu** (via each machine's
`imports`, not `common.nix`). Provides two things: the `choragos_run_plan` MCP tool — a deterministic
ai-coding plan-cycle orchestrator (clean-start gate, branch, run, PR-on-green,
run-ledger) — and a standalone `choragos` CLI wrapper on `PATH`.

### What the overlay contains

| Key | Value | Description |
|---|---|---|
| `mcp.choragos` | MCP server block | Registers the store-built `choragos-mcp-server` binary (from the `choragos` flake input) as a `type: "local"` server. Sets `AI_CODING_MONOREPO` and `CHORAGOS_DEFAULT_PROFILE` explicitly in `environment` (the MCP host process may not carry the interactive shell env). `timeout = 600000` (10 min) so a full plan-cycle run is not aborted by the 5 s MCP client default. |

The server's `command` is the absolute store path of the store-built binary
(`${choragosPkg}/bin/choragos-mcp-server`). The wrapped `choragos` CLI is added
to `home.packages`, pre-seeded with the same `AI_CODING_MONOREPO` and
`CHORAGOS_DEFAULT_PROFILE` env vars so `choragos --plan PLAN.md` works from any
shell without exporting anything. The MCP server binary itself is deliberately
left off `PATH` — OpenCode launches it via the absolute store path in the MCP
registration.

### Options

| Option | Type | Default | Description |
|---|---|---|---|
| `programs.choragos.opencodeOverlay` | attrs (read-only) | — | opencode.json overlay registering the choragos-mcp server; consumed by machine modules via `lib.recursiveUpdate` before their single `lib.mkForce` write |
| `programs.choragos.defaultProfile` | str | `"bedrock-sonnet"` | Model profile passed as `CHORAGOS_DEFAULT_PROFILE` to both the CLI wrapper and the MCP registration. Overridden per-machine (see below). |

### Per-machine default profile

`CHORAGOS_DEFAULT_PROFILE` is the profile choragos uses when a run does not pass
an explicit `--profile`. A command-line `--profile` still wins at runtime (the
orchestrator prefers `RunInputs.profile` over `Config.default_profile`). The
value is set once through the `programs.choragos.defaultProfile` option so
machines can diverge without editing this shared module:

| Machine | `defaultProfile` | Rationale |
|---|---|---|
| **M1** | `bedrock-sonnet` (inherited default) | Only AWS Bedrock access available (no direct Anthropic API key) |
| **M5** | `bedrock-sonnet` (inherited default) | Same as M1 |
| **oryp6** | `opencode-free` (override) | Free OpenCode Zen profile — set via `programs.choragos.defaultProfile = "opencode-free"` in `modules/machines/oryp6.nix` |
| **parallels-ubuntu** | `opencode-free` (override) | Colleague guest-VM baseline; matches oryp6 without requiring Bedrock credentials |

The `opencode-free` profile requires `OPENCODE_ZEN_MODEL` (set in
`modules/opencode.nix` — see its session-variables table). No `OPENCODE_ZEN_API_KEY`
is needed for the default free-tier model — OpenCode Zen's free models accept
unauthenticated requests; a key is only required if `OPENCODE_ZEN_MODEL` is
pointed at a paid Zen model, in which case export one from your own shell (not
committed, since this repo has no secret manager). Machines also set
`AI_CODING_MODEL_PROFILE` to the matching profile so the raw pipeline CLI and
the `/pipeline` tool default the
same way choragos does.

### Design invariant

Like `modules/athenaeum.nix` and `modules/cerebrum.nix`, this module does
**not** set `home.file` for `opencode.json`. It only assigns the read-only
`opencodeOverlay` option, which each consuming machine folds into its single
`lib.recursiveUpdate` + `lib.mkForce` write.

---

## `modules/ariadne.nix` — ariadne MCP server overlay {#ariadne-options}

Imported by oryp6, M1, M5 and parallels-ubuntu. Defines ariadne's environment
**once**, in the `ariadneEnv` let binding (`ARIADNE_DB_PATH` =
`<home>/.local/share/ai-coding/codebase.lance`, absolute from
`config.home.homeDirectory`; `ARIADNE_EMBED_MODEL = "nomic-embed-text"`), and
generates the `ariadne-mcp` wrapper's `exec env …` line from it (values
escaped with `lib.escapeShellArg`). The wrapper is installed via
`home.packages` on **all four machines**, at
`${home.profileDirectory}/bin/ariadne-mcp`.

Both clients launch that wrapper and carry no env block of their own:
OpenCode `mcp.ariadne` (`type: "local"`, `timeout = 180000`; tools
`ariadne_search` / `ariadne_status`) and, on M1/M5 only, Claude Code's
`ariadne-mcp` user-scope registration in `modules/claude-mcp.nix`
(`timeout = 180000`, write-once; tools `mcp__ariadne-mcp__search` /
`mcp__ariadne-mcp__status`). **Index refresh is disabled:**
`ARIADNE_REFRESH_CMD` is deliberately unset. Re-asserts `"ariadne*" = true`
on the six allowlisted agents; sets no global tool gate.

| Option | Type | Notes |
|---|---|---|
| `programs.ariadne.wrapperPath` | str (read-only) | `${home.profileDirectory}/bin/ariadne-mcp`; the command for both OpenCode and Claude |
| `programs.ariadne.opencodeOverlay` | attrs (read-only) | Folded by machine modules after choragos |

---

## `modules/linux.nix` — Linux only

Applied to all Linux machines (`x86_64-linux` and `aarch64-linux`).

### Packages

| Package | Purpose |
|---|---|
| `nixgl.nixGLIntel` | OpenGL wrapper required for GPU apps outside NixOS — only installed when `meta.nixGL = true` |
| `ghostty-nixgl` | Shell script that runs `ghostty` via `nixGLIntel` — only when `meta.nixGL = true` |

The nixGL wrapper and `.desktop` file are guarded by `meta.nixGL`. Machines that
don't need it (e.g. `parallels-ubuntu`) set no `nixGL` field and get neither.

### Dotfiles

| Destination | Content |
|---|---|
| `~/.local/share/applications/ghostty-nixgl.desktop` | freedesktop.org `.desktop` entry so Ghostty appears in application launchers |

---

## `modules/darwin.nix` — macOS only

Applied to all `aarch64-darwin` machines.

Currently a placeholder. Add macOS-wide config here when it emerges — for example,
macOS defaults (`defaults write`), or Homebrew integration.
A concrete `launchd.agents` example (the athenaeum corpus watcher) now exists in
`modules/machines/m1.nix` and `modules/machines/m5.nix` — machine-specific agents
belong in the machine module, not here.

Do **not** add machine-specific config here — that belongs in
`modules/machines/<name>.nix`.

---

## `modules/machines/oryp6.nix` — oryp6 only

Applied only to the `oryp6` profile (`x86_64-linux`, username `vansweej`).

Overrides `opencode.json` by merging the athenaeum-mcp overlay from
`modules/athenaeum.nix` onto the upstream ai-coding config via
`lib.recursiveUpdate` + `lib.mkForce`.

Sets `programs.choragos.defaultProfile = "opencode-free"`, overriding the shared
`bedrock-sonnet` default from `modules/choragos.nix` so choragos runs use the
free OpenCode Zen profile on this machine. Also folds the ariadne overlay from
`modules/ariadne.nix` (code search via the `ariadne-mcp` wrapper, refresh disabled).

### Packages

| Package | Purpose |
|---|---|
| `docker` | Container runtime |
| `slirp4netns` | Rootless Docker networking |
| `rootlesskit` | Rootless Docker helper |

### Session variables

| Variable | Value |
|---|---|
| `DOCKER_HOST` | `unix:///run/user/1000/docker.sock` |
| `AI_CODING_MODEL_PROFILE` | `opencode-free` — defaults the raw pipeline CLI and the `/pipeline` OpenCode tool to the free OpenCode Zen profile (choragos is defaulted separately via `programs.choragos.defaultProfile`) |

### Services

| Service | Type | Notes |
|---|---|---|
| `docker` | `systemd.user.services` | Runs `dockerd-rootless`; starts on `default.target` |
| `athenaeum-watch` | `systemd.user.services` | Runs `watchexec`; reingests `~/Documents/corpus` on change; `Restart = "always"` |

---

## `modules/machines/m1.nix` — M1 MacBook only

Applied only to the `M1` profile (`aarch64-darwin`, username `janvansweevelt`).

Overrides `opencode.json` by merging the athenaeum-mcp overlay from
`modules/athenaeum.nix` onto the upstream ai-coding config via
`lib.recursiveUpdate` + `lib.mkForce`. Registers `launchd.agents.athenaeum-watch`
(the corpus watcher). Imports `modules/ollama-imagegen.nix` (frozen Ollama 0.32.5
image-generation instance, `ollama-imagegen` on `127.0.0.1:11436`); otherwise has
no machine-specific packages. Also folds the ariadne overlay from
`modules/ariadne.nix` (code search via the `ariadne-mcp` wrapper, refresh
disabled); Claude Code registers the same wrapper via `modules/claude-mcp.nix`.

Sets `home.sessionVariables.AI_CODING_MODEL_PROFILE = "bedrock-sonnet"` so the
raw pipeline CLI and `/pipeline` tool default to Bedrock (choragos inherits the
same `bedrock-sonnet` default from `modules/choragos.nix`).

---

## `modules/machines/m5.nix` — M5 MacBook only

Applied only to the `M5` profile (`aarch64-darwin`, username `janvansweevelt`).

Overrides three shared defaults with M5-specific values:

- **`opencode.json`** — reads the upstream config from the `aiCodingPkg` Nix
  store path via `builtins.fromJSON`, then uses nested `lib.recursiveUpdate` to
  inject **both** the Ollama provider (`gemma4:26b`) and the athenaeum-mcp
  overlay from `modules/athenaeum.nix` in a single merge. The two overlays touch
  disjoint top-level keys (`provider.*` vs `mcp.*` / `tools.*` / `agent.*`), so
  there is no collision. All other settings — model, compaction, and permissions
  — are inherited from `ai-coding/opencode.json` unchanged.

  > **`lib.recursiveUpdate` note:** merges attrsets deeply but replaces lists
  > wholesale. The current schema has no lists at overlapping keys, so there is
  > no collision risk. If that changes, revisit the merge strategy.

- **ariadne** — folds the ariadne overlay from `modules/ariadne.nix` (code search via the `ariadne-mcp` wrapper, refresh disabled); Claude Code registers the same wrapper via `modules/claude-mcp.nix`.
- **`launchd.agents.athenaeum-watch`** — registers the corpus watcher (logs to
  `~/.local/share/athenaeum/watch.log`).
- **`ollama-imagegen`** — imports `modules/ollama-imagegen.nix`: frozen Ollama 0.32.5 image-generation instance on `127.0.0.1:11436`, separate from the daily Ollama.app on `11434` (which the OpenCode `provider.ollama` above points at). See `docs/ollama-imagegen.md`.

Also sets `home.sessionVariables.AI_CODING_MODEL_PROFILE = "bedrock-sonnet"` so
the raw pipeline CLI and `/pipeline` tool default to Bedrock (choragos inherits
the same `bedrock-sonnet` default from `modules/choragos.nix`).

---

## `modules/machines/parallels-ubuntu.nix` — Parallels Ubuntu VM guest-image baseline

Applied only to the `parallels-ubuntu` profile (`aarch64-linux`, username `parallels`,
a deliberate distribution convention — see `docs/parallels-ubuntu-guest.md`).

Distributable colleague guest-VM baseline. Imports `choragos.nix`, `cerebrum.nix`,
`athenaeum.nix` (with its systemd corpus watcher), `argus.nix`, and `pavo.nix` —
the full verified aarch64-linux-capable MCP stack. Enables `gh` directly (no
`dev-tools.nix`, since `apm`'s prebuilt binary is broken on aarch64-linux) and
sets `AI_CODING_MODEL_PROFILE` / `programs.choragos.defaultProfile` to
`opencode-free`. Builds a static merged `opencode.json` from the athenaeum,
cerebrum, choragos, and ariadne overlays, mirroring oryp6's pattern. Sets no
`nvimCheckoutDir` (see `modules/common.nix`) and no git identity — both are
left for the colleague to supply themselves.

---

## `modules/ollama-imagegen.nix` — frozen Ollama 0.32.5 image-generation instance

Imported by **M5, M1** only (aarch64-darwin). oryp6 does not get the `ollama-imagegen`
command and reaches the M5 instance only through `ollama-tunnel`.

A deliberately frozen, hash-pinned Ollama 0.32.5 (`ollama-darwin.tgz`, aarch64-darwin only)
exposed as the `ollama-imagegen` wrapper on `127.0.0.1:11436` with its own models dir
(`~/.local/share/ollama-imagegen/models`) and state dir (`~/.local/state/ollama-imagegen`).
It never shadows the daily Ollama.app (separate command name, port `11436` vs `11434`, and
models dir). The wrapper clears inherited `OLLAMA_*` env, runs `serve` in the background, and
passes other subcommands through to the frozen binary. No launchd, no models pulled at
activation.

### Packages

| Name | Description |
|---|---|
| `ollama-imagegen` | `writeShellApplication` wrapper over the frozen Ollama 0.32.5 derivation at `127.0.0.1:11436`; never a bare `ollama` |

### Activation scripts

| Name | Description |
|---|---|
| `createOllamaImagegenDirs` | Creates `~/.local/share/ollama-imagegen/models` and `~/.local/state/ollama-imagegen`; never pulls models |

See [`ollama-imagegen.md`](./ollama-imagegen.md).

## Where to put new config

| Config type | Target file |
|---|---|
| Applies to all machines | `modules/common.nix` |
| OpenCode agents, skills, commands, tools | `opencode/<category>/` + `git add` (auto-discovered) |
| Applies to all Linux machines | `modules/linux.nix` |
| Applies to all macOS machines | `modules/darwin.nix` |
| Applies to a subset of machines (e.g. oryp6, M5, M1) | Shared module (e.g. `modules/athenaeum.nix`) + imported by each machine's `modules/machines/<name>.nix` |
| Applies to one specific machine | `modules/machines/<name>.nix` |
| Machine identity (username, homeDir) | `machines/<name>.nix` (metadata, not a module) |
