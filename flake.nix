{
  description = "raclette: native windows, drawing and user interfaces for Common Lisp";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Tools for working on a live image and on Lisp source.
    spectacl = {
      url = "github:ToreAad/spectacl";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    clint = {
      url = "github:ToreAad/clint";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, spectacl, clint }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # The Lisp libraries raclette needs. There are no others.
      lispLibraries = ps: [ ps.cffi ps.trivial-garbage ps.bordeaux-threads ];

      devSbcl = pkgs: pkgs.sbcl.withPackages (ps: lispLibraries ps ++ [ ps.fiveam ps.slynk ]);

      # SDL3, the one native library, by its path in the store.
      sdl = pkgs: "${nixpkgs.lib.getLib pkgs.sdl3}/lib/${if pkgs.stdenv.hostPlatform.isDarwin then "libSDL3.0.dylib" else "libSDL3.so.0"}";

      # Run SCRIPT in a writable copy of the source.
      check = pkgs: name: environment: script:
        pkgs.runCommand "raclette-${name}" ({ nativeBuildInputs = [ (devSbcl pkgs) ]; } // environment) ''
          export HOME=$TMPDIR
          cp -r ${self} src
          chmod -R u+w src
          cd src
          export CL_SOURCE_REGISTRY="$PWD//"
          ${script}
          touch $out
        '';

      webPage = pkgs: options: import ./nix/web.nix pkgs options;

      # Google has its tools for this one system.
      androidSdk = import ./nix/android-sdk.nix { inherit nixpkgs; system = "x86_64-linux"; };
      androidApp = options:
        import ./nix/android.nix { pkgs = nixpkgs.legacyPackages.x86_64-linux; sdk = androidSdk.build; } options;

      # OpenGL without a screen or a graphics card: Mesa draws on the processor.
      headless = pkgs: {
        RACLETTE_SDL3 = sdl pkgs;
        SDL_VIDEODRIVER = "offscreen";
        SDL_AUDIODRIVER = "dummy";
        LIBGL_ALWAYS_SOFTWARE = "1";
        __EGL_VENDOR_LIBRARY_FILENAMES = "${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json";
      };
    in
    {
      packages = forAllSystems (pkgs: rec {
        # The library, for sbcl.withPackages in another flake.
        raclette = pkgs.sbcl.buildASDFSystem {
          pname = "raclette";
          version = "0.1.0";
          src = self;
          systems = [ "raclette" ];
          lispLibs = lispLibraries pkgs.sbcl.pkgs;
        };
        examples = pkgs.callPackage ./nix/examples.nix { lisp = devSbcl pkgs; sdl = sdl pkgs; };
        default = examples;
        # The examples as a web page, and the ECL it is made with: see docs/web.md.
        web = webPage pkgs { };
        ecl-wasm = pkgs.callPackage ./nix/ecl-wasm.nix { };
      } // nixpkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
        # The examples as an APK, one that takes Lisp from adb, and the tools and a telephone to try
        # them on: see docs/android.md.
        android = androidApp { title = "raclette"; };
        android-debug = androidApp { title = "raclette"; debuggable = true; };
        # The same with SBCL in the place of ECL.
        android-sbcl = androidApp { title = "raclette"; lisp = "sbcl"; };
        android-sbcl-debug = androidApp { title = "raclette"; lisp = "sbcl"; debuggable = true; };
        android-sdk = androidSdk.emulator;
      });

      # A web page of a program of your own: (raclette.lib.webPage pkgs { name = ...; system = ...; src = ...; })
      # and an APK of one: (raclette.lib.androidApp { name = ...; system = ...; src = ...; main = ...; id = ...; })
      lib = { inherit webPage androidApp; };

      # nix run . -- workbench
      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${self.packages.${pkgs.stdenv.hostPlatform.system}.examples}/bin/raclette-examples";
        };
      });

      devShells = forAllSystems (pkgs:
        let system = pkgs.stdenv.hostPlatform.system; in {
          default = pkgs.mkShell {
            packages = [
              (devSbcl pkgs)
              pkgs.just
              spectacl.packages.${system}.default
              clint.packages.${system}.default
            ];
            shellHook = ''
              export CL_SOURCE_REGISTRY="$PWD//"
              export RACLETTE_SDL3=${sdl pkgs}
              ${pkgs.callPackage ./nix/gl-fallback.nix { }}
            '';
          };
        });

      checks = forAllSystems (pkgs:
        let system = pkgs.stdenv.hostPlatform.system; in {
          library = self.packages.${system}.raclette;

          tests = check pkgs "tests" { } "sbcl --noinform --non-interactive --no-userinit --load test.lisp";

          # docs/reference.md is what the docstrings say.
          reference = check pkgs "reference" { } ''
            cp docs/reference.md before.md
            sbcl --noinform --non-interactive --no-userinit --load scripts/reference.lisp
            diff before.md docs/reference.md || { echo 'Run "just reference".' >&2; exit 1; }
          '';

          lint = pkgs.runCommand "raclette-lint" { nativeBuildInputs = [ clint.packages.${system}.default ]; } ''
            cd ${self} # where .clint.json is
            clint --fail-on error src
            touch $out
          '';
        } // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          # The examples, used a little in a web page in Chromium.
          web = pkgs.runCommand "raclette-web-check" {
            nativeBuildInputs = [ pkgs.nodejs ];
            PLAYWRIGHT_MODULE = "${pkgs.playwright-driver}";
            PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
            LD_LIBRARY_PATH = nixpkgs.lib.makeLibraryPath [ pkgs.libglvnd pkgs.mesa ];
            inherit (headless pkgs) LIBGL_ALWAYS_SOFTWARE __EGL_VENDOR_LIBRARY_FILENAMES;
          } ''
            export HOME=$TMPDIR
            node ${./web/check.mjs} ${self.packages.${system}.web} ${webPage pkgs { single = true; }}
            touch $out
          '';

          # OpenGL draws what the software renderer draws.
          opengl = check pkgs "opengl" (headless pkgs) "sbcl --noinform --non-interactive --no-userinit --load tests/gl.lisp";

          # The saved executable opens a window and closes it again.
          executable = pkgs.runCommand "raclette-executable" (headless pkgs) ''
            export HOME=$TMPDIR
            ${self.packages.${system}.examples}/bin/raclette-examples widgets 2
            touch $out
          '';
        } // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
          # An app that was not asked to be debuggable lets nobody in. Its core is made only if neither Slynk nor
          # the profiler is in it, which a program that has the profiler shows; and it asks for no permission.
          # One that SLY may come into asks for the one that it needs. None of this needs Google's tools.
          android =
            let
              apps = self.packages.${system};
              refused = pkgs.testers.testBuildFailure
                ((androidApp { name = "profiled"; system = "profiled"; src = ./tests/profiled; lisp = "sbcl"; }).core "x86_64");
            in
            pkgs.runCommand "raclette-android-check" { } ''
              test -s ${apps.android-sbcl.core "x86_64"}
              grep -F 'The package SB-SPROF is in this program' ${refused}/testBuildFailure.log
              # "! grep" would not end this, whatever it found.
              if grep uses-permission ${apps.android.manifest} ${apps.android-debug.manifest} ${apps.android-sbcl.manifest}; then
                exit 1
              fi
              grep -q 'android:debuggable="false"' ${apps.android-sbcl.manifest}
              test "$(grep -c uses-permission ${apps.android-sbcl-debug.manifest})" = 1
              grep -q 'uses-permission android:name="android.permission.INTERNET"' ${apps.android-sbcl-debug.manifest}
              touch $out
            '';
        });
    };
}
