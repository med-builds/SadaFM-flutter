import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var roomAudioService: RoomAudioServiceImpl?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let messenger = controller.binaryMessenger
      DpopSignerHostApiSetup.setUp(binaryMessenger: messenger, api: DpopSignerImpl())

      let roomFlutterApi = RoomAudioFlutterApi(binaryMessenger: messenger)
      let audioService = RoomAudioServiceImpl(flutterApi: roomFlutterApi)
      self.roomAudioService = audioService
      RoomAudioHostApiSetup.setUp(binaryMessenger: messenger, api: audioService)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
