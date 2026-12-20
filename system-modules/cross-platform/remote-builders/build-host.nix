# Remote builder, server side: the account other machines' nix daemons
# connect as.
#
# The client side is nixSpace.nix.remoteBuilders. A host can be both, so the
# client module filters out any machine entry naming itself.
#
# Only the options live here. Making a user account and letting it in over
# SSH works differently on NixOS and macOS, so each platform has its own half:
# system-modules/linux/nix/build-host.nix and system-modules/darwin/nix/build-host.nix.
{ lib, ... }:
{
  options.nixSpace.nix.buildHost = {
    enable = lib.mkEnableOption "accepting remote build jobs";

    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Public keys permitted to connect as the build account.

        Supplied by the caller: these are the fleet operator's keys, not
        something the library can know. A build host with none accepts no
        jobs, which is a working configuration for a machine that is not
        yet a builder.
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "remotebuild";
      description = ''
        Account the connecting daemon authenticates as. Must match the
        client's sshUser.
      '';
    };
  };
}
