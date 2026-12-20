# git, lazygit, and commit linting module.
#
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkOption
    mkEnableOption
    mkIf
    types
    ;

  cfg = config.nixSpace.programs.git;

  # Written to the XDG config dir so the hook can name it by path; gitlint has
  # no per-user config file of its own. A stable path also means rule changes
  # reach repositories whose hook was copied at init time.
  gitlintConfigFile = "${config.xdg.configHome}/gitlint";

  gitlintConfig = ''
    [general]
    ignore=${
      lib.concatStringsSep "," (
        [ "title-trailing-punctuation" ] ++ lib.optional (!cfg.gitlint.requireBody) "body-is-missing"
      )
    }
    contrib=contrib-title-conventional-commits

    [title-max-length]
    line-length=${toString cfg.gitlint.titleMaxLength}

    [title-min-length]
    min-length=${toString cfg.gitlint.titleMinLength}
  '';

  # Git copies templateDir into every new repository at init/clone time.
  # Only hooks/, info/, and description are meaningful there.
  commitMsgHook = pkgs.writeShellApplication {
    name = "gitlint-commit-msg";
    runtimeInputs = [ pkgs.gitlint ];

    text = # sh
    ''
      GITLINT_CONFIG_FILE="${gitlintConfigFile}"
    ''
    + builtins.readFile ./gitlint-commit-msg.sh;
  };

  # The hook as installed in the user profile. This path never changes, and
  # always leads to the current build.
  stableHookPath = "${config.home.profileDirectory}/bin/${commitMsgHook.name}";

  # git copies a template's symlink as written. A store path there would pin
  # every new repository to the hook build of the day it was cloned, and leave
  # a dangling link once that build is garbage-collected. So the template link
  # must name the stable profile path instead. home.file can only make links
  # into the store, so an activation step writes it.

  # The style hook: refuses a commit whose files nxs-treefmt would change
  # or nxs-lint finds a mistake in, in clones of the forge's group only.
  # Built with their store paths, so it needs nothing from PATH, and runs
  # the very packages CI runs (checks/run format, checks/run lint).
  preCommitHook = pkgs.replaceVarsWith {
    name = "style-pre-commit";
    src = ./style-pre-commit.sh;
    dir = "bin";
    isExecutable = true;
    replacements = {
      treefmt = "${pkgs.nsPkgs.nxs-treefmt}/bin/treefmt";
      lint = "${pkgs.nsPkgs.nxs-lint}/bin/nxs-lint";
      forge = cfg.styleHookForge;
      group = cfg.styleHookGroup;
    };
  };

  # Each hook this module puts in the template: its name in hooks/, and
  # the stable profile path its link names (see stableHookPath).
  templateHooks =
    lib.optional cfg.gitlint.installHook {
      hook = "commit-msg";
      target = stableHookPath;
    }
    ++ lib.optional cfg.styleHook {
      hook = "pre-commit";
      target = "${config.home.profileDirectory}/bin/${preCommitHook.name}";
    };
  templateHooksDirectory = "${config.home.homeDirectory}/.git-templates/hooks";

  # Repositories cloned before these links existed keep whatever hooks they
  # got. Run this inside one to give it the template's hooks. A hook of the
  # repository's own under the same name is replaced: the template's is the
  # one this module stands behind.
  hookInstaller = pkgs.writeShellApplication {
    name = "git-hooks-install";
    text = ''
      hooks="$(git rev-parse --git-path hooks)"
      mkdir -p "$hooks"
    ''
    + lib.concatMapStrings (entry: ''
      ln -sfn "${entry.target}" "$hooks/${entry.hook}"
      echo "$hooks/${entry.hook} -> ${entry.target}"
    '') templateHooks
    + ''
      if [ -n "$(git config core.hooksPath)" ]; then
        echo "Note: core.hooksPath is set here ($(git config core.hooksPath)), so git runs the hooks there, not these." >&2
      fi
    '';
  };
