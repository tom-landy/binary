# Binary - Habits & Focus

**Binary** (`Binary - Habits & Focus`) is Warhound’s daily habit tracker and Work/Rest focus timer for iPhone, iPad, and Apple Watch.

Its **Orbital** interface mirrors the Warhound Binary app icon—deep obsidian dark mode, crisp alabaster light mode, two-stop accent gradients, tactile binary orb toggles, 7-day cadence strips, and a 60-tick chronograph focus dial.

## Generate and open the project

Use macOS with Xcode 16 or later and the iOS and watchOS platforms installed in Xcode Settings. Open Terminal in the extracted `Binary` folder. If you use Homebrew, install [XcodeGen](https://github.com/yonaskolb/XcodeGen) with `brew install xcodegen`. Then run:

```sh
xcodegen generate
open Binary.xcodeproj
```

For a first build, select the **Binary** scheme and an iOS 18+ iPhone simulator, then choose **Product → Run**. You can also build without signing from Terminal:

```sh
xcodebuild -project Binary.xcodeproj -scheme Binary \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Run on your iPhone

1. Add your Apple Developer account in **Xcode → Settings → Accounts**. Use an Apple Developer Program team that can provision the capabilities below.
2. In **Signing & Capabilities**, enable **Automatically manage signing** and choose the same team for all three targets. Create or select these identifiers and capability assignments in your Apple Developer account.

   | Target | Bundle identifier | Capability assignments |
   | --- | --- | --- |
   | Binary | `com.warhound.binary` | App Group `group.com.warhound.binary`, CloudKit `iCloud.com.warhound.binary`, Push Notifications |
   | BinaryWidgets | `com.warhound.binary.widgets` | App Group `group.com.warhound.binary` |
   | BinaryWatch | `com.warhound.binary.watchkitapp` | CloudKit `iCloud.com.warhound.binary`, Push Notifications |

3. Connect and trust your iPhone, enable **Developer Mode** if prompted, and select the phone as the destination for the **Binary** scheme. Choose **Product → Run**.
4. For iCloud and Watch testing, sign into the same iCloud account on the devices. If SwiftData cannot open its CloudKit-backed configuration on iPhone, iPad, or Watch, Binary falls back to a local store and shows its sync status in Settings.

## TestFlight

Already set in the project: version 1.0.1 (build 1), privacy manifests (`PrivacyInfo.xcprivacy`) for the app, widget extension, and Watch app, the encryption declaration (`ITSAppUsesNonExemptEncryption` = NO, so uploads skip the export compliance question), all four iPad orientations, the app category, and a launch background that matches Orbital light and dark mode. Every push to `main` and every pull request is compiled by the GitHub Actions workflow in `.github/workflows/build.yml`.

One-time setup, in this order:

1. In the Apple Developer portal, register the three bundle identifiers, the App Group and the iCloud container listed in the table above.
2. In App Store Connect, create the app record with bundle identifier `com.warhound.binary`.
3. Run Binary once from Xcode on a device signed into iCloud, create a habit and mark it done (so both `CD_Habit` and `CD_HabitLog` exist), then open CloudKit Console, select `iCloud.com.warhound.binary` and choose **Deploy Schema Changes** to production. TestFlight builds use the production CloudKit environment, so sync fails until this is done.

## Xcode Cloud

Builds for TestFlight run on Xcode Cloud. `ci_scripts/ci_post_clone.sh` runs after each clone and generates `Binary.xcodeproj` from `project.yml`, because the project file is not committed. Xcode Cloud assigns a new build number to every build, so `CURRENT_PROJECT_VERSION` no longer needs changing. Change `MARKETING_VERSION` in `project.yml` when you want a new version number.

One-time setup, in Xcode on a Mac:

1. Pull `main`, run `xcodegen generate`, and open `Binary.xcodeproj`.
2. Choose **Product → Xcode Cloud → Create Workflow**, select the **Binary** app, and follow the prompts. When asked, grant Xcode Cloud access to the `tom-landy/binary` GitHub repository.
3. In the workflow editor:
   - **Start Conditions:** Branch Changes on `main`.
   - **Environment:** the latest release of Xcode.
   - **Actions:** add **Archive**, platform iOS, scheme **Binary**, with deployment preparation set to **TestFlight (Internal Testing Only)**.
   - **Post-Actions:** add **TestFlight Internal Testing** and choose your internal testing group.
4. Save, then choose **Start Build** for the first run.

Xcode Cloud signs the build with cloud-managed certificates and the capabilities already registered for the three bundle identifiers. Build logs and results are in Xcode's Report navigator under **Cloud**, and in App Store Connect under **Xcode Cloud**.

To build by hand instead, increase `CURRENT_PROJECT_VERSION`, run `xcodegen generate`, choose **Any iOS Device (arm64)**, then **Product → Archive** and **Distribute App → TestFlight & App Store**.

## Device checks

- On a fresh install, confirm the first-run guide appears, tapping **Add a habit** opens the New habit sheet, and **Settings → About** displays `Binary - Habits & Focus`, the version/build number, and **How Binary works**.
- Create a check-off weekday habit and a timed habit. Toggle the check-off habit in the app and in its Home Screen or Lock Screen widget. Check the row’s 7-day strip, the header gauge, and the streak pill. Tap the orb on the timed habit to mark it done manually, and press and hold any row to edit. Confirm Today, Focus, and New/Edit Habit stay locked without unnecessary scrolling.
- Start a timer, then tap a different timed habit, a preset, Reset, Skip, the inactive Work/Rest segment, or the **Clear** button. Binary should ask before replacing or discarding an active timer.
- Edit or delete a timed habit while it is loaded in Focus and confirm the Focus screen and widgets stay in sync.
- Give a timed habit a one-minute Work timer (and spot-check a 90-minute custom timer for `H:MM:SS` formatting). Pause and resume in the app and in the Live Activity. Let Work finish, reopen Binary if it was suspended, and verify the timed habit logs on the Work deadline’s date.
- Enable completion notifications and test a locked-device timer. Confirm that denying notification permission shows an inline **Open Settings** link instead of silently reverting the toggle. Test Keep screen awake before and after returning from background.
- Add the medium Today widget and toggle habits from it—confirm undone check-off habits surface first, and that toggling a widget while the app is closed syncs to iCloud on next foreground wake.
- Test the Binary Timer widget: confirm the live countdown flips cleanly from Pause to Play at `00:00`. Let a habit-linked Work timer finish with Binary closed, then press Play on the widget: the habit should log, Rest should start, and a Live Activity should appear. Confirm stale Live Activities show `"Open Binary to save"` only for habit-linked Work rounds, and `"Open Binary for the next round"` for Rest and free timers.
- Test Siri shortcuts, Action Button shortcut assignment, and the Binary Focus filter (verifying the Focus filter leaves paused timers untouched and updates the timer widget). Test light and dark appearance, and switch among the 10 gradient accents while a Live Activity is running to confirm live tint updates and app icon matching.
- Open Binary on an iPad and confirm the two-pane layout at regular width. Toggle a habit on the paired Watch and verify iCloud sync and rollover across midnight.
