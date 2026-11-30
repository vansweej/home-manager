{ config, lib, pkgs, inputs, meta, ... }:

let
  athenaeumPkg = inputs.athenaeum.packages.${meta.system}.default;
  choragosPkg  = inputs.choragos.packages.${meta.system}.default;
  aiCodingPkg  = inputs.ai-coding.packages.${meta.system}.default;

  # Stable per-user wrapper commands, deployed via home.packages (so they land
  # at ~/.nix-profile/bin/<name> on PATH — the same pattern already used by the
  # `choragos` CLI wrapper in choragos.nix). Claude Code's ~/.claude.json is
  # write-once: `claude mcp add-json` registers a server ONE TIME, and nothing
  # ever rewrites that file on later `home-manager switch` runs (unlike
  # OpenCode's opencode.json, which IS rewritten every switch). If we pointed
  # Claude directly at a raw /nix/store/<hash> path, that entry would go stale
  # the moment a flake input bumps. Pointing it at a stable wrapper instead
  # means the *path* Claude calls never changes — only the wrapper's target
  # store path (`.nix-profile` is repointed at each new generation) — so the
  # registration survives every future flake update with no re-registration.
  #
  # Both athenaeum and cerebrum now self-locate their LanceDB data directory
  # in-binary (XDG_DATA_HOME, else HOME/.local/share — see athenaeum.nix's and
  # cerebrum.nix's default_data_dir comments), so neither wrapper needs a `cd`
  # or any environment variable: a bare `exec` of the real binary is correct on
  # any client, including Claude Code's stdio transport, which has no `cwd`
  # field at all (unlike OpenCode's mcp.<name>.cwd).
  cerebrumMcpWrapper = pkgs.writeShellScriptBin "cerebrum-mcp" ''
    exec env \
      CEREBRUM_TABLE_NAME="memories_qwen3" \
      CEREBRUM_EMBED_MODEL="qwen3-embedding:0.6b" \
      CEREBRUM_EMBEDDING_DIM="1024" \
      ${config.programs.cerebrum.binPath} "$@"
  '';

  athenaeumMcpWrapper = pkgs.writeShellScriptBin "athenaeum-mcp" ''
    exec ${athenaeumPkg}/bin/athenaeum-mcp-server "$@"
  '';

  # choragos-mcp-server DOES need environment variables baked in (it has no
  # in-binary self-location — it shells out to the ai-coding monorepo and to
  # the cerebrum binary, per choragos.nix's own opencodeOverlay registration).
  # Baking them into the wrapper — rather than into a Claude `env` block, which
  # would embed the same churning /nix/store/<hash> paths choragos.nix computes
  # for OpenCode — keeps the ~/.claude.json entry itself stable across bumps.
  choragosMcpWrapper = pkgs.writeShellScriptBin "choragos-mcp" ''
    exec env \
      AI_CODING_MONOREPO="${aiCodingPkg}" \
      CHORAGOS_DEFAULT_PROFILE="${config.programs.choragos.defaultProfile}" \
      CEREBRUM_BIN="${config.programs.cerebrum.binPath}" \
      "${choragosPkg}/bin/choragos-mcp-server" "$@"
  '';

  homeBinDir        = "${config.home.homeDirectory}/.nix-profile/bin";
  cerebrumMcpPath   = "${homeBinDir}/cerebrum-mcp";
  athenaeumMcpPath  = "${homeBinDir}/athenaeum-mcp";
  choragosMcpPath   = "${homeBinDir}/choragos-mcp";

  # JSON bodies for `claude mcp add-json <name> -s user '<json>'`. Registered
  # at USER scope (available in every project, not just the one where `claude`
  # first ran) — see docs.claude.com/en/docs/claude-code/mcp#user-scope.
  # Non-exclusive and outside ~/.claude/settings.json entirely: Claude Code
  # NEVER stores MCP server definitions in settings.json (only approval/allow-
  # deny keys live there), so this cannot clobber the corporate Bedrock config
  # that claude.nix deliberately leaves undeclared (see claude.nix's own
  # comment on that invariant).
  serverConfigs = {
    cerebrum-mcp  = builtins.toJSON { type = "stdio"; command = cerebrumMcpPath; };
    athenaeum-mcp = builtins.toJSON { type = "stdio"; command = athenaeumMcpPath; };
    choragos-mcp  = builtins.toJSON {
      type = "stdio";
      command = choragosMcpPath;
      # choragos_run_plan drives a full plan-cycle run, which can take several
      # minutes — mirrors the same timeout choragos.nix sets for OpenCode's MCP
      # client (the 5s MCP default would abort it mid-run otherwise).
      timeout = 600000;
    };
    # ariadne-mcp is the stable wrapper installed by ariadne.nix (env baked in
    # there from ariadneEnv); this file only registers it with Claude Code.
    ariadne-mcp = builtins.toJSON {
      type = "stdio";
      command = config.programs.ariadne.wrapperPath;
      # write-once registration; sized for refresh — keep ARIADNE_REFRESH_TIMEOUT_SECS + ARIADNE_EMBED_TIMEOUT_SECS below ~170 s, or re-register via `claude mcp remove ariadne-mcp -s user` + switch.
      timeout = 180000;
    };
  };
