# Scope view field test

**Status**  Physical tests pending. Simulator checks use a synthetic target.

Use a stationary water-safe target with a measured grid. Keep the barrel fixed while checking each distance. Note the phone model, physical lens, mount, and recording resolution. Use the rear camera alone for 4K/30 testing. Confirm the original track dimensions and frame rate before exporting. Exported video is HD.

1. Mount the phone, select 1× and open **Mods → Aim → Re-zero**. Spray at 5 m and tap the center of the spray pattern. Spray again and fine-tune using the arrows. Tap **Done**.
2. Record short clips at all three distances without adjusting the zero. Repeat at 2× using the same zero. Note horizontal and vertical impact offsets in centimeters, positive right and down. Water trajectory and parallax can change the impact at other distances.
3. Compare the same target landmark under the live crosshair and the exported crosshair. Record any discrepancy in the last column. Check both landscape rotations, vertical framing, and the uncropped plain landscape copy. In both Scope and Handheld, record the same grid upright and sideways. Save vertical and landscape versions in each available framing. Compare landmarks at all four guide corners with the saved picture. Verify black bands, a centered reticle in Scope, no reticle in sideways Handheld and an edge-to-edge upright Handheld vertical clip. Inspect Full for detail outside the scope.
4. With the barrel fixed, remove and reinstall the phone at 5 m three times. Log the shift of the crosshair against the grid before spraying. A large or inconsistent shift calls for a tighter mount. Repeat with each available physical lens and orientation.
5. Relaunch, switch lenses, switch to Handheld in Mods → Camera, relaunch and verify full-screen recording without a crosshair, return to Scope, and confirm each zero returns. Reset only one profile. Test a distant corner tap for the warning and check for empty edges. Try a close target and compare Scope and Full in review.

| Mount | Range | Zoom | Impact x, y (cm) | Preview vs export |
|---|---|---|---|---|
| Lens left | 2 m | 1× | | |
| Lens left | 2 m | 2× | | |
| Lens left | 5 m | 1× | | |
| Lens left | 5 m | 2× | | |
| Lens left | 8 m | 1× | | |
| Lens left | 8 m | 2× | | |
| Lens right | 2 m | 1× | | |
| Lens right | 2 m | 2× | | |
| Lens right | 5 m | 1× | | |
| Lens right | 5 m | 2× | | |
| Lens right | 8 m | 1× | | |
| Lens right | 8 m | 2× | | |
| Upright | 2 m | 1× | | |
| Upright | 2 m | 2× | | |
| Upright | 5 m | 1× | | |
| Upright | 5 m | 2× | | |
| Upright | 8 m | 1× | | |
| Upright | 8 m | 2× | | |

| Remount at 5 m | First x, y | Second x, y | Third x, y |
|---|---|---|---|
| Lens left | | | |
| Lens right | | | |
| Upright | | | |

## Automated checks

From the ios directory run the geometry tests with the following command.

```sh
swiftc SplashyCam/Sight.swift Tests/SightTests.swift -o /tmp/sight && /tmp/sight
```

For the simulator use Debug launch arguments `-checkMovie -checkScope`. The test records a synthetic off-axis target at two zoom levels, reads saved zoom metadata, checks preview and decoded Scope and Full output in all three orientations, and writes the result to tmp/check.txt in the app container.
