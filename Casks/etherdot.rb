cask "etherdot" do
  version "1.2.0"
  sha256 "377b06c01195b8c4fe2e97eb14bc1186427258d37aba7d36a3fdd91947cc336e"

  url "https://github.com/tfig-dev/EtherDot/releases/download/v#{version}/EtherDot-#{version}.dmg"
  name "EtherDot"
  desc "Menu bar indicator for Ethernet and Wi-Fi connections"
  homepage "https://github.com/tfig-dev/EtherDot"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :ventura

  app "EtherDot.app"

  zap trash: [
    "~/Library/Caches/com.tfigueiredo.EtherDot",
    "~/Library/HTTPStorages/com.tfigueiredo.EtherDot",
    "~/Library/Preferences/com.tfigueiredo.EtherDot.plist",
  ]
end
