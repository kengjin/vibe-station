cask "vibe-station" do
  # scripts/release.sh rewrites version and sha256 after each release.
  version "0.3.1"
  sha256 "05d466315cfc02e5fc083af2a78452a7ea9fba3967efb0be005eef2b06661f3a"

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
