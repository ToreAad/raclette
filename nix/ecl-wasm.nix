# ECL, a Common Lisp that becomes C, compiled to WebAssembly with Emscripten, for
# programs in a web page: see docs/web.md. Taken from clonsol, by the same author.
# It is built from the source of nixpkgs' ECL, which is also the ECL that compiles
# Lisp for it, as ECL's INSTALL describes for wasm32-unknown-emscripten. The result
# is the static libraries and headers a program is linked with, and target-info.lsp,
# from which the ECL of this machine knows what it compiles for. In the page itself
# ECL has only its bytecode compiler (--with-cmp=no).
{ lib, stdenv, ecl, emscripten, gnum4, python3, which }:

stdenv.mkDerivation {
  pname = "ecl-wasm";
  inherit (ecl) version src;

  nativeBuildInputs = [ emscripten ecl gnum4 python3 which ];

  # The garbage collector asks for the exceptions that go through JavaScript, which
  # do not go with those of WebAssembly (EMCC_CFLAGS below).
  postPatch = ''
    grep -rl -e -fexceptions src/bdwgc | xargs sed -i 's/-fexceptions/-fwasm-exceptions/g'
  '';

  # Emscripten writes its system libraries to a cache; start from the one
  # nixpkgs ships, in a writable copy.
  configurePhase = ''
    runHook preConfigure
    export HOME=$TMPDIR
    export EM_CACHE=$TMPDIR/emcache
    cp -r ${emscripten}/share/emscripten/cache $EM_CACHE
    chmod -R u+w $EM_CACHE
    export ECL_TO_RUN=${ecl}/bin/ecl
    # GMP's configure needs a compiler for the build machine.
    export CC_FOR_BUILD=${stdenv.cc}/bin/cc HOST_CC=${stdenv.cc}/bin/cc
    # The garbage collector finds Lisp objects on the stack only if the
    # linker spills pointers there; that pass needs the functions' names.
    export LDFLAGS="--profiling-funcs"
    # Lisp's non-local exits are C's setjmp and longjmp. Without this each call that
    # may meet one goes out to JavaScript and in again, which was 40 % of a busy page.
    export EMCC_CFLAGS="-sSUPPORT_LONGJMP=wasm"
    emconfigure ./configure \
      --host=wasm32-unknown-emscripten --build=${stdenv.buildPlatform.config} \
      --with-cross-config=$PWD/src/util/wasm32-unknown-emscripten.cross_config \
      --prefix=$out --disable-shared --with-tcp=no --with-cmp=no
    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild
    emmake make -j$NIX_BUILD_CORES
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    # For Emscripten ECL installs flat: the libraries (libecl.a and the
    # garbage collector's and GMP's), the headers in ecl/, and
    # target-info.lsp, which the host ECL compiles for this target with.
    emmake make install
    runHook postInstall
  '';

  dontStrip = true;
  dontPatchELF = true;
  dontFixup = true;

  meta = {
    description = "Embeddable Common Lisp compiled to WebAssembly";
    license = lib.licenses.lgpl21Plus;
    platforms = lib.platforms.linux;
  };
}
