#!/bin/bash
set -euo pipefail

dart pub get
dart analyze --fatal-infos
dart format --output=none --set-exit-if-changed .

if command -v flutter >/dev/null 2>&1; then
  flutter test app --coverage
fi
