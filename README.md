# RYXO Windows proof harness

This repository holds a test harness and nothing else: no application source, no assets, no themes, no credentials.
It exists to run one RYXO Windows package on a real GitHub-hosted Windows runner and bring back the evidence.

How it works: a workflow takes the URL and SHA-256 of a package zip that is already published somewhere, downloads
it, unpacks it twice (a normal folder and a folder whose name is Arabic), and runs the scripts in `ci/windows`
against that folder. Nothing is built here and nothing from the application's source is needed.

What a run brings back:

- `layer.png`, the app's own snapshot of its desktop layer scene, taken through `-Ddsx.captureLayer`
- the `desktop layer: attached to ...` and `desktop layer: placement ...` log lines, verbatim
- a full-screen and a desktop-only screenshot, and a pixel comparison of the two against `layer.png`
- the plain `Ryxo.cmd` start from a normal folder and from an Arabic-named folder, with window state and launcher.log
- `layer-capture.json`, `layer-lines.txt`, the app's own logs, and a heartbeat file

The scripts only observe. They start the app, read its log, read windows with the Win32 API, and take screenshots.

## Running it

Actions, "windows-proof", "Run workflow", with:

- `package_url`: the zip to test
- `package_sha256`: the hash it must match before anything runs (leave empty to skip the check)
- `job`: `layer` (the layer capture and the two plain starts) or `marked` (a first start of a copy that carries
  mark-of-the-web) or `arabic` (why an Arabic-named folder fails, if it does)

## Before a cut is announced

Before a cut is announced, run `check_surfaces.py --build <n>`; it exits non-zero if any surface still names the
previous build or prints a size, hash or link that disagrees with the release receipt.
