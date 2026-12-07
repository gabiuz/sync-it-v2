# Timestamp Retiming for Pace Override

**Pace Override** holds distance fixed (using **Distance Override** when active) and retimes **Trackpoint** timestamps from the original start time so the **Activity**'s duration matches the target overall pace or per-**Pace Split** targets. Elapsed inter-**Trackpoint** intervals scale uniformly without pause detection, existing **Laps** remap to their retimed boundary **Trackpoints**, and **Export Files** rely on those retimed timestamps rather than synthetic speed fields.

## Considered Options

- **Writing synthetic FIT or TCX speed fields without retiming timestamps**: Rejected because Strava recalculates pace from distance and timestamps, and GPX and KML do not carry speed fields, so synthetic speed values would be ignored or dropped on export.
- **Locking duration and scaling distance**: Rejected because it duplicates **Distance Override** for overall pace and breaks per-**Pace Split** editing, where changing individual split paces would change total distance and split count.
- **Preserving stationary pauses untouched (moving-time scaling)**: Rejected because GPX Lab tracks pure elapsed time, detecting stops requires heuristic thresholds, and long pauses can exceed a user's target split duration and make the edit unsolvable.

## Consequences

- The non-destructive transform pipeline applies overrides in a fixed order: **Distance Override**, then **Pace Override**, then **Elevation Override**, then **Channel** stripping.
- Because **Pace Override** retimes timestamps while **Distance Override** scales cumulative distance, pairing both overrides in GPX or KML exports (which drop cumulative distance) skews pace on platforms that recompute distance from GPS; the export UI extends its GPX and KML warning to cover this case.
- Saved per-**Pace Split** edits record their split length (`1 km` or `1 mi`) alongside split indices so switching unit preferences never misaligns saved splits.