in
{
  options.nixSpace.programs.git = {
    enable = mkEnableOption "git configuration";

    userName = mkOption {
      type = types.str;
      example = "darthgit";
      description = "Name recorded in commits.";
    };

    userEmail = mkOption {
      type = types.str;
      example = "darthgit@mail.com";
      description = "Email recorded in commits.";
    };

    defaultBranch = mkOption {
      type = types.str;
      default = "main";
      description = "Branch name used by git init.";
    };

    editor = mkOption {
      type = types.str;
      default = "vi";
      example = "nvim";
      description = ''
        Editor for commit messages and interactive rebase.

        Defaults to vi, which is present on every POSIX system. Setting nvim
        here without the nixvim tag gives git an editor that is not installed,
        and the failure appears at commit time rather than at build time.
      '';
    };

    signingKey = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "0x1234ABCD";
      description = ''
        GPG key ID for commit signing, or null to leave signing unconfigured.

        Setting this enables signing for all commits. With a key on a YubiKey,
        every commit then requires a touch, worth knowing before a rebase of
        forty commits.
      '';
    };

    sshHosts = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, ... }:
          {
            options = {
              hostName = mkOption {
                type = types.str;
                default = name;
                description = "Real hostname to connect to.";
              };

              user = mkOption {
                type = types.str;
                default = "git";
                description = "SSH user. Forges almost always use 'git'.";
              };

              identityFiles = mkOption {
                type = types.listOf types.str;
                default = [ ];
                example = [ ".ssh/id_ed25519_sk_rk_github" ];
                description = ''
                  Identity files, relative to the home directory.

                  Relative so the module can resolve them against
                  config.home.homeDirectory: /home/<user> is wrong on Darwin.

                  Order matters: ssh offers them in sequence, and a server
                  with a low MaxAuthTries can disconnect before reaching the
                  right one.
                '';
              };
            };
          }
        )
      );
      default = { };
      example = lib.literalExpression ''
        {
          "github github.com" = {
            hostName = "github.com";
            identityFiles = [
              ".ssh/id_ed25519_sk_rk_github"
              ".ssh/id_ed25519_user"
            ];
          };
        }
      '';
      description = ''
        SSH host entries for git forges. The attribute name is the Host
        pattern, so it may list several aliases separated by spaces.
      '';
    };

    keychain = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Run keychain to hold decrypted SSH keys across shell sessions.

          Unnecessary for hardware-backed keys. A FIDO2 key requires a touch
          per use regardless, so there is nothing to cache.
        '';
      };

      keys = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "darthgit" ];
        description = "Key names in ~/.ssh for keychain to load.";
      };

      shells = mkOption {
        type = types.listOf (
          types.enum [
            "bash"
            "zsh"
          ]
        );
        default = [ "bash" ];
        description = ''
          Shells to add keychain integration to.
        '';
      };
    };

    gitlint = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Write the gitlint config and install gitlint.

          Enabling this alone does not enforce anything; it makes `gitlint`
          available. Run it by hand with `gitlint -C ~/.config/gitlint`, since
          gitlint reads only a repository's ./.gitlint on its own. See
          installHook for enforcement.
        '';
      };

      installHook = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Install a commit-msg hook in the git template directory, so NEW
          repositories reject non-conforming commit messages.

          Templates apply only at git init and git clone. For an existing
          repository, run `git-hooks-install` inside it once. Either way the
          repository's hook links to the profile, so later rule changes reach
          it with no reinstall.

          The hook is a hard stop. It fires again on every commit touched by a
          rebase, so an interactive rebase across old non-conforming commits
          will hit it repeatedly. The failure message names --no-verify.
        '';
      };

      requireBody = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Reject commits whose message is a title alone (gitlint rule B6).

          Off by default so `git commit -m "type: description"` works. When a
          body is present it must still be at least 20 characters (B5).
        '';
      };

      titleMaxLength = mkOption {
        type = types.int;
        default = 80;
        description = "Maximum commit title length.";
      };

      titleMinLength = mkOption {
        type = types.int;
        default = 5;
        description = "Minimum commit title length.";
      };
    };

    styleHook = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Install a pre-commit hook in the git template directory, beside
        gitlint's, that refuses a commit whose staged files nxs-treefmt
        (nix-space's formatting standard: Nix, Python, shell) would
        change, or in which nxs-lint (its lint standard: statix, deadnix,
        shellcheck, ruff check) finds a mistake, so a slip is caught
        before nix-space's CI finds it. It checks only clones with a remote
        in styleHookGroup on styleHookForge; elsewhere it steps aside. It
        only checks, never changes a file; `git commit --no-verify` skips it
        once.

        As with gitlint.installHook: new clones get it; for an existing
        repository run `git-hooks-install` once.
      '';
    };

    styleHookForge = mkOption {
      type = types.str;
      default = "github.com";
      description = "Host name of the forge whose clones the style hook checks.";
    };

    styleHookGroup = mkOption {
      type = types.str;
      default = "pete3n";
      example = "my-org";
      description = ''
        Organisation or user on styleHookForge whose clones the style hook
        checks. A clone of any other project keeps its own style, and the
        hook steps aside.
      '';
    };

    pager = mkOption {
      type = types.enum [
        "default"
        "diff-so-fancy"
        "delta"
      ];
      default = "diff-so-fancy";
      description = ''
        Diff pager.

        "default" leaves core.pager unset, which means less.
      '';
    };

  };

  config = mkIf cfg.enable {
    programs = {
      git = {
        enable = true;
        lfs.enable = true;

        settings = {
          core = {
            inherit (cfg) editor;
          }
          // lib.optionalAttrs (cfg.pager == "diff-so-fancy") {
            pager = "diff-so-fancy | less --tabs=4 -RF";
          };

          interactive = lib.optionalAttrs (cfg.pager == "diff-so-fancy") {
            diffFilter = "diff-so-fancy --patch";
          };

          init = {
            inherit (cfg) defaultBranch;
          }
          // lib.optionalAttrs (templateHooks != [ ]) {
            templateDir = "${config.home.homeDirectory}/.git-templates";
          };

          user = {
            name = cfg.userName;
            email = cfg.userEmail;
          }
          // lib.optionalAttrs (cfg.signingKey != null) {
            signingkey = cfg.signingKey;
          };

          commit = lib.optionalAttrs (cfg.signingKey != null) {
            gpgsign = true;
          };
        };
      };

      delta.enable = cfg.pager == "delta";
      lazygit.enable = true;

      keychain = mkIf cfg.keychain.enable {
        enable = true;
        inherit (cfg.keychain) keys;
        enableBashIntegration = builtins.elem "bash" cfg.keychain.shells;
        enableZshIntegration = builtins.elem "zsh" cfg.keychain.shells;
      };

      ssh.settings = lib.mapAttrs (_: host: {
        HostName = host.hostName;
        User = host.user;
        IdentityFile = map (f: "${config.home.homeDirectory}/${f}") host.identityFiles;
        IdentitiesOnly = true;
      }) cfg.sshHosts;
    };

    home.packages =
      lib.optional cfg.gitlint.enable pkgs.gitlint
      ++ lib.optional (cfg.pager == "diff-so-fancy") pkgs.diff-so-fancy
      ++ lib.optional cfg.gitlint.installHook commitMsgHook
      ++ lib.optional cfg.styleHook preCommitHook
      ++ lib.optional (templateHooks != [ ]) hookInstaller;

    xdg.configFile = mkIf cfg.gitlint.enable {
      gitlint.text = gitlintConfig;
    };

    # After linkGeneration, which removes the home.file link that older
    # versions of this module put here.
    home.activation.gitTemplateHooks = mkIf (templateHooks != [ ]) (
      lib.hm.dag.entryAfter [ "linkGeneration" ] (
        ''
          $DRY_RUN_CMD mkdir -p "${templateHooksDirectory}"
        ''
        + lib.concatMapStrings (entry: ''
          $DRY_RUN_CMD ln -sfn "${entry.target}" "${templateHooksDirectory}/${entry.hook}"
        '') templateHooks
      )
    );
  };
}
