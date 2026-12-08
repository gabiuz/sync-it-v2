# GPX Lab

A mobile workbench for inspecting, combining, editing, and exporting fitness activity files before uploading them to platforms like Strava.

## Language

**Source File**:
An imported GPX, TCX, FIT, or KML file exported from a watch or wellness app as input to an editing session.
_Avoid_: Raw file, track file, upload

**Health Workout**:
An external workout record read on-device from Apple Health or Health Connect that can be imported as an **Activity** or used to enrich an **Activity**'s missing **Channels**.
_Avoid_: Health file, health session

**Export File**:
The generated GPX, TCX, FIT, or KML file produced from an edited activity for manual upload or sharing to a target platform.
_Avoid_: Output file, download

**Activity Sticker**:
A transparent graphic generated from an **Activity**'s summary metrics, **Pace Splits**, or route geometry for saving, copying, or sharing outside GPX Lab.
_Avoid_: Workout sticker, share card, overlay

**Activity**:
The format-independent representation of a single workout built from one or more **Source Files** or a **Health Workout** for inspection, editing, and export.
_Avoid_: Session, recording, unqualified workout

**Trackpoint**:
A single timestamped sample along an activity's timeline carrying optional values for each channel.
_Avoid_: Record, waypoint, data point

**Lap**:
A contiguous time-bounded interval within an activity—such as an auto-split or stitch boundary—with its own summary metrics.
_Avoid_: Unqualified split, segment

**Pace Split**:
A uniform distance-bounded slice of an **Activity**, such as 1 km or 1 mi plus any trailing partial slice, used for per-interval **Pace Override** editing independently of **Laps**.
_Avoid_: Lap, kilometer bucket, segment

**Channel**:
A single telemetry series within an activity—such as GPS position, elevation, cumulative distance, heart rate, cadence, or power—that can be kept, stripped, or selected independently.
_Avoid_: Stream, series, sensor track

**Base Timeline**:
The source file whose trackpoint timestamps serve as the master clock when aligning secondary channels during channel blending.
_Avoid_: Master file, primary file

**Channel Blending**:
Combining two or more source files recorded during the same workout by aligning them in time and choosing which source supplies each channel.
_Avoid_: Merge (unqualified)

**Sequential Stitching**:
Concatenating two or more back-to-back source files into one continuous activity.
_Avoid_: Merge (unqualified), join, append

**Strava Tax**:
The downward distance discrepancy that occurs when a target platform recalculates distance from raw GPS points or truncates fractional distance downward rather than honoring the source device's recorded total.
_Avoid_: Distance bug, GPS drift

**Distance Override**:
A user-specified target total distance that proportionally scales an activity's cumulative distance channel across its timeline.
_Avoid_: Distance hack, fake distance

**Elevation Override**:
A user-specified adjustment to an **Activity**'s elevation **Channel** that scales its climb profile to a target total elevation gain, shifts its baseline altitude by a constant offset, or both.
_Avoid_: Elevation hack, altitude edit, fake elevation

**Pace Override**:
A user-specified target pace, either an overall pace scaled across an **Activity** or per-**Pace Split** targets, that retimes **Trackpoint** timestamps while keeping distance fixed.
_Avoid_: Speed hack, fake pace, time warp

**Account**:
A GPX Lab user identity that unlocks persistent **Activity History** across sessions.
_Avoid_: Profile, login

**Guest Mode**:
Using GPX Lab offline without signing into an **Account**, with full **Source File** import, editing, and **Export File** support but no saved **Activity History**.
_Avoid_: Anonymous mode, trial mode

**Activity History**:
The offline-first log of past edited **Activities** stored for a signed-in **Account** so they can be reopened later.
_Avoid_: History log, recent sessions, edit log
