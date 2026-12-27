# Splashy Cam for iPhone

Open **SplashyCam.xcodeproj** in Xcode 16 or newer. This SwiftUI app targets iOS 17 and later, with no packages, service accounts or backend. The native app is independent of the older Expo app. The bundle identifier starts at `txt.teddy.splashycam` to match that draft.

## Scope view

Choose **Scope** or **Handheld** in **Mods → Camera**. First launch offers a skippable setup. Mounted opens a guide and live aim check. Handheld goes straight to the camera. Skipping keeps the current mode, which defaults to Scope. Handheld fills the screen and leaves the crosshair and zero out of preview and clips. Date and target settings still apply. Raise to record is off by default and shares one switch across both modes.

In Scope, hold the phone sideways for a top mount or upright for a side mount. The camera loads the saved zero for that rotation and lens. Open **Mods → Aim** for calibration. **Left-handed** swaps the landscape panels. The corner marks frame the live picture. In landscape, zoom sits above the centered shutter with Mods below. Portrait splits the Stats readouts between equal top and bottom panels with the shutter above the bottom panel. Choose **Adjust aim**, spray at a target about 5 m away and tap the impact. Spray again to check, then use the arrows to fine-tune. Use the undo arrow to reverse a tap or nudge. **Skip for now** discards the draft. **Looks good** saves it. **Mods → Aim → Undo last aim change** restores the previous saved aim, including after a reset. Changes save on the phone for this orientation and physical lens. The 2× shortcut shares the main lens zero. Reset restores the 2-inch correction at 5 m for the active profile. Landscape also aims the view 2 inches lower at that distance to account for the mount height.

Scope records the full rear picture at 30 fps, preferring 4K for rear-only capture and using HD for dual capture or when 4K is unavailable. Review opens vertically. **Scope** uses the recorded aim and zoom changes and fills the chosen format. **Full** uses the original rear feed and projects the calibrated crosshair onto it. For Full and Handheld, changing orientation defaults to **Fill**, which crops the edges. Choose **Fit** to keep the whole shot with a soft background. Split keeps the rear shot in its panel even if the front camera stops. Its footer keeps the metrics off the front view. The additional plain landscape copy always keeps the entire rear picture. See [the field test](Tests/Sight.md).

## Show me at the end

Enable **Mods → Camera → Show me at the end** to record a separate front-camera reaction with sound. The switch defaults off and is remembered independently of Bubble and Split. A manual stop saves the main clip in Recent clips before starting the countdown. Tap Stop during the countdown to keep a shorter reaction. Automatic lowering, backgrounding and capture interruptions skip the ending.

Review includes the reaction after a short splash. Trim and speed edits affect the main recording only. Turn off **Include my ending** in Edit → Layout to leave out both the splash and reaction. If the ending fails, retry or explicitly choose to continue without it. The separate landscape original stays rear-only. A completed reaction expires or is deleted with its original.

For device testing, check portrait and both landscape directions in Scope and Handheld. Test the full countdown, early stop, camera interruption and backgrounding during the handoff. Reopen from Recent clips and check sound, face orientation, splash, date and branding with the ending included and removed.

## Run on an iPhone

1. Use **Xcode → Settings → Apple Accounts** to add your own Apple Account. A personal team works for initial device testing. For the shared app, use an account invited to the developer team that manages the bundle ID.
2. Connect and unlock the iPhone. Trust the Mac if asked. Enable Developer Mode under **Settings → Privacy & Security** on the iPhone if prompted, restart and confirm.
3. In Xcode select the blue SplashyCam project, then **Targets → SplashyCam → Signing & Capabilities**. Enable **Automatically manage signing** and pick the team. If the team cannot register the existing ID, use a unique identifier for local testing. Restore the distribution team's ID before archiving.
4. Pick the iPhone in the toolbar, press **⌘R** and grant camera and microphone access. Allow motion access if prompted. Photos add-only access is requested when saving.
5. The small “2” next to REC means both cameras are active. Get permission from everyone you record. The front camera defaults to Off. Bubble and Split show and record both cameras on supported phones.

## Privacy and support

Open Mods → Recent clips within 48 hours to play, re-edit or save the original to Photos. Choosing **Done** keeps the original on this iPhone until it expires. Delete now in Recent clips permanently removes the original without affecting saved copies. Originals are excluded from iCloud Backup. Expired clips are removed while the app is running or when it next opens.

