# ghostty terminal module.
#
# Appearance comes from nixSpace.programs.terminals: see that module for
# more information.
#
# ghostty writes $XDG_CONFIG_HOME/ghostty/themes/<name> and settings then names
# it with `theme`
#
# Color palette entries carry a leading '#' ("0=#45475a") while background,
# foreground, and cursor-color do NOT ("1e1e2e"). Both forms appear in ghostty's
# own documentation. stripHash below is applied where appropriate.
#
# home-manager runs `ghostty +validate-config` on change, so a mistake here
# surfaces at activation rather than the first time the terminal is opened.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  shared = config.nixSpace.programs.terminals;
  cfg = config.nixSpace.programs.terminals.ghostty;
  clr = shared.colors;

  stripHash = lib.removePrefix "#";

  # Palette entries keep the hash; the standalone colour keys drop it.
  paletteEntry = i: color: "${toString i}=${color}";

  themeName = "nixspace";
in
{
  options.nixSpace.programs.terminals.ghostty = {
    enable = lib.mkEnableOption "ghostty terminal";

    systemd = lib.mkOption {
      type = lib.types.bool;
      default = pkgs.stdenv.hostPlatform.isLinux;
      description = ''
        Use ghostty's systemd user service on Linux.

        Starts the process ahead of the first window, so opening a terminal is
        immediate rather than paying startup cost each time. Ignored on
        Darwin, where the upstream module refuses it.
      '';
    };

    bell = {
      enable = lib.mkEnableOption "a sound when a program rings the terminal bell";

      sound = lib.mkOption {
        type = lib.types.path;
        default =
          if pkgs.stdenv.hostPlatform.isDarwin then
            "/System/Library/Sounds/Glass.aiff"
          else
            "${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/complete.oga";
        defaultText = lib.literalMD "the freedesktop `complete` sound, or `Glass` on Darwin";
        description = "Sound file to play when the bell rings.";
      };

      volume = lib.mkOption {
        type = lib.types.numbers.between 0 1;
        default = 0.5;
        description = "Bell volume relative to the system volume, from 0 to 1.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    programs.ghostty = {
      enable = true;

      # NOT setting package. Upstream declares it with mkPackageOption and
      # nullable = true, so it already defaults to pkgs.ghostty and null means
      # DO NOT INSTALL - a wrapper option here would invert that meaning.
      # Anyone needing a specific build sets programs.ghostty.package.

      systemd.enable = cfg.systemd;

      themes.${themeName} = {
        palette = [
          (paletteEntry 0 clr.normal.black)
          (paletteEntry 1 clr.normal.red)
          (paletteEntry 2 clr.normal.green)
          (paletteEntry 3 clr.normal.yellow)
          (paletteEntry 4 clr.normal.blue)
          (paletteEntry 5 clr.normal.magenta)
          (paletteEntry 6 clr.normal.cyan)
          (paletteEntry 7 clr.normal.white)
          (paletteEntry 8 clr.bright.black)
          (paletteEntry 9 clr.bright.red)
          (paletteEntry 10 clr.bright.green)
          (paletteEntry 11 clr.bright.yellow)
          (paletteEntry 12 clr.bright.blue)
          (paletteEntry 13 clr.bright.magenta)
          (paletteEntry 14 clr.bright.cyan)
          (paletteEntry 15 clr.bright.white)
        ];

        background = stripHash clr.background;
        foreground = stripHash clr.foreground;
        cursor-color = stripHash clr.cursor;
        cursor-text = stripHash clr.cursorText;
      };

      settings = {
        theme = themeName;

        font-family = shared.font.family;
        font-size = shared.font.size;

        background-opacity = shared.opacity;
        window-padding-x = shared.padding;
        window-padding-y = shared.padding;
        window-decoration = shared.decorations;
      }
      // lib.optionalAttrs cfg.bell.enable {
        # ghostty ships with bell audio off. attention and title are its
        # defaults, listed here so turning on audio does not lose them.
        bell-features = "audio,attention,title";
        # The quotes copy a local file into the Nix store, so ghostty can
        # still find it after activation.
        bell-audio-path = "${cfg.bell.sound}";
        bell-audio-volume = cfg.bell.volume;
      };
    };
  };
}
