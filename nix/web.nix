# A web page with a program that uses raclette, compiled to WebAssembly: a directory
# to put on any web server. See docs/web.md. Without a program it has the examples.
pkgs:
{ name ? "raclette-examples"
  # The ASDF system to compile after raclette, such as "garden" or "garden/page", and the
  # directory with its ASD file. Of what it depends on, the systems in the same file come along.
, system ? null
, src ? null
  # Directories in src that it reads files from, when it is built or in the page.
, files ? [ ]
  # The page itself: see web/index.html.
, page ? ../web/index.html
  # One HTML file that has everything in it, instead of several.
, single ? false
}:
let
  inherit (pkgs) lib stdenv callPackage ecl emscripten nodejs;
  ecl-wasm = callPackage ./ecl-wasm.nix { };
  directory = lib.head (lib.splitString "/" system);
  systems = if system == null then "raclette.asd raclette/examples" else "${directory}/${directory}.asd ${system}";
in
stdenv.mkDerivation {
  pname = "${name}-web";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ ../raclette.asd ../src ../assets ../examples ../ecl ../web ../LICENSE ../NOTICE.md ];
  };

  nativeBuildInputs = [ ecl emscripten nodejs ];

  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    # Emscripten writes to its cache, so it gets a copy.
    export EM_CACHE=$TMPDIR/emcache
    cp -r ${emscripten}/share/emscripten/cache $EM_CACHE
    chmod -R u+w $EM_CACHE
    # As ECL itself is compiled: see ecl-wasm.nix.
    export EMCC_CFLAGS="-sSUPPORT_LONGJMP=wasm"

    ${lib.optionalString (system != null) "cp -r ${src} ${directory}; chmod -R u+w ${directory}"}
    mkdir objects page
    ecl --norc --load ecl/compile.lisp -- web ${ecl-wasm}/target-info.lsp objects raclette.asd raclette ${systems}

    emcc web/raclette.c -I${ecl-wasm} -O2 -c -o objects/raclette.o
    emcc ecl/pixels.c -O2 -c -o objects/pixels.o
    flags=(
      # The garbage collector finds Lisp objects on the stack only if the linker
      # spills pointers there, and that pass needs the names of functions.
      -O0 --profiling-funcs -sBINARYEN_EXTRA_PASSES=--spill-pointers
      # The interpreter of ECL takes 9 kB of this stack for each call, with all its pointers there. More
      # than this, and the browser's own stack runs out first: see "A page has two stacks" in design.md.
      -sSTACK_SIZE=16777216 -sALLOW_MEMORY_GROWTH=1
      -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2
      -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web -lidbfs.js
      -sEXPORTED_RUNTIME_METHODS=HEAPU32,FS,IDBFS,stackSave,stackRestore -sEXPORTED_FUNCTIONS=_main,_malloc,_free
      --embed-file assets@/assets
      ${lib.optionalString single "-sSINGLE_FILE=1"}
      ${lib.concatMapStringsSep " " (f: "--embed-file ${directory}/${f}@/${directory}/${f}") files}
    )
    emcc objects/raclette.o objects/pixels.o objects/libraclette-lisp.a ${ecl-wasm}/libecl.a ${ecl-wasm}/libeclgc.a \
      ${ecl-wasm}/libeclgmp.a -lm "''${flags[@]}" -o page/raclette-web.js
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    cp -r page $out
    cp web/raclette.js LICENSE NOTICE.md assets/OFL.txt $out/
    ${if single then ''
      node web/single.mjs ${page} $out > index.html
      rm $out/*.js
      mv index.html $out/
    '' else "cp ${page} $out/index.html"}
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
