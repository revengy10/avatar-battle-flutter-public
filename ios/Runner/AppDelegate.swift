import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

  /// Which orientations iOS may use right now.
  ///
  /// This exists because the app embeds Unity. UnityFramework brings its own
  /// view controller, and once Unity has run, iOS asks that controller which
  /// orientations are allowed rather than asking Flutter -- so
  /// `SystemChrome.setPreferredOrientations` stops having any effect and the
  /// whole app is left sideways after one visit to the fight.
  ///
  /// Answering from the app delegate takes the question away from both of
  /// them. Dart sets this through the channel below; nothing else writes it.
  static var orientationLock: UIInterfaceOrientationMask = .portrait

  override func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    return AppDelegate.orientationLock
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    guard
      let registrar = engineBridge.pluginRegistry.registrar(
        forPlugin: "AvatarBattleOrientation"
      )
    else { return }

    let channel = FlutterMethodChannel(
      name: "avatarbattle/orientation",
      binaryMessenger: registrar.messenger()
    )

    channel.setMethodCallHandler { call, result in
      guard call.method == "set", let mode = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }

      let mask: UIInterfaceOrientationMask = (mode == "landscape")
        ? .landscape
        : .portrait
      AppDelegate.orientationLock = mask

      // Changing the mask only says what is ALLOWED. iOS re-reads it when
      // something asks it to, so the rotation has to be requested explicitly
      // or the screen keeps whatever it had.
      DispatchQueue.main.async {
        let scene = UIApplication.shared.connectedScenes
          .compactMap { $0 as? UIWindowScene }
          .first

        if #available(iOS 16.0, *) {
          scene?.keyWindow?.rootViewController?
            .setNeedsUpdateOfSupportedInterfaceOrientations()
          scene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        } else {
          let orientation: UIInterfaceOrientation =
            (mode == "landscape") ? .landscapeLeft : .portrait
          UIDevice.current.setValue(orientation.rawValue, forKey: "orientation")
          UIViewController.attemptRotationToDeviceOrientation()
        }
      }

      result(nil)
    }
  }
}
