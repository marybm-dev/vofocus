# Homebrew formula for VOFocus. On a release, .github/workflows/bottle.yml sets url and
# sha256 for the new tag and adds the bottle block; copy its result here and to the tap
# repository as Formula/vofocus.rb (see docs/RELEASING.md).
class Vofocus < Formula
  desc "Drive real VoiceOver on iOS Simulators and devices from agents and CI"
  homepage "https://github.com/marybm-dev/vofocus"
  url "https://github.com/marybm-dev/vofocus/archive/refs/tags/v0.12.1.tar.gz"
  sha256 "1c50aad247017ac770298aad893f5f56a502a5be0c4b6381dc4aff63045940f8"
  license "Apache-2.0"
  head "https://github.com/marybm-dev/vofocus.git", branch: "main"

  bottle do
    root_url "https://github.com/marybm-dev/vofocus/releases/download/v0.12.1"
    sha256 cellar: :any_skip_relocation, arm64_golden_gate: "9b32afa2edb0dc2cbf797dab6638e29df83bd1ff6b07307bf8d3283fe90743d2"
  end

  # Only to build; installing a bottle doesn't need it.
  depends_on "xcodegen" => :build
  depends_on :macos
  # Needed at run time too, bottle or not: the runner is built on first use, with
  # XCUIVoiceOverService from Xcode 27.
  depends_on xcode: "27.0"

  def install
    # SwiftPM's own sandbox can't nest inside Homebrew's.
    ENV["SWIFT_BUILD_FLAGS"] = "--disable-sandbox"
    system "scripts/install.sh", prefix
  end

  def caveats
    <<~EOS
      The first time it starts, VOFocus builds its runner with Xcode (a few minutes),
      into ~/Library/Caches/vofocus.

      To use it from an agent (on the Simulator):
        claude mcp add vofocus -- #{opt_bin}/vofocus-mcp
      Then restart the agent session so it loads the server.

      For an iPhone or iPad, run this once in a terminal; it checks the device
      and saves the team that signs the runner:
        vofocus setup
      Then ask the agent to use the device: the same server lists your devices
      and starts on the one you confirm. With options, the server's name comes
      before -e, as in: claude mcp add vofocus -e VOFOCUS_PORT=8741 -- ...
    EOS
  end

  test do
    assert_equal version.to_s, shell_output("#{bin}/vofocus --version").strip
    assert_match "No device signing", shell_output("#{bin}/vofocus setup")
    assert_path_exists pkgshare/"VOFocus.xcodeproj"
    # `vofocus demo` builds the demo app from these and runs its scenarios.
    assert_path_exists pkgshare/"DemoApp"
    assert_path_exists pkgshare/"scripts/build-demo.sh"
    assert_path_exists pkgshare/"scenarios/demo/static-order.yml"
    assert_match "no demo scenario named nonexistent", shell_output("#{bin}/vofocus demo nonexistent 2>&1", 2)
  end
end
