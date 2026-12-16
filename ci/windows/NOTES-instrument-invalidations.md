# Instrument invalidations

Assertions this harness printed that measure the harness, not the package. Read these before reading a verdict line
from the run named below.

## Run 49805383281, harness 6da5e4b, transition 10 (interactive promote failure)

Verdict lines as printed:

    FAIL t10 the window is still open with the message on it: no console window with the message was found, which for a person-run install is the defect
    FAIL t10 the installer exited with code 6: exit -1 after 361.4 s

Both are invalidated by this harness, and neither is a finding about the installer:

- The installer never left its main menu. The harness waited for the mode menu (the one that says "Press Enter for
  Complete") without first typing 1 for Install at the main menu, so it never typed anything that the main menu
  accepts. The log says it directly: "the menu was never caught within 60 s, so Complete was not chosen".
- Because the install never started, the promote step never ran, no failure window could exist, and the process was
  still waiting for a Selection when the harness killed it at 361.4 s. "exit -1" is the kill, not the installer's
  exit code.

The two lines are UNMEASURED, not FAIL. What the run does establish: the edition marker was unchanged
([Infinity 2.0.0 2.0.0-infinity.113]) and the tree was intact, which is what an install that never started leaves.

Fixed in f8141fb: the harness types 1 at the main menu, then Enter for Complete at the mode menu. Since this note was
added, a run that never gets past a menu writes `instrument-note-transition-<n>.txt` into its own evidence artifact and
prints UNMEASURED instead of FAIL for the window and exit-code assertions.

## Run 49805383281, transition 10 - incidental

The quiet install in the same job printed 976 non-empty stdout lines (copy listing, [4/8] checksum, [5/8] moving,
[6/8] Start menu entry, [7/8] registry entries). That is the channel that hid the :fail_promote sentences on 112,
and it is captured in every artifact from 452e94b onward.
