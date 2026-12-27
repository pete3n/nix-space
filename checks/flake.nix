# The tools CI runs, from a pinned nixpkgs, for checks/run. nix-space has
# no flake of its own (homes import it as a plain source), so this small
# one pins the nixpkgs the tools come from. Keep its nixpkgs on the same
# release as the homes' flakes (nix-homes' flake.lock): the pre-commit
# hook is built from the homes' nixpkgs, and CI from this one, so a
# formatter version that differs between them could make the hook and CI
# disagree about a file.
{
  description = "nix-space checks: the formatter and linter CI runs";

  inputs.nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.2611";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
        "x86_64-darwin"
      ];
    in
    {
      packages = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          tools = import ../packages/cross-platform { inherit pkgs; };
        in
        {
          treefmt = tools.nxs-treefmt;
          lint = tools.nxs-lint;

          # Everything the hook's test runs, so checks/run hooks needs
          # nothing from the machine's PATH: a CI runner and the
          # development jail (which can't see the host's store) both get
          # the same tools.
          hook-test-tools = pkgs.buildEnv {
            name = "hook-test-tools";
            paths = [
              tools.nxs-treefmt
              tools.nxs-lint
              pkgs.bashInteractive
              pkgs.coreutils
              pkgs.diffutils
              pkgs.findutils
              pkgs.git
              pkgs.gnugrep
              pkgs.gnused
            ];
          };

          # What host-sync's test runs: a real unison, since the test
          # checks host-sync against unison's own rules.
          host-sync-test-tools = pkgs.buildEnv {
            name = "host-sync-test-tools";
            paths = [
              pkgs.bashInteractive
              pkgs.coreutils
              pkgs.unison
            ];
          };
        }
      );
    };
}
