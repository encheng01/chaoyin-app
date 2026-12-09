# 潮音 · iOS CarPlay 适配说明

## 这次改了什么

| 文件 | 作用 |
| --- | --- |
| `ios/App/App/CarPlaySceneDelegate.swift` | 车机界面：入口、我的收藏、最近播放、搜索、正在播放 |
| `ios/App/App/ChaoyinCarPlayCore.swift` | 登录态读取、REST 接口、AVPlayer 播放器、方向盘按键、锁屏信息 |
| `ios/App/App/App.entitlements` | 新增 `com.apple.developer.carplay-audio` |
| `ios/App/App/Info.plist` | 新增 `UISceneConfigurations`（CarPlay Scene，指向 `CarPlaySceneDelegate`） |
| `ios/App/App.xcodeproj/project.pbxproj` | 引入上面两个 Swift 文件、entitlements、弱链接 CarPlay.framework，版本号提到 1.1 (build 2) |

手机端页面、Android、下载站都不受影响；只多了 `CarPlay.framework` 的弱链接，没装车机也不会崩。

## 车机上的样子

1. **首页**（`CPListTemplate`）：`正在播放`（带当前曲名/歌手）、`搜索歌曲`，下面两段是 `我的收藏（N 首）` 和 `最近播放`。
2. **点歌**：点任意一首 → 直接开始播，播放队列就是当前这张列表，上一首/下一首在这个队列里走。
3. **正在播放页**：用系统的 `CPNowPlayingTemplate`，封面、进度条、上/下一首都是苹果渲染，方向盘按键也走 `MPRemoteCommandCenter`。
4. **搜索**：`CPSearchTemplate`，边输边搜（打 `/api/v1/search`，走洛雪聚合音源），选中即播，然后自动回首页。

## 数据怎么走（车机不加载网页）

- 收藏：`GET https://cy.qzxf.cc/api/favs?token=…`
- 播放地址：`GET https://cy.qzxf.cc/api/play?id=…`，取返回里的 `url`
- 搜索：`GET https://cy.qzxf.cc/api/v1/search?keyword=…&limit=30`
- 登录态：手机端 Capacitor 的 WebView 把登录信息写在 `cy.qzxf.cc` 的 localStorage（key `chaoyin.user`）。车机端与手机端共用同一个 `WKWebsiteDataStore`，所以在车机上起一个隐藏 `WKWebView` 读同站 localStorage 拿 token，读到后缓存到 `UserDefaults`（键 `cy.carplay.token`），12 秒读不到就提示“请先在手机上登录”。

播放器用原生 `AVPlayer`，不是 WebView 里的 `<audio>`，所以车机断连、锁屏、来电打断、切歌都能保持正确；已声明 `UIBackgroundModes = audio`，App 退到后台也能续播。

## 三条硬条件（代码之外）

1. **App 已经在 Apple Developer 后台建好**：Bundle ID `cc.qzxf.chaoyin`。
2. **申请 CarPlay 音频权限**：`Certificates, Identifiers & Profiles → Identifiers → cc.qzxf.chaoyin → Capabilities` 勾上 `CarPlay` 的 `Audio`；再到 `developer.apple.com/contact/request/carplay/` 提交“音频类 App”申请，说明是音乐播放器、用什么音源、界面用系统模板。审核一般 1–4 周，个人开发者账号也能申请。
3. **用带这个权限的描述文件签名**：拿到权限后重新生成 Provisioning Profile，Xcode 里 Automatic 签名会自动带上。**没拿到权限前，任何签名（包括现有的共享企业证书、自签工具）都无法让车机主屏出现潮音图标**——这是苹果校验的 entitlement，不是代码能不能编过的问题。

## 为什么这次给的是工程改动、不是新 IPA

CarPlay 版必须用 Xcode + 带 `carplay-audio` 权限的描述文件编译签名，这台 Windows 机器上没有 Xcode，也没有你的开发者证书，所以这次是把代码完整落进工程（`桌面\潮音APP\ios`），在 Mac 上 `open ios/App/App.xcworkspace` 就能直接编译。

如果只想先做一版“不含 CarPlay 权限”的普通 IPA（临时用），把 `project.pbxproj` 里两处 `CODE_SIGN_ENTITLEMENTS = App/App.entitlements;` 删掉即可，其余改动不影响手机端运行；到时候再把这行加回来。

## 怎么验证

1. Mac 上打开 `ios/App/App.xcworkspace`（先 `pod install`），真机跑一次，确认手机端照旧可用。
2. 装 **Additional Tools for Xcode** 里的 **CarPlay Simulator**，接上 iPhone（或模拟器）就能看到车机界面，不用真车。
3. 真车：USB 或无线 CarPlay 连上，车机主屏出现“潮音”→ 进首页看收藏是否拉到 → 点歌听是否出声 → 按方向盘上一首/下一首看是否跟着切。
4. 若首页显示“请先在手机上登录潮音”，说明车机读不到 localStorage：先在手机上打开一次潮音并登录，再重连车机。
