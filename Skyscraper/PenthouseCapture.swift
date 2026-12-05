//
//  PenthouseCapture.swift
//  Skyscraper
//
//  ペントハウスのフェーズ2：画像と範囲の切り抜き。
//
//  ・画像：右クリックした画像の元ファイルを取りに行く。
//    ページと同じ Cookie と Referer を付けるので、ログインが要る画像や
//    直リンク避けのある画像も、ページで見えている物ならたいてい取れる。
//    取れない物 (blob: や、取りに行くと弾かれる物) は、画面に映っている姿を写す
//  ・範囲：ページの上に帳を降ろし、ドラッグした四角をそのまま写す
//
//  どちらも写しは WKWebView.takeSnapshot で、帳 (SwiftUI) は写り込まない
//

import AppKit
import SwiftUI
import WebKit

// MARK: - 元の画像を取りに行く

enum PenthouseImageFetcher {
    // これより大きい物は飾らない (壁に掛ける物ではない)
    static let maxBytes = 40 * 1024 * 1024

    // 取れたら画像のデータを返す。画像として読めない物は nil
    static func fetch(_ url: URL,
                      referer: String?,
                      userAgent: String?,
                      cookies: [HTTPCookie]) async -> Data? {
        let scheme = url.scheme?.lowercased() ?? ""
        guard ["http", "https", "data"].contains(scheme) else { return nil }

        var request = URLRequest(url: url, timeoutInterval: 30)
        if scheme != "data" {
            if let referer { request.setValue(referer, forHTTPHeaderField: "Referer") }
            if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
            request.setValue("image/avif,image/webp,image/png,image/svg+xml,image/*;q=0.8,*/*;q=0.5",
                             forHTTPHeaderField: "Accept")
            for (key, value) in cookieHeader(for: url, from: cookies) {
                request.setValue(value, forHTTPHeaderField: key)
            }
        }

        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) { return nil }
            guard !data.isEmpty, data.count <= maxBytes,
                  let image = NSImage(data: data),
                  image.size.width > 0, image.size.height > 0 else { return nil }
            return data
        } catch {
            return nil
        }
    }

    // Cookie は自分で組み立てて渡す。共有の入れ物には触らせない
    // (DownloadManager の ResumeDownloader と同じ考え)
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    // 行き先に送ってよい Cookie だけを選んで、Cookie 頭書きにする。
    // ドメイン・パス・Secure・期限を見る
    private static func cookieHeader(for url: URL, from cookies: [HTTPCookie]) -> [String: String] {
        guard let host = url.host()?.lowercased() else { return [:] }
        let path = url.path.isEmpty ? "/" : url.path
        let isHTTPS = url.scheme?.lowercased() == "https"
        let now = Date()
        let matched = cookies.filter { c in
            if let expires = c.expiresDate, expires < now { return false }
            if c.isSecure && !isHTTPS { return false }
            var domain = c.domain.lowercased()
            // 先頭に点が付くのはサブドメインにも送る Cookie。無ければそのホストだけ
            let hostOnly = !domain.hasPrefix(".")
            if !hostOnly { domain.removeFirst() }
            let domainOK = hostOnly
                ? host == domain
                : (host == domain || host.hasSuffix("." + domain))
            return domainOK && path.hasPrefix(c.path)
        }
        return HTTPCookie.requestHeaderFields(with: matched)
    }
}

// MARK: - 写す

