# Run in PowerShell from this folder. Requires Flutter + Android Studio (both free).
flutter create --org com.taskman --project-name taskman app
Copy-Item lib\main.dart app\lib\main.dart -Force
$k = "app\android\app\src\main\kotlin\com\taskman\taskman"
New-Item -ItemType Directory -Force $k | Out-Null
Copy-Item MainActivity.kt "$k\MainActivity.kt" -Force
$m = "app\android\app\src\main\AndroidManifest.xml"
(Get-Content $m -Raw) -replace '<application', '<uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/><uses-permission android:name="android.permission.INTERNET"/><application' | Set-Content $m
Set-Location app
flutter build apk --release
Write-Host "APK: app\build\app\outputs\flutter-apk\app-release.apk"
