import AVFoundation
import Cocoa
import Carbon.HIToolbox

private final class CallKeys {
  private let channel: FlutterMethodChannel
  private var keys: [EventHotKeyRef] = []
  private var handler: EventHandlerRef?
  private let signature = OSType(0x4C54414B)

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "org.loungetalk/keys", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      self.clear()
      result(call.method != "enable" || self.enable())
    }
  }

  private func enable() -> Bool {
    var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
      guard let context = context, let event = event else { return OSStatus(eventNotHandledErr) }
      let owner = Unmanaged<CallKeys>.fromOpaque(context).takeUnretainedValue()
      var id = EventHotKeyID()
      guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
        nil, &id) == noErr, id.signature == owner.signature, id.id < 3
        else { return OSStatus(eventNotHandledErr) }
      if GetEventKind(event) == UInt32(kEventHotKeyPressed) {
        owner.channel.invokeMethod(["talk", "mute", "deaf"][Int(id.id)], arguments: nil)
      } else if id.id == 0 {
        owner.channel.invokeMethod("release", arguments: nil)
      }
      return noErr
    }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    guard status == noErr else { return false }
    for (i, code) in [kVK_F8, kVK_F9, kVK_F10].enumerated() {
      var key: EventHotKeyRef?
      let id = EventHotKeyID(signature: signature, id: UInt32(i))
      guard RegisterEventHotKey(UInt32(code), 0, id, GetApplicationEventTarget(), 0, &key) == noErr,
        let key = key else { clear(); return false }
      keys.append(key)
    }
    return true
  }

  private func clear() {
    for key in keys { UnregisterEventHotKey(key) }
    keys.removeAll()
    if let handler = handler { RemoveEventHandler(handler) }
    handler = nil
  }
  deinit { clear() }
}
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var callKeys: CallKeys?
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    callKeys = CallKeys(flutterViewController.engine.binaryMessenger)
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
