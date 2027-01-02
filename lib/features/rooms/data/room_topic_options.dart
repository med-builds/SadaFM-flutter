import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

const defaultRoomTopic = 'Just chatting';

const roomTopicOptions = [
  'Just chatting',
  'Daily life',
  'Travel & culture',
  'Food & cooking',
  'Movies & books',
  'Music & hobbies',
  'Pronunciation',
  'Grammar & vocabulary',
  'Work & study',
  'News & ideas',
];

(IconData, SadaAccent) roomTopicStyle(String topic) => switch (topic.trim()) {
  'Just chatting' => (Icons.chat_bubble_outline, SadaAccent.ocean),
  'Daily life' => (Icons.wb_sunny_outlined, SadaAccent.amber),
  'Travel & culture' => (Icons.flight_takeoff_outlined, SadaAccent.dailyBlue),
  'Food & cooking' => (Icons.restaurant_outlined, SadaAccent.coral),
  'Movies & books' => (Icons.menu_book_outlined, SadaAccent.lavender),
  'Music & hobbies' => (Icons.music_note_outlined, SadaAccent.rose),
  'Pronunciation' => (Icons.record_voice_over_outlined, SadaAccent.positive),
  'Grammar & vocabulary' => (Icons.translate_outlined, SadaAccent.periwinkle),
  'Work & study' => (Icons.school_outlined, SadaAccent.ocean),
  'News & ideas' => (Icons.lightbulb_outline, SadaAccent.amber),
  _ => (Icons.forum_outlined, SadaAccent.ocean),
};

bool isPresetRoomTopic(String topic) => roomTopicOptions.contains(topic.trim());

/// Localized display label for a preset topic. The canonical English value
/// above is what is stored/sent to the backend, so rooms created in any UI
/// language still match preset detection and icons everywhere.
String roomTopicLabel(AppLocalizations l, String topic) =>
    switch (topic.trim()) {
      'Just chatting' => l.roomTopicPresetJustChatting,
      'Daily life' => l.roomTopicPresetDailyLife,
      'Travel & culture' => l.roomTopicPresetTravelCulture,
      'Food & cooking' => l.roomTopicPresetFoodCooking,
      'Movies & books' => l.roomTopicPresetMoviesBooks,
      'Music & hobbies' => l.roomTopicPresetMusicHobbies,
      'Pronunciation' => l.roomTopicPresetPronunciation,
      'Grammar & vocabulary' => l.roomTopicPresetGrammarVocabulary,
      'Work & study' => l.roomTopicPresetWorkStudy,
      'News & ideas' => l.roomTopicPresetNewsIdeas,
      _ => topic,
    };
