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

## The console the installer opens is titled "Administrator: ..." - which is why two scrapers found nothing

Two harnesses (6da5e4b and f8141fb) polled for a console window whose title matched `ryxo|setup|cmd` and never saw one.
The pictures from run 49820869705 show why: the installer runs elevated, and an elevated console's title is
`Administrator: C:\Windows\s...`, not the name of the batch file and not `cmd`. The scraper was matching a title that
never existed. It is not that consoles cannot be enumerated on this runner; it is that this one does not carry the name
we looked for.

Two consequences for anyone reading this later:
- Do not identify the installer's console by title. The installer asks for elevation, so the title carries
  `Administrator:` and the command line, and the command line is truncated by the window width.
- The failure message a person sees appears in an elevated console. That is correct behaviour, and it is worth knowing
  when describing the path to a user.

## A pause cannot be exercised through a pipe, and pictures are how it is proven

- `pause` prints "Press any key to continue . . ." and returns at once when its stdin is not a console. A pipe that is
  open and empty, a closed pipe, and a pipe with a key all end the same way, so no pipe-based probe can distinguish a
  hold from a release. Written as UNMEASURED, never as FAIL.
- The proof that the window holds is a pair of full-desktop screenshots twenty seconds apart with no key sent between
  them: the same console, the same message, nothing changed but the clock (run 49820869705, shot-t10-hold-1.png and
  shot-t10-hold-2.png).
- A scripted launch DOES produce a visible console on this runner: `Start-Process cmd.exe -ArgumentList '/c "<setup>"'
  -WindowStyle Normal`, driven blind with SendKeys. Only enumeration cannot see it.

## ANSI colour in the installer's output

The installer wraps its lines in colour codes, so a captured line never equals its expected text until the escapes are
stripped: `(([string]$l) -replace "\`e\[[0-9;]*[A-Za-z]", '').Trim()`. A comparison that fails on every line at once
("matched 0 of 7") is almost always the encoding, not the content.

## The language dropdown's "N entries" line is a tree walk, not the list

lang-switch-proof.ps1 reported "the dropdown offers 18 entries" on 114 and listed each language twice with live monitor
text in between ("92%  (4 cores)", "1.4 KB/s ... 1.2 KB/s"). The photograph taken with the list open
(lang-infinity-2b-dropdown-open.png, run 49825850440) shows seven entries, one line each:

  العربية / English / Español / Français / Deutsch / Português (Brasil) / 简体中文

So the app's list is correct and the enumeration over-reads: a tree walk from the dropdown picks up neighbouring list
items. Read that line as "the tree exposes N strings near the dropdown" until the reader is narrowed to the popup's own
bounds or the ComboBox's item list. The same rule as everywhere else today: when a count looks wrong, photograph the
thing before believing the count.

## The language dropdown's order is alphabetical by ENGLISH name after Arabic

العربية first, then English, Español, Français, Deutsch, Português (Brasil), 简体中文. That is deliberate and coherent,
not a defect: Arabic is pinned first and the rest sort by their English names. Anyone adding a language should know
this before assuming the order is alphabetical by native name, which would put Deutsch second.

## A verdict computed from an unassigned variable invents a number

T10 on 117 printed:

  FAIL t10 the installer exited with code 6: exit  after -63933031135.4 s

The exit code and the timestamp were never assigned on that path, so the comparison ran against an empty string and the
elapsed time was a null subtracted from a date - about two thousand years of it. The other five instrument faults today
were green about the wrong thing; this one was red about nothing, which is worse in one way: a FAIL looks like a
measurement and will be argued with. The fix is to wait for the process once and record its real exit code and time
before any verdict, and to assert three things rather than one: the code is the expected number, the timestamp is inside
the run's own window, and the code was read after the wait rather than after the output file stopped growing.

## The installer's own %TEMP%\ryxo-setup.log is the record of what the menu's read did

menuconsole now copies it into the artifact. On 117 lite it read:

  mode sizes: the measuring tool exited [1]
  mode sizes: the tool said [Exception in thread "main" java.nio.file.InvalidPathException: Illegal char <"> index 14: D:\a\_temp\pkg" ]
  mode sizes: [C:\Users\RUNNER~1\AppData\Local\Temp\ryxo-modes.txt] is [0] bytes
  mode sizes: findstr matched [0] minimal line(s) and [0] complete line(s)]

A path with one stray quote ended the measuring tool, so the file the menu reads was empty and no size could appear.
Four diagnostics settled in one run what screenshots could not settle in three builds.

## Six instrument faults, one shape: a state is worth more than a verdict

Every fault found today was named by something that reported a STATE, not by something that reported a verdict:

  1. A FAIL with no explanation under it - two failures that read as the installer's when the harness never left the menu.
  2. A window scraper looking for a title that never existed ("Administrator: ..." on an elevated console).
  3. A pipe read that could not tell a hold from a release - fixed by photographing the screen.
  4. A text comparison that failed on colour escapes ("matched 0 of 7" was the encoding, not the content).
  5. A dropdown count from a tree walk that over-read a neighbouring list - the picture showed seven, once each.
  6. A verdict computed from an unassigned variable ("exit  after -63933031135.4 s") - a fail about nothing.

