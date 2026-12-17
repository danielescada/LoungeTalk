import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let mic = FlutterMethodChannel(
      name: "org.loungetalk/mic",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    mic.setMethodCallHandler { call, result in
      guard call.method == "request" else { result(FlutterMethodNotImplemented); return }
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        DispatchQueue.main.async { result(granted) }
      }
    }
    self.setContentSize(NSSize(width: 1120, height: 760))
    super.awakeFromNib()
  }
}
