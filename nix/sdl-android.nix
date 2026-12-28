# SDL3 compiled for Android with Google's NDK, from the source of nixpkgs' SDL3: the
# library, its headers, and in java/ the half of it that is written in Java.
{ lib, stdenv, sdl3, cmake, ninja, ndkRoot, abi, api }:

stdenv.mkDerivation {
  pname = "sdl3-android-${abi}";
  inherit (sdl3) version src;

  nativeBuildInputs = [ cmake ninja ];
  hardeningDisable = [ "all" ];
  cmakeFlags = [
    "-DCMAKE_TOOLCHAIN_FILE=${ndkRoot}/build/cmake/android.toolchain.cmake"
    "-DANDROID_ABI=${abi}"
    "-DANDROID_PLATFORM=android-${toString api}"
    "-DSDL_SHARED=ON"
    "-DSDL_STATIC=OFF"
    "-DSDL_TEST_LIBRARY=OFF"
    "-DSDL_ANDROID_JAR=OFF"
  ];
  dontUseCmakeBuildDir = false;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib $out/java
    cp -L libSDL3.so $out/lib/
    cp -r ../include $out/include
    cp -r ../android-project/app/src/main/java/org $out/java/
    cp ../LICENSE.txt $out/
    runHook postInstall
  '';

  dontStrip = true;
  dontPatchELF = true;
  dontFixup = true;

  meta = { description = "SDL3 compiled for Android"; license = lib.licenses.zlib; platforms = [ "x86_64-linux" ]; };
}