If you leave while recording, Splashy Cam tries to finish the file. After a crash, reopen the app and check Recent clips. The end may be missing, and very short recordings may not be recoverable. A low storage warning means you should free up space. Recording may stop early.

Scroll to the bottom of **Mods** for **Privacy Policy** and **Contact Support**. The policy opens offline. Support opens a draft addressed to splashycam.shop@gmail.com or offers to copy the address when no mail app is available. Both controls are available through the gear even if camera access is denied.

[Apple’s device setup guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)

## Find your settings in Mods

**Camera** opens first. In Scope, **film me too** appears on phones that support simultaneous 0.5× and front capture. It starts off and remembers your choice. The live bubble stays in the readout strip. Zoom stays on the ultrawide lens and uses its saved zero. If the phone gets hot or falls behind, the front view drops out while the rear keeps recording. Review starts with an upper-right bubble. In **Edit → Layout**, choose **Stats** or **No stats** for rear only, **Bubble** for either upper corner, or **Split** for both views. Handheld keeps its separate front camera and layout settings. Under Recording controls, choose whether raising the phone or pressing a volume button starts recording.

In **Mods → Display → Edited videos**, **Date and time** starts on. Turn it off for new edited clips. The plain landscape copy always omits labels. The timestamp follows the recorded time through trims and slow motion.

Enter a **Target name** before recording to add a label such as **TARGET: Blue Team**. Clear it to omit the label from future recordings. The setting stays on this phone and is excluded from iCloud Backup. Each take remembers its own name for re-editing. Anyone who sees the exported video can see the label unless you hide it. In **Edit → Layout**, use **Crosshair in clip** to show or hide the crosshair. Handheld starts with it off. Scope follows your saved choice. Use **… → Date and time** to change the timestamp or the target switch to hide a name before saving or sharing. These choices affect the current edit only. **Recent clips → Save** immediately starts an export with the original settings. Use Re-edit first to change them.

The **Camera clock** shows the current date and time by default in Scope and Handheld before and during recording. Turning it off in Mods → Display leaves the export timestamp setting unchanged. Stats, Reaction and Bubble share the REC indicator, timer, zoom, corners, speed, filter name and orientation settings. Edited exports can include a timestamp at the lower left. The shutter and zoom controls stay off the exported video. Zoom shows the starting magnification. The timer follows the original footage through trims and slow motion.

Choose **Mods → Aim → Edit crosshair** to change the crosshair. The Mods crosshair switch sets the default for Scope clips. Scope always displays a live crosshair. To align the sight, open **Aim → Adjust aim** and follow the prompt.

## Test the updated app

1. Open in portrait. It should stay idle. Tap the gear for **Mods**. In Handheld under **Camera → Front camera**, verify Off on a fresh installation or after upgrading from Hidden. Existing Bubble and Split selections should be preserved.
   Close Mods with Done or tap outside the drawer. Switching between Bubble and Split should preserve the session and zoom. Turning front capture on or off reconfigures the session and keeps the last rear frame visible until ready. After selecting Off, record a clip and verify that Bubble and Reaction exports are unavailable.
2. Enable **Raise to record** in **Mods → Camera**. Lower the phone briefly, then hold it upright. Raise to record waits for a stable angle change. Lower to stop an automatic recording. Test manual start and stop separately. Manual recordings ignore tilt. On iOS 17.2 or later, test a volume button while the camera is active.
3. Tap an available zoom shortcut or slide upward from the shutter. Release to keep recording. Turn sideways before starting a second clip. Orientation is fixed at the start of each take. Check both landscape directions. Split stacks the views in portrait and places the rear view on the left in landscape. The gear drawer follows the camera. Handheld review opens in the recorded format. Rotate the phone either way for full-screen playback. Tap to pause, then use the arrows to return to editing.
4. Try a clap to check sound sync. Choose **Done** on one take and check that it stays in Recent clips without reaching Photos. For the next take choose **edit**, drag the orange handles, then choose **Slow-mo**. Set the section and playback speed. Switch back to Trim and verify the speed indicator and **Reset speed** action. Use **preview selection** to play the whole edited cut.
5. Rear-only Handheld review opens in **Stats**. Choose **Edit → Layout**. Stats overlays recording details on full-frame video. No stats hides the stats and keeps the same framing. With a front recording, Bubble appears on the right below the timer and Reaction puts the front camera below the rear view in portrait and to its right in landscape. Switch between **Vertical** and **Landscape** to compare the same frame. Switch between Fit and Fill and compare the edges of the shot. Pause and change layouts to verify the same frame is shown. Turn off **crosshair in the clip** if you want an empty center. Test both a short clip and a longer recording.
6. From Preview, try **Share** before saving. Cancel, choose **Save to Photos**, allow Photos access and check for **Saved** with a checkmark. Tap **Share** underneath. Cancel sharing and verify the saved clip remains. Sideways recordings should also produce a separate plain rear-only copy at normal speed, trimmed to the chosen range. The share sheet sends the selected format.
7. Temporary exports clear on leaving review or the next app launch after interruption. The app keeps a versioned JSON preference record. See AUDIT.md for feature decisions, differences and remaining checks.

