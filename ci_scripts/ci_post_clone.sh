#!/bin/sh
# Xcode Cloud runs this right after it clones the repository.
# Binary.xcodeproj is not committed: it is generated from project.yml by XcodeGen, so build it here.
set -e

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1

if ! command -v xcodegen >/dev/null 2>&1; then
  brew install xcodegen
fi

cd "$CI_PRIMARY_REPOSITORY_PATH"
xcodegen generate
