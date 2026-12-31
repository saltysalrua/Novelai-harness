#!/usr/bin/env python3
"""Lint shell steps in composite GitHub Actions (.github/actions/**/action.y{,a}ml).

Supports `run: |`, `run: >`, and single-line `run:` steps while requiring each
composite `run:` step to declare an explicit `shell:` value, honoring POSIX
dialects (`bash`, `sh`, `dash`, `ksh`), and skipping non-POSIX shells (such as
`pwsh`, `powershell`, `cmd`, or `python`).
"""

from __future__ import annotations

import os
import pathlib
import shlex
import shutil
import subprocess
import sys
from typing import Any

POSIX_SHELLS = frozenset({'bash', 'sh', 'dash', 'ksh'})


def _resolve_shell_dialect(raw_shell: Any) -> str | None:
    """Return a shellcheck-supported POSIX dialect, or None to skip."""
    if raw_shell is None:
        return None
    shell_str = str(raw_shell).strip()
    if not shell_str:
        return None
    try:
        tokens = shlex.split(shell_str)
    except ValueError:
        tokens = shell_str.split()
    if not tokens:
        return None
    dialect = os.path.basename(tokens[0]).lower()
    if dialect in POSIX_SHELLS:
        return dialect
    return None


def _parse_steps_with_pyyaml(text: str) -> list[dict[str, Any]]:
    import yaml  # type: ignore[import-not-found]

    data = yaml.safe_load(text)
    if not isinstance(data, dict):
        return []
    runs = data.get('runs')
    if not isinstance(runs, dict):
        return []
    steps = runs.get('steps')
    if not isinstance(steps, list):
        return []
    return [step for step in steps if isinstance(step, dict)]


