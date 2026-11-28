cask "vibe-station" do
  # scripts/release.sh rewrites version and sha256 after each release.
  version "0.2.0"
  sha256 "e7092cc47fbf2190abd6713e88706634bceac0780551b8a84572e771147ee770"

  url "https://github.com/kengjin/vibe-station/releases/download/v#{version}/VibeStation-#{version}.zip"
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
