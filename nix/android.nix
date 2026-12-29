# An APK of a program that uses raclette, for Android 7 and later: see docs/android.md.
# Without a program it has the examples. It is put together with Google's tools alone,
# without Gradle, which would fetch things while it builds.
{ pkgs, sdk }:
{ name ? "raclette-examples"
  # The ASDF system to compile after raclette, such as "garden" or "garden/telephone", and the
  # directory with its ASD file. Of what it depends on, the systems in the same file come along.
, system ? null
, src ? null
  # "ecl" or "sbcl": docs/android.md compares them.
, lisp ? "ecl"
  # With SBCL, more libraries of nixpkgs' sbclPackages, such as ps: [ ps.alexandria ].
, libraries ? (ps: [ ])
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
  # Lets "just android-evaluate" run Lisp in it, and with SBCL lets SLY and a profiler in over the cable:
  # see docs/android.md. Not for others to have, so its file is called NAME-debug.apk.
, debuggable ? false
  # Signed with a key that everybody has, to try it. False leaves that to you.
, signed ? true
}:
assert pkgs.lib.assertOneOf "lisp" lisp [ "ecl" "sbcl" ];
assert pkgs.lib.assertMsg (lisp == "sbcl" || libraries pkgs.sbclPackages == [ ]) "libraries are only for lisp = \"sbcl\"";
assert pkgs.lib.assertMsg (signed || !debuggable)
  "debuggable = true makes a program that runs whatever Lisp it is sent, and signed = false one to sign and give to others: not both";
