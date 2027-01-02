#!/usr/bin/env python3
"""Unit and git-integration tests for tool/prerelease_guard.py."""

from __future__ import annotations

import json
import pathlib
import subprocess
import tempfile
import unittest

import prerelease_guard


class _TempGitRepo:
    def __init__(self, root: pathlib.Path) -> None:
        self.root = root
        self._git('init', '-b', 'master')
        self._git('config', 'user.email', 'test@example.com')
        self._git('config', 'user.name', 'Test User')

    def _git(self, *args: str) -> str:
        res = subprocess.run(
            ['git', *args],
            cwd=str(self.root),
            capture_output=True,
            text=True,
            check=True,
        )
        return res.stdout.strip()

    def commit_files(self, files: dict[str, str], message: str) -> str:
        for rel, content in files.items():
            path = self.root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding='utf-8')
        self._git('add', '.')
        self._git('commit', '-m', message)
        return self._git('rev-parse', 'HEAD')

    def checkout(self, ref: str) -> None:
        self._git('checkout', '--quiet', ref)


class PrereleaseGuardTests(unittest.TestCase):
    def test_multi_commit_push_detects_intermediate_version_bump(self) -> None:
        """Push A -> B (version bump) -> C (other change) must trigger release."""
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A: baseline',
            )
            _sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B: bump version',
            )
            sha_c = repo.commit_files(
                {'README.md': 'updated docs\n'},
                'C: non-version follow-up in same push',
            )

            ctx = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='1001',
                before_sha=sha_a,
                head_sha=sha_c,
                repo_dir=root,
            )
            self.assertTrue(ctx['version_changed'])
            self.assertEqual(ctx['previous_version'], '1.0.0+1')
            self.assertEqual(ctx['full_version'], '1.0.1+2')
            self.assertEqual(ctx['before_sha'], sha_a)
            self.assertEqual(ctx['head_sha'], sha_c)

            ctx_file = root / 'push-context.json'
            ctx_file.write_text(json.dumps(ctx), encoding='utf-8')

            result = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_c,
                workflow_run_id='1001',
                workflow_run_head_sha=sha_c,
                context_file=ctx_file,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertTrue(result['should_run'])
            self.assertEqual(result['target_sha'], sha_c)
            self.assertEqual(result['version'], '1.0.1')
            self.assertEqual(result['build_number'], 2)

    def test_non_version_push_skips_prerelease(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A: baseline',
            )
            sha_b = repo.commit_files(
                {'README.md': 'docs\n'},
                'B: docs only',
            )
            ctx = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='1002',
                before_sha=sha_a,
                head_sha=sha_b,
                repo_dir=root,
            )
            self.assertFalse(ctx['version_changed'])
            ctx_file = root / 'push-context.json'
            ctx_file.write_text(json.dumps(ctx), encoding='utf-8')

            result = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_b,
                workflow_run_id='1002',
                workflow_run_head_sha=sha_b,
                context_file=ctx_file,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertFalse(result['should_run'])
            self.assertEqual(result['skip_reason'], 'version_unchanged')

    def test_stale_workflow_run_skipped_when_github_sha_differs(self) -> None:
        """If master moved past target_sha, skip to avoid stale build & provenance mismatch."""
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A: baseline',
            )
            sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B: bump 1',
            )
            ctx_b = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='2001',
                before_sha=sha_a,
                head_sha=sha_b,
                repo_dir=root,
            )
            sha_c = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.2+3\n'},
                'C: bump 2',
            )

            # Out-of-order: CI for B completes after master is already at C.
            repo.checkout(sha_b)
            ctx_file = root / 'ctx-b.json'
            ctx_file.write_text(json.dumps(ctx_b), encoding='utf-8')

            result = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_c,
                workflow_run_id='2001',
                workflow_run_head_sha=sha_b,
                context_file=ctx_file,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertFalse(result['should_run'])
            self.assertEqual(
                result['skip_reason'], 'stale_head_provenance_mismatch'
            )

    def test_out_of_order_publish_guard_blocks_tag_rollback(self) -> None:
        """Stale run whose target_sha is an ancestor of existing prerelease tag must not roll back."""
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A: baseline',
            )
            sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B: older release',
            )
            sha_c = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.2+3\n'},
                'C: newer release',
            )

            # B started when master was B (GITHUB_SHA == B), but C already moved tag to C.
            res_rollback = prerelease_guard.check_publish_guard(
                target_sha=sha_b,
                github_sha=sha_b,
                existing_tag_sha=sha_c,
                compare_status='',
                repo_dir=root,
            )
            self.assertFalse(res_rollback['can_publish'])
            self.assertEqual(res_rollback['reason'], 'stale_tag_rollback')

            # Fast-forward A -> C is allowed.
            res_ff = prerelease_guard.check_publish_guard(
                target_sha=sha_c,
                github_sha=sha_c,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertTrue(res_ff['can_publish'])
            self.assertEqual(res_ff['reason'], 'fast_forward')

            # Re-publishing same commit C -> C is allowed.
            res_same = prerelease_guard.check_publish_guard(
                target_sha=sha_c,
                github_sha=sha_c,
                existing_tag_sha=sha_c,
                compare_status='',
                repo_dir=root,
            )
            self.assertTrue(res_same['can_publish'])
            self.assertEqual(res_same['reason'], 'same_commit')

            # First publish with no existing tag is allowed.
            res_new = prerelease_guard.check_publish_guard(
                target_sha=sha_c,
                github_sha=sha_c,
                existing_tag_sha='',
                compare_status='',
                repo_dir=root,
            )
            self.assertTrue(res_new['can_publish'])
            self.assertEqual(res_new['reason'], 'new_tag')

    def test_publish_guard_fails_closed_on_provenance_sha_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A',
            )
            sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B',
            )
            with self.assertRaisesRegex(ValueError, 'Provenance SHA mismatch'):
                prerelease_guard.check_publish_guard(
                    target_sha=sha_a,
                    github_sha=sha_b,
                    existing_tag_sha='',
                    compare_status='',
                    repo_dir=root,
                )

    def test_evaluate_prerelease_rejects_mismatched_context_binding(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A',
            )
            sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B',
            )
            ctx = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='3001',
                before_sha=sha_a,
                head_sha=sha_b,
                repo_dir=root,
            )
            ctx_file = root / 'ctx.json'
            ctx_file.write_text(json.dumps(ctx), encoding='utf-8')

            with self.assertRaisesRegex(ValueError, 'ci_run_id'):
                prerelease_guard.evaluate_prerelease(
                    event_name='workflow_run',
                    github_sha=sha_b,
                    workflow_run_id='9999',
                    workflow_run_head_sha=sha_b,
                    context_file=ctx_file,
                    existing_tag_sha='',
                    compare_status='',
                    repo_dir=root,
                )

    def test_compare_status_fallback_when_existing_tag_not_in_local_git(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A',
            )
            fake_remote_sha = 'deadbeef' * 5

            allowed, reason = prerelease_guard.evaluate_tag_update(
                existing_tag_sha=fake_remote_sha,
                target_sha=sha_a,
                repo_dir=root,
                compare_status='ahead',
            )
            self.assertFalse(allowed)
            self.assertEqual(reason, 'stale_tag_rollback')

            allowed_ff, reason_ff = prerelease_guard.evaluate_tag_update(
                existing_tag_sha=fake_remote_sha,
                target_sha=sha_a,
                repo_dir=root,
                compare_status='behind',
            )
            self.assertTrue(allowed_ff)
            self.assertEqual(reason_ff, 'fast_forward')

    def test_workflow_dispatch_and_cli_github_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 2.0.0+10\n'},
                'A: release',
            )
            gh_out = root / 'github_output.txt'
            rc = prerelease_guard.main(
                [
                    'evaluate-prerelease',
                    '--event-name',
                    'workflow_dispatch',
                    '--github-sha',
                    sha_a,
                    '--repo-dir',
                    str(root),
                    '--github-output',
                    str(gh_out),
                ]
            )
            self.assertEqual(rc, 0)
            outputs = dict(
                line.split('=', 1)
                for line in gh_out.read_text(encoding='utf-8').splitlines()
                if '=' in line
            )
            self.assertEqual(outputs['version'], '2.0.0')
            self.assertEqual(outputs['build_number'], '10')
            self.assertEqual(outputs['should_run'], 'true')
            self.assertEqual(outputs['target_sha'], sha_a)

    def test_missing_context_file_fails_closed_for_workflow_run(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A',
            )
            with self.assertRaisesRegex(ValueError, 'Missing required CI push context'):
                prerelease_guard.evaluate_prerelease(
                    event_name='workflow_run',
                    github_sha=sha_a,
                    workflow_run_id='100',
                    workflow_run_head_sha=sha_a,
                    context_file=root / 'does-not-exist.json',
                    existing_tag_sha='',
                    compare_status='',
                    repo_dir=root,
                )


if __name__ == '__main__':
    unittest.main()
