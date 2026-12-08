# frozen_string_literal: true

# Cask di What's Going On per il tap GGuidotz/homebrew-tap. Version e sha256 li aggiorna release.sh.
cask "whats-going-on" do
  version "0.8.0"
  sha256 "d773ec48b779cf6dc6b70b2efe8af79da57f64d53d1287ab4fc28fc5c6216897"

  url "https://github.com/GGuidotz/whats-going-on/releases/download/v#{version}/WhatsGoingOn-#{version}.dmg"
  name "What's Going On"
  desc "Menu bar system monitor that tells you what's going on in one sentence"
  homepage "https://github.com/GGuidotz/whats-going-on"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "What's Going On.app"

  postflight_steps do
    # L'app non è notarizzata (niente account Apple Developer): togliere la quarantena evita "Apri comunque".
    run "/usr/bin/xattr",
        args:           ["-dr", "com.apple.quarantine", "{{appdir}}/What's Going On.app"],
        writable_paths: ["{{appdir}}/What's Going On.app"],
        must_succeed:   false
  end

  uninstall quit: "local.whatsgoingon.app"

  zap trash: [
    "~/Library/Application Support/What's Going On",
    "~/Library/Preferences/local.whatsgoingon.app.plist",
  ]

  caveats <<~EOS
    What's Going On lives in the menu bar. Alerts can go to Cocaine's island:
      brew install --cask mattiakart/tap/cocaine
    Cocaine shows them while you're at the Mac only with AI alerts > When > Also at the Mac;
    otherwise What's Going On also sends a macOS notification.
  EOS
end
