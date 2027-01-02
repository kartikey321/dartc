#!/bin/sh
# Taps and scrolls app.dart with the Dart VM and with dartc, and compares the
# picture of each step of script.h.
set -e
here=$(cd "$(dirname "$0")" && pwd)
engine=$here/../flutter-engine/flutter/engine/src/out/host_release_arm64
vm=$here/build/touch-vm
dc=$here/build/touch-dartc
mkdir -p "$vm" "$dc"
# Builds both programs, and draws the first frame on the way.
sh "$here/run.sh" >/dev/null
clang -O1 -Wall -I "$engine" "$here/vm_host.c" -L "$engine" -lflutter_engine \
  -rpath "$engine" -framework CoreFoundation -framework CoreGraphics \
  -framework ImageIO -o "$here/build/vm_host"
echo "== Dart VM"
"$here/build/vm_host" "$here/build/vm/app.so" "$engine/icudtl.dat" \
  "$here/build/vm/assets" "$vm" 400 600
echo "== dartc"
DYLD_LIBRARY_PATH="$here/../engine-dartc/build" "$here/../engine-dartc/build/host" \
  "$engine/icudtl.dat" "$dc/last.png" 400 600 script
for picture in "$vm"/*.png; do
  name=${picture##*/}
  if cmp -s "$picture" "$dc/$name"; then echo "$name identical"; else echo "$name DIFFERS"; fi
done