## Simulator check

Use `-checkMovie -checkScope -checkPair` for a short synthetic dual recording. It checks aim and zoom, layout changes, both corners and rear continuity after a simulated front dropout across three rotations. Real camera timing and thermal behavior require hardware.

Run a Debug simulator build with **Product → Scheme → Edit Scheme → Run → Arguments**. Add `-checkMovie` to generate synthetic rear and front feeds and an audio test tone. The test exports each layout and writes its result to `tmp/check.txt` inside the simulator app container. Add `-sixty` to test 60 fps input, `-sideways` or `-reverse` for a landscape take and `-fullReview` for rotated playback. Add `-saveAs` to display the layout selector. Use `-demo -mods -aimMods` or `-demo -mods -displayMods` to preview the other Mods tabs. For UI only, launch with `-demo` and optionally one of `-mods`, `-recording`, `-editor` or `-sideways`. Use `-demo -split` or `-demo -bubble` for labeled test feeds. Add `-sideways` or `-reverse` for opposite landscape directions. Remove these arguments before normal testing.

## TestFlight

1. Use an Apple Developer Program team with upload access. In App Store Connect, open **Apps**, then select the existing app record or create an iOS app with **+ → New App**. Match its bundle ID to the signed target. Use a unique internal SKU for a new record.
2. In Xcode confirm the team, identifier, version and build number under the target. Before each new upload, set Build to the last uploaded build number plus 1 in both configurations. Keep the same number for local rebuilds before upload. Select a physical iPhone or **Any iOS Device** as destination, then **Product → Archive**.
3. In **Window → Organizer → Archives**, select the signed archive. Use **Validate App** first. Choose **Distribute App → App Store Connect** and follow the upload prompts. Use normal App Store Connect distribution if external testing is planned.
4. After processing, open **App Store Connect → Apps → Splashy Cam → TestFlight**. Answer any export compliance questions accurately and fill in test information. Add the build to an internal group for team members. For friends outside the team, create an external group, add the build, submit for beta review if requested, then invite by email or public link. Testers install Apple's TestFlight app and accept the invitation.

[Apple’s distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases) · [TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)

## Recent clips checks

- Run `-checkMovie -quick` to check backup exclusion, recovery, capture metadata, byte equality, scratch cleanup, expiry and permanent deletion. The time tests use a separate folder.
- Run `-checkMovie -interruptMovie`. When `tmp/check.txt` reads READY, stop the process within 60 seconds. Relaunch with `-demo -mods -recent` and play the recovered clip. Only complete fragments can survive.
- On an iPhone, lock the screen while recording, reopen the app and check playback and sound. Repeat after trimming, leaving review, saving and relaunching. Delete now should remove only that original. Check low storage on a test device. Below 1 GB or an estimated 90 seconds left, the camera warns. The estimate uses capture dimensions, camera count, elapsed time and room for a rendered video and Photos. A landscape take reserves more space. Less than five estimated seconds prevents starting. Reaching zero stops the take early. Actual storage varies with video content and slow motion.
- Repeat the interruption check with `-withSound`. For the eight-second fixture, expect about seven completed seconds in both cases, with audio preserved for the sound fixture. A recovery notice should appear in Recent clips and review.
- Use `-checkMovie -quick -saveAs -target` to inspect labels on a small simulator with large text. On an isolated simulator, `-checkMovie -quick -recentSave` exercises the real Photos save flow with a generated clip.
- With Auto-Lock at 30 seconds, check that the live camera and active saves stay awake and that normal lock behavior resumes in Mods, after review or on backgrounding.
