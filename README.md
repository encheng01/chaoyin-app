# 潮音 App（iOS + Android）

这是把线上 `https://cy.qzxf.cc/` 打包成手机 App 的壳工程，基于 Capacitor 7。

App 打开后 WebView 直接加载线上页面，所以**页面以后更新，App 不用重新发版**；
只有原生层（图标、权限、包名）改动时才需要重新打包。

## 目录

```
潮音APP/
├─ capacitor.config.json      # appId / 名称 / 加载地址 cy.qzxf.cc
├─ www/index.html             # 本地兜底页（断网时显示 1 秒再跳线上）
├─ assets/icon.png            # 图标源图（1024+）
├─ android/                   # Android Studio 工程
│  └─ app/src/main/java/cc/qzxf/chaoyin/MainActivity.java   # WebView 定位授权
├─ ios/App/App/               # Xcode 工程（Info.plist 已配定位/相册/后台音频）
└─ .github/workflows/build.yml # 云端编译（不需要 Mac 也能出 ipa）
```

包名 / Bundle ID：`cc.qzxf.chaoyin`。

## 一、改完页面后

网页端改动不影响 App，直接刷新即可；如果改了 `capacitor.config.json`：

```powershell
npm install
npx cap sync
```

## 二、Android 打包（Windows 上就能做，本机已可用）

本机已经装好工具链（都在 D 盘，没装进 C 盘系统盘）：

- JDK 21：`D:\DevTools\jdk21\jdk-21.0.13.1+2`（Gradle 用）
- JDK 17：`D:\DevTools\jdk17\jdk-17.0.21.1+2`（备用）
- Android SDK：`D:\DevTools\android-sdk`（platform-tools / android-35 / build-tools 35.0.0）
- Gradle 8.11.1：`D:\DevTools\gradle\gradle-8.11.1`

一键打包：

```powershell
cd "$env:USERPROFILE\Desktop\潮音APP"
.\build-apk.ps1
```

产物直接落到项目根目录：`潮音-android-debug.apk`（当前 7.3MB），拷到手机安装即可。

手动命令（脚本里也是这套）：

```powershell
$env:JAVA_HOME="D:\DevTools\jdk21\jdk-21.0.13.1+2"
$env:ANDROID_HOME="D:\DevTools\android-sdk"
cd android
& "D:\DevTools\gradle\gradle-8.11.1\bin\gradle.bat" assembleDebug --no-daemon
```

注意：项目路径含中文时 Gradle 会报 `non-ASCII characters`，已在 `android/gradle.properties`
里加了 `android.overridePathCheck=true` 绕过，别删。

上架/正式包用 `assembleRelease`，需要在 `android/app/build.gradle` 里配置签名：

```gradle
signingConfigs {
    release {
        storeFile file("chaoyin.jks")
        storePassword "你的密码"
        keyAlias "chaoyin"
        keyPassword "你的密码"
    }
}
buildTypes { release { signingConfig signingConfigs.release } }
```

生成签名文件：`keytool -genkey -v -keystore chaoyin.jks -alias chaoyin -keyalg RSA -keysize 2048 -validity 10000`

## 三、iOS 打包

iOS 必须有 macOS + Xcode（Apple 的硬性规定）。三条路：

1. **有 Mac**：`cd ios/App && pod install`，用 Xcode 打开 `ios/App/App.xcworkspace`，
   scheme 选 `App`，真机运行；上架需要 Apple 开发者账号（$99/年）配签名。
2. **没 Mac，用云端 macOS 编译**（推荐，免费额度够用）：
   把本目录推到 GitHub，Actions 里的 `iOS 未签名包` 会自动用 macOS 14 runner 编译，
   产出 `chaoyin-unsigned.ipa`。未签名 ipa 需要用自己的证书重签名（Sideloadly / AltStore）才能装真机。
3. **D 盘装 macOS 虚拟机**：本机 CPU 是 Xeon E5-2667 v2（Ivy Bridge，无 AVX2），
   只能跑到 macOS Monterey + Xcode 14，且需要 VMware + macOS Unlocker + 约 12GB 安装镜像，
   装机时间通常 2–4 小时，稳定性一般。除非必须在本机出包，否则不建议。

## 四、当前已配好的原生能力

| 能力 | Android | iOS |
| --- | --- | --- |
| 定位（打开即请求） | `ACCESS_FINE_LOCATION/COARSE` + `MainActivity` 接管 `onGeolocationPermissionsShowPrompt` | `NSLocationWhenInUseUsageDescription` |
| 头像相册/相机 | WebView `input file`（Capacitor 已支持） | `NSPhotoLibraryUsageDescription`、`NSCameraUsageDescription` |
| 后台放歌 | 前台时正常；息屏继续播需另加前台服务 | `UIBackgroundModes: audio`（已配） |
| 全屏 / 状态栏 | Capacitor 默认 edge-to-edge | `viewport-fit=cover` 已配 |

## 五、常见问题

- **打开卡在“定位门”**：先确认系统里给了潮音定位权限；Android 首次会弹系统权限框。
- **页面白屏**：手机网络问题，`www/index.html` 会兜底 1 秒后跳线上；也可在
  `capacitor.config.json` 里把 `server.url` 换成局域网地址调试。
- **改了网页但 App 没变**：App 加载的是线上页面，确认线上已更新（看页面底部 build 号）。
- **Android 编译报 JDK 版本**：装 JDK 17 并设 `JAVA_HOME`。

## iOS 未签名包（云端编译产物）

- 文件：`潮音-ios-unsigned.ipa`（约 4.0 MB，Bundle ID `cc.qzxf.chaoyin`，未签名）
- 来源：GitHub Actions 公共仓库 https://github.com/encheng01/chaoyin-app （macos-15-intel runner，Xcode 16 + Capacitor 7，CODE_SIGNING_ALLOWED=NO）
- 安装：需自签后才能装到 iPhone —— Windows 上用 Sideloadly，或用 Apple ID 通过 AltStore 签名（免费 Apple ID 有效期 7 天，开发者账号 1 年）。
- 若要上架 App Store：需 Apple Developer 99 美元/年，用 Xcode 归档 + 上传 App Store Connect。

