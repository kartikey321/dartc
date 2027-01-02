#!/bin/sh
# run.sh [app.dart out-folder width height [package config]]
# Compiles the app (by default frame.dart) the way a Flutter release build does (with the Dart VM),
# runs it in the engine built here, and saves the frame to
# out-folder/frame.png.
set -e
here=$(cd "$(dirname "$0")" && pwd)
src=$here/../flutter-engine/flutter/engine/src
engine=$src/out/host_release_arm64
dart=$src/flutter/prebuilts/macos-arm64/dart-sdk
app=${1:-$here/frame.dart}
out=${2:-$here/out}
width=${3:-400}
height=${4:-200}
mkdir -p "$out/assets"

"$dart/bin/dartaotruntime" "$dart/bin/snapshots/frontend_server_aot.dart.snapshot" \
  --sdk-root "$engine/flutter_patched_sdk/" --target=flutter --aot --tfa \
  -Ddart.vm.product=true ${5:+--packages "$5"} \
  --output-dill "$out/app.dill" "$app" \
  > "$out/compile.log"
"$engine/gen_snapshot" --deterministic --snapshot_kind=app-aot-elf \
  --elf="$out/app.so" "$out/app.dill"
clang -O1 -Wall -I "$engine" "$here/host.c" -L "$engine" -lflutter_engine \
  -rpath "$engine" -framework CoreFoundation -framework CoreGraphics \
  -framework ImageIO -o "$out/host"
"$out/host" "$out/app.so" "$engine/icudtl.dat" "$out/assets" "$out/frame.png" \
  "$width" "$height"