And the one fault found by a diagnostic rather than a picture or a widened check was the menu's sizes: four lines of
state from the installer's own log (tool exit code, first stderr line, the redirect file's size, the match counts) named
a stray quote in the path in a single run, after four builds of screenshots had not.

So: record state, compute verdicts from it, and never print a verdict from a variable that may be unassigned. A verdict
from nothing is worse than no verdict, because it looks like a measurement and will be argued with.

## When a test and a build disagree, check which of them changed before touching either

Two expectations moved under their tests in one afternoon:

- T10 required the sentence "put back", which had been removed from the block on purpose. The test would have failed a
  correct build.
- langnotice sets ui.language to "pt-br" expecting a rejection; on 117 the resolver accepts that key and renders
  Portuguese, so no fallback was due and no notice appeared. The test measured a build that understood the key.

In both cases the expectation was the stale thing, and in both cases reading the expectation - not watching the test
fail - is what caught it. So: when a test and a build disagree, decide which of the two changed first. A test that is
wrong about a correct build costs a run and, worse, teaches everyone to disbelieve the test. It sits in the same family
as "read the source, not the capture" and "photograph the thing before believing the count".

langnotice now uses a key that cannot be a language ("zz-ZZ"), so the fallback path is taken on any build. The record of
117 keeps the earlier result: the fallback was not exercised there.

## OPEN QUESTION: Settings and Desktop measure identically

On 119 the census reported Settings and Desktop with the same numbers - 81 interactive controls, 18 unnamed - and on 112
the Settings row duplicated Desktop's. Same signature, two builds apart. Not chased and not resolved. If Settings is
reporting Desktop's tree, then the Desktop number is not Desktop's either, and both rows should be treated as one
unverified measurement until a run prints each page's own heading before its counts.

## A census reports coverage with its numbers, always

On 119 the census measured 4 of the build's 25 pages and said so in two lines: which pages it measured, and which it did
not reach, by name. A census that measured four pages and let a reader believe it covered twenty-five would be the same
fault as the dropdown count that read sixteen entries off a tree when seven were on screen. Every count goes out with
its coverage.

## What 119 measured, and the gap it named

Every Button named: 36 on the opening page, 505 on Theme Engine, 0 unnamed on any page measured. Every ComboBox, Edit
and Slider unnamed: 14 of 14, 3 of 3, 3 of 3 on Theme Engine, 18 unnamed of 81 on Desktop and again on Settings. That
shape - a whole control type perfect and three types wholly unnamed - is a code gap, not a platform quirk: the naming
work covered buttons and did not reach the others. The honest sentence is "every button, no combo box, edit or slider".

## The census's method is fixed between builds, or the comparison means nothing

Two runs of a11ycensus are only comparable if the clicks, the counting and the reader are the same. A count of zero
unnamed is worth something only because an earlier run of the SAME method found 53. So: no method changes between the
build that found the fault and the build that claims to fix it. Improvements go in after the comparison, or in a
separate labelled run.

## OPEN QUESTION: three unnamed sliders that should not have been unnamed

The accessible-name fault on 119 was role-specific: TEXT_FIELD, TEXT_AREA and COMBO_BOX are deliberately unnamed in
WinAccessible.GetPropertyValue (their text attribute is the value, so the name comes from a label node), while every
other role - sliders included - is named from the accessible text. Yet the census counted 3 of 3 sliders unnamed on
Theme Engine. Either those controls are a different class than the fix assumes, or the counting is matching something
that is not a JavaFX Slider. Look at the per-kind table on the next build rather than assuming either.

## The navigation stop on the Automation page: WITHDRAWN (2026-12-16)

