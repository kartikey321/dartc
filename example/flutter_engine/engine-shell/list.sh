#!/bin/sh
# Links a real embedder host (../widget-frame/vm_host.c) against the engine
# without the Dart VM, and lists what is missing. Nothing here runs.
# Needs what ../engine-dartc/build.sh has built.
set -e
here=$(cd "$(dirname "$0")" && pwd)
dartc=$here/../engine-dartc
engine=$here/../flutter-engine/flutter/engine/src/out/host_release_arm64
cd "$here" && mkdir -p build

link() {
  python3 -I "$dartc/engine.py" link build/host build/host.o \
    "$dartc/build/vm.o" "$dartc/build/names.o" "$dartc/build/natives.o" \
    "$dartc/build/dart_api_dl.o" "$dartc/build/libapp.dylib" \
    -framework CoreFoundation -framework CoreGraphics -framework ImageIO \
    -Wl,-rpath,"$dartc/build" -Wl,--error-limit=0 "$@"
}

clang -O1 -I "$engine" -c -o build/host.o ../widget-frame/vm_host.c
link > build/link.log 2>&1 && { echo "nothing is missing"; exit 0; }
python3 -I report.py stubs
# That the program links with these stubbed shows that the list is complete.
clang -c -o build/stubs.o build/stubs.s
link build/stubs.o -Wl,-map,"$here/build/map.txt" > build/link-stubbed.log 2>&1
python3 -I report.py report
