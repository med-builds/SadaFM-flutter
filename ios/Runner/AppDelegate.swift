import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    private var roomAudioController: IosRoomAudioController?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)

        if let controller = window?.rootViewController as? FlutterViewController {
            let messenger = controller.binaryMessenger
            DpopSignerHostApiSetup.setUp(binaryMessenger: messenger, api: IosDpopSigner())
            let flutterApi = RoomAudioFlutterApi(binaryMessenger: messenger)
            let audioController = IosRoomAudioController(flutterApi: flutterApi)
            roomAudioController = audioController
            RoomAudioHostApiSetup.setUp(binaryMessenger: messenger, api: audioController)
        }

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
}
