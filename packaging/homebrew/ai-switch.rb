cask "ai-switch" do
  version "0.8.1"
  sha256 "3b07e8989986e5c12b137ab7e1ad85d28440c29e2a0f9d855e6d41b43946b803"

  url "https://github.com/habitusnet/ai-tweak-switch/releases/download/v#{version}/AI.Switch-#{version}.dmg"
  name "AI Switch"
  desc "Shows what Apple Intelligence, Siri and coding agents can reach"
  homepage "https://aiswitch.toolman.ch/"

  livecheck do
    url :url
    strategy :github_latest
  end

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
