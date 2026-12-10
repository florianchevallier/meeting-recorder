cask "meety" do
  version "0.13.0"
  sha256 "37b5ed9ec92f82d67a923a21033253b5c2ad6da030c01676624ac3e7e4b4c72b"

  url "https://github.com/florianchevallier/meeting-recorder/releases/download/v#{version}/Meety-#{version}.dmg"
  name "Meety"
  desc "Meeting recorder with Teams detection and system audio capture"
  homepage "https://github.com/florianchevallier/meeting-recorder"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Meety.app"

  uninstall quit: "com.meetingrecorder.meety"

  zap trash: [
    "~/Documents/Meety_debug.log",
    "~/Library/Preferences/com.meetingrecorder.meety.plist",
  ]

  caveats <<~EOS
    Launch Meety from /Applications (open /Applications/Meety.app) and look for
    the waveform icon in your menu bar.

    On first launch Meety guides you through its permissions:
      1. Microphone - record your voice
      2. System Audio Recording - capture system audio (Teams, Zoom, etc.)
      3. Accessibility - auto-detect Teams meetings

      4. Calendar (optional) - name recordings after your meetings

    Recordings are saved to ~/Library/Application Support/Meety/Recordings/
    Help: https://github.com/florianchevallier/meeting-recorder#readme
  EOS
end