in
{
  config.home.packages = [ cerebrumMcpWrapper athenaeumMcpWrapper choragosMcpWrapper ];

  # Idempotent registration, run once per server per machine. `claude mcp get
  # <name>` exits non-zero when the server isn't registered yet; re-running
  # `claude mcp add-json` for an already-registered name errors ("already
  # exists"), so the guard is required, not just a nicety.
  #
  # `claude` is installed by the separate ~/.aits-claude-code-setup tool at
  # $HOME/.local/bin/claude, NOT managed by this flake and NOT on the
  # activation script's own hermetic PATH (home-manager's activation script
  # sets an explicit PATH containing only Nix store tool paths — it does not
  # inherit the interactive shell's PATH, so a plain `command -v claude` here
  # always fails even when claude genuinely is installed). Resolve it
  # explicitly: prefer PATH if some other mechanism already put it there, else
  # fall back to the known install location. Skips entirely (no error) when
  # neither resolves (e.g. a machine where Claude Code hasn't been installed).
  #
  # Corporate policyHelper: the IT-managed Claude Code runs an MDM policyHelper
  # bash script (under /Library/Application Support/PhilipsClaude) on EVERY
  # invocation, including `claude mcp get` and `claude mcp add-json`. That
  # script calls `python3`, `curl`, `security` and `mkdir` by bare name, and
  # python3 lives in /usr/local/bin (IT install) or /usr/bin (Apple), neither
  # of which is on the hermetic activation PATH, so it exits 127 and claude
  # fails. We therefore give ONLY the claude child processes a PATH prefixed
  # with /usr/local/bin:/usr/bin:/bin (via `env PATH=...`, never exported, so
  # the rest of activation and the CLAUDE_BIN resolution above are untouched).
  # These system paths are a deliberate exception to "no absolute paths in
  # modules": the tool and its helper live outside Nix. M1/M5 only (darwin).
  #
  # Soft-fail: the `mcp get` guard cannot distinguish "not registered" from
  # "claude cannot start" (policy failure, expired Entra token, ...). So a
  # failed `add-json` prints a warning to stderr and skips ALL remaining
  # servers with one notice; it never aborts `home-manager switch`. This also
  # bounds the worst case (the policyHelper may wait up to 120 s for a browser
  # login per call) to one `get` plus one `add-json`, not two calls per server.
  # Skipped servers are registered by the next successful switch.
  config.home.activation.registerClaudeMcpServers =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      CLAUDE_BIN="$(command -v claude 2>/dev/null || true)"
      if [ -z "$CLAUDE_BIN" ] && [ -x "$HOME/.local/bin/claude" ]; then
        CLAUDE_BIN="$HOME/.local/bin/claude"
      fi
      if [ -n "$CLAUDE_BIN" ]; then
        CLAUDE_PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
        CLAUDE_MCP_SKIP=0
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: json: ''
          if [ "$CLAUDE_MCP_SKIP" = 0 ]; then
            if ! env PATH="$CLAUDE_PATH" "$CLAUDE_BIN" mcp get ${name} >/dev/null 2>&1; then
              if ! run env PATH="$CLAUDE_PATH" "$CLAUDE_BIN" mcp add-json ${name} -s user '${json}'; then
                echo "registerClaudeMcpServers: WARNING: 'claude mcp add-json ${name}' failed (claude or its corporate policyHelper could not run); not aborting switch" >&2
                CLAUDE_MCP_SKIP=1
              fi
            fi
          fi
        '') serverConfigs)}
        if [ "$CLAUDE_MCP_SKIP" != 0 ]; then
          echo "registerClaudeMcpServers: skipped remaining Claude MCP registrations; re-run home-manager switch once 'claude mcp list' works" >&2
        fi
      fi
    '';
}
