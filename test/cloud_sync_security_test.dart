import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/cloud_sync_codecs.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';

import 'helpers/prompt_library_sync_test_helpers.dart';
import 'helpers/symlink_test_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PromptLibrarySync & CloudSync Security Hardening Tests', () {
    test(
      'crafted JSON import with outside canary path never uploads canary bytes on sync',
      () async {
        final storageDir = await Directory.systemTemp.createTemp(
          'sync_sec_storage_',
        );
        final outsideDir = await Directory.systemTemp.createTemp(
          'sync_sec_outside_',
        );
        final library = PromptLibraryService.instance;
        library.setCustomStorageDirectory(storageDir.path);
        addTearDown(() async {
          library.setCustomStorageDirectory(null);
          if (storageDir.existsSync()) storageDir.deleteSync(recursive: true);
          if (outsideDir.existsSync()) outsideDir.deleteSync(recursive: true);
        });

        final canaryFile = File(
          '${outsideDir.path}${Platform.pathSeparator}canary.txt',
        );
        await canaryFile.writeAsString('TOP_SECRET_CANARY_BYTES_FOR_SYNC_TEST');

        final craftedJson = jsonEncode([
          {
            'id': 'canary_import_1',
            'title': 'Canary Import',
            'prompt': '1girl, solo',
            'category': '角色',
            'previewImagePath': canaryFile.path,
          },
        ]);
        await library.importFromJson(craftedJson, replaceAll: true);
        final entries = await library.loadEntries();
        expect(
          entries
              .singleWhere((e) => e.id == 'canary_import_1')
              .previewImagePath,
          isNull,
        );

        // Even if a persisted entry directly referenced an outside path or escaping symlink,
        // CloudSyncTransport.collectLocalPathHashes & PromptLibrarySyncService.sync must not read or upload it.
        final previewDir = await library.getPreviewDirectory();
        final escapeLink = await tryCreateTestSymlink(
          '${previewDir.path}${Platform.pathSeparator}escape_preview.png',
          canaryFile.path,
        );

        final hashCache = <String, PromptPreviewHashCacheEntry>{};
        final hashes = await CloudSyncTransport.collectLocalPathHashes(
          {canaryFile.path, if (escapeLink != null) escapeLink.path},
          hashCache,
          allowedRoots: [previewDir.path],
        );
        expect(hashes, isEmpty);

        // Inject an entry directly into storage pointing to outside canary and escaping symlink
        await library.saveEntries([
          PromptComboEntry(
            id: 'direct_outside_1',
            title: 'Direct Outside',
            category: '角色',
            prompt: '1girl, solo',
            previewImagePath: canaryFile.path,
            preciseReferences: [
              if (escapeLink != null)
                PromptLibraryPreciseRef(
                  id: 'ref_link',
                  imagePath: escapeLink.path,
                ),
            ],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ]);

        final server = FakeCloudflareSyncServer(expectedToken: 't');
        final syncService = PromptLibrarySyncService(
          libraryService: library,
          httpClient: server.client,
        );
        await syncService.sync(
          const PromptLibrarySyncConfig(
            endpoint: 'https://sync.example.invalid',
            token: 't',
          ),
          mode: PromptLibrarySyncMode.merge,
        );

        expect(server.imageUploadCount, 0);
        expect(server.images, isEmpty);
      },
    );

    test(
      'CloudSyncCodecs.gunzipJson rejects 64 MiB high-ratio gzip bomb and returns null',
      () {
        const targetBytes = 64 * 1024 * 1024;
        final rawJson = Uint8List(targetBytes)
          ..setAll(0, utf8.encode('{"padding":"'))
          ..fillRange(12, targetBytes - 2, 0x41)
          ..setAll(targetBytes - 2, utf8.encode('"}'));
        final gzJson = Uint8List.fromList(gzip.encode(rawJson));

        expect(CloudSyncCodecs.gunzipJson(gzJson), isNull);

        // Valid small payload still decodes normally.
        final validGz = CloudSyncCodecs.gzipJson({'ok': true, 'n': 42});
        expect(
          CloudSyncCodecs.gunzipJson(validGz),
          equals({'ok': true, 'n': 42}),
        );
      },
    );
  });
}
