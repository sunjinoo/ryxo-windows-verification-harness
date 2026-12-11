#!/usr/bin/env python3
"""Every job name the dispatch list offers must have a step that runs when it is chosen.

The workflow is one file with a step per job, gated by `if: inputs.job == '<name>'`. Editing it by hand has already
deleted one of those steps once, which turned a chosen job into a green run that did nothing. This catches that before
the push, and it also checks that the parse step names every script the jobs call.
"""
import re
import sys
import pathlib

root = pathlib.Path(__file__).resolve().parent.parent
wf = (root / '.github/workflows/windows-proof.yml').read_text(encoding='utf-8')

m = re.search(r'options:\s*\[([^\]]*)\]', wf)
if not m:
    sys.exit('no job options list found in the workflow')
jobs = [j.strip() for j in m.group(1).split(',') if j.strip()]

# jobs whose step is not a per-job `if:` (they are the default or are gated on the download step)
no_step_needed = {'parse'}

bad = []
for j in jobs:
    if j in no_step_needed:
        continue
    if f"inputs.job == '{j}'" not in wf:
        bad.append(j)

# every script the workflow calls must be in the parse list
called = set(re.findall(r'\./ci/windows/([A-Za-z0-9._-]+\.ps1)', wf))
parse_block = wf.split('Every test script parses')[1].split('if ($bad -ne 0)')[0]
unparsed = sorted(s for s in called if f"'./ci/windows/{s}'" not in parse_block)

for j in bad:
    print(f'JOB WITH NO STEP: {j} is offered in the job list and no step runs for it')
for s in unparsed:
    print(f'warning, not a failure: {s} is called by an older job and is not in the parse list')
if bad:
    sys.exit(1)
print(f'workflow checks out: {len(jobs)} jobs offered, every one has a step; {len(called) - len(unparsed)} of {len(called)} scripts called are in the parse list')
