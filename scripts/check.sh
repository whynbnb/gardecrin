#!/bin/sh
set -e
cd "$(dirname "$0")/.."
flutter pub get
flutter_rust_bridge_codegen generate
(cd rust && cargo test)
flutter analyze
flutter build macos --debug
