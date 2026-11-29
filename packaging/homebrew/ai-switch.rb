cask "ai-switch" do
  version "0.8.0"
  sha256 "c53c4acbab4247f8dc5449383c8f332548fe12b225271a764b0e43038d13711f"

  url "https://github.com/habitusnet/ai-tweak-switch/releases/download/v#{version}/AI.Switch-#{version}.dmg"
  name "AI Switch"
  desc "Shows what Apple Intelligence, Siri and coding agents can reach"
  homepage "https://aiswitch.toolman.ch/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :golden_gate

  app "AI Switch.app"

  zap trash: [
    "~/Library/Application Support/AI Switch",
    "~/Library/Caches/ch.habitusnet.aiswitch",
    "~/Library/HTTPStorages/ch.habitusnet.aiswitch",
    "~/Library/Preferences/ch.habitusnet.aiswitch.plist",
    "~/Library/Saved Application State/ch.habitusnet.aiswitch.savedState",
  ]
end
