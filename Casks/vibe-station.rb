cask "vibe-station" do
  # scripts/release.sh rewrites version and sha256 after each release.
  version "0.4.2"
  sha256 "9b6d7ab0d57ad27b458289e5e86562dd138b000ed2ad3f26b832dca18ca8c631"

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

  # Sparkle updates the app itself, so brew leaves it alone.
  auto_updates true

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
