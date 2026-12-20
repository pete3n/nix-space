# nxs-treefmt: the one formatting standard, as a treefmt with its
# formatters and their settings built in. The same package everywhere:
# CI's formatting job (checks/run format), the homes' pre-commit hook
# (programs.git's styleHook), and the treefmt in every home
# (programs.nixTools). A desk therefore formats exactly as CI checks.
#
#   nix      nixfmt
#   python   ruff format, lines up to 120 (nxs-lint's limit too)
#   shell    shfmt, tab indents, the style most scripts already had
#
# It only formats: what a person must fix, rather than what a tool can,
# is nxs-lint's. Both take their file lists from files.nix.
#
# The settings are given on each command line, and ruff format runs
# --isolated, so no config file in a repository changes them: a home, a
# nix-space clone and the hook's copy of the staged files all format the
# same way.
{ pkgs }:
let
  files = import ./files.nix;
in
pkgs.treefmt.withConfig {
  name = "nxs-treefmt";
  runtimeInputs = [
    pkgs.nixfmt
    pkgs.ruff
    pkgs.shfmt
  ];
  settings = {
    # Files no formatter takes (Markdown, HTML, ...) are expected, not news.
    on-unmatched = "debug";

    inherit (files) excludes;

    formatter.nixfmt = {
      command = "nixfmt";
      includes = files.nix;
    };

    formatter.ruff-format = {
      command = "ruff";
      options = [
        "format"
        "--isolated"
        "--no-cache"
        "--line-length"
        "120"
        "--target-version"
        "py314"
      ];
      includes = files.python;
    };

    # shfmt picks bash or POSIX sh for each file from its shebang. An
    # indent of 0 means tabs, and redirects stay unspaced (2>/dev/null):
    # most of nix-space's scripts were written that way before this
    # standard existed, so the standard follows them.
    formatter.shfmt = {
      command = "shfmt";
      options = [
        "--write"
        "--indent"
        "0"
        "--case-indent"
        "--binary-next-line"
      ];
      includes = files.shell;
    };
  };
}
