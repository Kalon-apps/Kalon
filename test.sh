#!/bin/bash
# Runs the tests, without a sound. Apple's Command Line Tools keep the test framework where the compiler does not look by itself.
cd "$(dirname "$0")"
./prelude.sh
t="$(xcode-select -p)/Library/Developer"; f="$t/Frameworks"
flags=()
[ -d "$f/Testing.framework" ] && flags=(-Xswiftc -F -Xswiftc "$f" -Xlinker -F -Xlinker "$f" -Xlinker -rpath -Xlinker "$f" -Xlinker -rpath -Xlinker "$t/usr/lib")
swift build --build-tests ${flags[@]+"${flags[@]}"} || exit 1
run() { swift test --skip-build ${flags[@]+"${flags[@]}"} "$@"; }
# macOS rings its alert sound while these drag and click in unseen windows, so they run where the sound service cannot be reached.
# The rest cannot run like that: extensions close themselves in, which is not possible from inside.
noisy='DraggingOnThePage|ThePickerItself'
quiet='(version 1)(allow default)(deny mach-lookup (global-name "com.apple.audio.SystemSoundServer-OSX"))'
run --skip "$noisy" "$@"; first=$?
[ $# -gt 0 ] && exit $first  # a chosen part runs as asked, without those two
sandbox-exec -p "$quiet" swift test --skip-build --disable-sandbox ${flags[@]+"${flags[@]}"} --filter "$noisy" "$@"; second=$?
exit $((first || second))
