# Google's tools for Android, at fixed versions. Whoever builds with them accepts Google's license:
# https://developer.android.com/studio/terms. Only what is for Android asks for this.
{ nixpkgs, system }:
let
  pkgs = import nixpkgs { inherit system; config = { allowUnfree = true; android_sdk.accept_license = true; }; };
  compose = extra: (pkgs.androidenv.composeAndroidPackages ({
    platformVersions = [ "36" ];
    buildToolsVersions = [ "36.0.0" ];
    includeNDK = true;
    ndkVersions = [ "28.2.13676358" ];
    abiVersions = [ "x86_64" ];
  } // extra)).androidsdk;
in
{
  # What a program is built with, and the same with a telephone to try it on.
  build = compose { };
  emulator = compose {
    includeEmulator = true;
    includeSystemImages = true;
    systemImageTypes = [ "google_apis" ];
  };
}
