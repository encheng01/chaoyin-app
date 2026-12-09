//
//  ChaoyinCarPlayCore.swift
//  潮音 · CarPlay 数据层与播放器
//
//  车机端不加载网页，直接走 cy.qzxf.cc 的 REST 接口：
//    GET /api/favs?token=      -> 我的收藏
//    GET /api/v1/search?keyword=&limit= -> 搜索
//    GET /api/play?id=         -> 解析直链（url 字段）
//  播放用 AVPlayer，这样 CarPlay 断连、锁屏、来电打断都能正确续播。
//

import Foundation
import UIKit
import AVFoundation
import MediaPlayer
import WebKit

// MARK: - 曲目模型

struct CYTrait: Codable, Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String?
    var cover: String?
    var duration: Double?

    static func == (lhs: CYTrait, rhs: CYTrait) -> Bool { lhs.id == rhs.id }

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        self.title = (json["title"] as? String) ?? (json["name"] as? String) ?? "未知歌曲"
        self.artist = (json["artist"] as? String) ?? (json["singer"] as? String) ?? "未知歌手"
        self.album = json["album"] as? String
        self.cover = (json["cover"] as? String) ?? (json["cover_url"] as? String) ?? (json["pic"] as? String)
        if let d = json["duration"] as? Double { self.duration = d }
        else if let d = json["duration"] as? Int { self.duration = Double(d) }
        else if let d = json["duration_s"] as? Double { self.duration = d }
        else if let d = json["duration_s"] as? Int { self.duration = Double(d) }
    }
}

// MARK: - 登录态

/// 手机端 Capacitor 的 WKWebView 把登录信息存在 cy.qzxf.cc 的 localStorage（key: chaoyin.user）。
/// 车机端与手机端共用同一个 WKWebsiteDataStore，所以这里起一个隐藏 WKWebView 把 token 捞出来缓存。
final class ChaoyinToken: NSObject, WKNavigationDelegate {

    static let shared = ChaoyinToken()

    private let storeKey = "cy.carplay.token"
    private var probe: WKWebView?
    private var pendings: [(String?) -> Void] = []
    private var finished = false

    var cached: String? {
        get {
            let v = UserDefaults.standard.string(forKey: storeKey) ?? ""
            return v.isEmpty ? nil : v
        }
        set {
            if let v = newValue, !v.isEmpty {
                UserDefaults.standard.set(v, forKey: storeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: storeKey)
            }
        }
    }

    func resolve(_ done: @escaping (String?) -> Void) {
        if let t = cached { done(t); return }
        pendings.append(done)
        if probe != nil { return }              // 正在探测，等本次结果一起回调
        finished = false
        let wv = WKWebView(frame: .zero)
        wv.navigationDelegate = self
        probe = wv
        // 同域根页面能把 document origin 落到 cy.qzxf.cc，从而读到该站 localStorage
        wv.load(URLRequest(url: URL(string: "https://cy.qzxf.cc/")!))

        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, !self.finished else { return }
            self.finish(nil)
        }
    }

    func invalidate() {
        cached = nil
        finish(nil)
    }

    private func finish(_ token: String?) {
        finished = true
        if let t = token, !t.isEmpty { cached = t }
        let callbacks = pendings
        pendings.removeAll()
        probe?.stopLoading()
        probe = nil
        for cb in callbacks { cb(token) }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("localStorage.getItem('chaoyin.user')") { [weak self] value, _ in
            guard let self, !self.finished else { return }
            guard let raw = value as? String,
                  let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = obj["token"] as? String else {
                // 可能是未登录，也可能是网页还没写入；再给一次机会读 token 单键
                webView.evaluateJavaScript("localStorage.getItem('chaoyin.token')") { v2, _ in
                    self.finish(v2 as? String)
                }
                return
            }
            self.finish(token)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(nil)
    }
}

// MARK: - 接口

enum ChaoyinAPI {

    static let base = "https://cy.qzxf.cc"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg)
    }()

    static func fetchJSON(_ path: String,
                          query: [String: String] = [:],
                          completion: @escaping (Result<[String: Any], Error>) -> Void) {
        var comps = URLComponents(string: base + path)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else {
            completion(.failure(err("地址拼装失败")))
            return
        }
        session.dataTask(with: url) { data, resp, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                completion(.failure(err("服务器返回 \(code)")))
                return
            }
            completion(.success(obj))
        }.resume()
    }

    /// 我的收藏
    static func favorites(token: String, completion: @escaping (Result<[CYTrait], Error>) -> Void) {
        fetchJSON("/api/favs", query: ["token": token]) { result in
            switch result {
            case .success(let json):
                let arr = (json["favs"] as? [[String: Any]]) ?? []
                completion(.success(arr.compactMap { CYTrait(json: $0) }))
            case .failure(let e):
                completion(.failure(e))
            }
        }
    }

    /// 搜索（洛雪聚合音源，返回 lx:tx / lx:kg … 的 id）
    static func search(keyword: String, completion: @escaping (Result<[CYTrait], Error>) -> Void) {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { completion(.success([])); return }
        fetchJSON("/api/v1/search", query: ["keyword": kw, "limit": "30"]) { result in
            switch result {
            case .success(let json):
                let arr = (json["items"] as? [[String: Any]]) ?? []
                completion(.success(arr.compactMap { CYTrait(json: $0) }))
            case .failure(let e):
                completion(.failure(e))
            }
        }
    }

    /// 解析可播放直链
    static func streamURL(for id: String, completion: @escaping (Result<URL, Error>) -> Void) {
        fetchJSON("/api/play", query: ["id": id]) { result in
            switch result {
            case .success(let json):
                if let s = json["url"] as? String, let u = URL(string: s) {
                    completion(.success(u))
                } else if let s = json["stream"] as? String,
                          let u = URL(string: base + s) {
                    completion(.success(u))
                } else {
                    completion(.failure(err((json["error"] as? String) ?? "没有拿到播放地址")))
                }
            case .failure(let e):
                completion(.failure(e))
            }
        }
    }

    private static func err(_ msg: String) -> NSError {
        NSError(domain: "chaoyin.carplay", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
    }
}

