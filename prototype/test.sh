#!/bin/bash
# Runs the tests. Apple's Command Line Tools keep the test framework where the compiler does not look by itself.
cd "$(dirname "$0")"
./prelude.sh
t="$(xcode-select -p)/Library/Developer"; f="$t/Frameworks"
[ -d "$f/Testing.framework" ] || exec swift test "$@"
exec swift test -Xswiftc -F -Xswiftc "$f" -Xlinker -F -Xlinker "$f" -Xlinker -rpath -Xlinker "$f" -Xlinker -rpath -Xlinker "$t/usr/lib" "$@"
