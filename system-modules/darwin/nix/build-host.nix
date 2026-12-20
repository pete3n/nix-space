# Remote builder, server side — darwin half. The options shared with NixOS
# are in cross-platform/remote-builders/build-host.nix.
#
# What a Mac builds: its own system (aarch64-darwin), plus aarch64-linux when
# Determinate Nix's native Linux builder is running. That builder is a small
# VM Determinate starts by itself, so nothing here sets it up. Clients just
# list both systems for this machine.
{
  config,
  lib,
  options,
  ...
}:
let
  cfg = config.nixSpace.nix.buildHost;

  # A Determinate Nix host ignores nix.settings: Determinate writes nix.conf
  # itself and reads extra settings from determinateNix.customSettings.
  # Checking `options` rather than config keeps this module usable on a Mac
  # without Determinate, where that option does not exist at all.
  hasDeterminate = options ? determinateNix;
in
{
  options.nixSpace.nix.buildHost = {
    uid = lib.mkOption {
      type = lib.types.int;
      default = 450;
      description = ''
        User id for the build account. macOS needs a fixed number here;
        nix-darwin will not pick one. Under 500 so macOS treats it as a
        service account and keeps it off the login window. Determinate's
        _nixbld users sit at 351 and up, so keep clear of that range.
      '';
    };

    gid = lib.mkOption {
      type = lib.types.int;
      default = 450;
      description = "Group id for the builders group. Same reasoning as uid.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # The incoming build runs `nix-daemon --stdio` through the account's
        # shell without a login, so only /etc/zshenv is read. nix-darwin's
        # zsh module writes that file and puts the Nix profile on PATH there.
        # Without it the client sees "nix-daemon: command not found".
        assertions = [
          {
            assertion = config.programs.zsh.enable;
            message = ''
              nixSpace.nix.buildHost needs programs.zsh.enable: the build
              account's shell is /bin/zsh, and only nix-darwin's /etc/zshenv
              puts nix-daemon on its PATH.
            '';
          }
        ];

        users = {
          # nix-darwin only creates or deletes accounts named here. Anything
          # else in users.users is treated as already existing.
          knownUsers = [ cfg.user ];
          knownGroups = [ "builders" ];

          groups.builders = {
            inherit (cfg) gid;
            description = "Nix remote build accounts";
          };

          users.${cfg.user} = {
            inherit (cfg) uid gid;
            isHidden = true;
            # No home directory: nothing is stored there, and sshd only needs
            # the keys, which nix-darwin keeps under /etc/ssh.
            home = "/var/empty";
            createHome = false;
            shell = "/bin/zsh";
            openssh.authorizedKeys.keys = cfg.authorizedKeys;
          };
        };

        # Turns on macOS "Remote Login" (Apple's own sshd).
        services.openssh.enable = true;

        # When Remote Login is set to "Only these users", macOS keeps that
        # list in the com.apple.access_ssh group. sshd accepts the build
        # account's key and then hangs up on it if it is not in the group;
        # the client only sees "Connection closed". So add it on every switch.
        #
        # With "All users" the group does not exist, and there is nothing to
        # do. Adding the account is done here, not once by hand, so that
        # switching Remote Login back to a user list later can't silently
        # break builds.
        #
        # A failure only warns: editing the group can be refused when
        # darwin-rebuild runs over SSH without Full Disk Access, and that
        # should not stop the rest of the system from switching.
        system.activationScripts.postActivation.text = lib.mkAfter ''
          if /usr/sbin/dseditgroup -o read com.apple.access_ssh >/dev/null 2>&1 \
            && ! /usr/sbin/dseditgroup -o checkmember -m ${cfg.user} com.apple.access_ssh >/dev/null 2>&1; then
            echo "allowing ${cfg.user} to log in over SSH (com.apple.access_ssh)..." >&2
            /usr/sbin/dseditgroup -o edit -a ${cfg.user} -t user com.apple.access_ssh \
              || echo "warning: could not add ${cfg.user} to com.apple.access_ssh; remote builds will be refused" >&2
          fi
        '';

        # For a Mac without Determinate. On a Determinate host this is
        # ignored, and the block below does the same job.
        nix.settings.trusted-users = [
          cfg.user
          "root"
        ];
      }

      # The account is named directly rather than as @builders: the host's
      # own config also sets trusted-users here, and these lists are joined.
      (lib.optionalAttrs hasDeterminate {
        determinateNix.customSettings.trusted-users = [ cfg.user ];
      })
    ]
  );
}
