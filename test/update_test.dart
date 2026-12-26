import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:streambert_flutter/services/storage_service.dart';
import 'package:streambert_flutter/services/update_service.dart';
import 'package:streambert_flutter/ui/widgets/update_dialog.dart';

final _apk = List.generate(300000, (i) => i % 251);

String _release(String tag, {String? digest, int? size}) => jsonEncode({
      'tag_name': tag,
      'body': "## What's new\r\n- **Faster** [start](https://example.com)\r\n- `Fixes`",
      'assets': [
        {'name': 'notes.txt', 'size': 3, 'browser_download_url': 'https://example.com/notes.txt'},
        {
          'name': 'streamkier.apk',
          'size': size ?? _apk.length,
          'digest': digest ?? 'sha256:${sha256.convert(_apk)}',
          'browser_download_url': 'https://example.com/streamkier.apk',
        },
      ],
    });

/// Takes the place of the download and Android's installer in the dialog tests.
class _FakeUpdates extends UpdateService {
  final result = Completer<File>();
  void Function(int)? progress;
  final installed = <String>[];
  int downloads = 0;
  _FakeUpdates(super.storage);

  @override
  Future<File> download(AppUpdate update, {required void Function(int received) onProgress}) {
    downloads++;
    progress = onProgress;
    return result.future;
  }

  @override
  Future<void> install(File apk) async => installed.add(apk.path);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const app = MethodChannel('streamkier/app');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory temp;
  late StorageService storage;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('streamkier_update_test');
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(app, (call) async => call.method == 'version' ? '1.9.0' : null)
      ..setMockMethodCallHandler(paths, (_) async => temp.path);
  });

  tearDown(() async {
    binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(app, null)
      ..setMockMethodCallHandler(paths, null);
    await temp.delete(recursive: true);
  });

  UpdateService service(Future<http.Response> Function(http.Request) answer) =>
      UpdateService(storage, client: MockClient(answer));

  test('versions compare by number, not by letter', () {
    expect(UpdateService.isNewer('1.10.0', '1.9.0'), isTrue);
    expect(UpdateService.isNewer('2.0', '1.9.9'), isTrue);
    expect(UpdateService.isNewer('1.9.0', '1.9.0'), isFalse);
    expect(UpdateService.isNewer('1.9', '1.9.0+7'), isFalse);
    expect(UpdateService.isNewer('1.8.9', '1.9.0'), isFalse);
  });

  test('finds the APK of a newer release only', () async {
    final update = await service((_) async => http.Response(_release('v1.10.0'), 200)).check();
    expect(update!.version, '1.10.0');
    expect(update.url.path, '/streamkier.apk');
    expect(update.size, _apk.length);
    expect(update.sha256, '${sha256.convert(_apk)}');

    expect(await service((_) async => http.Response(_release('v1.9.0'), 200)).check(), isNull);
    expect(await service((_) async => http.Response('{}', 404)).check(), isNull);
    final withoutApk = jsonEncode({'tag_name': 'v3.0.0', 'assets': []});
    expect(await service((_) async => http.Response(withoutApk, 200)).check(), isNull);
  });

  test('offers an update once, and not again on the day it was put off', () async {
    var requests = 0;
    UpdateService start() => service((_) async {
          requests++;
          return http.Response(_release('v2.0.0'), 200);
        });
    final first = start();
    final update = await first.updateToOffer();
    expect(update, isNotNull);
    expect(await first.updateToOffer(), isNull);
    expect(requests, 1);

    await first.putOff(update!);
    expect(await start().updateToOffer(), isNull);
    expect(await start().check(), isNotNull, reason: 'Settings still finds it');
    expect(storage.isUpdatePutOff('2.0.1'), isFalse);
  });

  test('being offline is not an error at launch', () async {
    final offline = service((_) async => throw const SocketException('offline'));
    expect(await offline.updateToOffer(), isNull);
    expect(offline.check(), throwsA(isA<SocketException>()));
  });

  test('downloads once, checks the file and clears older ones', () async {
    var downloads = 0;
    final updates = service((request) async {
      if (request.url.path != '/streamkier.apk') return http.Response(_release('v2.0.0'), 200);
      downloads++;
      return http.Response.bytes(_apk, 200);
    });
    final old = File('${temp.path}/updates/streamkier-1.9.0.apk');
    await old.create(recursive: true);

    final update = (await updates.check())!;
    final progress = <int>[];
    final file = await updates.download(update, onProgress: progress.add);
    expect(await file.readAsBytes(), _apk);
    expect(progress.last, _apk.length);
    expect(await old.exists(), isFalse);

    await updates.download(update, onProgress: progress.add);
    expect(downloads, 1);

    // Once it is installed, the file is only taking up space.
    final updated = service((_) async => http.Response(_release('v1.9.0'), 200));
    expect(await updated.updateToOffer(), isNull);
    expect(await file.exists(), isFalse);
  });

  test('a damaged or stopped download is never kept', () async {
    final updates = service((request) async => request.url.path == '/streamkier.apk'
        ? http.Response.bytes([..._apk]..[5] = 0, 200)
        : http.Response(_release('v2.0.0'), 200));
    final update = (await updates.check())!;
    await expectLater(
      updates.download(update, onProgress: (_) {}),
      throwsA(isA<FileSystemException>()),
    );
    await expectLater(
      updates.download(update, onProgress: (_) => throw const FormatException('stopped')),
      throwsA(isA<FormatException>()),
    );
    expect(await File('${temp.path}/updates/streamkier-2.0.0.apk').exists(), isFalse);
  });

  group('dialog', () {
    late _FakeUpdates updates;

    Future<void> open(WidgetTester tester, {Size size = const Size(360, 740)}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      updates = _FakeUpdates(storage);
      final update = AppUpdate.fromRelease(jsonDecode(_release('v2.0.0', size: 50000000)))!;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showUpdateDialog(context, service: updates, update: update),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the notes, downloads and opens the installer', (tester) async {
      await open(tester);
      expect(find.text('Streamkier 2.0.0 is out (50 MB).'), findsOneWidget);
      expect(find.text("What's new\n• Faster start\n• Fixes"), findsOneWidget);

      await tester.tap(find.text('Update'));
      await tester.pump();
      updates.progress!(25000000);
      await tester.pump();
      expect(find.text('25 of 50 MB'), findsOneWidget);
      expect(
        tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value,
        0.5,
      );

      updates.result.complete(File('new.apk'));
      await tester.pumpAndSettle();
      expect(updates.installed, ['new.apk']);
      // Still here if the user backs out of Android's installer.
      await tester.tap(find.text('Install'));
      expect(updates.installed, hasLength(2));
    });

    testWidgets('a failed download can be tried again', (tester) async {
      await open(tester);
      await tester.tap(find.text('Update'));
      await tester.pump();
      updates.result.completeError(const SocketException('offline'));
      await tester.pumpAndSettle();
      expect(find.text('Update failed'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(updates.downloads, 2);
    });

    testWidgets('Cancel stops the download and Later remembers', (tester) async {
      await open(tester);
      await tester.tap(find.text('Update'));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(() => updates.progress!(26000000), throwsA(anything));
      expect(find.byType(AlertDialog), findsNothing);
      expect(storage.isUpdatePutOff('2.0.0'), isTrue);
    });

    testWidgets('fits a phone on its side', (tester) async {
      await open(tester, size: const Size(640, 300));
      expect(tester.takeException(), isNull);
      expect(find.text('Update').hitTestable(), findsOneWidget);
    });
  });
}
