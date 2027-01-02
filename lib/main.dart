import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'features/room/data/livekit_room_engine.dart';
import 'features/room/data/pigeon_room_audio_controller.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiveKitClient.initialize();

  final config = AppConfig.fromEnvironment();
  await Firebase.initializeApp(options: SadaFirebaseOptions.fromConfig(config));

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        nativeRoomAudioControllerProvider.overrideWithValue(
          PigeonRoomAudioController(),
        ),
      ],
      child: const SadaFmApp(),
    ),
  );
}
