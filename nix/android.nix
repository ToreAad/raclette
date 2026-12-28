# An APK of a program that uses raclette, for Android 7 and later: see docs/android.md.
# Without a program it has the examples. It is put together with Google's tools alone,
# without Gradle, which would fetch things while it builds.
{ pkgs, sdk }:
{ name ? "raclette-examples"
  # The ASDF system to compile after raclette, such as "garden" or "garden/telephone", and the
  # directory with its ASD file. Of what it depends on, the systems in the same file come along.
, system ? null
, src ? null
  # Directories in src that it reads files from, when it is built or on the telephone.
, files ? [ ]
  # The function to begin with, which calls RUN.
, main ? "raclette-examples.gallery:main"
  # What Android calls the program, for ever; and the name people see.
, id ? "org.raclette.examples"
, title ? name
  # Android installs over a version only one whose versionCode is not lower.
, version ? "1.0"
, versionCode ? 1
  # res/ with drawable/icon.xml or icon.png, and values/styles.xml.
, resources ? ../android/res
  # Such as "android.permission.INTERNET".
, permissions ? [ ]
  # Telephones have arm64-v8a; the emulator on a PC has x86_64.
, abis ? [ "arm64-v8a" "x86_64" ]
  # Lets "just android-evaluate" run Lisp in it. Not for others to have.
, debuggable ? false
  # Signed with a key that everybody has, to try it. False leaves that to you.
, signed ? true
}:
let
  inherit (pkgs) lib stdenv callPackage ecl jdk17_headless zip;
  api = 24;
  target = 36;
  root = "${sdk}/libexec/android-sdk";
  tools = "${root}/build-tools/36.0.0";
  jar = "${root}/platforms/android-${toString target}/android.jar";
  ndkRoot = "${root}/ndk/28.2.13676358";
  ndk = "${ndkRoot}/toolchains/llvm/prebuilt/linux-x86_64";
  directory = lib.head (lib.splitString "/" system);
  systems = if system == null then "raclette.asd raclette/examples" else "${directory}/${directory}.asd ${system}";

  source = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ ../raclette.asd ../src ../assets ../examples ../ecl ../android ../LICENSE ../NOTICE.md ];
  };
  withProgram = lib.optionalString (system != null) "cp -r ${src} ${directory}; chmod -R u+w ${directory}";

  sdl = abi: callPackage ./sdl-android.nix { inherit ndkRoot abi api; };

  # libmain.so, all the Lisp of the program, for one kind of processor.
  library = abi:
    let
      ecl-android = callPackage ./ecl-android.nix { inherit ndk abi api; };
      sdl3 = sdl abi;
      triple = { "arm64-v8a" = "aarch64-linux-android"; "x86_64" = "x86_64-linux-android"; }.${abi};
    in
    stdenv.mkDerivation {
      name = "${name}-${abi}";
      src = source;
      nativeBuildInputs = [ ecl ];
      hardeningDisable = [ "all" ];
      buildPhase = ''
        runHook preBuild
        export HOME=$TMPDIR
        ${withProgram}
        mkdir objects
        # gl.lisp and sdl.lisp include the headers of both.
        export C_INCLUDE_PATH=$PWD:${sdl3}/include
        ecl --norc --load ecl/compile.lisp -- android ${ecl-android}/lib/ecl-${ecl.version}/target-info.lsp objects raclette.asd raclette ${systems}

        cc="${ndk}/bin/clang --target=${triple}${toString api} -O2 -fPIC -I. -I${sdl3}/include -I${ecl-android}/include"
        $cc -c android/raclette.c -o objects/raclette.o
        $cc -c ecl/pixels.c -o objects/pixels.o
        $cc -shared -Wl,-soname,libmain.so -Wl,--no-undefined -Wl,--gc-sections -s -o libmain.so \
          objects/raclette.o objects/pixels.o objects/libraclette-lisp.a \
          -L${ecl-android}/lib -lecl -leclgc -leclatomic -leclgmp -L${sdl3}/lib -lSDL3 -lGLESv3 -llog -landroid -ldl -lm
        runHook postBuild
      '';
      installPhase = "install -D libmain.so $out/libmain.so";
      dontStrip = true;
      dontPatchELF = true;
      dontFixup = true;
    };
