cask "vibe-station" do
  # scripts/release.sh rewrites version and sha256 after each release.
  version "0.3.0"
  sha256 "d53b400c1c2aa82d3f3d8efa05993451a9a4a6d9908212fb6e9e78934f95494c"

  url "https://github.com/kengjin/vibe-station/releases/download/v#{version}/VibeStation-#{version}.dmg"
  name "Vibe Station"
  desc "Remembers and restores window layouts for each set of connected monitors"
  homepage "https://github.com/kengjin/vibe-station"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "VibeStation.app"

  uninstall quit: "dev.vibestation.VibeStation"

  zap trash: [
    "~/Library/Application Support/VibeStation",
    "~/Library/Preferences/dev.vibestation.VibeStation.plist",
  ]

  caveats <<~EOS
    Vibe Station needs Accessibility access to read and move windows.
    Turn it on in System Settings > Privacy & Security > Accessibility.
  EOS
end
