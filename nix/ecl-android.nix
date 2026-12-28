# ECL, a Common Lisp that becomes C, compiled for Android with Google's NDK: see
# docs/android.md. As ecl-wasm.nix does, it takes the source of nixpkgs' ECL, which
# is also the ECL that compiles Lisp for it. The result is static libraries, headers
# and target-info.lsp, from which the ECL of this machine knows what it compiles for.
{ lib, stdenv, ecl, gnum4, which, ndk, abi, api }:

let
  machine = { "arm64-v8a" = "aarch64"; "x86_64" = "x86_64"; }.${abi};
  target = "${machine}-linux-android";
in
stdenv.mkDerivation {
  pname = "ecl-android-${abi}";
  inherit (ecl) version src;

  nativeBuildInputs = [ ecl gnum4 which ];

  # The compiler of nixpkgs hardens code in ways that are for this machine.
  hardeningDisable = [ "all" ];

  configurePhase = ''
    runHook preConfigure
    export HOME=$TMPDIR
    export ECL_TO_RUN=${ecl}/bin/ecl
    # GMP's configure needs a compiler for the build machine.
    export CC_FOR_BUILD=${stdenv.cc}/bin/cc HOST_CC=${stdenv.cc}/bin/cc
    export CC="${ndk}/bin/clang --target=${target}${toString api}"
    export CXX="${ndk}/bin/clang++ --target=${target}${toString api}"
    export LD=${ndk}/bin/ld.lld AR=${ndk}/bin/llvm-ar RANLIB=${ndk}/bin/llvm-ranlib STRIP=${ndk}/bin/llvm-strip NM=${ndk}/bin/llvm-nm
    export CFLAGS="-O2 -fPIC"
    # The answers for arm64 are right for x86_64 too: both have the same sizes of numbers.
    ./configure --host=${target} --build=${stdenv.buildPlatform.config} \
      --with-cross-config=$PWD/src/util/android-arm64.cross_config \
      --prefix=$out --disable-shared --disable-c99complex --enable-threads \
      --enable-boehm=included --enable-gmp=included --with-dffi=no --with-tcp=no --with-cmp=no
    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild
    make -j$NIX_BUILD_CORES
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    make install
    runHook postInstall
  '';

  dontStrip = true;
  dontPatchELF = true;
  dontFixup = true;

  meta = {
    description = "Embeddable Common Lisp compiled for Android";
    license = lib.licenses.lgpl21Plus;
    platforms = [ "x86_64-linux" ];
  };
}
