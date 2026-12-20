# Splashy Cam for iPhone

Open **SplashyCam.xcodeproj** in Xcode 16 or newer. This SwiftUI app targets iOS 17 and later, with no packages, service accounts or backend. The native app is independent of the older Expo app. The bundle identifier starts at `txt.teddy.splashycam` to match that draft.

## Run on an iPhone

1. Use **Xcode → Settings → Apple Accounts** to add your own Apple Account. A personal team works for initial device testing. For the shared app, use an account invited to the developer team that manages the bundle ID.
2. Connect and unlock the iPhone. Trust the Mac if asked. Enable Developer Mode under **Settings → Privacy & Security** on the iPhone if prompted, restart and confirm.
3. In Xcode select the blue SplashyCam project, then **Targets → SplashyCam → Signing & Capabilities**. Enable **Automatically manage signing** and pick the team. If the team cannot register the existing ID, use a unique identifier for local testing. Restore the distribution team's ID before archiving.
4. Pick the iPhone in the toolbar, press **⌘R** and grant camera and microphone access. Allow motion access if prompted. Photos add-only access is requested when saving.
5. The small “2” next to REC means both cameras are active. Get permission from everyone you record. The front camera defaults to Off. Bubble and Split show and record both cameras on supported phones.

## Privacy and support

Scroll to the bottom of **Mods** for **Privacy Policy** and **Contact Support**. The policy opens offline. Support opens a draft addressed to splashycam.shop@gmail.com or offers to copy the address when no mail app is available. Both controls are available through the gear even if camera access is denied.

[Apple’s device setup guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)

## Preview and edit a clip style

Tap the palette beside the shutter before recording, or choose **Mods → Clip crosshair → edit**. This preview uses a graphic background. The decoration appears on recorded clips when **Include in saved clips** is enabled. The same crosshair appears on the rear camera preview before and during recording. The saved-clip switch only affects exports.

## Test the updated app

1. Open in portrait. It should stay idle. Tap the gear for **Mods**. Under **Front camera**, verify Off on a fresh installation or after upgrading from Hidden. Existing Bubble and Split selections should be preserved.
   Close Mods with Done or tap outside the drawer. Switching between Bubble and Split should preserve the session and zoom. Turning front capture on or off reconfigures the session and keeps the last rear frame visible until ready. After selecting Off, record a clip and verify that Bubble and Reaction exports are unavailable.
2. Lower the phone briefly, then hold it upright. Raise to record waits for a stable angle change. Lower to stop an automatic recording. Test manual start and stop separately. Manual recordings ignore tilt. On iOS 17.2 or later, test a volume button while the camera is active.
3. Tap an available zoom shortcut or slide upward from the shutter. Release to keep recording. Turn sideways before starting a second clip. Orientation is fixed at the start of each take. Check both landscape directions. Split stacks the views in portrait and places the rear view on the left in landscape. The gear drawer and palette follow the camera. Clip review remains portrait.
4. Try a clap to check sound sync. Delete one take and check that it never reaches Photos. For the next take choose **edit**, drag the orange handles, then choose **Slow-mo**. Set the section and playback speed. Use **preview selection** to play the whole edited cut.
5. Review opens in **Clean**. Choose **save as**. Stats uses recorded details. Clean removes the frame. With a front recording, Bubble always appears at the top right and Reaction puts the front camera below the rear view. Turn off **crosshair in the clip** if you want an empty center. Test both a short clip and a longer recording.
6. Choose **save to camera roll**, allow Photos access and check the share sheet. Cancel sharing and verify the saved clip remains. Sideways recordings should also produce a separate plain rear-only copy at normal speed, trimmed to the chosen range. The share sheet sends the vertical version.
7. Temporary working files clear on delete, share sheet dismissal or the next app launch after interruption. The app keeps a versioned JSON preference record. See AUDIT.md for feature decisions, differences and remaining checks.

## Simulator check

Run a Debug simulator build with **Product → Scheme → Edit Scheme → Run → Arguments**. Add `-checkMovie` to generate synthetic rear and front feeds and an audio test tone. The test exports each layout and writes its result to `tmp/check.txt` inside the simulator app container. Add `-saveAs` to display the layout selector. For UI only, launch with `-demo` and optionally one of `-mods`, `-recording`, `-editor` or `-sideways`. Use `-demo -split` or `-demo -bubble` for labeled test feeds. Add `-sideways` or `-reverse` for opposite landscape directions. Remove these arguments before normal testing.

## TestFlight

1. Use an Apple Developer Program team with upload access. In App Store Connect, open **Apps**, then select the existing app record or create an iOS app with **+ → New App**. Match its bundle ID to the signed target. Use a unique internal SKU for a new record.
2. In Xcode confirm the team, identifier, version and build number under the target. Increment the build for every new upload. Select a physical iPhone or **Any iOS Device** as destination, then **Product → Archive**.
3. In **Window → Organizer → Archives**, select the signed archive. Use **Validate App** first. Choose **Distribute App → App Store Connect** and follow the upload prompts. Use normal App Store Connect distribution if external testing is planned.
4. After processing, open **App Store Connect → Apps → Splashy Cam → TestFlight**. Answer any export compliance questions accurately and fill in test information. Add the build to an internal group for team members. For friends outside the team, create an external group, add the build, submit for beta review if requested, then invite by email or public link. Testers install Apple's TestFlight app and accept the invitation.

[Apple’s distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases) · [TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