in
stdenv.mkDerivation {
  pname = "${name}-android";
  inherit version;
  src = source;
  nativeBuildInputs = [ jdk17_headless zip ];

  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    ${withProgram}

    substitute android/AndroidManifest.xml AndroidManifest.xml \
      --subst-var-by id ${lib.escapeShellArg id} --subst-var-by main ${lib.escapeShellArg main} \
      --subst-var-by title ${lib.escapeShellArg (lib.escapeXML title)} \
      --subst-var-by version ${lib.escapeShellArg version} --subst-var-by versionCode ${toString versionCode} \
      --subst-var-by minimum ${toString api} --subst-var-by target ${toString target} \
      --subst-var-by debuggable ${lib.boolToString debuggable} \
      --subst-var-by permissions ${lib.escapeShellArg (lib.concatMapStrings (p: ''<uses-permission android:name="${p}" />'') permissions)}

    mkdir -p apk/lib apk/assets/program classes
    ${tools}/aapt2 compile --dir ${resources} -o resources.zip
    ${tools}/aapt2 link -I ${jar} --manifest AndroidManifest.xml -o linked.apk resources.zip
    (cd apk && ${jdk17_headless}/bin/jar xf ../linked.apk)

    # SDL's Java, whose thread for main has too small a stack for Lisp, and raclette's.
    cp -r ${sdl (lib.head abis)}/java java
    chmod -R u+w java
    substituteInPlace java/org/libsdl/app/SDLActivity.java \
      --replace-fail 'new Thread(new SDLMain(), "SDLThread")' 'new Thread(null, new SDLMain(), "SDLThread", 16 << 20)'
    cp -r android/java/org/raclette java/org/
    javac -encoding UTF-8 -nowarn -source 11 -target 11 -classpath ${jar} -d classes $(find java -name '*.java')
    ${tools}/d8 --release --min-api ${toString api} --lib ${jar} --output apk $(find classes -name '*.class')

    ${lib.concatMapStrings (abi: ''
      install -D ${library abi}/libmain.so apk/lib/${abi}/libmain.so
      install -D ${sdl abi}/lib/libSDL3.so apk/lib/${abi}/libSDL3.so
      ${ndk}/bin/llvm-strip apk/lib/${abi}/libSDL3.so
    '') abis}

    cp -r assets apk/assets/program/assets
    cp LICENSE NOTICE.md apk/assets/program/
    cp ${sdl (lib.head abis)}/LICENSE.txt apk/assets/program/SDL-LICENSE.txt
    ${lib.concatMapStrings (f: ''
      mkdir -p "$(dirname apk/assets/program/${directory}/${f})"
      cp -r ${directory}/${f} apk/assets/program/${directory}/${f}
    '') files}

    # The same time for all files, and Android maps libraries from the APK, so they are not compressed.
    find apk -exec touch -h -d @315619200 {} +
    (cd apk && find . -type f | LC_ALL=C sort | sed 's|^\./||' | zip -X -q -n .so:.arsc -@ ../unaligned.apk)
    ${tools}/zipalign -P 16 4 unaligned.apk ${name}.apk
    ${lib.optionalString signed ''
      ${tools}/apksigner sign --ks android/debug.keystore --ks-pass pass:android --v4-signing-enabled false ${name}.apk
      ${tools}/apksigner verify ${name}.apk
    ''}
    runHook postBuild
  '';

  installPhase = "install -D ${name}.apk $out/${name}.apk";
  dontFixup = true;

  passthru = { inherit id; };
  meta = {
    description = "${title} for Android";
    # raclette is MIT and SDL zlib; ECL and GMP are linked in.
    license = with lib.licenses; [ mit zlib lgpl21Plus lgpl3Plus ];
    platforms = [ "x86_64-linux" ];
  };
}
