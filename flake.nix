{
  description = "headup: head-posture reminders from earbud head tracking";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # Commands the live-test tools run for prompts (tools/freeclip2/device/: pw-play, notify-send).
      toolDeps = pkgs: [
        pkgs.pipewire
        pkgs.libnotify
      ];
      # headup built from `pkgs`, so its dependencies come from that package
      # set: this flake's own for `packages`, the user's for the Home Manager
      # module, so their overlays and pinned packages reach it.
      headupFor =
        pkgs:
        pkgs.rustPlatform.buildRustPackage {
          pname = "headup";
          version = (pkgs.lib.importTOML ./Cargo.toml).package.version;
          src = self;
          cargoLock.lockFile = ./Cargo.lock;
          nativeBuildInputs = [ pkgs.pkg-config ];
          buildInputs = [
            pkgs.dbus # BlueZ D-Bus API (device auto-detection)
            pkgs.alsa-lib # cpal's ALSA output, used when no PulseAudio server is running
          ];
          meta = {
            mainProgram = "headup";
            license = pkgs.lib.licenses.mit;
            platforms = pkgs.lib.platforms.linux;
          };
        };
    in
    {
      packages = forAllSystems (pkgs: {
        default = headupFor pkgs;
      });

      # `nix flake check`: the package build (which runs the tests), Clippy with warnings denied,
      # rustdoc with warnings denied (so a doc link to a removed item fails), and rustfmt. This is
      # what CI runs.
      checks = forAllSystems (
        pkgs:
        let
          pkg = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        in
        {
          build = pkg;
          clippy = pkg.overrideAttrs (old: {
            pname = "headup-clippy";
            nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.clippy ];
            buildPhase = "cargo clippy --offline --locked --all-targets -- --deny warnings";
            doCheck = false;
            installPhase = "touch $out";
          });
          doc = pkg.overrideAttrs (old: {
            pname = "headup-doc";
            buildPhase = ''
              RUSTDOCFLAGS="--deny warnings" cargo doc --offline --locked --no-deps --document-private-items
            '';
            doCheck = false;
            installPhase = "touch $out";
          });
          fmt =
            pkgs.runCommand "headup-fmt"
              {
                nativeBuildInputs = [
                  pkgs.cargo
                  pkgs.rustfmt
                ];
              }
              ''
                cd ${self}
                cargo fmt --check
                touch $out
              '';
        }
      );

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
          packages = [
            pkgs.cargo
            pkgs.rustc
            pkgs.clippy
            pkgs.rustfmt
            pkgs.rust-analyzer
            pkgs.python3 # tools/*.py (stdlib only)
            pkgs.espeak-ng # spoken prompts in tools/freeclip2/device/guided.py and tools/freeclip2/device/wear_test.py
          ]
          ++ toolDeps pkgs;
        };
      });

      homeManagerModules.default = import ./nix/hm-module.nix headupFor;

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
