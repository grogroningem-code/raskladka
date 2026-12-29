#!/bin/zsh
# Runs the engine tests. With only the Command Line Tools installed, swift-testing
# lives outside the default search path, so point the compiler and linker at it.
set -euo pipefail
cd "${0:A:h}/.."
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
if [[ "$(xcode-select -p)" == *CommandLineTools* && -d $F/Testing.framework ]]; then
  swift test -Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L "$@"
else
  swift test "$@"
fi
