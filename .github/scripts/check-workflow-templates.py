#!/usr/bin/env python3
"""CI check: no run: body may contain ${{ needs.|steps.|inputs.|github.event. }} expressions.

Those values must be passed through env: and used as quoted shell variables.
Usage: check-workflow-templates.py [workflow_dir]
"""
import re
import sys
from pathlib import Path

import yaml

FORBIDDEN = re.compile(r"\$\{\{\s*(needs\.|steps\.|inputs\.|github\.event\.)")


def violations(path):
    doc = yaml.safe_load(Path(path).read_text())
    found = []
    for job_name, job in (doc.get("jobs") or {}).items():
        for i, step in enumerate(job.get("steps") or []):
            run = step.get("run")
            if isinstance(run, str) and FORBIDDEN.search(run):
                found.append(f"{path}: job '{job_name}' step {i + 1} ({step.get('name', 'unnamed')})")
    return found


def main():
    wf_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".github/workflows")
    found = [v for f in sorted(wf_dir.glob("*.yml")) for v in violations(f)]
    for v in found:
        print(f"::error::{v} expands untrusted context into a run: script; pass it via env:")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
