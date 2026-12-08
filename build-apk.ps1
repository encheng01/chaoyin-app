# 一键打包 Android APK（本机已配好 JDK21 + Android SDK）
$env:JAVA_HOME = "D:\DevTools\jdk21\jdk-21.0.13.1+2"
$env:ANDROID_HOME = "D:\DevTools\android-sdk"
$env:PATH = "$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:PATH"
$env:GRADLE_OPTS = "-Dorg.gradle.java.installations.paths=$($env:JAVA_HOME),D:\DevTools\jdk17\jdk-17.0.21.1+2"

Set-Location $PSScriptRoot
npx cap sync android
Set-Location android
& "D:\DevTools\gradle\gradle-8.11.1\bin\gradle.bat" assembleDebug --no-daemon

$apk = "app\build\outputs\apk\debug\app-debug.apk"
if (Test-Path $apk) {
  Copy-Item $apk "..\潮音-android-debug.apk" -Force
  Write-Host "OK -> 潮音-android-debug.apk" -ForegroundColor Green
} else {
  Write-Host "构建失败" -ForegroundColor Red
}
