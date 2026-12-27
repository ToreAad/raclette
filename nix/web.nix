# A web page with a program that uses raclette, compiled to WebAssembly: a directory
# to put on any web server. See docs/web.md. Without a program it has the examples.
pkgs:
{ name ? "raclette-examples"
  # The ASDF system to compile after raclette, and the directory with its ASD file.
, system ? null
, src ? null
  # Directories in src that it reads files from, when it is built or in the page.
, files ? [ ]
  # The page itself: see web/index.html.
, page ? ../web/index.html
}:
let
  inherit (pkgs) lib stdenv callPackage ecl emscripten;
  ecl-wasm = callPackage ./ecl-wasm.nix { };
  systems = if system == null then "raclette.asd raclette/examples" else "${system}/${system}.asd ${system}";
in
stdenv.mkDerivation {
  pname = "${name}-web";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ ../raclette.asd ../src ../assets ../examples ../web ../LICENSE ../NOTICE.md ];
  };

  nativeBuildInputs = [ ecl emscripten ];

  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    # Emscripten writes to its cache, so it gets a copy.
    export EM_CACHE=$TMPDIR/emcache
    cp -r ${emscripten}/share/emscripten/cache $EM_CACHE
    chmod -R u+w $EM_CACHE

    ${lib.optionalString (system != null) "cp -r ${src} ${system}; chmod -R u+w ${system}"}
    mkdir objects page
    ecl --norc --load web/compile.lisp -- ${ecl-wasm}/target-info.lsp objects raclette.asd raclette ${systems}

    emcc web/raclette.c -I${ecl-wasm} -O2 -c -o objects/raclette.o
    flags=(
      # The garbage collector finds Lisp objects on the stack only if the linker
      # spills pointers there, and that pass needs the names of functions.
      -O0 --profiling-funcs -sBINARYEN_EXTRA_PASSES=--spill-pointers
      -sSTACK_SIZE=4194304 -sALLOW_MEMORY_GROWTH=1
      -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2
      -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web -lidbfs.js
      -sEXPORTED_RUNTIME_METHODS=HEAPU32,FS,IDBFS -sEXPORTED_FUNCTIONS=_main,_malloc,_free
      --embed-file assets@/assets
      ${lib.concatMapStringsSep " " (f: "--embed-file ${system}/${f}@/${system}/${f}") files}
    )
    emcc objects/raclette.o objects/libraclette-web.a ${ecl-wasm}/libecl.a ${ecl-wasm}/libeclgc.a \
      ${ecl-wasm}/libeclgmp.a -lm "''${flags[@]}" -o page/raclette-web.js
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    cp -r page $out
    cp web/raclette.js LICENSE NOTICE.md assets/OFL.txt $out/
    cp ${page} $out/index.html
    runHook postInstall
  '';

  dontStrip = true;
  dontFixup = true;

  meta = {
    description = "${name} as a web page";
    # raclette is MIT; ECL and GMP are linked in.
    license = with lib.licenses; [ mit lgpl21Plus lgpl3Plus ];
  };
}
