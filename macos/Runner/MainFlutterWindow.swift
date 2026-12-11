import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    MetalFXChannelGlitch.shared.attach(flutterViewController.engine.binaryMessenger) // GLITCH
    PageTranslateChannelGlitch.shared.attach(flutterViewController.engine.binaryMessenger) // GLITCH
    AppleIntelligenceChannelGlitch.shared.attach(flutterViewController.engine.binaryMessenger) // GLITCH
    PageOcrChannelGlitch.shared.attach(flutterViewController.engine.binaryMessenger) // GLITCH
    MediaRemoteChannelGlitch.shared.attach(flutterViewController.engine.binaryMessenger) // GLITCH
    SecretStorageChannelGlitch.shared.attach(flutterViewController.engine.binaryMessenger) // GLITCH
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
