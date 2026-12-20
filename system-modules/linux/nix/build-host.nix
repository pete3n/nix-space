# Remote builder, server side — NixOS half. The options are in
# cross-platform/remote-builders/build-host.nix.
{
  config,
  lib,
  ...
}:
let
  cfg = config.nixSpace.nix.buildHost;
in
{
  config = lib.mkIf cfg.enable {
    users = {
      groups.builders = { };
      users.${cfg.user} = {
        isSystemUser = true;
        group = "builders";
        # The nix daemon needs a real shell to run nix-store over SSH.
        useDefaultShell = true;
        openssh.authorizedKeys.keys = cfg.authorizedKeys;
      };
    };

    # trusted-users, not just allowed-users: a remote builder writes to the
    # local store, which allowed-users alone does not permit. The failure is
    # a permission error partway through a build rather than at connect.
    nix.settings = {
      allowed-users = [
        "@builders"
        "root"
      ];
      trusted-users = [
        "@builders"
        "root"
      ];
    };
  };
}
