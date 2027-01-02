#!/bin/sh
# window.sh [app.dart]
# Builds window.m for both engines, on what build.sh builds for the app.
#   build/window        the engine without the VM, the app built by dartc
#   build/window-vm     the engine with the VM
# and saves what each is run with in build/window.args and build/window-vm.args.
set -e
here=$(cd "$(dirname "$0")" && pwd)
cd "$here"
engine=$here/../flutter-engine/flutter/engine/src/out/host_release_arm64
NO_RUN=1 sh build.sh "$@" > build/build.log 2>&1 || { tail -20 build/build.log; exit 1; }
if [ -z "$1" ]; then of_vm=$here/../widget-frame/build/vm; else of_vm=$here/build/vm-app; fi

frameworks="-framework Cocoa -framework Metal -framework QuartzCore
  -framework CoreGraphics -framework ImageIO"
flags="-O1 -Wall -Wno-unused-function -fobjc-arc -mmacosx-version-min=14.0"
clang $flags -I "$engine" -DDARTC -Dmain=host_main -c -o build/window.o window.m
python3 -I engine.py link build/window build/window.o $(cat build/objects) \
  build/lacks.o $frameworks -Wl,-export_dynamic -Wl,-rpath,"$here/build" \
  > build/link.log 2>&1 || { grep error build/link.log; exit 1; }
clang $flags -I "$engine" window.m -L "$engine" -lflutter_engine \
  -rpath "$engine" $frameworks -o build/window-vm

echo "- $engine/icudtl.dat $of_vm/assets" > build/window.args
echo "$of_vm/app.so $engine/icudtl.dat $of_vm/assets" > build/window-vm.args
