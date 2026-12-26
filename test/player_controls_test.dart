import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:streambert_flutter/models/media_item.dart';
import 'package:streambert_flutter/models/streaming_source.dart';
import 'package:streambert_flutter/providers/library_provider.dart';
import 'package:streambert_flutter/providers/settings_provider.dart';
import 'package:streambert_flutter/services/anilist_service.dart';
import 'package:streambert_flutter/services/app_window.dart';
import 'package:streambert_flutter/services/storage_service.dart';
import 'package:streambert_flutter/ui/screens/player_screen.dart';

/// Never resolves, so the player stays in its connecting state and no
/// platform WebView is needed.
class _PendingAnilistService extends AnilistService {
  @override
  Future<String?> resolveTmdbId(String anilistId, {bool allowRelated = true}) =>
      Completer<String?>().future;
}

class _FailingAnilistService extends AnilistService {
  int calls = 0;
  @override
  Future<String?> resolveTmdbId(String anilistId, {bool allowRelated = true}) async {
    calls++;
    return null;
  }
}

void main() {
  const title = 'Test Anime';
  final serverLabel = find.textContaining('Server: ');

  Future<void> pumpPlayer(WidgetTester tester, {AnilistService? anilist}) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AnilistService>(create: (_) => anilist ?? _PendingAnilistService()),
          ChangeNotifierProvider(create: (_) => LibraryProvider(storage)),
          ChangeNotifierProvider(create: (_) => SettingsProvider(storage)),
        ],
        child: MaterialApp(
          home: PlayerScreen(
            item: const MediaItem(
              id: '1',
              title: title,
              overview: '',
              mediaType: MediaType.anime,
              source: 'anilist',
            ),
            source: StreamingSource.allSources.first,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250)); // Fade
  }

  void expectControls({required bool visible}) {
    final matcher = visible ? findsOneWidget : findsNothing;
    expect(find.text(title), matcher);
    expect(serverLabel, matcher);
  }

  testWidgets('tapping the player hides and shows the controls and details', (tester) async {
    await pumpPlayer(tester);
    expectControls(visible: true);

    for (final visible in [false, true, false]) {
      await tester.tapAt(const Offset(400, 300));
      await settle(tester);
      expectControls(visible: visible);
    }
  });

  testWidgets('controls hide on their own after 4 seconds', (tester) async {
    await pumpPlayer(tester);
    await tester.pump(const Duration(milliseconds: 3900));
    expectControls(visible: true);
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester);
    expectControls(visible: false);

    // A tap brings them back for another 4 seconds.
    await tester.tapAt(const Offset(400, 300));
    await settle(tester);
    expectControls(visible: true);
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expectControls(visible: false);
  });

  testWidgets('tapping the title or bottom details hides the controls', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.text(title));
    await settle(tester);
    expectControls(visible: false);

    await tester.tapAt(const Offset(400, 300));
    await settle(tester);
    await tester.tapAt(tester.getCenter(serverLabel));
    await settle(tester);
    expectControls(visible: false);
  });

  testWidgets('dragging, long pressing and top bar buttons keep the controls', (tester) async {
    await pumpPlayer(tester);
    await tester.dragFrom(const Offset(200, 300), const Offset(200, 0));
    await settle(tester);
    expectControls(visible: true);

    // longPressAt sends zero timestamps, so give the release a real one.
    final press = await tester.startGesture(const Offset(400, 300));
    await press.up(timeStamp: const Duration(seconds: 1));
    await settle(tester);
    expectControls(visible: true);

    await tester.tap(find.byIcon(Icons.refresh));
    await settle(tester);
    expectControls(visible: true);
  });

  testWidgets('the full screen button follows the window, and leaving the player ends it', (
    tester,
  ) async {
    final calls = <Object?>[];
    const channel = MethodChannel('streamkier/app');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await pumpPlayer(tester);
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await settle(tester);
    expect(calls, [true]);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

    // The page or a key can change it too.
    await AppWindow.setFullScreen(false);
    await settle(tester);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    await AppWindow.setFullScreen(true);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(calls, [true, false, true, false]);
    expect(AppWindow.fullScreen.value, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a failed lookup offers a retry instead of loading forever', (tester) async {
    final anilist = _FailingAnilistService();
    await pumpPlayer(tester, anilist: anilist);
    await settle(tester);
    expect(anilist.calls, 2);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(anilist.calls, 4);
  });
}
