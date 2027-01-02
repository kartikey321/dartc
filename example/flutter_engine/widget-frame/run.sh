#!/bin/sh
# Draws app.dart with the Dart VM and with dartc, and compares the two pictures.
set -e
here=$(cd "$(dirname "$0")" && pwd)
python3 -I "$here/packages.py" "$here/build/package_config.json"
sh "$here/../engine-frame/run.sh" "$here/app.dart" "$here/build/vm" 400 600 \
  "$here/build/package_config.json"
sh "$here/../engine-dartc/build.sh" "$here/app.dart" "$here/build/dartc" 400 600
cmp "$here/build/vm/frame.png" "$here/build/dartc/frame.png" &&
  echo "identical: $here/build/dartc/frame.png"
