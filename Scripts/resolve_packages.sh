#!/bin/bash
# Downloads the app's Swift packages before a build, and tries again when the network drops out: now and
# then a Mac on GitHub can't find github.com for half a minute, and xcodebuild gives up at once.
# Run it from the repository root. Arguments go to xcodebuild (-derivedDataPath, for example).
set -uo pipefail

tries=5
for ((try = 1; try <= tries; try++)); do
  # Now and then it hangs instead of giving up, so every try gets five minutes. It takes one at most.
  if perl -e 'alarm 300; exec @ARGV' xcodebuild -resolvePackageDependencies \
      -project MusicPracticeApp/MusicPracticeApp.xcodeproj -scheme MusicPracticeApp "$@"; then
    exit 0
  fi
  [ "$try" -lt "$tries" ] || break
  # On a line of its own: xcodebuild doesn't end its last one, and GitHub wouldn't see the warning.
  printf '\n%s\n' "::warning::The Swift packages couldn't be downloaded (try $try of $tries). Trying again in $((try * 15)) seconds."
  # Nothing half-finished may be left behind.
  [ -z "${CI:-}" ] || rm -rf ~/Library/Caches/org.swift.swiftpm/repositories
  sleep $((try * 15))
done
printf '\n%s\n' "::error::The Swift packages couldn't be downloaded in $tries tries."
exit 1
