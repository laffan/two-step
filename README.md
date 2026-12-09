# Two Step

A minimal pedometer for iPhone and Apple Watch, built on the step counts HealthKit already keeps.

- **iPhone:** each day's steps as a chart of 10-minute bars. Two handles pick out a stretch of the day and show the steps taken in it. Drag a handle to resize the range, drag the shaded band to slide it, double-tap the chart to select the whole day. Chevrons move between days, and the range stays put so the same hours can be compared day to day.
- **Apple Watch:** today's steps and how many are left to reach 10,000.
- **Widgets (both):** steps taken above steps still needed for 10,000. iPhone: Home Screen small, Lock Screen rectangular, circular and inline. Watch: rectangular, circular, corner and inline.

Requires iOS 17 and watchOS 10.

## Carrying one device or both

Every count comes from a HealthKit statistics query (`HKStatisticsQuery` or `HKStatisticsCollectionQuery` with `.cumulativeSum`). HealthKit merges overlapping samples from the iPhone, the watch and other sources for those queries, so a walk is counted once whether you carried the phone, the watch or both. Raw sample queries would double count, so the app never sums samples itself.

The watch keeps only about a week of Health data and doesn't sync with the phone in real time, so the watch can be missing steps the phone recorded (and the other way round until they sync). To cover that, the iPhone app sends its total to the watch over WatchConnectivity, and the watch and its complications show the larger of its own total and the phone's.

## Project layout

| Folder | Built into |
| --- | --- |
| `iOS/` | iPhone app |
| `Watch/` | Watch app |
| `Widgets/` | iPhone and Watch widget extensions (one source, `#if os(watchOS)` for watch-only families) |
| `Shared/` | All four targets: HealthKit queries, the App Group cache, the goal |
| `Sync/` | Both apps: refresh, background delivery, WatchConnectivity |
| `Config/` | Entitlements and Info.plist files (not compiled) |

The Xcode project uses folder references (Xcode 16 or later), so new files dropped into a folder are picked up automatically.

## Running it

1. Open `TwoStep.xcodeproj` in Xcode 16 or later.
2. Select the project, then each of the four targets (TwoStep, TwoStepWidgets, TwoStepWatch, TwoStepWatchWidgets), and pick your team under **Signing & Capabilities**. Automatic signing registers the HealthKit and App Group capabilities from the entitlements files.
3. If Xcode says the bundle identifier or App Group is taken, change the `com.laffan.twostep` prefix everywhere it appears: the four `PRODUCT_BUNDLE_IDENTIFIER` settings, `INFOPLIST_KEY_WKCompanionAppBundleIdentifier`, `Config/TwoStepWatch-Info.plist`, the four `.entitlements` files and `StepGoal.appGroup`.
4. Run the **TwoStep** scheme on an iPhone. Allow Steps when Health asks. The watch app installs with it on a paired watch, or run the **TwoStepWatch** scheme directly; open it once on the watch so it can ask for Health access too.
5. Add the widgets from the Home Screen, Lock Screen or watch face editor.

The simulator has no step data unless you add some in its Health app, so a real iPhone and watch are the useful test.

## Notes

- HealthKit can't be read while the iPhone is locked. Widgets then show the last count the app or widget saved in the App Group.
- HealthKit background delivery for steps runs at most about once an hour, so widgets can lag a little behind the Health app between refreshes.
- The whole-day number is one statistics query for the day, so it should match Health. A partial range is the sum of its 10-minute bars (each a deduplicated statistic), so it can differ from a single query over the same hours by a few steps.
