cask "flowatt" do
  version "0.1.1"
  sha256 "0e23e32e730c5301060bdcb72efeb4a75411c97bce09d85f3f2ce14c842ebaab"

  url "https://github.com/JasonG98/Flowatt/releases/download/v#{version}/Flowatt-#{version}.zip"
  name "Flowatt"
  desc "Menu bar network and power monitor for Apple Silicon Macs"
  homepage "https://github.com/JasonG98/Flowatt"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :golden_gate

  app "Flowatt.app"

  # Ad-hoc signed and not notarized: Homebrew quarantines every cask download, so Gatekeeper
  # would block the first launch. Removing the flag here keeps `brew install` one command.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/Flowatt.app"]
  end

  uninstall quit: "io.flowatt.app"

  caveats <<~EOS
    Flowatt is ad-hoc signed and not notarized. This cask clears the quarantine flag on
    install, so macOS will not block it. Monitoring works immediately.

    To enable fan control, open Flowatt, go to 设置 → 功率与风扇, click 设置…, then
    启用风扇控制…. Flowatt creates a self-signed certificate on this Mac, signs itself,
    and relaunches. No Apple developer account is needed; the private key stays in your
    keychain and the resulting build cannot be distributed.
  EOS
end
