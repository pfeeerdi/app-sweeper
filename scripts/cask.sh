#!/bin/bash
# Prints the Homebrew cask for a release: scripts/cask.sh <version> <sha256>
set -euo pipefail
VERSION="$1"
SHA="$2"
cat <<EOF
cask "app-sweeper" do
  version "$VERSION"
  sha256 "$SHA"

  url "https://github.com/pfeeerdi/app-sweeper/releases/download/v#{version}/App-Sweeper-#{version}.zip"
  name "App Sweeper"
  desc "Remove apps together with their settings, caches and support files"
  homepage "https://github.com/pfeeerdi/app-sweeper"

  depends_on macos: ">= :ventura"

  app "App Sweeper.app"

  zap trash: [
    "~/Library/Caches/io.github.pfeeerdi.app-sweeper",
    "~/Library/HTTPStorages/io.github.pfeeerdi.app-sweeper",
    "~/Library/Preferences/io.github.pfeeerdi.app-sweeper.plist",
    "~/Library/Saved Application State/io.github.pfeeerdi.app-sweeper.savedState",
  ]
end
EOF
