#!/bin/sh
# build.sh [app.dart out-folder width height]
# Builds the app (by default ../engine-frame/frame.dart) with dartc and the
# engine without the Dart VM, and saves its first frame to out-folder/frame.png.
set -e
start=$PWD
cd "$(dirname "$0")"
here=$PWD
engine=$here/../flutter-engine/flutter/engine/src/out/host_release_arm64
include=$here/../flutter-engine/flutter/engine/src/flutter/third_party/dart/runtime/include
# The dartc of this checkout.
checkout=$here/../../..
dartc=$checkout/build/dartc
mkdir -p build .dart_tool
app=${1:-$here/../engine-frame/frame.dart}
out=${2:-$here/build}
width=${3:-400}
height=${4:-200}
case $app in /*) ;; *) app=$start/$app ;; esac
case $out in /*) ;; *) out=$start/$out ;; esac
mkdir -p "$out"
echo "export 'file://$app';" > build/app_under_test.dart

# glue.dart needs `package:dartc`, which the compiler's checkout resolves, and an
# app may need Flutter's framework.
python3 -I ../widget-frame/packages.py .dart_tool/package_config.json \
  "$checkout/.dart_tool/package_config.json"

[ -f build/libengine_novm.a ] || python3 -I engine.py archive
# DARTC_FLAGS adds flags, such as -S <file> for lines in stack traces.
"$dartc" build glue.dart --emit shared $DARTC_FLAGS -o build/libapp.dylib --header build/app.h

python3 -I natives.py build
for source in vm host; do
  python3 -I engine.py cc $source.cc build/$source.o
done
clang++ -std=c++17 -I. -c -o build/names.o build/names.cc
clang -c -o build/natives.o build/natives.s
clang -O1 -I "$include" -c -o build/dart_api_dl.o "$include/dart_api_dl.c"

link() {
  python3 -I engine.py link build/host build/host.o build/vm.o build/names.o \
    build/natives.o build/dart_api_dl.o build/libapp.dylib "$@" \
    -Wl,-export_dynamic -Wl,-rpath,"$here/build"
}

# The VM functions that vm.cc does not write stop the program, naming
# themselves. The linker says which they are.
link -Wl,--error-limit=0 > build/link.log 2>&1 || true
sed -nE 's/^ld64.lld: error: undefined symbol: (Dart_[A-Za-z0-9_]+)$/\1/p' \
  build/link.log | awk 'BEGIN {
    print "#include <cstdio>\n#include <cstdlib>"
    print "#define LACKS(name) extern \"C\" void name() { \\"
    print "  fputs(\"the glue lacks \" #name \"\\n\", stderr); abort(); }"
  } { print "LACKS(" $1 ")" }' > build/lacks.cc
echo "$(grep -c '^LACKS(' build/lacks.cc) VM functions stop the program"
python3 -I engine.py cc build/lacks.cc build/lacks.o
link build/lacks.o | grep -v "warning:" || true
DYLD_LIBRARY_PATH=build build/host "$engine/icudtl.dat" "$out/frame.png" \
  "$width" "$height"
