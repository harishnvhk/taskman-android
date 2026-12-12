# Run in PowerShell from this folder. Requires Flutter + Android Studio (both free).
flutter create --org com.taskman --project-name taskman app
Copy-Item lib\main.dart app\lib\main.dart -Force
$k = "app\android\app\src\main\kotlin\com\taskman\taskman"
New-Item -ItemType Directory -Force $k | Out-Null
Copy-Item MainActivity.kt "$k\MainActivity.kt" -Force
Copy-Item TaskmanForegroundService.kt "$k\TaskmanForegroundService.kt" -Force
$m = "app\android\app\src\main\AndroidManifest.xml"
$manifestText = Get-Content $m -Raw
$permissions = @(
    'android.permission.QUERY_ALL_PACKAGES',
    'android.permission.INTERNET',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_SPECIAL_USE',
    'android.permission.POST_NOTIFICATIONS'
)
foreach ($permission in $permissions) {
    if ($manifestText -notmatch [regex]::Escape("android:name=`"android.permission.$permission`"")) {
        $manifestText = $manifestText -replace '<application', "<uses-permission android:name=`"android.permission.$permission`"/><application"
    }
}
$serviceDeclaration = '<service android:name=".TaskmanForegroundService" android:exported="false" android:foregroundServiceType="specialUse"><property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE" android:value="keeps the authenticated PC clipboard link active while the app runs in the background"/></service>'
if ($manifestText -notmatch [regex]::Escape('android:name=".TaskmanForegroundService"')) {
    $manifestText = $manifestText -replace '</application>', "$serviceDeclaration</application>"
}
Set-Content $m $manifestText
Set-Location app
flutter build apk --release
Write-Host "APK: app\build\app\outputs\flutter-apk\app-release.apk"
