cask "vink" do
  version "1.2.0"
  sha256 :no_check

  url "https://github.com/Haip-as/vink/releases/download/v#{version}/Vink-macOS.dmg"
  name "Vink"
  desc "Apple-native Dynamic Island, floating glass HUD, and 1-click workflow runner for AI coding agents"
  homepage "https://github.com/Haip-as/vink"

  depends_on macos: ">= :sonoma"

  app "Vink.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/Vink.app"],
                   sudo: false
  end

  zap trash: [
    "~/.vink",
    "~/Library/LaunchAgents/com.vink.app.plist",
    "~/Library/Preferences/com.vink.app.plist",
  ]
end
