# nxs-lint: the one lint standard, as a treefmt whose "formatters" only
# check and never change a file. The same package everywhere: CI's
# linting job (checks/run lint), the homes' pre-commit hook
# (programs.git's styleHook), and every home (programs.nixTools).
# Run it anywhere in a clone; it lints the whole clone and exits 1 on any
# finding.
#
#   nix      statix (all but repeated_keys and empty_pattern,
#            statix.toml), deadnix
#   python   ruff check (F, E, B, I, UP; ruff.toml)
#   shell    shellcheck, at its default severity
#   shebang  #!/usr/bin/env <interpreter>, for shell and Python
#
# nxs-treefmt formats; this lints. They read the same file lists
# (../nxs-treefmt/files.nix), so whatever one formats the other lints.
# Settings are files in this package, read by store path, and shellcheck
# runs --norc, so no config in a repository changes them: a home, a
# nix-space clone and the hook's copy of the staged files lint the same.
#
# It is installed as nxs-lint, not treefmt, so a home can hold both.
{ pkgs }:
let
  files = import ../nxs-treefmt/files.nix;

  # treefmt hands each linter many files; statix takes one at a time.
  statixEach = pkgs.writeShellApplication {
    name = "statix-each";
    runtimeInputs = [ pkgs.statix ];
    text = builtins.readFile ./statix-each.sh;
  };

  shebangCheck = pkgs.writeShellApplication {
    name = "shebang-check";
    text = builtins.readFile ./shebang-check.sh;
  };

  lintTreefmt = pkgs.treefmt.withConfig {
    name = "nxs-lint-treefmt";
    runtimeInputs = [
      pkgs.deadnix
      pkgs.ruff
      pkgs.shellcheck
      shebangCheck
      statixEach
    ];
    settings = {
      # Files no linter takes (Markdown, HTML, ...) are expected, not news.
      on-unmatched = "debug";

      inherit (files) excludes;

      formatter.statix = {
        command = "statix-each";
        options = [ "${./statix.toml}" ];
        includes = files.nix;
      };

      # --fail: deadnix only reports otherwise, and exits 0.
      formatter.deadnix = {
        command = "deadnix";
        options = [ "--fail" ];
        includes = files.nix;
      };

      formatter.ruff-check = {
        command = "ruff";
        options = [
          "check"
          "--no-cache"
          "--config"
          "${./ruff.toml}"
        ];
        includes = files.python;
      };

      # No -x: the hook's copy holds only the staged files, so a file a
      # script sources may not be there. A source line gets a suppression.
      formatter.shellcheck = {
        command = "shellcheck";
        options = [ "--norc" ];
        includes = files.shell;
      };

      formatter.shebang = {
        command = "shebang-check";
        includes = files.shell ++ files.python;
      };
    };
  };
in
# --no-cache: treefmt would otherwise skip a file it saw before, and a
# finding in it would go quiet. Linting all of nix-space takes seconds.
pkgs.writeShellApplication {
  name = "nxs-lint";
  text = ''
    exec ${lintTreefmt}/bin/treefmt --no-cache "$@"
  '';
}