// MARK: - 播放器

final class ChaoyinPlayer: NSObject {

    static let shared = ChaoyinPlayer()

    private let player = AVPlayer()
    private var queue: [CYTrait] = []
    private var index: Int = -1
    private var timeObserver: Any?
    private var artworkTask: URLSessionDataTask?
    private var ready = false

    private(set) var current: CYTrait?
    private(set) var isPlaying: Bool = false

    /// 队列/曲目变化时通知车机界面刷新
    var onTrackChanged: ((CYTrait?) -> Void)?

    // MARK: 启动

    func configure() {
        guard !ready else { return }
        ready = true

        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default, options: [])
            try s.setActive(true)
        } catch { }

        player.actionAtItemEnd = .pause
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                              object: nil,
                                              queue: .main) { [weak self] note in
            guard let self,
                  (note.object as? AVPlayerItem) === self.player.currentItem else { return }
            self.next()
        }

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 2, preferredTimescale: 600),
                                                      queue: .main) { [weak self] _ in
            self?.refreshNowPlayingTime()
        }

        registerRemoteCommands()
    }

    // MARK: 队列

    func setQueue(_ tracks: [CYTrait], startAt index: Int) {
        queue = tracks
        self.index = max(0, min(index, tracks.count - 1))
        loadCurrent()
    }

    func play(track: CYTrait, in tracks: [CYTrait]? = nil) {
        if let tracks = tracks, !tracks.isEmpty {
            queue = tracks
            index = tracks.firstIndex(of: track) ?? 0
        } else if queue.firstIndex(of: track) == nil {
            queue.insert(track, at: 0)
            index = 0
        } else {
            index = queue.firstIndex(of: track) ?? 0
        }
        loadCurrent()
    }

    func toggle() {
        if isPlaying {
            pause()
        } else if player.currentItem == nil {
            loadCurrent()
        } else {
            resume()
        }
    }

    func resume() {
        player.play()
        isPlaying = true
        MPNowPlayingInfoCenter.default().playbackState = .playing
    }

    func pause() {
        player.pause()
        isPlaying = false
        MPNowPlayingInfoCenter.default().playbackState = .paused
    }

    func next() {
        guard !queue.isEmpty else { return }
        index = (index + 1) % queue.count
        loadCurrent()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        index = (index - 1 + queue.count) % queue.count
        loadCurrent()
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    var elapsed: Double {
        let t = player.currentTime().seconds
        return t.isFinite ? t : 0
    }

    var duration: Double {
        if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 { return d }
        return current?.duration ?? 0
    }

    // MARK: 内部

    private func loadCurrent() {
        guard queue.indices.contains(index) else { return }
        let track = queue[index]
        current = track
        onTrackChanged?(track)
        saveRecent(track)

        ChaoyinAPI.streamURL(for: track.id) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let url):
                let item = AVPlayerItem(url: url)
                self.player.replaceCurrentItem(with: item)
                self.resume()
                self.updateNowPlaying(artwork: nil)
            case .failure:
                // 换源失败：跳到下一首，但不无限循环
                self.isPlaying = false
                MPNowPlayingInfoCenter.default().playbackState = .stopped
                self.updateNowPlaying(artwork: nil)
            }
        }
    }

    private func updateNowPlaying(artwork: UIImage?) {
        guard let t = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let art = artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused

        if artwork == nil, let cover = t.cover, let url = URL(string: cover) {
            artworkTask?.cancel()
            artworkTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data = data, let image = UIImage(data: data) else { return }
                DispatchQueue.main.async { self?.updateNowPlaying(artwork: image) }
            }
            artworkTask?.resume()
        }
    }

    private func refreshNowPlayingTime() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: 车机方向盘按键 / 车机屏幕控制

    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.toggle()
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: e.positionTime)
            return .success
        }
    }

    // MARK: 最近播放（本地留存，车机断连重连后还能继续）

    private let recentKey = "cy.carplay.recent"

    func recentTracks() -> [CYTrait] {
        guard let data = UserDefaults.standard.data(forKey: recentKey),
              let list = try? JSONDecoder().decode([CYTrait].self, from: data) else { return [] }
        return list
    }

    private func saveRecent(_ track: CYTrait) {
        var list = recentTracks()
        list.removeAll { $0.id == track.id }
        list.insert(track, at: 0)
        if list.count > 30 { list = Array(list.prefix(30)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: recentKey)
        }
    }
}
