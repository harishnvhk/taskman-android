# Task Manager (Android) - step 1

1. Install Flutter + Android Studio (free).
2. Run `setup.ps1` in PowerShell. It creates the project, copies the code, adds the permission and builds the APK.
3. Install `app-release.apk` on your phone (enable "install unknown apps").

Manual alternative: `flutter create --org com.taskman --project-name taskman app`, copy `lib/main.dart` over `app/lib/main.dart`, copy `MainActivity.kt` to `app/android/app/src/main/kotlin/com/taskman/taskman/`, and add `<uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/>` before `<application` in AndroidManifest.xml.

## Reading the dashboard

- **CPU frequency** is the average current core clock as a percentage of the reported maximum clock. It is not CPU utilization, and may be unavailable on devices that restrict clock-frequency access.
- **Memory** and **storage** usage are calculated as total minus available memory/storage. Android-reported available memory can include reclaimable cache.
- **Network** shows live, device-wide receive and transmit rates calculated from counter deltas and actual sample time, formatted in B/s, KB/s, or MB/s to keep low speeds readable. Readings begin after two samples; the chart shows the recent rate history and its peak. It is not limited to this app; rates are unavailable when Android does not expose the counters.
- Charts fill in as samples arrive. Values that the device cannot report are shown as unavailable rather than treated as zero.