The seven rail items from Clipboard Center onward that would not open, and the claim that a person who opens Automation
cannot leave it, are withdrawn. Run 49880793773 on 121 infinity read the app's own RAILGEOM: navButtons=24,
contentHeight=1070, viewportHeight=623, navInViewport=20. The window was 1024x720. Every item that would not open had a
click point between y=718 and y=1102 - outside a 720-tall window, on the desktop. With Automation open the rail exposed
all 24 items, every one enabled=True, five top-level windows (taskbar, the app, the runner's terminal, the dock, Progman)
and no dialog; Dashboard clicked by name at a proven point inside the rail produced [Under pressure]. The stop was the
reader, not the app.

The lesson: a click point must be proven inside the window and over the rail column before the mouse goes down, and a
rail item scrolled out of the viewport still reads perfectly by name. rail-nav-map-proof.ps1 does both.

## The Settings / Desktop duplicate: under test (2026-12-16)

On 120, Settings by its label landed on [Desktop customisation]; on 121 it lands on [Settings] with 58 controls. The
120 reading is suspected of being the same fold/offset artefact as the seven above. The test that settles it: Desktop by
name with a proven point, read its heading and counts; then Settings by name with a proven point, read its heading and
counts. Two different pages withdraw the duplicate; the same page keeps it.

## The right-edge strip: another window behind the frame, not content (2026-12-16)

A column of about nine pixels of clipped glyphs sits between the content pane's scroll bar and the window frame at 1024
and at 1600 wide. It is not the app's content. rail-nav-map-proof's "elements past the scene edge" test measured the
window's own chrome (Minimize/Maximize/Close, the title bar, the scroll bar) because the scene is 16 px narrower than the
window, so that test is not a measure of content overflow - do not use it as one.

What decided it: SetWindowPos moved the app window 200 px left, and the area that had been behind its right edge became
visible as the runner's own terminal full of JSON - the left halves of that window's text, seen through the app window's
16 px unpainted right margin. Every element in the right-hand band moved with the window by exactly -200; nothing the app
owns crosses its right edge at 1600 (0 elements), and at 1024 the only crossing element is the title-bar OS chip text at
981,226 393x19. The app's scene is 16 px narrower and 39 px shorter than its window at both sizes (1008x681 of 1024x720,
1404x861 of 1420x900), which is Windows 11 drawing a transparent resize border.

Lesson: when a sliver of something appears at a window's edge, move the window and photograph again before calling it
content. A strip that stays put belongs to another window.

## The rail map is 25 of 25 on 121 infinity (2026-12-16)

rail-nav-map-proof.ps1 with the fold fix (width >= 90, x < 250, no floor on y so scrolled-up items are still found)
reached every rail item on 121: coverage line "the build answers 25 page(s); this walk clicked 25 rail item(s) and read
23 distinct heading(s)". Unnamed controls: 0 on 24 of the 25 pages; Mod Forge has 1, the DESCRIPTION field
(ControlType.Edit, automation id JavaFX10110, 626,387 341x55). Theme Studio 84/0, AI Assistant 38/0, Launcher 384/0.
The heading rule reads the biggest text in the content area, which is why Dashboard reads [Under pressure] - that is the
reader's choice, not the page's title (the title bar says "System dashboard").

## A zero unnamed count cannot see a misnamed field (2026-12-16)

On 121 the Mod Forge form had five fields announcing the wrong caption and one silent, and the census counted only the
silent one. On 122 all six announce their own caption (ID, NAME, VERSION, AUTHOR, DESCRIPTION, ACCENT). The check that
catches the other five is rail-nav-map-proof's "MOD FORGE FORM" block: every edit control printed with the name it
announces against the caption that sits above it.

Its second reading, "text to its left on its row", is unreliable on this layout - it caught [Files], [Screens], [my.accent],
[1.0.0], [SYSTEM], [Integration Manager], i.e. the neighbouring field's value and text from pages that are not on screen.
Do not use it as evidence; the caption-above reading is the one that matches.

## Arabic right-to-left: what was measured, and what was not (2026-12-18, builds 122-124)

Evidenced on 124 infinity, asset 900726576, sha256 43315f78...:
- 25 page ids on every build; 24 rail items walked in Arabic on 122, 123 and 124, each opened by its own Arabic name,
  brought into the rail viewport with the app's own wheel, and clicked only at a point proven inside the window and over
  the rail column. Coverage on 123: "the build answers 25 page(s); this walk clicked 24 rail item(s) and read 23 distinct
  heading(s)". The 25th id, hardware, has no rail item - it exists and cannot be reached from the rail.
- 0 nodes out of a card-sized parent on all 24 pages, on 122 and on 123, by a parent-by-parent walk of the raw tree.
- AI Assistant in Arabic was a stale paint on 122 (content region mean luminance 16.2, brightest 166.7, 223 distinct
  colours, unchanged over 25 s, 0 content text nodes against 32 in English). Fixed on 123: heading المساعد الذكي, 121 text
  nodes of which 61 Arabic, region mean 22.3 brightest 240, healthy after the first switch and again after a round trip.
- The live switch was run in both directions twice over on 123 (English-Arabic-English-Arabic-English): the Assistant page
  healthy after every switch, Gaming's three named inputs identical before and after each, at the same rectangles.
- Desktop's five colour-row captions were Latin on an Arabic page (CLOCK, DOCK, WIDGETS, MEDIA, VISUALIZER at 373,1374 to
  373,1554) and read الساعة, الرصيف, الودجات, الوسائط, المؤثر البصري on 124 at the same rectangles. The header button that
  read [Layout] in Latin reads [التخطيط] on 124.
- The widget picker announces الودجة المراد إضافتها ("Widget to add") on the Widget Studio page in Arabic.

NOT measured, and never to be described as clean: no physical Windows machine, no real GPU, no real sensors, and no Linux
outside the one host used here. Max and lite were not walked in Arabic: the editions differ in what they package, not in
the UI code that draws these pages, and right-to-left layout risk is edition-independent.
