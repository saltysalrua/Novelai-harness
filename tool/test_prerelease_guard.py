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

    def test_cross_push_docs_followup_inherits_unpublished_version_with_full_verify(
        self,
    ) -> None:
        """A (1.0.0+1, tagged) -> push B (1.0.1+2) -> push C (docs-only, 1.0.1+2) before B finishes.

        B is skipped due to stale GITHUB_SHA (C); C inherits the unpublished 1.0.1+2
        version, forces full verification (require_verify=True) so docs-only CI does not
        substitute for full checks, publishes once, and moves the rolling tag A -> C.
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A: published 1.0.0+1',
            )
            sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B: push 1 bumps version to 1.0.1+2',
            )
            ctx_b = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='4001',
                before_sha=sha_a,
                head_sha=sha_b,
                repo_dir=root,
                verify_docs_only=False,
                verify_ran_flutter=True,
                verify_ran_static_checks=True,
            )
            self.assertTrue(ctx_b['version_changed'])

            sha_c = repo.commit_files(
                {'README.md': 'clarify release notes\n'},
                'C: push 2 docs-only while still at 1.0.1+2',
            )
            ctx_c = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='4002',
                before_sha=sha_b,
                head_sha=sha_c,
                repo_dir=root,
                verify_docs_only=True,
                verify_ran_flutter=False,
                verify_ran_static_checks=False,
            )
            self.assertFalse(ctx_c['version_changed'])

            ctx_b_file = root / 'ctx-b.json'
            ctx_c_file = root / 'ctx-c.json'
            ctx_b_file.write_text(json.dumps(ctx_b), encoding='utf-8')
            ctx_c_file.write_text(json.dumps(ctx_c), encoding='utf-8')

            # Both workflow_run evaluations see default-branch GITHUB_SHA == sha_c.
            repo.checkout(sha_b)
            res_b = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_c,
                workflow_run_id='4001',
                workflow_run_head_sha=sha_b,
                context_file=ctx_b_file,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertFalse(res_b['should_run'])
            self.assertEqual(
                res_b['skip_reason'], 'stale_head_provenance_mismatch'
            )

            repo.checkout(sha_c)
            res_c = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_c,
                workflow_run_id='4002',
                workflow_run_head_sha=sha_c,
                context_file=ctx_c_file,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertTrue(res_c['should_run'])
            self.assertEqual(res_c['target_sha'], sha_c)
            self.assertEqual(
                res_c['trigger_reason'], 'unpublished_version_inherited'
            )
            self.assertTrue(res_c['require_verify'])

            # C publishes once and advances rolling tag A -> C.
            pub_c = prerelease_guard.check_publish_guard(
                target_sha=sha_c,
                github_sha=sha_c,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
                trigger_reason=res_c['trigger_reason'],
                target_version=res_c['full_version'],
            )
            self.assertTrue(pub_c['can_publish'])
            self.assertEqual(pub_c['reason'], 'fast_forward')

            # If a later docs-only push D arrives after C already published 1.0.1+2,
            # D must be skipped because existing_tag_sha (C) already has 1.0.1+2.
            repo.checkout('master')
            sha_d = repo.commit_files(
                {'README.md': 'another docs edit\n'},
                'D: docs edit after 1.0.1+2 published',
            )
            ctx_d = prerelease_guard.build_push_context(
                event_name='push',
                ref='refs/heads/master',
                ci_run_id='4003',
                before_sha=sha_c,
                head_sha=sha_d,
                repo_dir=root,
                verify_docs_only=True,
                verify_ran_flutter=False,
                verify_ran_static_checks=False,
            )
            ctx_d_file = root / 'ctx-d.json'
            ctx_d_file.write_text(json.dumps(ctx_d), encoding='utf-8')
            res_d = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_d,
                workflow_run_id='4003',
                workflow_run_head_sha=sha_d,
                context_file=ctx_d_file,
                existing_tag_sha=sha_c,
                compare_status='',
                repo_dir=root,
            )
            self.assertFalse(res_d['should_run'])
            self.assertEqual(res_d['skip_reason'], 'version_unchanged')

    def test_cross_push_concurrent_publish_guard_prevents_double_publish_and_rollback(
        self,
    ) -> None:
        """If B and C both entered build before tag moved, publish guard publishes once with no rollback."""
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = _TempGitRepo(root)
            _sha_a = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.0+1\n'},
                'A: 1.0.0+1',
            )
            sha_b = repo.commit_files(
                {'pubspec.yaml': 'name: app\nversion: 1.0.1+2\n'},
                'B: 1.0.1+2',
            )
            sha_c = repo.commit_files(
                {'README.md': 'docs\n'},
                'C: docs on 1.0.1+2',
            )

            # Ordering 1: B published first (tag -> B); C (inherited) must skip as already published.
            pub_c_after_b = prerelease_guard.check_publish_guard(
                target_sha=sha_c,
                github_sha=sha_c,
                existing_tag_sha=sha_b,
                compare_status='',
                repo_dir=root,
                trigger_reason='unpublished_version_inherited',
                target_version='1.0.1+2',
            )
            self.assertFalse(pub_c_after_b['can_publish'])
            self.assertEqual(
                pub_c_after_b['reason'], 'version_already_published'
            )

            # Ordering 2: C published first (tag -> C); B must be blocked from rolling back tag to B.
            pub_b_after_c = prerelease_guard.check_publish_guard(
                target_sha=sha_b,
                github_sha=sha_b,
                existing_tag_sha=sha_c,
                compare_status='',
                repo_dir=root,
                trigger_reason='version_changed',
                target_version='1.0.1+2',
            )
            self.assertFalse(pub_b_after_c['can_publish'])
            self.assertEqual(pub_b_after_c['reason'], 'stale_tag_rollback')

    def test_version_changed_with_docs_only_ci_forces_require_verify(
        self,
    ) -> None:
        """Defense-in-depth: even if version_changed=True, incomplete CI forces require_verify=True."""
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
                ci_run_id='5001',
                before_sha=sha_a,
                head_sha=sha_b,
                repo_dir=root,
                verify_docs_only=True,
                verify_ran_flutter=False,
                verify_ran_static_checks=False,
            )
            ctx_file = root / 'ctx.json'
            ctx_file.write_text(json.dumps(ctx), encoding='utf-8')

            res = prerelease_guard.evaluate_prerelease(
                event_name='workflow_run',
                github_sha=sha_b,
                workflow_run_id='5001',
                workflow_run_head_sha=sha_b,
                context_file=ctx_file,
                existing_tag_sha=sha_a,
                compare_status='',
                repo_dir=root,
            )
            self.assertTrue(res['should_run'])
            self.assertTrue(res['require_verify'])
            self.assertEqual(res['trigger_reason'], 'version_changed')


if __name__ == '__main__':
    unittest.main()
