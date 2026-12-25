#!/bin/bash
# Writes the Homebrew cask for one released version. It reads the DMG and prints the cask; it uploads nothing.
#   scripts/release/cask.sh 1.0.0 dist/LightMac-1.0.0.dmg > ../homebrew-tap/Casks/lightmac.rb
# Upload that same DMG to the GitHub release v1.0.0 first: Homebrew checks the download against this sum.
set -euo pipefail

version="${1:?usage: cask.sh <version> <dmg>}"
dmg="${2:?usage: cask.sh <version> <dmg>}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "not a version: $version" >&2; exit 64; }
[[ "$(basename "$dmg")" == "LightMac-$version.dmg" ]] || { echo "expected LightMac-$version.dmg, got $(basename "$dmg")" >&2; exit 64; }
sum="$(shasum -a 256 "$dmg" | cut -d' ' -f1)"

cat <<CASK
cask "lightmac" do
  version "$version"
  sha256 "$sum"

  url "https://github.com/thevrus/lightmac/releases/download/v#{version}/LightMac-#{version}.dmg",
      verified: "github.com/thevrus/lightmac/"
  name "LightMac"
  desc "Clears junk files, uninstalls apps and shows what fills the disk"
  homepage "https://lightmac.app/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sequoia

  app "LightMac.app"
  binary "#{appdir}/LightMac.app/Contents/MacOS/clm"

  uninstall quit: "app.lightmac.LightMac"

  zap trash: [
    "~/Library/Application Support/clmfm",
    "~/Library/Application Support/LightMac",
    "~/Library/Caches/app.lightmac.LightMac",
    "~/Library/Caches/LightMac",
    "~/Library/HTTPStorages/app.lightmac.LightMac",
    "~/Library/Preferences/app.lightmac.LightMac.plist",
    "~/Library/Saved Application State/app.lightmac.LightMac.savedState",
  ]
end
CASK
