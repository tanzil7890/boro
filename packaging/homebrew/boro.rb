# Draft cask for a future tap: github.com/REPLACE_WITH_GITHUB_OWNER/homebrew-tap (Casks/boro.rb).
# Install with:  brew install --cask REPLACE_WITH_GITHUB_OWNER/tap/boro
#
# Before publishing: replace REPLACE_WITH_GITHUB_OWNER everywhere, set version and sha256 from Scripts/package-release.sh output, and make
# sure the release v#{version} has Boro.zip attached.
cask "boro" do
  version "1.0.0"
  sha256 "REPLACE_WITH_SHA256_FROM_Boro.zip.sha256"

  url "https://github.com/REPLACE_WITH_GITHUB_OWNER/boro/releases/download/v#{version}/Boro.zip"
  name "Boro for Mac"
  desc "Notch and menu bar boro with media, Cinema mode, Teleprompter and Claude Code"
  homepage "https://github.com/REPLACE_WITH_GITHUB_OWNER/boro"

  livecheck do
    url :url
    strategy :github_latest
  end

  # In-app updates are off in this build, so brew does the upgrades. Add `auto_updates true` here once
  # Boro has its own update feed, so brew does not fight the in-app updater.
  depends_on macos: ">= :sonoma"

  app "Boro.app"

  # The app is ad-hoc signed, not notarised (no paid Apple Developer account), so remove the
  # download quarantine flag from Boro.app only. Then connect the Chrome extension.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Boro.app"],
                   must_succeed: false
    system_command "#{appdir}/Boro.app/Contents/Resources/install-chrome-host.sh",
                   env:          { "BORO_APP" => "#{appdir}/Boro.app" },
                   must_succeed: false
  end

  uninstall_preflight do
    system_command "#{appdir}/Boro.app/Contents/Resources/install-chrome-host.sh",
                   args:         ["--uninstall"],
                   env:          { "BORO_APP" => "#{appdir}/Boro.app" },
                   must_succeed: false
  end

  uninstall quit: "app.boroformac.boro"

  zap trash: [
    "~/Library/Application Support/Boro",
    "~/Library/Caches/Boro",
    "~/Library/Preferences/app.boroformac.boro.plist",
  ]

  caveats <<~EOS
    Cinema mode needs the Boro Chrome extension. In chrome://extensions turn on
    Developer mode, click Load unpacked and choose:
      ~/Library/Application Support/Boro/Chrome Extension

    Claude Code hooks are optional. See:
      #{appdir}/Boro.app/Contents/Resources/INSTALL-HOOKS.md
  EOS
end
