# Native prototype execution plan

The first native candidate implements the supplied probabilistic disappearance design without capturing the desktop.

1. Separate monotonic idle / audio / pause / recovery logic into a pure session engine and test a virtual hour.
2. Render transparent / opaque-black masks with Metal over each selected live display. Keep fixed coordinate thresholds during a cycle and reverse the same field during recovery.
3. Add a nonactivating, click-through menu-bar app, persisted timing / mode settings, audio-output-state hold, optional cursor hiding and temporary display-awake assertion.
4. Add bounded accelerated preview, display / sleep cleanup, diagnostics, release packaging and repeatable test scripts.
5. Run the core, CLI and packaging checks in CI, plus offscreen Metal and bounded small-window checks when supported. Keep panel and user-input acceptance separate.

Each overlay owns its presentation history. The renderer takes a fresh drawable per submission. A positive, increasing presentation timestamp confirms the frame. After a black submission, a missing confirmation permits one retry every 250 ms until the endpoint is acknowledged or the overlay closes. Closing invalidates callbacks from that window. The system sleep, screen sleep and user-session gates must all clear before automatic fading and its power assertion resume.

Steps 1–4 are implemented in this candidate. Test coverage and remaining acceptance items are in [TESTING.md](TESTING.md). Blue noise, accurate signal-level silence detection, per-display timing/effect profiles, signed/notarized distribution and guaranteed cursor hiding are not implemented. Normal launch starts disabled until the user explicitly enables automatic fading. There is no login item or background service installation.