extension SkyscraperWebView {
    // 左上を原点にした矩形 (SwiftUI や JS と同じ向き) を、このビューの座標へ直す。
    // takeSnapshot の rect はビューの座標系で受け取る
    func viewRect(fromTopLeft rect: CGRect) -> CGRect {
        let r = rect.intersection(CGRect(origin: .zero, size: bounds.size))
        guard !r.isNull else { return .zero }
        if isFlipped { return r }
        return CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)
    }

    // ページの CSS ピクセルの矩形 (getBoundingClientRect) を、左上原点のビュー座標へ。
    // 右クリック位置の換算 (rightMouseDown) の逆向き
    func topLeftRect(fromCSS rect: CGRect) -> CGRect {
        let scale = pageZoom * magnification
        return CGRect(x: rect.minX * scale, y: rect.minY * scale,
                      width: rect.width * scale, height: rect.height * scale)
    }

    // 左上原点の矩形を写して PNG で返す。画素は画面の解像度のまま (Retina なら倍)
    func snapshotPNG(topLeft rect: CGRect) async -> Data? {
        let target = viewRect(fromTopLeft: rect)
        guard target.width >= 1, target.height >= 1 else { return nil }
        let config = WKSnapshotConfiguration()
        config.rect = target
        config.afterScreenUpdates = true
        return await withCheckedContinuation { continuation in
            takeSnapshot(with: config) { image, _ in
                // NSImage は Sendable でないので、ここで PNG の素のデータにしてから渡す
                continuation.resume(returning: image.flatMap(Self.pngData(of:)))
            }
        }
    }

    private static func pngData(of image: NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        // 画素の数とは別に「画面での大きさ (ポイント)」を持たせる。
        // PNG に解像度 (Retina なら 144dpi) として書き込まれ、読み戻した NSImage の
        // size が画面で見ていた大きさになる。これが無いと「元の大きさ」が倍に膨らむ
        rep.size = image.size
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - カーソルの後始末

// pointerStyle を付けたビューが、マウスの下に居るまま消えると、
// SwiftUI の中に「ここは十字 (や指)」という覚えが古いまま残る。
// こちらで矢印に戻しても、サイドバーのようなカーソルを決めない所へ入った途端、
// SwiftUI がその古い覚えで付け直してしまう (Ken が実機で確認)。
//
// なので消す側は、先に pointerStyle を nil にして SwiftUI に外させ、
// 見届ける間 (leaveDelay) を置いてから消す。reset は念のための保険
enum PenthouseCursor {
    static let leaveDelay: TimeInterval = 0.06

    static func reset() {
        DispatchQueue.main.async { NSCursor.arrow.set() }
    }

    // カーソルを外してから、少し置いて action を走らせる
    static func afterLeaving(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + leaveDelay, execute: action)
    }
}

// MARK: - 範囲を選ぶ帳

// ページの上に降ろす帳。ドラッグした四角だけが明るく抜け、離すとそこを写す。
// 枠 (ペイン) と WebView は同じ矩形に置かれているので、
// ここの座標はそのまま WebView の左上原点の座標になる
struct AreaClipOverlay: View {
    @ObservedObject var tab: Tab

    @State private var start: CGPoint?
    @State private var current: CGPoint?
    // 畳みにかかったか。立ったら十字を外し、見届けてから帳を下ろす
    @State private var closing = false
    // Esc を拾う見張り。WKWebView が焦点を持っていても届くよう、
    // AppKit の層で拾う (覗き窓 Peek.swift と同じ)
    @State private var escMonitor: Any?

    // これより小さい四角は、うっかりのクリックとみなして写さない
    private static let minSide: CGFloat = 8

    private var selection: CGRect? {
        guard let start, let current else { return nil }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 帳。選んだ所だけ抜く (偶奇の塗りで穴を開ける)
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: geo.size))
                    if let selection { p.addRect(selection) }
                }
                .fill(Deco.ink.opacity(0.5), style: FillStyle(eoFill: true))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if start == nil { start = value.startLocation }
                            current = clamp(value.location, to: geo.size)
                        }
                        .onEnded { _ in finish() }
                )
                .pointerStyle(closing ? nil : PointerStyle.rectSelection)

                if let selection {
                    Rectangle()
                        .stroke(Deco.gold, lineWidth: 1)
                        .frame(width: selection.width, height: selection.height)
                        .position(x: selection.midX, y: selection.midY)
                        .allowsHitTesting(false)
                }

                VStack {
                    hint
                    Spacer()
                }
                .padding(.top, 16)
            }
        }
        .onAppear(perform: startEscWatch)
        .onDisappear {
            stopEscWatch()
            // 別のタブへ移るなどで帳が下りたら、選んでいる最中の状態も畳む
            tab.isSelectingArea = false
            PenthouseCursor.reset()
        }
    }

    private var hint: some View {
        HStack(spacing: 12) {
            Image(systemName: "diamond.fill")
                .font(.system(size: 5))
                .foregroundColor(Deco.gold)
            Text("Drag over the area to hang in the Penthouse.")
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.cream)
            Button("Cancel") { cancel() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold, design: .serif))
                .foregroundColor(Deco.gold)
                .help("Cancel (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Deco.panel)
        .overlay(Rectangle().stroke(Deco.gold.opacity(0.6), lineWidth: 1))
    }

    private func clamp(_ p: CGPoint, to size: CGSize) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), size.width), y: min(max(p.y, 0), size.height))
    }

    private func finish() {
        defer { start = nil; current = nil }
        guard let selection,
              selection.width >= Self.minSide, selection.height >= Self.minSide else { return }
        close { tab.hangArea(selection) }
    }

    private func cancel() {
        close { tab.isSelectingArea = false }
    }

    // 十字を外してから畳む (PenthouseCursor の説明を参照)
    private func close(_ action: @escaping () -> Void) {
        guard !closing else { return }
        closing = true
        PenthouseCursor.afterLeaving(action)
    }

    private func startEscWatch() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53,
                  let window = tab.webView.window,
                  event.window === window else { return event }
            cancel()
            return nil
        }
    }

    private func stopEscWatch() {
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
    }
}
