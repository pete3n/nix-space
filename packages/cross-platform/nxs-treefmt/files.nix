# Which files are which language, for nxs-treefmt (formatting) and
# nxs-lint (linting). Both read this list, so a file one of them formats
# is a file the other lints. treefmt's * crosses folders: "*.sh" is every
# .sh in the tree. A script without a .sh name must be listed by its path.
{
  # Hosts' hardware-configuration.nix files are left as they are:
  # nixos-generate-config writes them, and their header says not to edit
  # them by hand.
  excludes = [ "**/hardware-configuration.nix" ];

  nix = [ "*.nix" ];

  python = [ "*.py" ];

  # shfmt and shellcheck pick bash or POSIX sh for each file from its
  # shebang.
  shell = [
    "*.sh"
    "*.bash"
    "checks/run"
  ];
}
