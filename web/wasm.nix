{ pkgs, zig, zigDeps, zigSource }:
pkgs.stdenvNoCC.mkDerivation {
  name = "glob-demo-wasm";
  src = zigSource;
  strictDeps = true;
  nativeBuildInputs = [ zig ];
  dontConfigure = true;
  buildPhase = ''
    runHook preBuild
    export ZIG_GLOBAL_CACHE_DIR=$TMPDIR/zig-cache
    mkdir -p "$ZIG_GLOBAL_CACHE_DIR"
    cp -R ${zigDeps}/p "$ZIG_GLOBAL_CACHE_DIR/"
    chmod -R u+w "$ZIG_GLOBAL_CACHE_DIR"
    jobs=()
    if [ "''${NIX_BUILD_CORES:-0}" -gt 0 ]; then jobs=(-j"$NIX_BUILD_CORES"); fi
    zig build "''${jobs[@]}" -Dtarget=wasm32-wasi -Doptimize=ReleaseSafe --prefix "$out"
    runHook postBuild
  '';
  installPhase = "true";
  dontFixup = true;
}
