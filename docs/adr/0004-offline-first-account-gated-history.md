# Offline-First Guest Mode with Account-Gated Activity History

GPX Lab remains offline-first and fully usable in **Guest Mode** without signing in—users can import **Source Files** or **Health Workouts**, edit **Activities**, and generate **Export Files** locally with zero network dependency—while persisting an **Activity History** across sessions requires a GPX Lab **Account**. This preserves frictionless offline utility for one-off edits while giving users a clear reason to create an **Account** for durable, sync-ready history.

## Considered Options

- **Zero-account local history**: Previously stored up to 15 local sessions on-device with no account; dropped because history is now an **Account**-backed feature that will sync across sessions and devices.
- **Mandatory sign-in wall**: Rejected because blocking basic offline file repair behind login breaks GPX Lab's offline-first value on trail/race day.

## Consequences

- **Guest Mode** editing is ephemeral: leaving the workbench does not save the **Activity** to **Activity History**.
- Signed-in **Accounts** still operate offline-first, caching **Activity History** locally and syncing when online.
- Onboarding presents **Account** sign-in as an optional, skippable step behind an injectable auth seam so guest usage and feature branches stay decoupled.
