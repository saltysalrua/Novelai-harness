#!/usr/bin/env python3
"""Unit tests for tool/workflow_lint.py using only the Python standard library."""

from __future__ import annotations

import contextlib
import io
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock

import workflow_lint


class FallbackParserTests(unittest.TestCase):
    def test_nested_env_and_with_keys_do_not_shadow_step_fields(self) -> None:
        yaml_text = """\
name: Shadow test
runs:
  using: composite
  steps:
    - name: Real step
      shell: bash
      env:
        shell: pwsh
        name: Fake step
        run: echo fake
      with:
        shell: cmd
      run: |
        echo "$FOO"
"""
        steps = workflow_lint._parse_steps_fallback(yaml_text)
        self.assertEqual(len(steps), 1)
        self.assertEqual(steps[0]['name'], 'Real step')
        self.assertEqual(steps[0]['shell'], 'bash')
        self.assertEqual(steps[0]['run'], 'echo "$FOO"\n')

    def test_extra_spaces_after_dash_and_block_scalars(self) -> None:
        yaml_text = """\
name: Indentation and folding test
runs:
  using: composite
  steps:
    -   name: Folded step
        shell: bash --noprofile --norc {0}
        env:
          shell: pwsh
        run: >-
          echo hello
          world
    -
      name: Dash on own line
      shell: sh
      run: "echo single"
"""
        steps = workflow_lint._parse_steps_fallback(yaml_text)
        self.assertEqual(len(steps), 2)
        self.assertEqual(steps[0]['name'], 'Folded step')
        self.assertEqual(steps[0]['shell'], 'bash --noprofile --norc {0}')
        self.assertEqual(steps[0]['run'], 'echo hello world\n')
        self.assertEqual(steps[1]['name'], 'Dash on own line')
        self.assertEqual(steps[1]['shell'], 'sh')
        self.assertEqual(steps[1]['run'], 'echo single\n')


class ShellDialectAndLintTests(unittest.TestCase):
    def test_resolve_shell_dialect(self) -> None:
        self.assertIsNone(workflow_lint._resolve_shell_dialect(None))
        self.assertIsNone(workflow_lint._resolve_shell_dialect(''))
        self.assertIsNone(workflow_lint._resolve_shell_dialect('   '))
        self.assertIsNone(workflow_lint._resolve_shell_dialect('pwsh'))
        self.assertIsNone(workflow_lint._resolve_shell_dialect('python'))
        self.assertEqual(workflow_lint._resolve_shell_dialect('bash'), 'bash')
        self.assertEqual(
            workflow_lint._resolve_shell_dialect('/bin/bash --noprofile --norc {0}'),
            'bash',
        )
        self.assertEqual(workflow_lint._resolve_shell_dialect('sh -e {0}'), 'sh')

    def test_missing_or_blank_shell_fails_lint(self) -> None:
        yaml_text = """\
name: Missing shell test
runs:
  using: composite
  steps:
    - name: Omitted shell
      run: echo "hi"
    - name: Blank shell
      shell: "   "
      run: echo "hi"
"""
        with tempfile.TemporaryDirectory() as tmp:
            action_file = pathlib.Path(tmp) / 'action.yml'
            action_file.write_text(yaml_text, encoding='utf-8')
            stderr_buf = io.StringIO()
            with (
                contextlib.redirect_stderr(stderr_buf),
                mock.patch.object(workflow_lint.subprocess, 'run') as mock_run,
            ):
                ok = workflow_lint.lint_action_file(action_file)
                self.assertFalse(ok)
                mock_run.assert_not_called()
            stderr_out = stderr_buf.getvalue()
            self.assertIn('Omitted shell', stderr_out)
            self.assertIn('Blank shell', stderr_out)

    def test_non_posix_shell_is_skipped_and_posix_shell_invokes_shellcheck(self) -> None:
        yaml_text = """\
name: Mixed shells
runs:
  using: composite
  steps:
    - name: PowerShell step
      shell: pwsh
      run: Write-Host "ok"
    - name: Bash step
      shell: bash --noprofile --norc {0}
      env:
        shell: pwsh
      run: |
        set -euo pipefail
        echo "ok"
"""
        with tempfile.TemporaryDirectory() as tmp:
            action_file = pathlib.Path(tmp) / 'action.yml'
            action_file.write_text(yaml_text, encoding='utf-8')
            fake_ok = subprocess.CompletedProcess(args=['shellcheck'], returncode=0)
            with mock.patch.object(
                workflow_lint.subprocess,
                'run',
                return_value=fake_ok,
            ) as mock_run:
                ok = workflow_lint.lint_action_file(action_file)
                self.assertTrue(ok)
                mock_run.assert_called_once()
                called_args = mock_run.call_args.args[0]
                self.assertEqual(called_args, ['shellcheck', '-s', 'bash', '-'])


class DiscoveryTests(unittest.TestCase):
    def test_discover_action_files_finds_yaml_and_nested_actions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp) / '.github' / 'actions'
            files = [
                root / 'alpha' / 'action.yml',
                root / 'beta' / 'action.yaml',
                root / 'nested' / 'sub' / 'action.yml',
                root / 'nested' / 'sub2' / 'action.yaml',
            ]
            for path in files:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('name: test\n', encoding='utf-8')
            (root / 'ignore' / 'other.yml').parent.mkdir(parents=True, exist_ok=True)
            (root / 'ignore' / 'other.yml').write_text('name: ignore\n', encoding='utf-8')

            discovered = workflow_lint.discover_action_files(root)
            self.assertEqual(discovered, sorted(files))


if __name__ == '__main__':
    unittest.main()
