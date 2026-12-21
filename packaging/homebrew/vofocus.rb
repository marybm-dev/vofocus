# Homebrew formula for VOFocus. On a release, .github/workflows/bottle.yml sets url and
# sha256 for the new tag and adds the bottle block; copy its result here and to the tap
# repository as Formula/vofocus.rb (see docs/RELEASING.md).
class Vofocus < Formula
  desc "Drive real VoiceOver on iOS Simulators and devices from agents and CI"
  homepage "https://github.com/marybm-dev/vofocus"
  url "https://github.com/marybm-dev/vofocus/archive/refs/tags/v1.0.1.tar.gz"
  sha256 "26e7685825de388ad1a164e87860dc3e011e81fc0bcad7237eef64b137ec819b"
  license "Apache-2.0"
  head "https://github.com/marybm-dev/vofocus.git", branch: "main"

  bottle do
    root_url "https://github.com/marybm-dev/vofocus/releases/download/v1.0.1"
    sha256 cellar: :any_skip_relocation, arm64_golden_gate: "89407b009d14282f48d36b33d8a8f387cbf0ea6d7556855605f5890fcdd85f64"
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
    # Xcode 27.3's build tool starts the C compiler with a fresh environment, which
    # Homebrew's compiler wrapper refuses ("The build tool has reset ENV"): use
    # Xcode's clang itself for the C code in the dependencies.
    ENV["CC"] = Utils.safe_popen_read("xcrun", "--find", "clang").chomp
    ENV["CXX"] = Utils.safe_popen_read("xcrun", "--find", "clang++").chomp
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