def _unquote_yaml_scalar(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == "'" and value[-1] == "'":
        return value[1:-1].replace("''", "'")
    if len(value) >= 2 and value[0] == '"' and value[-1] == '"':
        inner = value[1:-1]
        return (
            inner.replace('\\n', '\n')
            .replace('\\t', '\t')
            .replace('\\"', '"')
            .replace('\\\\', '\\')
        )
    return value


def _decode_block_scalar(block_lines: list[str], indicator: str) -> str:
    non_empty = [line for line in block_lines if line.strip()]
    if not non_empty:
        return ''
    min_indent = min(len(line) - len(line.lstrip(' ')) for line in non_empty)
    dedented = [
        line[min_indent:] if len(line) >= min_indent else ''
        for line in block_lines
    ]
    if indicator.startswith('>'):
        folded_parts: list[str] = []
        current_para: list[str] = []
        for line in dedented:
            if not line.strip():
                if current_para:
                    folded_parts.append(' '.join(current_para))
                    current_para = []
                folded_parts.append('')
            elif line.startswith((' ', '\t')):
                if current_para:
                    folded_parts.append(' '.join(current_para))
                    current_para = []
                folded_parts.append(line)
            else:
                current_para.append(line)
        if current_para:
            folded_parts.append(' '.join(current_para))
        script = '\n'.join(folded_parts)
    else:
        script = '\n'.join(dedented)
    return script.rstrip('\n') + '\n'


def _parse_steps_fallback(text: str) -> list[dict[str, Any]]:
    """Pure-Python fallback parser for composite action YAML steps."""
    lines = text.splitlines()
    steps: list[dict[str, Any]] = []
    in_runs = False
    runs_indent = -1
    in_steps = False
    steps_indent = -1
    current_step: dict[str, Any] | None = None
    step_item_indent = -1
    step_key_indent = -1

    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.lstrip(' ')
        if not stripped or stripped.startswith('#'):
            i += 1
            continue
        indent = len(line) - len(stripped)

        if not in_runs:
            if stripped == 'runs:' or stripped.startswith('runs: '):
                in_runs = True
                runs_indent = indent
            i += 1
            continue

        if indent <= runs_indent:
            break

        if not in_steps:
            if stripped == 'steps:' or stripped.startswith('steps: '):
                in_steps = True
                steps_indent = indent
            i += 1
            continue

        if indent <= steps_indent and not (
            stripped == '-' or stripped.startswith('- ')
        ):
            break

        if (stripped == '-' or stripped.startswith('- ')) and (
            step_item_indent == -1 or indent == step_item_indent
        ):
            if current_step is not None:
                steps.append(current_step)
            current_step = {}
            step_item_indent = indent
            after_dash = stripped[1:]
            rest = after_dash.lstrip(' ')
            if not rest:
                step_key_indent = -1
                i += 1
                continue
            step_key_indent = indent + 1 + (len(after_dash) - len(rest))
            key_indent = step_key_indent
        elif current_step is not None and indent > step_item_indent:
            if step_key_indent == -1:
                step_key_indent = indent
            if indent != step_key_indent:
                i += 1
                continue
            rest = stripped
            key_indent = step_key_indent
        else:
            i += 1
            continue

        if rest.startswith('name:'):
            current_step['name'] = _unquote_yaml_scalar(rest[5:])
            i += 1
            continue
        if rest.startswith('shell:'):
            current_step['shell'] = _unquote_yaml_scalar(rest[6:])
            i += 1
            continue
        if rest.startswith('run:'):
            raw_val = rest[4:].strip()
            if raw_val in {'|', '|-', '|+', '>', '>-', '>+'}:
                i += 1
                block_lines: list[str] = []
                while i < len(lines):
                    cur = lines[i]
                    if cur.strip() == '':
                        block_lines.append('')
                        i += 1
                        continue
                    cur_indent = len(cur) - len(cur.lstrip(' '))
                    if cur_indent <= key_indent:
                        break
                    block_lines.append(cur)
                    i += 1
                current_step['run'] = _decode_block_scalar(block_lines, raw_val)
                continue
            current_step['run'] = _unquote_yaml_scalar(raw_val) + '\n'
            i += 1
            continue

        i += 1

    if current_step is not None:
        steps.append(current_step)
    return steps


def extract_composite_steps(action_file: pathlib.Path) -> list[dict[str, Any]]:
    text = action_file.read_text(encoding='utf-8')
    try:
        return _parse_steps_with_pyyaml(text)
    except ModuleNotFoundError:
        return _parse_steps_fallback(text)


def lint_action_file(action_file: pathlib.Path) -> bool:
    try:
        steps = extract_composite_steps(action_file)
    except Exception as exc:  # noqa: BLE001
        print(
            f'::error file={action_file}::failed to parse composite action YAML: {exc}',
            file=sys.stderr,
        )
        return False

    ok = True
    step_idx = 0
    for step in steps:
        raw_run = step.get('run')
        if raw_run is None:
            continue
        step_idx += 1
        step_name = step.get('name') or f'#{step_idx}'
        raw_shell = step.get('shell')
        if raw_shell is None or not str(raw_shell).strip():
            print(
                f'::error file={action_file}::composite action step {step_name} (#{step_idx}) with run: must declare an explicit non-empty shell:',
                file=sys.stderr,
            )
            ok = False
            continue
        script = str(raw_run)
        if not script.strip():
            continue
        dialect = _resolve_shell_dialect(raw_shell)
        if dialect is None:
            continue
        if not script.endswith('\n'):
            script += '\n'
        # Send LF-delimited UTF-8 on every host, including Windows.
        res = subprocess.run(
            ['shellcheck', '-s', dialect, '-'],
            input=script.encode('utf-8'),
            check=False,
        )
        if res.returncode != 0:
            print(
                f'::error file={action_file}::shellcheck ({dialect}) failed for composite action step {step_name} (#{step_idx})',
                file=sys.stderr,
            )
            ok = False
    return ok


def discover_action_files(
    actions_dir: pathlib.Path = pathlib.Path('.github/actions'),
) -> list[pathlib.Path]:
    """Recursively discover composite action.yml and action.yaml files."""
    if not actions_dir.is_dir():
        return []
    discovered = {
        *actions_dir.rglob('action.yml'),
        *actions_dir.rglob('action.yaml'),
    }
    return sorted(discovered)


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if shutil.which('shellcheck') is None:
        print(
            'Error: shellcheck is required on PATH to lint composite actions.',
            file=sys.stderr,
        )
        return 1

    if args:
        action_files = [pathlib.Path(arg) for arg in args]
    else:
        action_files = discover_action_files()

    failed = False
    for action_file in action_files:
        if not action_file.is_file():
            print(
                f'::error file={action_file}::composite action file not found',
                file=sys.stderr,
            )
            failed = True
            continue
        if not lint_action_file(action_file):
            failed = True

    return 1 if failed else 0


if __name__ == '__main__':
    raise SystemExit(main())
