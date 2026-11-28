cask "ai-switch" do
  version "0.7.0"
  sha256 "e293adc76e4e780aae0fd2288ac753adcbdc3b8a00b700a082810b30fd9662b4"

  url "https://github.com/habitusnet/ai-tweak-switch/releases/download/v#{version}/AI.Switch-#{version}.dmg",
      verified: "github.com/habitusnet/ai-tweak-switch/"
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
