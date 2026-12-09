//
//  CarPlaySceneDelegate.swift
//  潮音 · CarPlay 车机界面
//
//  前置条件（缺一不可）：
//    1. Bundle ID cc.qzxf.chaoyin 已在 Apple Developer 后台获批
//       com.apple.developer.carplay-audio（需说明是音乐类 App）；
//    2. Info.plist 已声明 UISceneConfigurations → CPTemplateApplicationSceneSessionRoleApplication；
//    3. 描述文件里带上上述权限，否则车机主屏不会出现潮音图标（苹果侧限制，不是代码问题）。
//

import CarPlay
import Capacitor
import UIKit

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {

    private var interfaceController: CPInterfaceController?
    private weak var rootList: CPListTemplate?

    private var favorites: [CYTrait] = []
    private var favoritesLoaded = false
    private var favoritesError: String?

    private var searchResults: [CYTrait] = []

    // MARK: - 生命周期

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController

        ChaoyinPlayer.shared.configure()
        ChaoyinPlayer.shared.onTrackChanged = { [weak self] _ in
            self?.refreshEntrySectionIfNeeded()
        }

        let template = CPListTemplate(title: "潮音", sections: [entrySection()])
        rootList = template
        interfaceController.setRootTemplate(template, animated: true, completion: nil)

        reloadFavorites()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        self.interfaceController = nil
    }

    // MARK: - 首页

    private func entrySection() -> CPListSection {
        let nowPlaying = CPListItem(text: "正在播放", detailText: nowPlayingDetail(), image: nil)
        nowPlaying.accessoryType = .disclosureIndicator
        nowPlaying.handler = { [weak self] _, completion in
            self?.pushNowPlaying()
            completion()
        }

        let search = CPListItem(text: "搜索歌曲", detailText: "按歌名或歌手在车机上找歌", image: nil)
        search.accessoryType = .disclosureIndicator
        search.handler = { [weak self] _, completion in
            self?.pushSearch()
            completion()
        }

        return CPListSection(items: [nowPlaying, search], header: "潮音", sectionIndexTitle: nil)
    }

    private func nowPlayingDetail() -> String {
        guard let t = ChaoyinPlayer.shared.current else { return "还没有开始播放" }
        let state = ChaoyinPlayer.shared.isPlaying ? "播放中" : "已暂停"
        return "\(state) · \(t.title) - \(t.artist)"
    }

    private func refreshEntrySectionIfNeeded() {
        guard let root = rootList, !root.sections.isEmpty else { return }
        var sections = root.sections
        sections[0] = entrySection()
        root.updateSections(sections)
    }

    // MARK: - 收藏

    private func reloadFavorites() {
        ChaoyinToken.shared.resolve { [weak self] token in
            guard let self else { return }
            guard let token = token else {
                DispatchQueue.main.async {
                    self.favoritesLoaded = true
                    self.favoritesError = "请先在手机上登录潮音，车机才能读取你的收藏"
                    self.applyFavorites()
                }
                return
            }
            ChaoyinAPI.favorites(token: token) { result in
                DispatchQueue.main.async {
                    self.favoritesLoaded = true
                    switch result {
                    case .success(let list):
                        self.favorites = list
                        self.favoritesError = nil
                    case .failure(let error):
                        self.favoritesError = error.localizedDescription
                        if (error as NSError).code == 401 { ChaoyinToken.shared.invalidate() }
                    }
                    self.applyFavorites()
                }
            }
        }
    }

    private func applyFavorites() {
        guard let root = rootList else { return }
        var sections = root.sections
        let section = makeFavoritesSection()
        // 首页固定三段：入口 / 我的收藏 / 最近播放
        if sections.count >= 2 {
            sections[1] = section
        } else {
            sections.append(section)
        }
        if sections.count >= 3 {
            sections[2] = recentSection()
        } else {
            sections.append(recentSection())
        }
        root.updateSections(sections)
    }

    private func makeFavoritesSection() -> CPListSection {
        if !favoritesLoaded {
            let loading = CPListItem(text: "正在读取收藏…", detailText: nil, image: nil)
            return CPListSection(items: [loading], header: "我的收藏", sectionIndexTitle: nil)
        }
        if let message = favoritesError {
            let item = CPListItem(text: message, detailText: nil, image: nil)
            return CPListSection(items: [item], header: "我的收藏", sectionIndexTitle: nil)
        }
        if favorites.isEmpty {
            let empty = CPListItem(text: "还没有收藏", detailText: "在手机上点红心加进来就会出现在这里", image: nil)
            return CPListSection(items: [empty], header: "我的收藏", sectionIndexTitle: nil)
        }
        let list = favorites
        let items = list.map { track -> CPListItem in
            let item = CPListItem(text: track.title, detailText: track.artist, image: nil)
            item.handler = { _, completion in
                ChaoyinPlayer.shared.play(track: track, in: list)
                completion()
            }
            loadCover(track.cover, for: item)
            return item
        }
        return CPListSection(items: items, header: "我的收藏（\(list.count) 首）", sectionIndexTitle: nil)
    }

    // MARK: - 最近播放

    private func recentSection() -> CPListSection {
        let recent = ChaoyinPlayer.shared.recentTracks()
        guard !recent.isEmpty else {
            let empty = CPListItem(text: "还没有播放记录", detailText: "车机上播放过的歌会自动出现在这里", image: nil)
            return CPListSection(items: [empty], header: "最近播放", sectionIndexTitle: nil)
        }
        let list = recent
        let items = list.map { track -> CPListItem in
            let item = CPListItem(text: track.title, detailText: track.artist, image: nil)
            item.handler = { _, completion in
                ChaoyinPlayer.shared.play(track: track, in: list)
                completion()
            }
            loadCover(track.cover, for: item)
            return item
        }
        return CPListSection(items: items, header: "最近播放", sectionIndexTitle: nil)
    }

    // MARK: - 正在播放

    private func pushNowPlaying() {
        CPNowPlayingTemplate.shared.isUpNextButtonEnabled = false
        interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    // MARK: - 搜索

    private func pushSearch() {
        let search = CPSearchTemplate()
        search.delegate = self
        interfaceController?.pushTemplate(search, animated: true, completion: nil)
    }

    // MARK: - 封面

    private func loadCover(_ urlString: String?, for item: CPListItem) {
        guard let urlString = urlString, let url = URL(string: urlString) else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                item.setImage(image)
            }
        }.resume()
    }
}