let
  inherit (pkgs) lib stdenv callPackage ecl jdk17_headless zip;
  api = 24;
  target = 36;
  root = "${sdk}/libexec/android-sdk";
  tools = "${root}/build-tools/36.0.0";
  jar = "${root}/platforms/android-${toString target}/android.jar";
  ndkRoot = "${root}/ndk/28.2.13676358";
  ndk = "${ndkRoot}/toolchains/llvm/prebuilt/linux-x86_64";
  # Slynk for SLY, and the profiler of SBCL: only in a core that was asked to be debuggable.
  served = debuggable && lisp == "sbcl";
  allowed = lib.unique (permissions ++ lib.optional served "android.permission.INTERNET");
  apk = "${name}${lib.optionalString debuggable "-debug"}.apk";
  directory = lib.head (lib.splitString "/" system);
  systems = if system == null then "raclette.asd raclette/examples" else "${directory}/${directory}.asd ${system}";

  source = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ ../raclette.asd ../src ../assets ../examples ../ecl ../android ../LICENSE ../NOTICE.md ];
  };
  withProgram = lib.optionalString (system != null) "cp -r ${src} ${directory}; chmod -R u+w ${directory}";

  sdl = abi: callPackage ./sdl-android.nix { inherit ndkRoot abi api; };

  clang = abi:
    let triple = { "arm64-v8a" = "aarch64-linux-android"; "x86_64" = "x86_64-linux-android"; }.${abi};
    in "${ndk}/bin/clang --target=${triple}${toString api} -O2 -fPIC -I. -I${sdl abi}/include";

  # libmain.so, for one kind of processor. With ECL, all the Lisp of the program is in it.
  library = { ecl = eclLibrary; sbcl = sbclLibrary; }.${lisp};

  eclLibrary = abi:
    let
      ecl-android = callPackage ./ecl-android.nix { inherit ndk abi api; };
      sdl3 = sdl abi;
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

        cc="${clang abi} -I${ecl-android}/include"
        $cc -c android/raclette.c -o objects/raclette.o
        $cc -c ecl/pixels.c -o objects/pixels.o
        $cc -shared -Wl,-soname,libmain.so -Wl,--no-undefined -Wl,--gc-sections -s -o libmain.so \
          objects/raclette.o objects/pixels.o objects/libraclette-lisp.a \
          -L${ecl-android}/lib -lecl -leclgc -leclatomic -leclgmp -L${sdl3}/lib -lSDL3 -lGLESv3 -lEGL -llog -landroid -ldl -lm
        runHook postBuild
      '';
      installPhase = "install -D libmain.so $out/libmain.so";
      dontStrip = true;
      dontPatchELF = true;
      dontFixup = true;
    };

  # SBCL for Linux on the processor of the telephone, and how to run it here.
  sbclFor = abi: (import pkgs.path { system = { "arm64-v8a" = "aarch64-linux"; "x86_64" = "x86_64-linux"; }.${abi}; }).sbcl;
  runSbcl = abi: "${lib.optionalString (abi != "x86_64") "${pkgs.qemu-user}/bin/qemu-aarch64 "}${sbclFor abi}/bin/sbcl";
  sbcl-android = abi: callPackage ./sbcl-android.nix { inherit ndk abi api; sbcl = sbclFor abi; };

  # With SBCL, only what is written in C is in libmain.so, and SBCL loads the rest from a core.
  sbclLibrary = abi: pkgs.runCommand "${name}-${abi}" { } ''
    cp -r ${source}/{android,ecl} .
    ${clang abi} -DRACLETTE_SBCL -shared -Wl,-soname,libmain.so -Wl,--no-undefined -Wl,--no-as-needed -s -o libmain.so \
      android/raclette.c ecl/pixels.c -Wl,--whole-archive ${sbcl-android abi}/lib/libsbcl.a -Wl,--no-whole-archive \
      -L${sdl abi}/lib -lSDL3 -lGLESv3 -lEGL -llog -landroid -ldl -lm
    install -D libmain.so $out/libmain.so
  '';

  # Their source, since what nixpkgs has compiled is for another processor.
  lispLibraries = map (p: p.key) (builtins.genericClosure {
    startSet = map (p: { key = p.src.outPath; inherit p; })
      ((ps: [ ps.cffi ps.trivial-garbage ps.bordeaux-threads ] ++ lib.optional served ps.slynk) pkgs.sbclPackages
       ++ libraries pkgs.sbclPackages);
    operator = { p, ... }: map (p: { key = p.src.outPath; inherit p; }) p.lispLibs;
  });
  core = abi: pkgs.runCommand "${name}-${abi}.core" { } ''
    export HOME=$TMPDIR
    cp -r ${source} source
    chmod -R u+w source
    cd source
    ${withProgram}
    export CL_SOURCE_REGISTRY="$PWD//:${lib.concatMapStringsSep ":" (l: "${l}//") lispLibraries}"
    for core in - $out; do
      ${runSbcl abi} --script android/image.lisp -- $core ${if served then "debuggable" else "closed"} \
        raclette.asd raclette ${systems}
    done
  '';

  manifest = pkgs.runCommand "${name}-AndroidManifest.xml" { } ''
    substitute ${../android/AndroidManifest.xml} $out \
      --subst-var-by id ${lib.escapeShellArg id} --subst-var-by main ${lib.escapeShellArg main} \
      --subst-var-by title ${lib.escapeShellArg (lib.escapeXML title)} \
      --subst-var-by version ${lib.escapeShellArg version} --subst-var-by versionCode ${toString versionCode} \
      --subst-var-by minimum ${toString api} --subst-var-by target ${toString target} \
      --subst-var-by debuggable ${lib.boolToString debuggable} \
      --subst-var-by permissions ${lib.escapeShellArg (lib.concatMapStrings (p: ''<uses-permission android:name="${p}" />'') allowed)}
  '';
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

    mkdir -p apk/lib apk/assets/program classes
    ${tools}/aapt2 compile --dir ${resources} -o resources.zip
    ${tools}/aapt2 link -I ${jar} --manifest ${manifest} -o linked.apk resources.zip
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
      ${lib.optionalString (lisp == "sbcl") "install -D ${core abi} apk/assets/sbcl/${abi}.core"}
    '') abis}

    cp -r assets apk/assets/program/assets
    cp LICENSE NOTICE.md apk/assets/program/
    cp ${sdl (lib.head abis)}/LICENSE.txt apk/assets/program/SDL-LICENSE.txt
    ${lib.optionalString (lisp == "sbcl") ''
      cp ${sbcl-android (lib.head abis)}/COPYING apk/assets/program/SBCL-COPYING.txt
      cp ${sbcl-android (lib.head abis)}/TLSF-LICENSE apk/assets/program/TLSF-LICENSE.txt
      cp ${sbcl-android (lib.head abis)}/ZSTD-LICENSE apk/assets/program/ZSTD-LICENSE.txt
      # Those of the libraries, each in a directory of its own. A few only say theirs in the source.
      n=0; for library in ${toString lispLibraries}; do
        n=$((n + 1))
        for file in $(find $library -maxdepth 1 -type f \( -iname 'LICEN[CS]E*' -o -iname 'COPY*' \)); do
          install -D -m 644 $file apk/assets/program/licenses/$n/$(basename $file)
        done
      done
    ''}
    ${lib.concatMapStrings (f: ''
      mkdir -p "$(dirname apk/assets/program/${directory}/${f})"
      cp -r ${directory}/${f} apk/assets/program/${directory}/${f}
    '') files}

    # The same time for all files. Android maps libraries from the APK, and SBCL reads its core there, so
    # they are not compressed.
    find apk -exec touch -h -d @315619200 {} +
    (cd apk && find . -type f | LC_ALL=C sort | sed 's|^\./||' | zip -X -q -n .so:.arsc:.core -@ ../unaligned.apk)
    ${tools}/zipalign -P 16 4 unaligned.apk ${apk}
    ${lib.optionalString signed ''
      ${tools}/apksigner sign --ks android/debug.keystore --ks-pass pass:android --v4-signing-enabled false ${apk}
      ${tools}/apksigner verify ${apk}
    ''}
    runHook postBuild
  '';

  installPhase = "install -D ${apk} $out/${apk}";
  dontFixup = true;

  # The manifest, and with SBCL the core for a processor, are what a check can read without Google's tools.
  passthru = { inherit id apk manifest; } // lib.optionalAttrs (lisp == "sbcl") { inherit core; };
  meta = {
    description = "${title} for Android";
    # raclette is MIT and SDL zlib. ECL and GMP, or SBCL, TLSF and Zstandard, are linked in.
    license = with lib.licenses; [ mit zlib ] ++ (if lisp == "ecl" then [ lgpl21Plus lgpl3Plus ] else [ publicDomain bsd3 ]);
    platforms = [ "x86_64-linux" ];
  };
}
