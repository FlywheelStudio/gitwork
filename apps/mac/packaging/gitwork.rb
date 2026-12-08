# Homebrew cask for Gitwork for Mac (decision 041). scripts/release.sh fills in the version and hash;
# the filled copy goes to the tap as Casks/gitwork.rb.
cask "gitwork" do
  version "__VERSION__"
  sha256 "__SHA256__"

  url "https://github.com/FlywheelStudio/gitwork/releases/download/mac-v#{version}/Gitwork-#{version}.zip"
  name "Gitwork"
  desc "Native client for Gitwork, open-source project management on top of GitHub"
  homepage "https://github.com/FlywheelStudio/gitwork"

  livecheck do
    url "https://github.com/FlywheelStudio/gitwork/releases/download/mac-appcast/appcast.xml"
    strategy :sparkle
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Gitwork.app"

  zap trash: [
    "~/Library/Application Support/Gitwork",
    "~/Library/Caches/so.flywheel.gitwork",
    "~/Library/HTTPStorages/so.flywheel.gitwork",
    "~/Library/Preferences/so.flywheel.gitwork.plist",
  ]
end
