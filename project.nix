{ compiler ? "ghc914"
}:
let
  pins = {
    # Merge of https://github.com/NixOS/nixpkgs/pull/588926
    nixpkgs = fetchTarball {
      url = "https://github.com/NixOS/nixpkgs/archive/91e8120f66d9b1e913e53d97ac4b20974f2cf196.tar.gz";
      sha256 = "sha256-uRBNlJWqI5kxovbdMgHynFthg6E8OSIaeKHVMWzNkj4";
    };

    obelisk = import ./.obelisk/impl/thunk.nix;
  };

  nixpkgs = import pins.nixpkgs {
    inherit config;
    overlays = [(import (pins.obelisk + "/nixpkgs-overlays/default.nix"))];
  };

  overrides = self: super: with nixpkgs.haskell.lib.compose;
    let
      staticAssetsOverride =
        let
          obelisk = import pins.obelisk {};
          processed = (obelisk.processAssets { src = ./static; }).overrideAttrs (_: _: {
            # Otherwise defaults to obelisk-asset-manifest from bundled 8.10 package set and rebuilds the world
            nativeBuildInputs = [ nixpkgs.haskell.packages.${compiler}.obelisk-asset-manifest ];
          });
        in {
          obelisk-generated-static = self.callCabal2nix "obelisk-generated-static" processed.haskellManifest {};
        };

    in staticAssetsOverride // {
      backend = self.callCabal2nix "backend" ./backend {};
      common = self.callCabal2nix "common" ./common {};
      dev = self.callCabal2nix "dev" ./dev {};
      frontend = self.callCabal2nix "frontend" ./frontend {};

      # Flaky tests
      time-manager = dontCheck super.time-manager;
      tls = dontCheck super.tls;

      # 'Some' import conflicts. Let upstream handle it
      obelisk-route = dontCheck super.obelisk-route;

      obelisk-executable-config-lookup = self.callCabal2nixWithOptions
        "obelisk-executable-config-lookup"
        pins.obelisk
        "--subpath lib/executable-config/lookup"
        {};

      dependent-sum-template = doJailbreak super.dependent-sum-template;
      ghcjs-dom = doJailbreak super.ghcjs-dom;
      patch = doJailbreak super.patch;
      reflex = doJailbreak super.reflex;

      reflex-dom-core = appendPatch (nixpkgs.fetchpatch {
        name = "bump-bounds.patch";
        url = "https://github.com/reflex-frp/reflex-dom/commit/32c125a308fabf2c57749efc76e51b7b3d275157.patch";
        relative = "reflex-dom-core";
        sha256 = "sha256-qipqtL1iRIRuygSNYDCqpergocgF9ungH1QykIp+1ls";
      }) super.reflex-dom-core;

      # Remove on 9.14.2 which ships process 1.30 which Cabal 3.18 needs on darwin
      Cabal = self.Cabal_3_16_1_0;
      cabal-install = self.cabal-install_3_16_1_0;
    };

  config = {
    packageOverrides = nixpkgs: {
      haskell = nixpkgs.haskell // {
        packages = nixpkgs.haskell.packages // {
          "${compiler}" = nixpkgs.haskell.packages.${compiler}.override(old: {
            overrides = nixpkgs.lib.foldr nixpkgs.lib.composeExtensions  (_: _: {}) [
              (import (pins.obelisk + "/haskell-overlays/obelisk.nix"))
              overrides
            ];
          });
        };
      };
    };
  };

in {
  inherit nixpkgs;

  shell = nixpkgs.haskell.packages.${compiler}.shellFor {
    packages = p: with p; [ common backend frontend dev ];
    strictDeps = true;
    withHoogle = true;
    nativeBuildInputs = with nixpkgs; [
      cabal-install
      ghcid
      nixpkgs.haskell.packages.${compiler}.haskell-debugger
      haskell-language-server
      hlint
    ];
  };
}
