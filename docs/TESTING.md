# Testing Gentle Night

## Automated checks

Run `bash scripts/test.sh --with-display` on a logged-in Mac with Xcode 16+ and Python 3. It writes a timestamped log under `test-results/` and builds an ad-hoc signed candidate at `dist/Gentle Night.app`.

The script checks:

1. Swift tests cover the model, a virtual hour, recovery and invalid settings. They simulate selection, overlapping sleep and session events, cursor and power decisions, lost black confirmations, stale callbacks and a frozen second window.
2. CLI JSON at 0, 10, 35, 60 and 120 idle minutes in all modes; invalid arguments must fail.
3. Real Core Audio metadata and aggregate input-idle queries. A generated silent WAV plays briefly, demonstrating that output activity does not establish audible sound. No recording or microphone is used. Other playing audio can also make the status true; this is not a sound-level test.
4. The actual Metal shader executes 126 offscreen renders: three modes, forward and reverse. Tests read back black RGB, exact alpha endpoints, monotonicity and binary probabilistic alpha. These are GPU render pixels, not measured panel light.
5. The window driver runs bounded four-second cycles. See the acceptance criteria below.
6. Release packaging, plist validation and ad-hoc signature verification.

By default, `bash scripts/test.sh` runs script syntax, Swift, CLI, build and packaging checks. GitHub Actions also probes for a default Metal device and runs the offscreen test if available. On a GitHub-hosted runner with Metal and a graphical screen, a separate 64×64 MetalKit control checks presentation timestamps using the standard view delegate. If the GPU completes work but no positive presentation time is observed, CI prints `WINDOW SKIP`. Otherwise the window driver must pass. Local `--with-display` always requires the real window test. Check logs for explicit skips. Neither audio playback nor full-screen tests run in CI.

## Per-window acceptance

A smoke run first checks the unshown full-size frame of each logical display. Then it shows a **256×144** click-through window on **every** logical screen simultaneously, using temporary selections independent of saved preferences. Each overlay must report at least three increasing intermediate fade values, a presented black frame and two decreasing intermediate recovery values. Only positive, increasing Metal presentation timestamps count. At zero progress the app removes the window. Focus must stay with the original foreground app. The test does not inject input or acquire a cursor hide or power assertion.

The driver also suppresses the first black confirmation and separately skips the first black draw attempt. Both runs must recover. With two or more logical screens it excludes the first screen in one run, then freezes the second window after its first submission in another. That negative control **must** fail on window 2 with the others healthy and cleanup complete. Expect a deliberate `WINDOW FAIL` followed by `NEGATIVE CONTROL PASS`. A single screen reports `MULTI-DISPLAY SKIP`. A topology change or focus loss during these tests invalidates the run.

To repeat after building the debug executable, keep the Mac awake and the foreground app unchanged. The optional soak uses a single process for up to 1,000 cycles and prints resident memory samples. A memory trend requires interpretation. Output is local and contains window ordinals instead of hardware identifiers.

```sh
python3 scripts/test-windows.py
python3 scripts/test-windows.py --soak 200
```

See the [Mac hardware handoff](MAC-HANDOFF.zh-CN.md) for test order, evidence and remaining checks.

## Optional full-display accelerated check

`bash scripts/test.sh --full-screen` additionally runs the real full-display idle test, checks its temporary power assertion, waits for automatic exit, and verifies release. Select at least one display before starting. The extra stage takes about 45 seconds and requires a positive presentation callback for black on every selected overlay. User input can interrupt the fade and make this test fail; retain that result rather than retrying automatically.

Quit an existing Gentle Night instance, then run:

```sh
bash scripts/run-accelerated.sh
```

This explicitly starts the real overlay on the selected displays (identifiable screens by default): 3 seconds to begin, 12 seconds to black, proportional recovery up to 0.8 seconds. Move the mouse or type to restore. Audio hold is bypassed only in this test session. It exits after 45 seconds and releases its temporary display-awake assertion. Timing settings are not rewritten.

The regular menu preview compresses fading into eight seconds, holds black briefly, then restores automatically. Input can reverse it earlier. Preview does not prevent display sleep on its own.

## Checks still requiring observation

- At partial fade and full black, move the mouse, scroll, and type into a disposable document. Confirm first input reaches the original app, focus stays unchanged, and recovery has no flash. A blind click can activate the underlying control by design.
- Switch modes; compare sparse pixels against uniform and iris. GPU and CPU use different stable coordinate hashes, not blue noise. The survival law and endpoint contracts match; their random patterns are not identical.
- Test silent video, audible playback, paused playback, and headphones / HDMI changes. Output-active audio hold is a heuristic; actual silence detection is not implemented.
- Test the optional cursor-hiding switch. The default is off because macOS may require foreground ownership to hide the pointer. API success alone does not verify cursor invisibility. Restore on activity, disable and quit; do not claim cursor-free black without observing it.
- Test Spaces, fullscreen apps, display replug and resolution changes. Toggle each entry under **Displays to dim** and confirm only checked displays fade, including after replugging. Timing and effect are shared across displays.
- Confirm backing-scale / native-output alignment and SDR/HDR on the actual OLED. Display scaling may blend binary render pixels. Do not infer physical pixel-off or energy savings from the shader results.
- Test normal quit, disabled state, wake, session changes and manual lock. Inspect `pmset -g assertions` before / during / after enabling. The app never changes global screensaver or password settings; configure automatic screensavers separately if needed.
- Check screenshot/OCR/remote automation separately. The overlay may be present in captured images.

No automated result establishes burn-in prevention, long-term wear reduction, physical black level, or all automation compatibility. The smoke test does not exercise real cursor hiding or force-kill recovery.
