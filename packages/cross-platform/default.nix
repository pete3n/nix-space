# Packages for every platform.
{ pkgs, ... }:
{
  nxs-treefmt = import ./nxs-treefmt { inherit pkgs; };
  nxs-lint = import ./nxs-lint { inherit pkgs; };
}
