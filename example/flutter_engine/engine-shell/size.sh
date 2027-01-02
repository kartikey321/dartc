#!/bin/bash
# The size of each build, stripped, after window.sh. The host with the dartc app
# is linked again to export only what the app library looks up and the
# embedder's interface, as the VM's engine does, so that dead code goes.
set -e
here=$(cd "$(dirname "$0")" && pwd)
cd "$here"
engine=$here/../flutter-engine/flutter/engine/src/out/host_release_arm64
tools=$here/../flutter-engine/flutter/engine/src/flutter/buildtools/mac-arm64/clang/bin
of_vm=$here/../widget-frame/build/vm
out=build/size
mkdir -p $out

{ strings - build/libapp.dylib | sed 's/^/_/'
  nm -gU "$engine/libflutter_engine.dylib" | awk '{print $NF}' | grep '^_Flutter'
} | sort -u > $out/wanted
nm -gU build/window | awk '{print $NF}' | sort -u | comm -12 $out/wanted - \
  > $out/exports
python3 -I engine.py link $out/window build/window.o $(cat build/objects) \
  build/lacks.o -framework Cocoa -framework Metal -framework QuartzCore \
  -framework CoreGraphics -framework ImageIO \
  -Wl,-exported_symbols_list,"$here/$out/exports" -Wl,-rpath,"$here/build" \
  > $out/link.log 2>&1 || { grep error $out/link.log; exit 1; }

stripped() {  # file, then the command that strips a copy of it
  local file=$1; shift
  cp "$file" $out/copy && "$@" $out/copy && stat -f %z $out/copy
}
total() { awk -v name="$1" '{s += $1} END {printf "%s %.2f MiB\n", name, s / 1048576}'; }
{ stripped "$engine/libflutter_engine.dylib" strip -x
  stripped "$of_vm/app.so" "$tools/llvm-strip"
  stripped build/window-vm strip -x; } | total "Dart VM"
{ stripped $out/window strip -x; stripped build/libapp.dylib strip -x; } |
  total "dartc  "
