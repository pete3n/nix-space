{
  config,
  lib,
  pkgs,
  nixSpaceAttrs,
  ...
}:

let
  cfg = config.nixSpace.programs.nixvim;
  inherit (pkgs.stdenv.hostPlatform) isLinux isDarwin;
in
{
  options.nixSpace.programs.nixvim = {
    enable = lib.mkEnableOption "the nixvim-based Neovim build";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      example = lib.literalExpression "inputs.nixvim.packages.\${system}.default";
      description = ''
        The pre-built nixvim derivation. This must be supplied by the calling
        configuration, which is where the flake `inputs` are in lexical scope.
        This module deliberately does not reference `inputs` itself, so it
        carries no dependency on the caller's input names.

        `settings` are applied on top of it; see `finalPackage`.
      '';
    };

    settings = lib.mkOption {
      # attrsOf anything, not a plain attrs, so definitions from several
      # modules (and this module's own defaults) merge key by key instead of
      # one replacing the others.
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      example = lib.literalExpression ''
        {
          language_support = {
            go.enable = true;
            zig = {
              enable = true;
              debug.enable = false;
            };
          };
        }
      '';
      description = ''
        Options for the nixvim flake, passed unchanged to `package.extend`.
        The nixvim flake checks them, so an unknown or mistyped option fails
        the build with its error. See the nixvim flake's README for what is
        available.

        This module sets `language_support.nix.nixd.homeConfiguration`, and
        `nixosConfiguration` on Linux or `darwinConfiguration` on Darwin, to
        this host's configuration names, so nixd completes their options while
        you edit this flake. Set any of them here to override, or to `null` to
        turn it off.
      '';
    };

    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = ''
        `package` with `settings` applied. This is what gets installed and what
        EDITOR points at. Other modules can use it to refer to this Neovim.
      '';
    };

    binaryName = lib.mkOption {
      type = lib.types.str;
      default = "nvim";
      description = ''
        Name of the executable inside `finalPackage`, used to resolve EDITOR.
        Only consulted when `defaultEditor` is enabled.
      '';
    };

    defaultEditor = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Point EDITOR and VISUAL at this nixvim build.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = cfg.package != null;
            message = ''
              nixSpace.programs.nixvim is enabled but no package was supplied.

              Set it from a context where the flake inputs are in scope, e.g. in
              the per-user per-host flake:

                nixSpace.programs.nixvim.package =
                  inputs.nixvim.packages.''${nixSpaceAttrs.system}.default;
            '';
          }
          {
            assertion = !config.programs.neovim.enable;
            message = ''
              nixSpace.programs.nixvim and home-manager's programs.neovim both
              install an `nvim` binary into the profile; they collide on
              activation. Enable only one.
            '';
          }
        ];

        # The flake names its configurations after these attrs, so nixd can
        # find this host's options. mkDefault lets `settings` override them.
        nixSpace.programs.nixvim.settings.language_support.nix.nixd = {
          homeConfiguration = lib.mkDefault "${nixSpaceAttrs.user}@${nixSpaceAttrs.host}";
        }
        // lib.optionalAttrs isLinux {
          nixosConfiguration = lib.mkDefault nixSpaceAttrs.host;
        }
        // lib.optionalAttrs isDarwin {
          darwinConfiguration = lib.mkDefault nixSpaceAttrs.host;
        };
      }

      # Only when a package was given: without one the assertion above
      # explains the problem, and there would be nothing to extend.
      (lib.mkIf (cfg.package != null) {
        nixSpace.programs.nixvim.finalPackage = cfg.package.extend cfg.settings;

        home.packages = [ cfg.finalPackage ];

        home.sessionVariables = lib.mkIf cfg.defaultEditor {
          EDITOR = lib.getExe' cfg.finalPackage cfg.binaryName;
          VISUAL = lib.getExe' cfg.finalPackage cfg.binaryName;
        };
      })
    ]
  );
}
