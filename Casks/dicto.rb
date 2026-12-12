# Template for the tap repository `homebrew-dicto` (copy to Casks/dicto.rb there).
# Update `version` and `sha256` for every release (scripts/package_release.sh prints both).
cask "dicto" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_PRINTED_BY_package_release.sh"

  url "https://github.com/Teachh/Dicto/releases/download/v#{version}/Dicto-#{version}.zip"
  name "Dicto"
  desc "Local, open-source voice dictation into any app, from the menu bar"
  homepage "https://github.com/Teachh/Dicto"

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "Dicto.app"

  # The app is only ad-hoc signed (no Apple Developer ID), so Gatekeeper would block the quarantined download.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Dicto.app"]
  end

  zap trash: [
    "~/Library/Application Support/Dicto",
    "~/Library/Caches/com.teachh.dicto",
    "~/Library/Preferences/com.teachh.dicto.plist",
  ]

  caveats <<~EOS
    Dicto needs two permissions (System Settings > Privacy & Security):
      - Microphone: to record your voice.
      - Accessibility: to paste the text with Cmd+V into the active app.

    The first launch downloads the Whisper model (about 1.5 GB) and loads it, which can take a few minutes.
    After updating Dicto, macOS may ask you to grant Accessibility again (the app is ad-hoc signed).
  EOS
end
