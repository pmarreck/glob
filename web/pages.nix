{ pkgs, zig, wasm, guide, source }:
let
  ghostty = pkgs.fetchurl {
    url = "https://registry.npmjs.org/ghostty-web/-/ghostty-web-0.4.0.tgz";
    hash = "sha256-kL9HO2x/Q6teUu6Y2CleBPscawe5KOl5VInfHoy4gC4=";
  };
in pkgs.runCommand "glob-pages" {
  nativeBuildInputs = [ pkgs.wabt pkgs.nodejs pkgs.pandoc pkgs.gnutar pkgs.gzip pkgs.xz ];
  strictDeps = true;
} ''
  export HOME=$TMPDIR
  tar xzf ${ghostty} package/LICENSE package/dist/ghostty-web.umd.cjs
  tar xJOf '${zig.src}' --wildcards --no-wildcards-match-slash '*/LICENSE' > zig.txt
  cat ${zig}/lib/libc/wasi/LICENSE* ${zig}/lib/libc/musl/COPYRIGHT >> zig.txt
  # WASI libc brings in host hooks via its startup and panic paths. Drop
  # the command entry point and replace those imports in index order with
  # same-signature traps. No syscall can silently succeed in the browser.
  set -o pipefail
  wasm2wat ${wasm}/bin/glob.wasm |
    sed -E '/^  \(export "_start" /d; s/^  \(import "wasi_snapshot_preview1" "[^"]+" (\(func .*\))\)\)$/  \1 unreachable)/' |
    wat2wasm - -o "$TMPDIR/engine.wasm"
  mkdir "$out"
  cd ${source}
  node web/generate.mjs "$out" ${wasm} "$TMPDIR" ${guide}
''
