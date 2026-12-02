# Decisions

- 2026-12-02 — Use the public Core Graphics online display list, with AppKit screen names when available. Hardware mirrors can appear in the online list even when they have no independent AppKit screen.
- 2026-12-02 — Use a movable desktop-level window that comes forward when the app is activated. Control Center owns device selection. The app links to Displays in System Settings.
- 2026-12-02 — For the ingest desk, offer two explicit actions on the identified Lynx CHD1802. Restore the second desktop and set a matching 50 Hz mode. Use session-scoped Quartz transactions; initial activation stays in Control Center.
- 2026-12-02 — Widen the write path from the Lynx to any online display: mirror a display, use it as a separate display, or make it the main display, through the same public Quartz calls, operator action and fresh-reading confirmation. Changes stay session-scoped. The Lynx keeps only its restore and 50 Hz actions and is never offered as a mirror source. Connecting AirPlay and Sidecar targets stays in Control Center because no public API starts them.
