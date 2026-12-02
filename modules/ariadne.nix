{ lib, pkgs, inputs, meta, config, ... }:

let
  # Store-built ariadne binary (rmcp stdio MCP server for semantic code search
  # over the LanceDB index written by ai-coding's index-codebase).
  ariadnePkg = inputs.ariadne.packages.${meta.system}.default;

  # SINGLE SOURCE OF TRUTH for ariadne's environment. The wrapper below is
  # generated from this attrset; neither the OpenCode nor the Claude
  # registration carries an env block. The DB path is absolute (derived from
  # config.home.homeDirectory), never shell-expanded. Index refresh is
  # deliberately DISABLED in M2: no refresh command is set (unset = NoRefresh).
  ariadneEnv = {
    ARIADNE_DB_PATH = "${config.home.homeDirectory}/.local/share/ai-coding/codebase.lance";
    ARIADNE_EMBED_MODEL = "nomic-embed-text";
    ARIADNE_GRAMMARS_DIR = "${config.home.homeDirectory}/.local/share/ai-coding/grammars";
  };

  ariadneEnvArgs = lib.concatStringsSep " "
    (lib.mapAttrsToList (k: v: "${k}=${lib.escapeShellArg v}") ariadneEnv);

  # Stable launcher installed on every machine importing this module. Both
  # OpenCode (mcp.ariadne) and Claude Code (claude-mcp.nix, M1/M5) launch this
  # wrapper, so ariadneEnv is the only place the environment lives and the
  # write-once Claude registration never embeds a churning store path.
  ariadneMcpWrapper = pkgs.writeShellScriptBin "ariadne-mcp" ''
    exec env ${ariadneEnvArgs} ${lib.escapeShellArg "${ariadnePkg}/bin/ariadne"} "$@"
  '';

  # M4: launcher for the in-repo indexer, run from a dedicated detached
  # worktree of ariadne main so a branch switch in the dev checkout never
  # changes the code ariadne runs. M5 replaces this with a Nix-packaged binary.
  ariadneIndexerDir = "${config.home.homeDirectory}/.local/share/ariadne/indexer-checkout/indexer";
  ariadneIndexCodebase = pkgs.writeShellScriptBin "index-codebase" ''
    export ARIADNE_INDEXER_DIR=${lib.escapeShellArg ariadneIndexerDir}
    export ARIADNE_BUN=${lib.escapeShellArg "${pkgs.bun}/bin/bun"}
    exec ${lib.escapeShellArg "${ariadneIndexerDir}/bin/index-codebase"} "$@"
  '';
  # Manual alias: a legacy index-codebase is already on PATH, so the new one is
  # exposed as ariadne-index. The refresh command (O3) uses the store path.
  ariadneIndex = pkgs.writeShellScriptBin "ariadne-index" ''
    exec ${ariadneIndexCodebase}/bin/index-codebase "$@"
  '';

  # home.profileDirectory is home-manager's read-only profile path (the
  # .nix-profile in the home directory, or the XDG profile when
  # use-xdg-base-directories is on), so this is correct on every machine.
  ariadneMcpPath = "${config.home.profileDirectory}/bin/ariadne-mcp";
in
{
  # Single source of truth for the stable wrapper path, consumed by the
  # OpenCode overlay below and by claude-mcp.nix (M1/M5).
  options.programs.ariadne.wrapperPath = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    description = ''
      Absolute path of the ariadne-mcp wrapper in the home-manager profile
      (home.profileDirectory + /bin/ariadne-mcp). The wrapper bakes in
      ariadneEnv and execs the store-built ariadne binary. Consumed by the
      OpenCode overlay and by claude-mcp.nix.
    '';
  };

  # Read-only opencode.json overlay, folded by each machine module into its
  # single lib.recursiveUpdate chain before the one lib.mkForce write.
  options.programs.ariadne.opencodeOverlay = lib.mkOption {
    type = lib.types.attrs;
    readOnly = true;
    description = ''
      opencode.json overlay registering the ariadne-mcp wrapper as the
      ariadne MCP server over stdio (tools ariadne_search / ariadne_status).
      Enabled for all agents; the six allowlisted thinking agents get
      "ariadne*" re-asserted explicitly.
    '';
  };

  config.home.packages = [ ariadneMcpWrapper ariadneIndex ];

  config.programs.ariadne.wrapperPath = ariadneMcpPath;

  config.programs.ariadne.opencodeOverlay = {
    mcp = {
      ariadne = {
        type = "local";
        # The wrapper carries ariadneEnv; no `environment` block here.
        command = [ ariadneMcpPath ];
        # 180 s: embed timeout (60 s) + future refresh timeout (30 s default)
        # + table scan, with headroom. Matches the Claude registration.
        timeout = 180000;
        enabled = true;
      };
    };

    # Agents with a per-agent `tools` map (added by athenaeum.nix) treat it as
    # an MCP allowlist, so ariadne must be re-asserted there or it silently
    # drops off. Unlike athenaeum, NO global ariadne tool gate: build and
    # subagents keep ariadne by default.
    agent = {
      coordinator = { tools = { "ariadne*" = true; }; };
      brainstorm = { tools = { "ariadne*" = true; }; };
      spar       = { tools = { "ariadne*" = true; }; };
      teach      = { tools = { "ariadne*" = true; }; };
      plan       = { tools = { "ariadne*" = true; }; };
      explore    = { tools = { "ariadne*" = true; }; };
    };
  };
}
