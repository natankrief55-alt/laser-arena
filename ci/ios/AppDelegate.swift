import AVFoundation
import CoreMotion
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let compass = Compass()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "LaserLive")?.messenger() else { return }
    // Focus mode is Android's; here only the camera angle is answered, the rest
    // is "not implemented", which the game expects.
    FlutterMethodChannel(name: "laser_arena/focus", binaryMessenger: messenger).setMethodCallHandler { call, result in
      call.method == "cameraFov" ? result(cameraFov()) : result(FlutterMethodNotImplemented)
    }
    FlutterEventChannel(name: "laser_arena/compass", binaryMessenger: messenger).setStreamHandler(compass)
  }
}

/// Horizontal angle of the main back camera for the 1280x720 picture, degrees.
private func cameraFov() -> Double? {
  guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return nil }
  let hd = camera.formats.first {
    let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
    return d.width == 1280 && d.height == 720
  }
  return Double((hd ?? camera.activeFormat).videoFieldOfView)
}

/// The magnetic field with the phone's own magnets taken out, as Android gives
/// it. The raw sensor of an iPhone is too far off to tell directions.
private class Compass: NSObject, FlutterStreamHandler {
  private let motion = CMMotionManager()

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    guard CMMotionManager.availableAttitudeReferenceFrames().contains(.xMagneticNorthZVertical) else { return nil }
    motion.deviceMotionUpdateInterval = 1.0 / 15
    motion.startDeviceMotionUpdates(using: .xMagneticNorthZVertical, to: .main) { data, _ in
      guard let m = data?.magneticField, m.accuracy != .uncalibrated else { return }
      events([m.field.x, m.field.y, m.field.z])
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    motion.stopDeviceMotionUpdates()
    return nil
  }
}
