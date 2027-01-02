#!/bin/sh
# build.sh [app.dart]
# Builds host.c twice and runs both: against the engine with the Dart VM, and
# against the engine without it, with the app built by dartc. Each saves a
# picture for each step of ../widget-frame/script.h, and they are compared.
# Needs what ../engine-dartc/build.sh has built.
set -e
here=$(cd "$(dirname "$0")" && pwd)
cd "$here"
step2=$here/../engine-dartc
widget=$here/../widget-frame
engine=$here/../flutter-engine/flutter/engine/src/out/host_release_arm64
include=$here/../flutter-engine/flutter/engine/src/flutter/third_party/dart/runtime/include
checkout=$here/../../..
dartc=$checkout/build/dartc
mkdir -p build .dart_tool build/vm build/dartc

app=${1:-$widget/app.dart}
case $app in /*) ;; *) app=$here/$app ;; esac
# The app for the VM: widget-frame's as its run.sh built it, another one anew.
if [ -z "$1" ]; then
  of_vm=$widget/build/vm
  [ -f "$of_vm/app.so" ] || sh "$widget/run.sh"
else
  of_vm=$here/build/vm-app
  python3 -I "$widget/packages.py" build/vm_packages.json
  sh "$here/../engine-frame/run.sh" "$app" "$of_vm" 400 600 \
    "$here/build/vm_packages.json" > /dev/null
fi

echo "export 'file://$app';" > build/app_under_test.dart
python3 -I "$widget/packages.py" .dart_tool/package_config.json \
  "$checkout/.dart_tool/package_config.json"
[ -f build/libengine_shell.a ] || python3 -I engine.py archive
"$dartc" build shell.dart --emit shared $DARTC_FLAGS -o build/libapp.dylib \
  --header build/app.h

for source in "$step2/vm" runtime/vm runtime/isolate runtime/tonic vm_calls; do
  name=$(echo "$source" | sed 's|.*/engine-dartc/|step2_|; s|/|_|g')
  python3 -I engine.py cc "$source.cc" "build/$name.o"
done
python3 -I "$step2/natives.py" build
clang++ -std=c++17 -I"$step2" -c -o build/names.o build/names.cc
clang -c -o build/natives.o build/natives.s
clang -O1 -I "$include" -c -o build/dart_api_dl.o "$include/dart_api_dl.c"
clang -O1 -I "$engine" -DDARTC -Dmain=host_main -c -o build/host.o host.c
clang -O1 -c -o build/main.o main.c

# What the engine without the VM is linked with; window.sh uses it too.
objects="build/main.o build/step2_vm.o build/runtime_vm.o build/runtime_isolate.o
  build/runtime_tonic.o build/vm_calls.o build/names.o build/natives.o
  build/dart_api_dl.o build/libapp.dylib"
echo "$objects" > build/objects
link() {
  python3 -I engine.py link build/host build/host.o $objects "$@" \
    -framework CoreFoundation -framework CoreGraphics -framework ImageIO \
    -Wl,-export_dynamic -Wl,-rpath,"$here/build"
}

# The VM calls that nothing writes stop the program, naming themselves.
link -Wl,--error-limit=0 > build/link.log 2>&1 || true
sed -nE 's/^ld64.lld: error: undefined symbol: (Dart_[A-Za-z0-9_]+)$/\1/p' \
  build/link.log | awk 'BEGIN {
    print "#include <cstdio>\n#include <cstdlib>"
    print "#define LACKS(name) extern \"C\" void name() { \\"
    print "  fputs(\"the glue lacks \" #name \"\\n\", stderr); abort(); }"
  } { print "LACKS(" $1 ")" }' > build/lacks.cc
echo "$(grep -c '^LACKS(' build/lacks.cc) VM calls stop the program"
python3 -I engine.py cc build/lacks.cc build/lacks.o
link build/lacks.o > build/link.log 2>&1 || { grep error build/link.log; exit 1; }

clang -O1 -I "$engine" "$here/host.c" -L "$engine" -lflutter_engine \
  -rpath "$engine" -framework CoreFoundation -framework CoreGraphics \
  -framework ImageIO -o build/host-vm
# NO_RUN stops here: an app that never stops drawing would not end the run.
[ -z "$NO_RUN" ] || exit 0
echo "== Dart VM"
build/host-vm "$of_vm/app.so" "$engine/icudtl.dat" "$of_vm/assets" \
  build/vm 400 600
echo "== dartc"
DYLD_LIBRARY_PATH=build build/host - "$engine/icudtl.dat" \
  "$of_vm/assets" build/dartc 400 600
for picture in build/vm/*.png; do
  name=${picture##*/}
  if cmp -s "$picture" "build/dartc/$name"; then echo "$name identical"; else echo "$name DIFFERS"; fi
done
