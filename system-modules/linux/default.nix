# Directory hook for Linux system modules.
{ ... }:
{
  imports = [
    ./archetypes
    ./environment
    ./hardware
    ./identity-login
    ./identity-breakglass
    ./networking
    ./nix
    ./programs
    ./security
    ./security
    ./services
    ./users
  ];
}
