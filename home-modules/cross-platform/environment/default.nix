# Directory hook for cross-platform user environment configuration modules.
{ ... }:
{
  imports = [
    ./fonts
    ./palette
    ./xdg
  ];
}
