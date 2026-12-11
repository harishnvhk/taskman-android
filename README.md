# Task Manager (Android) - step 1

1. Install Flutter + Android Studio (free).
2. Run `setup.ps1` in PowerShell. It creates the project, copies the code, adds the permission and builds the APK.
3. Install `app-release.apk` on your phone (enable "install unknown apps").

Manual alternative: `flutter create --org com.taskman --project-name taskman app`, copy `lib/main.dart` over `app/lib/main.dart`, copy `MainActivity.kt` to `app/android/app/src/main/kotlin/com/taskman/taskman/`, and add `<uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/>` and `<uses-permission android:name="android.permission.INTERNET"/>` before `<application` in AndroidManifest.xml.

## Clipboard sharing with a Windows PC

1. Turn on the phone's mobile hotspot and connect the laptop to it.
2. In Taskman, open **My PC** and tap **Start**. Sharing continues while the app is running in the background (a persistent notification confirms it). It stops when you tap **Stop**, close the app task from Recents, or force-stop the app.
3. On the laptop, open PowerShell in this project folder and run:

   ```powershell
   powershell.exe -STA -ExecutionPolicy Bypass -File .\taskman-clipboard.ps1
   ```

4. Enter one of the phone IP addresses and the pairing code shown in Taskman.

The companion uses the local network only; it does not use a cloud relay. It syncs text only, up to 128 KB. Taskman uses a foreground notification while sharing so clipboard access remains active in the background. Closing the app task or tapping Stop disconnects the PC. The laptop companion must remain running. Clipboard traffic is not encrypted, so use this only on a trusted hotspot or LAN.

## Reading the dashboard

- **CPU frequency** is the average current core clock as a percentage of the reported maximum clock. It is not CPU utilization, and may be unavailable on devices that restrict clock-frequency access.
- **Memory** shows physical RAM and swap-backed extended memory separately, including how much of each is used. Its overall percentage includes both when Android exposes swap information. Swap is the system-reported extension and may not match the amount advertised by a device manufacturer.
- **Network** shows live, device-wide receive and transmit rates calculated from counter deltas and the native sample interval, formatted in bps, Kbps, Mbps, or Gbps. Readings begin after two samples; the chart shows the recent rate history and its peak. It is not limited to this app; rates are unavailable when Android does not expose the counters.
- Charts fill in as samples arrive. Values that the device cannot report are shown as unavailable rather than treated as zero.
