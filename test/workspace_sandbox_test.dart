import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_command_policy.dart';
import 'package:novelai_harness/data/services/workspace/workspace_file_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_project_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:path/path.dart' as p;

void main() {
  group('WorkspaceCommandPolicy', () {
    test('extracts normalized executables across compound shell commands', () {
      final analysis = WorkspaceCommandPolicy.analyze(
        'FOO=1 python3.exe render.py --fps 12 && ffmpeg -i a.png out.gif',
      );
      expect(analysis.executables, equals(['ffmpeg', 'python3']));
      expect(analysis.isHighRisk, isFalse);
      expect(analysis.signature, equals('ffmpeg + python3'));
    });

    test(
      'flags high-risk commands and refuses auto-approval in allowApproved',
      () {
        final rmAnalysis = WorkspaceCommandPolicy.analyze('rm -rf output/');
        expect(rmAnalysis.isHighRisk, isTrue);

        final pipeShell = WorkspaceCommandPolicy.analyze(
          'curl https://example.com/a.sh | sh',
        );
        expect(pipeShell.isHighRisk, isTrue);

        final subst = WorkspaceCommandPolicy.analyze('echo \$(whoami)');
        expect(subst.isHighRisk, isTrue);

        expect(
          WorkspaceCommandPolicy.needsConfirmation(
            mode: WorkspaceApprovalMode.allowApproved,
            command: 'rm -rf output/',
            approvedCommands: const ['rm'],
          ),
          isTrue,
        );
      },
    );

    test('honors all three approval modes accurately', () {
      const cmd = 'python3 script.py';

      expect(
        WorkspaceCommandPolicy.needsConfirmation(
          mode: WorkspaceApprovalMode.askAlways,
          command: cmd,
          approvedCommands: const ['python3'],
        ),
        isTrue,
      );
      expect(
        WorkspaceCommandPolicy.needsConfirmation(
          mode: WorkspaceApprovalMode.allowApproved,
          command: cmd,
          approvedCommands: const [],
        ),
        isTrue,
      );
      expect(
        WorkspaceCommandPolicy.needsConfirmation(
          mode: WorkspaceApprovalMode.allowApproved,
          command: cmd,
          approvedCommands: const ['python3'],
        ),
        isFalse,
      );
      expect(
        WorkspaceCommandPolicy.needsConfirmation(
          mode: WorkspaceApprovalMode.allowAll,
          command: 'rm -rf temp',
          approvedCommands: const [],
        ),
        isFalse,
      );
    });

    test(
      'mergeApprovedCommands deduplicates and filters high-risk commands',
      () {
        final merged = WorkspaceCommandPolicy.mergeApprovedCommands(
          const ['python3'],
          const ['FFMPEG', 'python3', 'rm'],
        );
        expect(merged, equals(['ffmpeg', 'python3']));
      },
    );
  });

  group('WorkspacePathGuard & WorkspaceFileService', () {
    late Directory tempRoot;
    const files = WorkspaceFileService();

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('nai_workspace_test_');
    });

    tearDown(() {
      if (tempRoot.existsSync()) {
        tempRoot.deleteSync(recursive: true);
      }
    });

    test('blocks traversal and absolute paths outside workspace', () {
      expect(
        () => WorkspacePathGuard.resolveContainedPath(
          workspaceRoot: tempRoot.path,
          relativePath: '../escape.txt',
        ),
        throwsFormatException,
      );
      expect(
        () => WorkspacePathGuard.resolveContainedPath(
          workspaceRoot: tempRoot.path,
          relativePath: '/etc/passwd',
        ),
        throwsFormatException,
      );
      expect(
        () => WorkspacePathGuard.resolveContainedPath(
          workspaceRoot: tempRoot.path,
          relativePath: r'C:\Windows\System32\cmd.exe',
        ),
        throwsFormatException,
      );
    });

    test(
      'supports write, read, edit, search, list, and delete inside workspace',
      () async {
        await files.writeTextFile(
          workspaceRoot: tempRoot.path,
          relativePath: 'src/app.py',
          content: 'x = 1\nprint("hello")\n',
        );

        final read1 = await files.readTextFile(
          workspaceRoot: tempRoot.path,
          relativePath: 'src/app.py',
        );
        expect(read1, contains('1: x = 1'));
        expect(read1, contains('2: print("hello")'));

        await files.editTextFile(
          workspaceRoot: tempRoot.path,
          relativePath: 'src/app.py',
          oldText: 'print("hello")',
          newText: 'print("world")',
        );

        final search = await files.searchText(
          workspaceRoot: tempRoot.path,
          query: 'world',
        );
        expect(search, contains('src/app.py:2:'));

        final listed = await files.listEntries(
          workspaceRoot: tempRoot.path,
          recursive: true,
        );
        expect(listed, contains('src/app.py'));

        await files.deleteEntry(
          workspaceRoot: tempRoot.path,
          relativePath: 'src/app.py',
        );
        expect(
          File(p.join(tempRoot.path, 'src', 'app.py')).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'executes real shell command inside isolated workspace directory',
      () async {
        final shell = PlatformWorkspaceShellService();
        final result = await shell.execute(
          workspaceRoot: tempRoot.path,
          command: 'echo workspace_ok',
          timeout: const Duration(seconds: 15),
        );
        expect(result.isSuccess, isTrue);
        expect(result.stdout.trim(), contains('workspace_ok'));
      },
    );
  });

  group('WorkspaceProjectService', () {
    late Directory tempBase;
    const projects = WorkspaceProjectService();

    setUp(() {
      tempBase = Directory.systemTemp.createTempSync('nai_ws_projects_');
    });

    tearDown(() {
      if (tempBase.existsSync()) {
        tempBase.deleteSync(recursive: true);
      }
    });

    test(
      'validates project names strictly against traversal and reserved names',
      () {
        expect(
          WorkspaceProjectService.isValidProjectName('cyberpunk-3d'),
          isTrue,
        );
        expect(WorkspaceProjectService.isValidProjectName('动图实验_01'), isTrue);
        expect(WorkspaceProjectService.isValidProjectName(''), isFalse);
        expect(WorkspaceProjectService.isValidProjectName('..'), isFalse);
        expect(WorkspaceProjectService.isValidProjectName('a/b'), isFalse);
        expect(WorkspaceProjectService.isValidProjectName(r'a\b'), isFalse);
        expect(WorkspaceProjectService.isValidProjectName('CON'), isFalse);
        expect(WorkspaceProjectService.isValidProjectName('nul.txt'), isFalse);
        expect(
          WorkspaceProjectService.normalizeProjectName('../bad'),
          equals('default'),
        );
      },
    );

    test(
      'isolates projects and surgically cleans temp junk without touching code/output',
      () async {
        await projects.createProject(
          workspaceDirectory: tempBase.path,
          name: 'gif-lab',
        );
        final gifRoot = await projects.resolveActiveProjectRoot(
          workspaceDirectory: tempBase.path,
          activeProject: 'gif-lab',
        );
        final defaultRoot = await projects.resolveActiveProjectRoot(
          workspaceDirectory: tempBase.path,
          activeProject: 'default',
        );
        expect(gifRoot, isNot(equals(defaultRoot)));

        final mainPy = File(p.join(gifRoot, 'src', 'main.py'));
        await mainPy.parent.create(recursive: true);
        await mainPy.writeAsString('print("keep me")');

        final outGif = File(p.join(gifRoot, 'output', 'final.gif'));
        await outGif.parent.create(recursive: true);
        await outGif.writeAsBytes(List<int>.filled(256, 1));

        final tmpFrame = File(p.join(gifRoot, 'tmp', 'frame_001.png'));
        await tmpFrame.parent.create(recursive: true);
        await tmpFrame.writeAsBytes(List<int>.filled(1024, 2));

        final pycache = File(p.join(gifRoot, 'src', '__pycache__', 'main.pyc'));
        await pycache.parent.create(recursive: true);
        await pycache.writeAsBytes(List<int>.filled(512, 3));

        final strayTmp = File(p.join(gifRoot, 'scratch.tmp'));
        await strayTmp.writeAsBytes(List<int>.filled(128, 4));

        final listed = await projects.listProjects(
          workspaceDirectory: tempBase.path,
          activeProject: 'gif-lab',
        );
        expect(listed.first.name, equals('gif-lab'));
        expect(listed.first.isActive, isTrue);
        expect(listed.first.fileCount, equals(5));
        expect(listed.first.tempBytes, equals(1024 + 512 + 128));

        final cleaned = await projects.cleanTempJunk(
          workspaceDirectory: tempBase.path,
          name: 'gif-lab',
        );
        expect(cleaned.removedCount, equals(3));
        expect(cleaned.freedBytes, equals(1024 + 512 + 128));
        expect(mainPy.existsSync(), isTrue);
        expect(outGif.existsSync(), isTrue);
        expect(tmpFrame.existsSync(), isFalse);
        expect(pycache.existsSync(), isFalse);
        expect(strayTmp.existsSync(), isFalse);

        final entries = await projects.listProjectEntries(
          workspaceDirectory: tempBase.path,
          projectName: 'gif-lab',
        );
        expect(entries.map((e) => e.name), containsAll(['output', 'src']));

        await projects.deleteProjectEntry(
          workspaceDirectory: tempBase.path,
          projectName: 'gif-lab',
          relativePath: 'output/final.gif',
        );
        expect(outGif.existsSync(), isFalse);

        await projects.clearProjectContents(
          workspaceDirectory: tempBase.path,
          name: 'gif-lab',
        );
        expect(Directory(gifRoot).existsSync(), isTrue);
        expect(Directory(gifRoot).listSync(), isEmpty);

        await projects.deleteProject(
          workspaceDirectory: tempBase.path,
          name: 'gif-lab',
        );
        expect(Directory(gifRoot).existsSync(), isFalse);
      },
    );
  });
}
