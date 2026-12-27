# The examples as one executable. It doubles as a pattern for packaging a
# program made with raclette: see docs/shipping.md.
{ lib, stdenv, callPackage, makeWrapper, lisp, sdl }:
let
  glFallback = callPackage ./gl-fallback.nix { };
in
stdenv.mkDerivation {
  pname = "raclette-examples";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ 
      ../raclette.asd ../build.lisp ../src ../assets ../examples ../LICENSE ../NOTICE.md
    ];
  };

  nativeBuildInputs = [ lisp makeWrapper ];
  dontStrip = true; # stripping breaks the Lisp image in the executable

  # It is built where its source is installed, so that the workbench, and M-. in
  # an Emacs that connects to it, find the source.
  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    mkdir -p $out/share/raclette
    cp -r . $out/share/raclette
    cd $out/share/raclette
    CL_SOURCE_REGISTRY="$PWD//" sbcl --non-interactive --no-userinit --load build.lisp
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 raclette-examples $out/libexec/raclette-examples
    rm raclette-examples
    makeWrapper $out/libexec/raclette-examples $out/bin/raclette-examples \
      --set-default RACLETTE_SDL3 ${sdl} \
      ${lib.optionalString (glFallback != "") "--run ${lib.escapeShellArg glFallback}"}
    runHook postInstall
  '';

  meta = {
    description = "Example programs of raclette";
    mainProgram = "raclette-examples";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
  };
}
