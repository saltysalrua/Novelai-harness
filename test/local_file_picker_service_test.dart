import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/services/local_file_picker_service.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:path/path.dart' as p;

class _FakeLocalFilePickerService extends LocalFilePickerService {
  _FakeLocalFilePickerService({
    this.nextPickedFile,
    this.nextPickedFiles = const [],
    this.nextDirectory,
    this.nextSavedPath,
    this.fileBytesByPath = const {},
    this.fileStringsByPath = const {},
  });

  PickedFilePayload? nextPickedFile;
  List<PickedFilePayload> nextPickedFiles;
  String? nextDirectory;
  String? nextSavedPath;
  Map<String, Uint8List> fileBytesByPath;
  Map<String, String> fileStringsByPath;
  final List<({String fileName, int byteCount, bool isMobile})> savedCalls = [];
  final List<({int byteCount, bool raw})> stagedClipboardCalls = [];

  @override
  Future<PickedFilePayload?> pickFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  }) async => nextPickedFile;

  @override
  Future<List<PickedFilePayload>> pickFiles({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool allowMultiple = true,
    bool loadBytes = true,
  }) async => nextPickedFiles;

  @override
  Future<String?> pickDirectory({String? dialogTitle}) async => nextDirectory;

  @override
  Future<String?> saveFileBytes({
    required String fileName,
    required Uint8List bytes,
    required bool isMobile,
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) async {
    savedCalls.add((
      fileName: fileName,
      byteCount: bytes.length,
      isMobile: isMobile,
    ));
    return nextSavedPath;
  }

  @override
  Future<Uint8List?> readFileBytes(String path) async => fileBytesByPath[path];

  @override
  Future<String?> readFileString(String path) async => fileStringsByPath[path];

  @override
  Future<String> stageClipboardTempPng(
    Uint8List bytes, {
    required bool raw,
  }) async {
    stagedClipboardCalls.add((byteCount: bytes.length, raw: raw));
    return '/fake/temp/nai_clipboard_${raw ? 'raw' : 'img'}.png';
  }
}

void main() {
  group('LocalFilePickerService', () {
    test(
      'resolveFileBytes prefers in-memory bytes and falls back to disk path',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('file_gateway_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final service = LocalFilePickerService();
        final diskPath = p.join(tempDir.path, 'sample.bin');
        final diskBytes = Uint8List.fromList([1, 2, 3, 4]);
        await service.writeFileBytes(diskPath, diskBytes);

        final inMemory = Uint8List.fromList([9, 8, 7]);
        expect(
          await service.resolveFileBytes(
            inMemoryBytes: inMemory,
            path: diskPath,
          ),
          equals(inMemory),
        );
        expect(
          await service.resolveFileBytes(
            inMemoryBytes: Uint8List(0),
            path: diskPath,
          ),
          equals(diskBytes),
        );
        expect(
          await service.resolveFileBytes(path: p.join(tempDir.path, 'missing')),
          isNull,
        );
      },
    );

    test('readFileString and writeFileBytes roundtrip UTF-8 content', () async {
      final tempDir = await Directory.systemTemp.createTemp('file_gateway_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final service = LocalFilePickerService();
      final jsonPath = p.join(tempDir.path, 'preset.json');
      const payload = '{"name":"测试预设"}';
      await service.writeFileBytes(
        jsonPath,
        Uint8List.fromList(utf8.encode(payload)),
      );

      expect(await service.readFileString(jsonPath), equals(payload));
      expect(
        await service.readFileString(p.join(tempDir.path, 'nope.json')),
        isNull,
      );
    });

    test(
      'stageClipboardTempPng writes temp PNG and prunes older staged files',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('clip_prune_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final service = LocalFilePickerService(
          getTemporaryDirectoryOverride: () async => tempDir,
        );

        // Seed 3 older staged clipboard PNGs plus an unrelated file.
        for (var i = 0; i < 3; i++) {
          final file = File(
            p.join(tempDir.path, 'nai_clipboard_raw_${1000 + i}.png'),
          );
          await file.writeAsBytes([i]);
          await file.setLastModified(DateTime(2025, 1, 1, 0, 0, i));
        }
        final unrelated = File(p.join(tempDir.path, 'keep_me.png'));
        await unrelated.writeAsBytes([42]);

        final stagedPath = await service.stageClipboardTempPng(
          Uint8List.fromList([137, 80, 78, 71]),
          raw: true,
        );
        // Explicitly await prune to make test deterministic.
        await service.pruneOldClipboardTempFiles(tempDir);

        expect(File(stagedPath).existsSync(), isTrue);
        expect(unrelated.existsSync(), isTrue);
        final remainingClipboardFiles = tempDir
            .listSync()
            .whereType<File>()
            .where((f) => p.basename(f.path).startsWith('nai_clipboard_'))
            .toList();
        expect(remainingClipboardFiles.length, equals(2));
      },
    );
  });

  group('Controller gateway injection', () {
    test(
      'SettingsController delegates preset file pick, read, and save to injected gateway',
      () async {
        final fake = _FakeLocalFilePickerService(
          nextPickedFile: const PickedFilePayload(
            name: 'presets.json',
            path: '/virtual/presets.json',
          ),
          fileStringsByPath: const {'/virtual/presets.json': '{"ok":true}'},
          nextSavedPath: '/virtual/exported.json',
        );
        final controller = SettingsController(filePickerService: fake);
        addTearDown(controller.dispose);

        final picked = await controller.pickLocalFile(
          allowedExtensions: const ['json'],
        );
        expect(picked?.name, equals('presets.json'));
        expect(
          await controller.readLocalFileString(picked!.path!),
          equals('{"ok":true}'),
        );

        final saved = await controller.saveLocalFileBytes(
          fileName: 'agent-preset.json',
          bytes: Uint8List.fromList([1, 2, 3]),
          isMobile: false,
        );
        expect(saved, equals('/virtual/exported.json'));
        expect(fake.savedCalls.single.fileName, equals('agent-preset.json'));
      },
    );

    test(
      'StudioViewModel delegates file pick, read, directory pick, and clipboard staging to injected gateway',
      () async {
        final sampleBytes = Uint8List.fromList([10, 20, 30]);
        final fake = _FakeLocalFilePickerService(
          nextPickedFile: PickedFilePayload(
            name: 'ref.png',
            path: '/virtual/ref.png',
            bytes: sampleBytes,
          ),
          nextPickedFiles: [
            PickedFilePayload(
              name: 'a.png',
              path: '/virtual/a.png',
              bytes: sampleBytes,
            ),
          ],
          nextDirectory: '/virtual/export',
          fileBytesByPath: {'/virtual/pasted.naiv4vibe': sampleBytes},
        );
        final vm = StudioViewModel(filePickerService: fake);
        addTearDown(vm.dispose);

        final picked = await vm.pickLocalFile(allowedExtensions: const ['png']);
        expect(picked?.bytes, equals(sampleBytes));

        final multi = await vm.pickLocalFiles(allowedExtensions: const ['png']);
        expect(multi.length, equals(1));

        expect(await vm.pickLocalDirectory(), equals('/virtual/export'));
        expect(
          await vm.readLocalFileBytes('/virtual/pasted.naiv4vibe'),
          equals(sampleBytes),
        );

        final staged = await vm.stageClipboardTempPng(sampleBytes, raw: true);
        expect(staged, contains('nai_clipboard_raw'));
        expect(fake.stagedClipboardCalls.single.raw, isTrue);
      },
    );
  });
}
