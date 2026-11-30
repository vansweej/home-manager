{ pkgs, lib, config, inputs, meta, ... }:
let
  # Read the upstream opencode.json from the pinned ai-coding Nix store path and
  # overlay both the M5-specific provider block and the athenaeum-mcp /
  # cerebrum-mcp / choragos / ariadne server registrations onto it (in that
  # merge order). All other settings — model, compaction, permission —
  # are inherited from the upstream file so they can never drift out of sync with
  # the other machines.
  #
  # Merge order: upstream base ← Ollama provider ← athenaeum overlay ← cerebrum overlay
  # ← choragos overlay ← ariadne overlay ← modelOverlay.
  # The overlays touch disjoint top-level keys (provider.* vs mcp.* / tools.* /
  # agent.*), so there is no collision. This stays a single merge feeding the
  # single lib.mkForce write below — adding a second opencode.json definition
  # would conflict with that mkForce.
  #
  # lib.recursiveUpdate merges attrsets deeply but replaces lists wholesale. The
  # current schema has no lists at overlapping keys under provider / mcp / tools
  # / agent, so there is no collision risk. If that changes, revisit.
  aiCodingPkg = inputs.ai-coding.packages.${meta.system}.default;
  baseConfig = builtins.fromJSON (builtins.readFile "${aiCodingPkg}/opencode.json");
  modelOverlay = {
    agent = {
      brainstorm = { model = "github-copilot/claude-opus-5.5"; };
      spar       = { model = "github-copilot/claude-opus-5.5"; };
      teach      = { model = "github-copilot/claude-opus-5.5"; };
      plan       = { model = "github-copilot/claude-opus-5.5"; };
      explore    = { model = "github-copilot/claude-opus-5.5"; };
    };
  };
  m5OpencodeConfig = builtins.toJSON (lib.recursiveUpdate
    (lib.recursiveUpdate
    (lib.recursiveUpdate
      (lib.recursiveUpdate
        (lib.recursiveUpdate
          (lib.recursiveUpdate baseConfig {
            provider = {
              ollama = {
                npm = "@ai-sdk/openai-compatible";
                name = "Ollama (local)";
                options = {
                  baseURL = "http://localhost:11434/v1";
                };
                models = {
                  "gemma4:26b" = {
                    name = "Gemma 4 26B (local)";
                    limit = {
                      context = 32768;
                      output = 8192;
                    };
                  };
                };
              };
            };
          })
          config.programs.athenaeum.opencodeOverlay)
        config.programs.cerebrum.opencodeOverlay)
      config.programs.choragos.opencodeOverlay)
    config.programs.ariadne.opencodeOverlay)
    modelOverlay);
in
{
  imports = [
    ../argus.nix
    ../pavo.nix
    ../athenaeum.nix
    ../cerebrum.nix
    ../choragos.nix
    ../ariadne.nix
    ../claude.nix
    ../claude-mcp.nix
    ../dev-tools.nix
    ../ollama-imagegen.nix
  ];

  programs.git.settings.user = {
    name = "Jan Van Sweevelt";
    email = "vansweej@gmail.com";
  };

  # Allow `#` comments in interactive zsh sessions (off by default in zsh).
  programs.zsh.initContent = ''
    setopt interactivecomments
  '';

  # M5 MacBook-specific configuration.

  home.packages = with pkgs; [
    awscli2
  ];

  # M5 defaults the raw pipeline CLI and /pipeline tool to bedrock-sonnet
  # (choragos inherits the same bedrock-sonnet default from
  # modules/choragos.nix's programs.choragos.defaultProfile option).
  home.sessionVariables = {
    AI_CODING_MODEL_PROFILE = "bedrock-sonnet";
  };

  # Override the shared opencode.json symlink (deployed by opencode.nix) with a
  # static file that merges the Ollama provider onto the upstream config. All
  # other settings (model, compaction, permission) are inherited from ai-coding.
  # NOTE: if ~/.config/opencode/opencode.json already exists as a plain file
  # (e.g. written by OpenCode before the first home-manager switch), remove it
  # before running home-manager switch:
  #   rm ~/.config/opencode/opencode.json
  home.file.".config/opencode/opencode.json".source = lib.mkForce
    (pkgs.writeText "m5-opencode.json" m5OpencodeConfig);

  # Create the mutable athenaeum data dir before any file writes. It is used as
  # the corpus-watcher unit's WorkingDirectory and log location below (the
  # athenaeum-mcp-server binary and athenaeum-ingest CLI self-locate their own
  # LanceDB store beneath this same path in-binary, so this mkdir no longer
  # needs to pre-create the /data subdirectory — the binary creates it lazily
  # on first write). The path comes from the athenaeum.nix option so it stays
  # in sync with what the watcher unit references. The old store under
  # ~/Projects/athenaeum-mcp is NOT migrated — re-ingest after switching.
  home.activation.createAthenaeumDataDir =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p "${config.programs.athenaeum.dataDir}"
      run mkdir -p "${config.programs.athenaeum.watchDir}"
    '';

  # Long-running corpus watcher (macOS). launchd keeps watchexec resident; it
  # invokes the short-lived athenaeum-ingest CLI on each debounced change.
  # ProgramArguments wraps watchCommand in `sh -lc` because launchd needs a list
  # and watchCommand is one string; -l (login shell) yields a sane PATH.
  # WorkingDirectory = dataDir is this unit's own cwd (for logs, below) — the
  # ingest subprocess itself no longer depends on cwd, since it self-locates its
  # LanceDB store in-binary. RunAtLoad + KeepAlive keep it running and relaunch
  # on exit. launchd has no journal, so stdout/stderr go to log files under
  # dataDir — kept out of watchDir so log writes cannot trigger the watcher.
  launchd.agents.athenaeum-watch = {
    enable = true;
    config = {
      ProgramArguments = [ "/bin/sh" "-lc" config.programs.athenaeum.watchCommand ];
      WorkingDirectory = config.programs.athenaeum.dataDir;
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "${config.programs.athenaeum.dataDir}/watch.log";
      StandardErrorPath = "${config.programs.athenaeum.dataDir}/watch.err.log";
    };
  };
}
