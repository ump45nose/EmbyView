import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test/embyview/subtitles/model/subtitle_document_test.dart'
    show checkLegacyChineseSubtitleDecoding, legacyChineseSubtitleTestName;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(legacyChineseSubtitleTestName, (_) async {
    checkLegacyChineseSubtitleDecoding();
  });
}
