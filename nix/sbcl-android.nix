# SBCL for Android: the C half of it, compiled with Google's NDK. The Lisp half is the SBCL
# that nixpkgs has for Linux on the same processor, as it is: Lisp code knows the processor
# and the kernel, which are the same there, and not the C library, which it reaches by name.
# So nothing has to be compiled on a telephone. See "On Android" in design.md.
{ lib, stdenv, zstd, sbcl, ndk, abi, api }: # sbcl is that for Linux on the processor of abi

let
  processor = { "arm64-v8a" = "arm64"; "x86_64" = "x86-64"; }.${abi};
  triple = { "arm64-v8a" = "aarch64-linux-android"; "x86_64" = "x86_64-linux-android"; }.${abi};
in
stdenv.mkDerivation {
  pname = "sbcl-android-${abi}";
  inherit (sbcl) version src;
  hardeningDisable = [ "all" ];

  postPatch = ''
    # What the compiler of Lisp wrote down for C, from the build of that SBCL.
    rm -rf src/runtime/genesis
    cp -r ${sbcl}/lib/sbcl/src/runtime/genesis src/runtime/
    chmod -R u+w src/runtime/genesis
    # Android has these later than ${toString api}, or not at all. Only C asks for them.
    sed -i '/LISP_FEATURE_GCC_TLS/d; /LISP_FEATURE_OS_PROVIDES_CLOSE_RANGE/d; /LISP_FEATURE_OS_PROVIDES_POSIX_SPAWN/d' \
      src/runtime/genesis/sbcl.h
    # A core belongs to one runtime, and knows it by this name.
    mkdir -p output
    name=$(head -c 400 ${sbcl}/lib/sbcl/sbcl.core | strings | grep -m1 '^hostname-id')
    echo "\"$name\"" > output/build-id.inc

    substituteInPlace src/runtime/x86-64-android-os.h \
      --replace-fail 'unsigned long os_context_fp_control' 'unsigned int os_context_fp_control'
    ${lib.optionalString (abi == "x86_64") ''
      # Lisp reads what stat found as the C library of Linux lays it out, where the number of links has 64 bits
      # on this processor. Android's has 32, and with them the length of every file was that of a block.
      substituteInPlace src/runtime/wrap.h \
        --replace-fail 'typedef nlink_t wst_nlink_t;' 'typedef unsigned long wst_nlink_t;'
    ''}
    # The core is a part of the APK, and android/raclette.c says where it begins.
    substituteInPlace src/runtime/runtime.c \
      --replace-fail 'os_vm_offset_t embedded_core_offset = 0;' \
        'extern long raclette_core_offset; os_vm_offset_t embedded_core_offset = raclette_core_offset;'
    # It would map some of the core, which can be done only where a page begins. Read it instead. And
    # Android looks for a function, such as sin, only in the libraries of the library that asks: say which.
    substituteInPlace src/runtime/os-common.c \
      --replace-fail 'static int buggy_map_private;' 'static int buggy_map_private = 1;' \
      --replace-fail 'dlsym(RTLD_DEFAULT, name)' 'dlsym(dlopen("libmain.so", RTLD_NOW), name)'
  '';

  buildPhase = ''
    runHook preBuild
    cp -r ${zstd.src}/lib zstd
    chmod -R u+w zstd
    cc="${ndk}/bin/clang --target=${triple}${toString api} -fPIC -w"
    mkdir objects
    cd src/runtime
    ln -s ${processor}-arch.h target-arch.h
    ln -s ${processor}-lispregs.h target-lispregs.h
    ln -s ${processor}-android-os.h target-arch-os.h
    ln -s android-os.h target-os.h
    # The files that GNUmakefile and Config.${processor}-linux name, without main.c.
    common=$(sed -n '/^COMMON_SRC =/,/[^\\]$/p' GNUmakefile | sed 's/COMMON_SRC =//; s/\\$//')
    for file in $common run-program.c sprof.c ${processor}-arch.c ${processor}-assem.S ${processor}-linux-os.c \
                linux-os.c linux-mman.c android-os.c ${processor}-android-os.c \
                fullcgc.c pmrgc.c traceroot.c mark-region.c incremental-compact.c gc-thread-pool.c \
                ../../tlsf-bsd/tlsf/tlsf.c; do
      [ $file = main.c ] || $cc -O3 -fno-omit-frame-pointer -DLISP_FEATURE_ANDROID -DLIBSBCL -I. -I../../zstd \
        -c $file -o ../../objects/$(basename $file).o
    done
    cd ../..
    # Cores are compressed with it, and so is what SBCL remembers for its debugger.
    for file in zstd/{common,compress,decompress}/*.c; do
      $cc -O2 -DZSTD_DISABLE_ASM -fvisibility=hidden -c $file -o objects/zstd-$(basename $file).o
    done
    ${ndk}/bin/llvm-ar rcs libsbcl.a objects/*.o
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -D -m 644 libsbcl.a $out/lib/libsbcl.a
    install -m 644 COPYING $out/COPYING
    install -m 644 tlsf-bsd/LICENSE $out/TLSF-LICENSE
    install -m 644 ${zstd.src}/LICENSE $out/ZSTD-LICENSE
    runHook postInstall
  '';
  dontConfigure = true;
  dontFixup = true;

  meta = { description = "The runtime of SBCL compiled for Android"; license = with lib.licenses; [ publicDomain bsd3 ]; platforms = [ "x86_64-linux" ]; };
}
