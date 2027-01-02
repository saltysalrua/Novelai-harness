#!/usr/bin/env python3
"""Guard helpers for SaltToast's CI -> Pre-release workflow_run pipeline.

Provides three subcommands:
  - record-push-context: Called by CI on push to refs/heads/master after
    verification passes. Compares before_sha..head_sha pubspec.yaml versions
    and writes a JSON artifact binding the verified commit and version delta.
  - evaluate-prerelease: Called by Pre-release's check job. Verifies the
    CI push-context artifact (for workflow_run), enforces provenance alignment
    (target_sha == GITHUB_SHA), and skips stale runs that would roll back the
    rolling prerelease tag.
  - check-publish-guard: Called by Pre-release's publish-prerelease job inside
    the serialized prerelease-publish concurrency group. Re-verifies provenance
    SHA alignment (fail-closed) and ensures the rolling prerelease tag is never
    moved backwards to an ancestor commit.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys
from typing import Any

VERSION_RE = re.compile(
    r'^version:\s*[\'"]?([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)\+([0-9]+)[\'"]?\s*(?:#.*)?$',
    re.MULTILINE,
)
ZERO_SHA = '0000000000000000000000000000000000000000'
EXPECTED_REF = 'refs/heads/master'


def parse_pubspec_version(text: str) -> tuple[str, int, str]:
    match = VERSION_RE.search(text)
    if match is None:
        raise ValueError(
            'Expected version with build number (x.y.z+N) in pubspec.yaml'
        )
    version = match.group(1)
    build_number = int(match.group(2))
    if build_number <= 0:
        raise ValueError(
            'Build number in pubspec.yaml must be a positive integer'
        )
    return version, build_number, f'{version}+{build_number}'


def _run_git(
    args: list[str],
    repo_dir: pathlib.Path,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ['git', *args],
        cwd=str(repo_dir),
        capture_output=True,
        text=True,
        check=False,
    )


def _git_commit_exists(sha: str, repo_dir: pathlib.Path) -> bool:
    if not sha:
        return False
    res = _run_git(['cat-file', '-e', f'{sha}^{{commit}}'], repo_dir)
    return res.returncode == 0


def _git_is_ancestor(
    ancestor: str,
    descendant: str,
    repo_dir: pathlib.Path,
) -> bool:
    res = _run_git(
        ['merge-base', '--is-ancestor', ancestor, descendant],
        repo_dir,
    )
    if res.returncode == 0:
        return True
    if res.returncode == 1:
        return False
    detail = res.stderr.strip() or res.stdout.strip() or f'exit {res.returncode}'
    raise RuntimeError(
        f'git merge-base --is-ancestor {ancestor} {descendant} failed: {detail}'
    )


def _parse_optional_bool(value: Any) -> bool | None:
    if value is None:
        return None
    if isinstance(value, bool):
        return value
    cleaned = str(value).strip().lower()
    if not cleaned:
        return None
    if cleaned == 'true':
        return True
    if cleaned == 'false':
        return False
    raise ValueError(f'Expected boolean string (true/false/empty), got {value!r}')


def read_commit_pubspec_version(
    commit_sha: str,
    repo_dir: pathlib.Path,
    pubspec_relpath: str = 'pubspec.yaml',
) -> str | None:
    """Return full version (x.y.z+N) from commit_sha:pubspec.yaml, or None."""
    sha = commit_sha.strip()
    if not sha or sha == ZERO_SHA:
        return None
    res = _run_git(['show', f'{sha}:{pubspec_relpath}'], repo_dir)
    if res.returncode != 0:
        return None
    try:
        _, _, full_version = parse_pubspec_version(res.stdout)
    except ValueError:
        return None
    return full_version


def compare_version_since_before(
    before_sha: str,
    full_version: str,
    repo_dir: pathlib.Path,
    pubspec_relpath: str = 'pubspec.yaml',
) -> tuple[bool, str | None, str]:
    """Return (version_changed, previous_full_version, reason)."""
    before = before_sha.strip()
    if not before or before == ZERO_SHA:
        return True, None, 'initial_or_synthetic_before'

    prev = _run_git(['show', f'{before}:{pubspec_relpath}'], repo_dir)
    if prev.returncode != 0:
        return True, None, 'unreadable_before_pubspec'

    try:
        _, _, prev_full_version = parse_pubspec_version(prev.stdout)
    except ValueError:
        return True, None, 'unparseable_before_pubspec'

    if prev_full_version == full_version:
        return False, prev_full_version, 'version_unchanged'
    return True, prev_full_version, 'version_changed'


def evaluate_tag_update(
    existing_tag_sha: str,
    target_sha: str,
    repo_dir: pathlib.Path,
    compare_status: str = '',
) -> tuple[bool, str]:
    """Check whether moving rolling tag from existing_tag_sha to target_sha is safe.

    Returns (allowed, reason).
    """
    existing = existing_tag_sha.strip()
    target = target_sha.strip()
    if not target:
        raise ValueError('target_sha must not be empty')
    if not existing:
        return True, 'new_tag'
    if existing == target:
        return True, 'same_commit'

    if _git_commit_exists(existing, repo_dir) and _git_commit_exists(
        target, repo_dir
    ):
        if _git_is_ancestor(target, existing, repo_dir):
            return False, 'stale_tag_rollback'
        if _git_is_ancestor(existing, target, repo_dir):
            return True, 'fast_forward'
        return False, 'diverged_tag'

    status = compare_status.strip().lower()
    if status == 'ahead':
        return False, 'stale_tag_rollback'
    if status == 'identical':
        return True, 'same_commit'
    if status == 'behind':
        return True, 'fast_forward'
    if status == 'diverged':
        return False, 'diverged_tag'

    raise RuntimeError(
        f'Unable to determine ancestry between target_sha={target} and '
        f'existing_tag_sha={existing} (compare_status={compare_status!r})'
    )


def build_push_context(
    *,
    event_name: str,
    ref: str,
    ci_run_id: str,
    before_sha: str,
    head_sha: str,
    repo_dir: pathlib.Path,
    pubspec_relpath: str = 'pubspec.yaml',
    verify_docs_only: bool | str | None = None,
    verify_ran_flutter: bool | str | None = None,
    verify_ran_static_checks: bool | str | None = None,
) -> dict[str, Any]:
    if event_name != 'push':
        raise ValueError(f'Expected push event, got {event_name!r}')
    if ref != EXPECTED_REF:
        raise ValueError(f'Expected ref {EXPECTED_REF!r}, got {ref!r}')
    ci_run_id_clean = str(ci_run_id).strip()
    if not ci_run_id_clean:
        raise ValueError('ci_run_id must not be empty')
    head_clean = head_sha.strip()
    if not head_clean:
        raise ValueError('head_sha must not be empty')

    pubspec_path = repo_dir / pubspec_relpath
    version, build_number, full_version = parse_pubspec_version(
        pubspec_path.read_text(encoding='utf-8')
    )
    version_changed, previous_version, reason = compare_version_since_before(
        before_sha=before_sha,
        full_version=full_version,
        repo_dir=repo_dir,
        pubspec_relpath=pubspec_relpath,
    )
    return {
        'schema_version': 1,
        'event_name': event_name,
        'ref': ref,
        'ci_run_id': ci_run_id_clean,
        'before_sha': before_sha.strip(),
        'head_sha': head_clean,
        'version': version,
        'build_number': build_number,
        'full_version': full_version,
        'previous_version': previous_version,
        'version_changed': version_changed,
        'reason': reason,
        'verify_docs_only': _parse_optional_bool(verify_docs_only),
        'verify_ran_flutter': _parse_optional_bool(verify_ran_flutter),
        'verify_ran_static_checks': _parse_optional_bool(
            verify_ran_static_checks
        ),
    }


def evaluate_prerelease(
    *,
    event_name: str,
    github_sha: str,
    workflow_run_id: str,
    workflow_run_head_sha: str,
    context_file: pathlib.Path | None,
    existing_tag_sha: str,
    compare_status: str,
    repo_dir: pathlib.Path,
    pubspec_relpath: str = 'pubspec.yaml',
) -> dict[str, Any]:
    github_sha_clean = github_sha.strip()
    if event_name == 'workflow_run':
        target_sha = workflow_run_head_sha.strip()
    else:
        target_sha = github_sha_clean

    if not target_sha:
        raise ValueError('Failed to resolve target_sha for pre-release workflow')

    pubspec_path = repo_dir / pubspec_relpath
    version, build_number, full_version = parse_pubspec_version(
        pubspec_path.read_text(encoding='utf-8')
    )

    head_res = _run_git(['rev-parse', 'HEAD'], repo_dir)
    if head_res.returncode == 0:
        checked_out = head_res.stdout.strip()
        if checked_out and checked_out != target_sha:
            raise ValueError(
                f'Checked-out HEAD ({checked_out}) does not match target_sha ({target_sha})'
            )

    should_run = True
    skip_reason = 'ok'
    trigger_reason = ''
    require_verify = False

    if event_name == 'workflow_run':
        if context_file is None or not context_file.is_file():
            raise ValueError(
                'Missing required CI push context artifact for workflow_run'
            )
        try:
            ctx = json.loads(context_file.read_text(encoding='utf-8'))
        except json.JSONDecodeError as exc:
            raise ValueError(
                f'Invalid JSON in CI push context artifact: {exc}'
            ) from exc
        if not isinstance(ctx, dict):
            raise ValueError('CI push context artifact must be a JSON object')

        if ctx.get('event_name') != 'push':
            raise ValueError(
                f'CI push context event_name mismatch: {ctx.get("event_name")!r}'
            )
        if ctx.get('ref') != EXPECTED_REF:
            raise ValueError(
                f'CI push context ref mismatch: {ctx.get("ref")!r}'
            )
        if str(ctx.get('ci_run_id', '')).strip() != str(workflow_run_id).strip():
            raise ValueError(
                f'CI push context ci_run_id ({ctx.get("ci_run_id")!r}) does not '
                f'match workflow_run.id ({workflow_run_id!r})'
            )
        if str(ctx.get('head_sha', '')).strip() != target_sha:
            raise ValueError(
                f'CI push context head_sha ({ctx.get("head_sha")!r}) does not '
                f'match workflow_run.head_sha ({target_sha!r})'
            )
        if (
            ctx.get('version') != version
            or int(ctx.get('build_number', -1)) != build_number
        ):
            raise ValueError(
                f'CI push context version ({ctx.get("version")}+{ctx.get("build_number")}) '
                f'does not match pubspec.yaml ({full_version})'
            )

        version_changed = bool(ctx.get('version_changed', False))
        verify_docs_only = _parse_optional_bool(ctx.get('verify_docs_only'))
        verify_ran_flutter = _parse_optional_bool(ctx.get('verify_ran_flutter'))
        verify_ran_static_checks = _parse_optional_bool(
            ctx.get('verify_ran_static_checks')
        )

        if not github_sha_clean or target_sha != github_sha_clean:
            should_run = False
            skip_reason = (
                'stale_head_provenance_mismatch'
                if version_changed
                else 'version_unchanged'
            )
        else:
            allowed, tag_reason = evaluate_tag_update(
                existing_tag_sha=existing_tag_sha,
                target_sha=target_sha,
                repo_dir=repo_dir,
                compare_status=compare_status,
            )
            if not allowed:
                should_run = False
                skip_reason = tag_reason
            elif version_changed:
                should_run = True
                skip_reason = 'ok'
                trigger_reason = 'version_changed'
                require_verify = (
                    verify_docs_only is True
                    or verify_ran_flutter is False
                    or verify_ran_static_checks is False
                )
            else:
                tag_version = (
                    read_commit_pubspec_version(
                        existing_tag_sha,
                        repo_dir,
                        pubspec_relpath=pubspec_relpath,
                    )
                    if tag_reason == 'fast_forward'
                    else None
                )
                if tag_version is not None and tag_version != full_version:
                    should_run = True
                    skip_reason = 'unpublished_version_inherited'
                    trigger_reason = 'unpublished_version_inherited'
                    require_verify = True
                else:
                    should_run = False
                    skip_reason = 'version_unchanged'
    elif event_name == 'workflow_dispatch':
        should_run = True
        skip_reason = 'workflow_dispatch'
        trigger_reason = 'workflow_dispatch'
        require_verify = False
    else:
        raise ValueError(f'Unsupported event_name: {event_name!r}')

    return {
        'version': version,
        'build_number': build_number,
        'full_version': full_version,
        'target_sha': target_sha,
        'should_run': should_run,
        'skip_reason': skip_reason,
        'trigger_reason': trigger_reason,
        'require_verify': require_verify,
    }


def check_publish_guard(
    *,
    target_sha: str,
    github_sha: str,
    existing_tag_sha: str,
    compare_status: str,
    repo_dir: pathlib.Path,
    trigger_reason: str = '',
    target_version: str = '',
    pubspec_relpath: str = 'pubspec.yaml',
) -> dict[str, Any]:
    target = target_sha.strip()
    gh_sha = github_sha.strip()
    if not target or not gh_sha:
        raise ValueError('Both target_sha and github_sha are required')
    if target != gh_sha:
        raise ValueError(
            f'Provenance SHA mismatch: built target_sha ({target}) != '
            f'workflow GITHUB_SHA ({gh_sha}); refusing to attest or publish.'
        )

    allowed, reason = evaluate_tag_update(
        existing_tag_sha=existing_tag_sha,
        target_sha=target,
        repo_dir=repo_dir,
        compare_status=compare_status,
    )
    if (
        allowed
        and trigger_reason.strip() == 'unpublished_version_inherited'
        and existing_tag_sha.strip()
        and target_version.strip()
    ):
        tag_version = read_commit_pubspec_version(
            existing_tag_sha,
            repo_dir,
            pubspec_relpath=pubspec_relpath,
        )
        if tag_version is not None and tag_version == target_version.strip():
            allowed = False
            reason = 'version_already_published'

    return {
        'can_publish': allowed,
        'reason': reason,
        'target_sha': target,
        'existing_tag_sha': existing_tag_sha.strip(),
    }


def _write_github_output(path: str | None, pairs: dict[str, Any]) -> None:
    if not path:
        return
    with open(path, 'a', encoding='utf-8') as out:
        for key, value in pairs.items():
            if isinstance(value, bool):
                rendered = 'true' if value else 'false'
            else:
                rendered = str(value)
            out.write(f'{key}={rendered}\n')


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description='Pre-release workflow guard')
    sub = parser.add_subparsers(dest='command', required=True)

    p_rec = sub.add_parser('record-push-context')
    p_rec.add_argument('--event-name', required=True)
    p_rec.add_argument('--ref', required=True)
    p_rec.add_argument('--ci-run-id', required=True)
    p_rec.add_argument('--before-sha', default='')
    p_rec.add_argument('--head-sha', required=True)
    p_rec.add_argument('--verify-docs-only', default='')
    p_rec.add_argument('--verify-ran-flutter', default='')
    p_rec.add_argument('--verify-ran-static-checks', default='')
    p_rec.add_argument('--output', required=True)
    p_rec.add_argument('--repo-dir', default='.')

    p_eval = sub.add_parser('evaluate-prerelease')
    p_eval.add_argument('--event-name', required=True)
    p_eval.add_argument('--github-sha', required=True)
    p_eval.add_argument('--workflow-run-id', default='')
    p_eval.add_argument('--workflow-run-head-sha', default='')
    p_eval.add_argument('--context-file', default='')
    p_eval.add_argument('--existing-tag-sha', default='')
    p_eval.add_argument('--compare-status', default='')
    p_eval.add_argument('--repo-dir', default='.')
    p_eval.add_argument(
        '--github-output', default=os.environ.get('GITHUB_OUTPUT', '')
    )

    p_pub = sub.add_parser('check-publish-guard')
    p_pub.add_argument('--target-sha', required=True)
    p_pub.add_argument('--github-sha', required=True)
    p_pub.add_argument('--existing-tag-sha', default='')
    p_pub.add_argument('--compare-status', default='')
    p_pub.add_argument('--trigger-reason', default='')
    p_pub.add_argument('--target-version', default='')
    p_pub.add_argument('--repo-dir', default='.')
    p_pub.add_argument(
        '--github-output', default=os.environ.get('GITHUB_OUTPUT', '')
    )

    args = parser.parse_args(argv)
    repo_dir = pathlib.Path(args.repo_dir).resolve()

    try:
        if args.command == 'record-push-context':
            ctx = build_push_context(
                event_name=args.event_name,
                ref=args.ref,
                ci_run_id=args.ci_run_id,
                before_sha=args.before_sha,
                head_sha=args.head_sha,
                repo_dir=repo_dir,
                verify_docs_only=args.verify_docs_only,
                verify_ran_flutter=args.verify_ran_flutter,
                verify_ran_static_checks=args.verify_ran_static_checks,
            )
            out_path = pathlib.Path(args.output)
            out_path.parent.mkdir(parents=True, exist_ok=True)
            out_path.write_text(
                json.dumps(ctx, indent=2, sort_keys=True) + '\n',
                encoding='utf-8',
            )
            print(
                f'Recorded push context: head={ctx["head_sha"]} '
                f'before={ctx["before_sha"] or "<empty>"} '
                f'version={ctx["full_version"]} '
                f'previous={ctx["previous_version"] or "<none>"} '
                f'version_changed={ctx["version_changed"]} '
                f'verify_docs_only={ctx["verify_docs_only"]} '
                f'reason={ctx["reason"]}'
            )
            return 0

        if args.command == 'evaluate-prerelease':
            ctx_path = pathlib.Path(args.context_file) if args.context_file else None
            result = evaluate_prerelease(
                event_name=args.event_name,
                github_sha=args.github_sha,
                workflow_run_id=args.workflow_run_id,
                workflow_run_head_sha=args.workflow_run_head_sha,
                context_file=ctx_path,
                existing_tag_sha=args.existing_tag_sha,
                compare_status=args.compare_status,
                repo_dir=repo_dir,
            )
            _write_github_output(
                args.github_output or None,
                {
                    'version': result['version'],
                    'build_number': result['build_number'],
                    'should_run': result['should_run'],
                    'target_sha': result['target_sha'],
                    'skip_reason': result['skip_reason'],
                    'trigger_reason': result['trigger_reason'],
                    'require_verify': result['require_verify'],
                },
            )
            print(
                f'Pre-release check: version={result["full_version"]} '
                f'target_sha={result["target_sha"]} '
                f'should_run={result["should_run"]} '
                f'require_verify={result["require_verify"]} '
                f'trigger_reason={result["trigger_reason"] or "<none>"} '
                f'reason={result["skip_reason"]}'
            )
            return 0

        if args.command == 'check-publish-guard':
            result = check_publish_guard(
                target_sha=args.target_sha,
                github_sha=args.github_sha,
                existing_tag_sha=args.existing_tag_sha,
                compare_status=args.compare_status,
                repo_dir=repo_dir,
                trigger_reason=args.trigger_reason,
                target_version=args.target_version,
            )
            _write_github_output(
                args.github_output or None,
                {
                    'can_publish': result['can_publish'],
                    'reason': result['reason'],
                },
            )
            print(
                f'Pre-release publish guard: target_sha={result["target_sha"]} '
                f'existing_tag_sha={result["existing_tag_sha"] or "<none>"} '
                f'can_publish={result["can_publish"]} '
                f'reason={result["reason"]}'
            )
            return 0
    except Exception as exc:  # noqa: BLE001
        print(f'::error::{exc}', file=sys.stderr)
        return 1

    return 1


if __name__ == '__main__':
    raise SystemExit(main())