// MARK: - 车机搜索

extension CarPlaySceneDelegate: CPSearchTemplateDelegate {

    func searchTemplate(_ searchTemplate: CPSearchTemplate,
                        updatedSearchText searchText: String,
                        completionHandler: @escaping ([CPListItem]) -> Void) {
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else {
            completionHandler([])
            return
        }
        ChaoyinAPI.search(keyword: searchText) { [weak self] result in
            guard case .success(let list) = result else {
                completionHandler([])
                return
            }
            self?.searchResults = list
            let items = list.map { track -> CPListItem in
                let item = CPListItem(text: track.title, detailText: track.artist, image: nil)
                item.handler = { _, done in
                    ChaoyinPlayer.shared.play(track: track, in: list)
                    done()
                }
                return item
            }
            completionHandler(items)
        }
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate,
                        selectedResult item: CPListItem,
                        completionHandler: @escaping () -> Void) {
        completionHandler()
        interfaceController?.popToRootTemplate(animated: true, completion: nil)
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
        // 车机键盘上的搜索按钮：结果已随输入实时刷新，这里不再重复请求
    }
}

// MARK: - 手机端 Scene

// 一旦 Info.plist 声明了 UIApplicationSceneManifest（CarPlay 必需），
// 手机端 UI 也要走场景生命周期，否则启动后是黑屏。
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        if let controller = UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController() {
            window.rootViewController = controller
        } else {
            window.rootViewController = CAPBridgeViewController()
        }
        self.window = window
        window.makeKeyAndVisible()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            _ = ApplicationDelegateProxy.shared.application(UIApplication.shared,
                                                            open: context.url,
                                                            options: [:])
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        _ = ApplicationDelegateProxy.shared.application(UIApplication.shared,
                                                        continue: userActivity,
                                                        restorationHandler: { _ in })
    }
}
