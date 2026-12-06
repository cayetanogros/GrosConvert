#!/bin/sh
# Runs the engine tests. With only the Command Line Tools installed, Swift Testing lives
# outside the default search paths; with Xcode selected, plain `swift test` is enough.
cd "$(dirname "$0")"
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
if xcode-select -p | grep -q CommandLineTools; then
  L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
  exec swift test -Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L "$@"
else
  exec swift test "$@"
fi
