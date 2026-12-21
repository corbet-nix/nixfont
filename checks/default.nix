# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/default.nix
#
# EVAL-TIME checks for the nixfont policy module and both backends. No VM: checks evaluate
# `lib.evalModules` over the policy module alone, over the NixOS backend with a minimal stub
# declaring the `fonts.*`/`warnings` surface it writes to, and over the Arch backend with a stub
# declaring `environment.etc`/`warnings` -- then inspect the rendered config. These check OUTPUT
# VALUES, never whether pacman itself actually converges on a real box. The NixOS fontconfig
# fragment file is additionally verified inside the `eval-checks` derivation below.
{
  pkgs,
  nixfontModule,
  nixosModule,
  archModule,
}:
let
  lib = pkgs.lib;

  check = name: ok: detail: { inherit name ok detail; };

  evalNixfont =
    extraConfig:
    (lib.evalModules {
      modules = [
        nixfontModule
        extraConfig
      ];
    }).config;

  # THE PROPERTY THIS SUITE EXISTS TO PIN: `ttf-google-fonts-typewolf` bundles Source Sans 3 and
  # Source Serif 4 under its own package name and conflicts (without providing) with
  # adobe-source-sans-fonts/adobe-source-serif-fonts. A host that selects `source-sans` /
  # `source-serif` for the families AND `typewolf` for the other 39 must not be handed both
  # conflicting packages -- see lib/fonts.nix's `typewolf.providesInstead` and
  # modules/nixfont.nix's `autoProvidedElsewhere`.
  cfgTypewolfSelected = evalNixfont {
    nixfont.ui = [
      "source-sans"
      "typewolf"
    ];
    nixfont.document = [ "source-serif" ];
  };

  # THE OTHER DIRECTION -- same font selection, minus typewolf. This is the shape a plain Arch
  # host without the bundle has always used; it must be completely unaffected by typewolf's
  # `providesInstead` existing in the catalogue at all.
  cfgTypewolfNotSelected = evalNixfont {
    nixfont.ui = [ "source-sans" ];
    nixfont.document = [ "source-serif" ];
  };

  # `archProvidedElsewhere` (the manual escape hatch) must keep working as its own, independent
  # input into the same suppression path -- proven by suppressing a name typewolf's own
  # `providesInstead` never mentions, so this cannot be passing merely because of the automatic
  # source above.
  cfgManualEscape = evalNixfont {
    nixfont.document = [ "source-serif" ];
    nixfont.archProvidedElsewhere.adobe-source-serif-fonts = "test fixture: pretend something else on this host already provides it";
  };
  cfgManualEscapeBaseline = evalNixfont {
    nixfont.document = [ "source-serif" ];
  };

  # The nixpkgs name-drift validator from experiments/, wired into the suite so `nix flake
  # check` covers it: every non-null nixpkgs attribute in lib/fonts.nix must actually resolve
  # (forced, not merely present -- see that file's own header for the throw-alias incident).
  # Imported in place -- its `../lib/fonts.nix` reference keeps working, no logic changes.
  namesValidation = import ../experiments/validate-nixpkgs-names.nix {
    nixpkgs = pkgs.path;
    system = pkgs.stdenv.hostPlatform.system;
  };

  ## ---- policy fixtures (modules/nixfont.nix) ----
  contains = needle: haystack: lib.hasInfix needle haystack;
  anyContains = needle: list: lib.any (s: contains needle s) list;

  cfgDefaults = evalNixfont {
    nixfont.defaults.sans = "Inter";
    nixfont.defaults.serif = "Source Serif 4";
    nixfont.defaults.monospace = "JetBrainsMono Nerd Font";
  };

  cfgEmoji = evalNixfont { nixfont.defaults.emoji = "Noto Color Emoji"; };

  cfgNullDefaults = evalNixfont { };

  cfgMatched = evalNixfont {
    nixfont.ui = [ "inter" ];
    nixfont.document = [ "source-serif" ];
    nixfont.mono = [ "jetbrains-mono-nerd" ];
    nixfont.coverage = [ "noto-emoji" ];
    nixfont.defaults.sans = "Inter";
    nixfont.defaults.serif = "Source Serif 4";
    nixfont.defaults.monospace = "JetBrainsMono Nerd Font";
    nixfont.defaults.emoji = "Noto Color Emoji";
  };

  cfgUnmatched = evalNixfont {
    nixfont.ui = [ "inter" ];
    nixfont.defaults.monospace = "Hack";
  };

  cfgUnavailable = evalNixfont {
    nixfont.ui = [
      "inter"
      "typewolf"
    ];
  };

  ## ---- NixOS backend fixtures (modules/nixos.nix) over a stub surface ----
  nixosStub = { lib, ... }: {
    options.fonts.packages = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
    };
    options.fonts.fontconfig.confPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
    };
    options.warnings = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };

  # NB: `lib` and `pkgs` in these stub modules must be the module-system's own
  # (evalModules passes them); the outer `lib` here is only `pkgs.lib` for the
  # assertion helpers. They coincide in content but must not be conflated above.
  evalNixos =
    extraConfig: extraPkgs:
    (lib.evalModules {
      specialArgs = {
        pkgs = extraPkgs;
      };
      modules = [
        nixosStub
        nixosModule
        extraConfig
      ];
    }).config;

  cfgNixosInstall = evalNixos {
    nixfont.ui = [
      "inter"
      "geist"
    ];
  } pkgs;

  cfgNixosConf = evalNixos {
    nixfont.ui = [ "inter" ];
    nixfont.defaults.sans = "Inter";
  } pkgs;

  cfgNixosWarnings = evalNixos {
    nixfont.ui = [ "typewolf" ];
    nixfont.defaults.sans = "Missing Font";
  } pkgs;

  cfgNixosStale = evalNixos {
    nixfont.ui = [ "inter" ];
    nixfont.document = [ "dejavu" ];
  } (pkgs // { inter = throw "simulated nixpkgs rename"; });

  ## ---- Arch backend fixtures (modules/arch.nix) over a stub surface ----
  archStub = { lib, ... }: {
    options.environment.etc = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.text = lib.mkOption {
            type = lib.types.str;
            default = "";
          };
        }
      );
      default = { };
    };
    options.warnings = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };

  evalArch =
    extraConfig:
    (lib.evalModules {
      modules = [
        archStub
        archModule
        extraConfig
      ];
    }).config;

  cfgArchFragment = evalArch {
    nixfont.ui = [ "inter" ];
    nixfont.defaults.sans = "Inter";
  };

  cfgArchUnmatched = evalArch { nixfont.defaults.monospace = "Hack"; };

  results = [
    (check "nixpkgs-names/every-non-null-catalogue-attribute-resolves" (namesValidation.missing == [ ])
      "stale nixpkgs mappings (checked ${toString namesValidation.checked}): ${builtins.toJSON namesValidation.missing}"
    )

    (check "typewolf-selected/adobe-source-sans-suppressed" (
      !(lib.elem "adobe-source-sans-fonts" cfgTypewolfSelected.nixfont.archPackages)
    ) "archPackages: ${builtins.toJSON cfgTypewolfSelected.nixfont.archPackages}")

    (check "typewolf-selected/adobe-source-serif-suppressed" (
      !(lib.elem "adobe-source-serif-fonts" cfgTypewolfSelected.nixfont.archPackages)
    ) "archPackages: ${builtins.toJSON cfgTypewolfSelected.nixfont.archPackages}")

    # The bundle itself is AUR-only (see lib/fonts.nix), so it belongs in `aurPackages`, not
    # `archPackages` -- unrelated to suppression, but proves the fixture actually selected it.
    (check "typewolf-selected/bundle-itself-lands-in-aur-packages"
      (lib.elem "ttf-google-fonts-typewolf" cfgTypewolfSelected.nixfont.aurPackages)
      "aurPackages: ${builtins.toJSON cfgTypewolfSelected.nixfont.aurPackages}"
    )

    # Suppression withholds the PACKAGE, not the FAMILY: `source-sans`/`source-serif` stay
    # selected (fontconfig still emits their aliases, `defaults.serif` may still name them) --
    # see archProvidedElsewhere's own doc comment on this exact promise.
    (check "typewolf-selected/families-stay-selected-despite-package-suppression" (
      lib.any (f: f.arch == "adobe-source-sans-fonts") cfgTypewolfSelected.nixfont.selected
      && lib.any (f: f.arch == "adobe-source-serif-fonts") cfgTypewolfSelected.nixfont.selected
    ) "selected arch names: ${builtins.toJSON (map (f: f.arch) cfgTypewolfSelected.nixfont.selected)}")

    # THE OTHER DIRECTION. A host that never selects typewolf must get both Adobe packages
    # normally -- suppression is conditional on the bundle actually being selected, never a
    # blanket rule keyed off the catalogue alone.
    (check "typewolf-not-selected/adobe-source-sans-present"
      (lib.elem "adobe-source-sans-fonts" cfgTypewolfNotSelected.nixfont.archPackages)
      "archPackages: ${builtins.toJSON cfgTypewolfNotSelected.nixfont.archPackages}"
    )

    (check "typewolf-not-selected/adobe-source-serif-present"
      (lib.elem "adobe-source-serif-fonts" cfgTypewolfNotSelected.nixfont.archPackages)
      "archPackages: ${builtins.toJSON cfgTypewolfNotSelected.nixfont.archPackages}"
    )

    (check "archProvidedElsewhere/manual-escape-hatch-still-suppresses" (
      !(lib.elem "adobe-source-serif-fonts" cfgManualEscape.nixfont.archPackages)
    ) "archPackages: ${builtins.toJSON cfgManualEscape.nixfont.archPackages}")

    (check "archProvidedElsewhere/baseline-without-override-keeps-it"
      (lib.elem "adobe-source-serif-fonts" cfgManualEscapeBaseline.nixfont.archPackages)
      "archPackages: ${builtins.toJSON cfgManualEscapeBaseline.nixfont.archPackages}"
    )

    # ---- policy: fontconfig emission, unmatched defaults, unavailable on NixOS ----
    (check "fontconfig/emits-prefer-aliases" (
      contains "<family>sans-serif</family>" cfgDefaults.nixfont.fontconfig
      && contains "<prefer><family>Inter</family></prefer>" cfgDefaults.nixfont.fontconfig
      && contains "<family>serif</family>" cfgDefaults.nixfont.fontconfig
      && contains "<prefer><family>Source Serif 4</family></prefer>" cfgDefaults.nixfont.fontconfig
      && contains "<family>monospace</family>" cfgDefaults.nixfont.fontconfig
      && contains "<prefer><family>JetBrainsMono Nerd Font</family></prefer>" cfgDefaults.nixfont.fontconfig
    ) "fontconfig: ${cfgDefaults.nixfont.fontconfig}")

    (check "fontconfig/emits-emoji-accept-fallbacks" (
      builtins.length (
        lib.splitString "<accept><family>Noto Color Emoji</family></accept>" cfgEmoji.nixfont.fontconfig
      ) == 4
    ) "fontconfig: ${cfgEmoji.nixfont.fontconfig}")

    (check "fontconfig/null-defaults-emit-no-alias" (
      contains "<fontconfig>" cfgNullDefaults.nixfont.fontconfig
      && !(contains "<alias>" cfgNullDefaults.nixfont.fontconfig)
    ) "fontconfig: ${cfgNullDefaults.nixfont.fontconfig}")

    (check "unmatchedDefaults/matched-defaults-produce-no-warning" (
      cfgMatched.nixfont.unmatchedDefaults == [ ]
    ) "unmatchedDefaults: ${builtins.toJSON cfgMatched.nixfont.unmatchedDefaults}")

    (check "unmatchedDefaults/unselected-family-warns" (
      cfgUnmatched.nixfont.unmatchedDefaults != [ ]
      && anyContains "Hack" cfgUnmatched.nixfont.unmatchedDefaults
    ) "unmatchedDefaults: ${builtins.toJSON cfgUnmatched.nixfont.unmatchedDefaults}")

    (check "unavailableOnNixos/reports-null-nixpkgs-entries" (
      lib.elem "ttf-google-fonts-typewolf" cfgUnavailable.nixfont.unavailableOnNixos
      && !(lib.elem "inter-font" cfgUnavailable.nixfont.unavailableOnNixos)
    ) "unavailableOnNixos: ${builtins.toJSON cfgUnavailable.nixfont.unavailableOnNixos}")

    # ---- NixOS backend: packages, conf package, warnings, stale mappings ----
    (check "nixos/installs-nixpkgs-packages-including-aur-on-arch"
      (
        lib.elem pkgs.inter.outPath (map (p: p.outPath) cfgNixosInstall.fonts.packages)
        && lib.elem pkgs.geist-font.outPath (map (p: p.outPath) cfgNixosInstall.fonts.packages)
      )
      "fonts.packages: ${
        builtins.toJSON (map (p: p.name or (toString p.outPath)) cfgNixosInstall.fonts.packages)
      }"
    )

    (check "nixos/contributes-fontconfig-conf-package" (
      builtins.length cfgNixosConf.fonts.fontconfig.confPackages == 1
    ) "confPackages length: ${toString (builtins.length cfgNixosConf.fonts.fontconfig.confPackages)}")

    (check "nixos/warns-on-unavailable-and-unmatched" (
      anyContains "ttf-google-fonts-typewolf" cfgNixosWarnings.warnings
      && anyContains "Missing Font" cfgNixosWarnings.warnings
    ) "warnings: ${builtins.toJSON cfgNixosWarnings.warnings}")

    (check "nixos/skips-and-warns-on-stale-nixpkgs-mapping"
      (
        builtins.length cfgNixosStale.fonts.packages == 1
        && (builtins.head cfgNixosStale.fonts.packages).outPath == pkgs.dejavu_fonts.outPath
        && anyContains "inter" cfgNixosStale.warnings
        && anyContains "stale" cfgNixosStale.warnings
      )
      "fonts.packages: ${
        builtins.toJSON (map (p: p.name or (toString p.outPath)) cfgNixosStale.fonts.packages)
      }; warnings: ${builtins.toJSON cfgNixosStale.warnings}"
    )

    # ---- Arch backend: fragment wiring, unmatched defaults in warnings ----
    (check "arch/writes-fontconfig-fragment"
      (
        cfgArchFragment.environment.etc."fonts/conf.d/50-nixfont.conf".text
        == cfgArchFragment.nixfont.fontconfig
        &&
          contains "<prefer><family>Inter</family></prefer>"
            cfgArchFragment.environment.etc."fonts/conf.d/50-nixfont.conf".text
      )
      "environment.etc fragment: ${cfgArchFragment.environment.etc."fonts/conf.d/50-nixfont.conf".text}"
    )

    (check "arch/surfaces-unmatched-defaults-in-warnings" (anyContains "Hack" cfgArchUnmatched.warnings)
      "warnings: ${builtins.toJSON cfgArchUnmatched.warnings}"
    )
  ];

  failed = builtins.filter (r: !r.ok) results;

  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
in
if failed != [ ] then
  throw ''
    nixfont eval-checks FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
    ${report}
  ''
else
  {
    # Constructing this derivation depends on `passedCount`, which forces `results` (and therefore
    # every `check` assertion above) even if nothing else in `nix flake check` ever reads the
    # attribute -- so the checks really do run, not just get defined. See nixarch/nixram's own
    # checks/default.nix for the incident this pattern guards against: a suite written, committed,
    # and never actually reachable from any flake output.
    eval-checks =
      pkgs.runCommand "nixfont-eval-checks"
        {
          passedCount = toString (builtins.length results);
          nixosConfPkg = builtins.head cfgNixosConf.fonts.fontconfig.confPackages;
        }
        ''
          test -f "$nixosConfPkg/etc/fonts/conf.d/50-nixfont.conf"
          grep -F -- '<prefer><family>Inter</family></prefer>' "$nixosConfPkg/etc/fonts/conf.d/50-nixfont.conf" >/dev/null
          echo "all $passedCount nixfont eval checks passed"
          touch $out
        '';
  }
