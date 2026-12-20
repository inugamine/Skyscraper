//
//  PageShare.swift
//  Skyscraper
//
//  今見ているページを共有の盤 (AirDrop・メール・メッセージ・メモ…) に渡す。
//
//  入口は二つ:
//  - アドレスバー右端の共有ボタン (星の隣)
//  - File メニューの「Share…」
//
//  macOS の共有先に加えて、X と Bluesky の投稿画面を開く項目を足してある。
//
//  渡すのはページの番地だけ。題名はメールの件名にだけ使う——
//  文字列として一緒に渡すと、メッセージなどで番地と題名が
//  二通に割れて届くため。
//  番地は追跡用の札 (utm_ など) を剥がしてから渡す (CleanLink.swift)。
//  人に渡す時こそ「誰がどこから来たか」を連れて行く理由が無い
//

import AppKit
import SwiftUI
import WebKit

@MainActor
enum PageShare {

    // 共有できるページか。ロビーや Penthouse、http(s) 以外は渡さない
    // (CleanLink.copyPage と同じ線引き)
    static func url(of tab: Tab?) -> URL? {
        guard let tab, !tab.isHome, !tab.isPenthouse,
              let url = tab.webView.url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return CleanLink.cleaned(url) ?? url
    }

    // 盤を出す。ボタンがあればその下から、
    // 無ければ (ボタンが画面に無い・メニューから呼ばれた) ページの右上から出す。
    // manager は SNS の投稿画面を新しいタブで開くのに使う
    static func share(_ tab: Tab?, in manager: TabManager?) {
        guard let tab, let url = url(of: tab) else { return }
        let picker = NSSharingServicePicker(items: [url])
        let delegate = PickerDelegate(tab: tab, manager: manager,
                                      url: url, title: tab.pageTitle)
        // picker の delegate は weak なので、閉じるまでこちらで抱えておく
        currentDelegate = delegate
        picker.delegate = delegate

        if let anchor = PageShareAnchorRegistry.shared.anchor(for: tab) {
            picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        } else {
            let view = tab.webView
            guard view.window != nil else { return }
            let corner = NSRect(x: view.bounds.maxX - 40,
                                y: view.isFlipped ? 0 : view.bounds.maxY - 1,
                                width: 1, height: 1)
            picker.show(relativeTo: corner, of: view, preferredEdge: .minY)
        }
    }

    private static var currentDelegate: PickerDelegate?

    private final class PickerDelegate: NSObject, NSSharingServicePickerDelegate {
        weak var tab: Tab?
        weak var manager: TabManager?
        let url: URL
        let title: String

        init(tab: Tab, manager: TabManager?, url: URL, title: String) {
            self.tab = tab
            self.manager = manager
            self.url = url
            self.title = title
        }

        // macOS の共有先の後ろに、SNS の投稿画面を開く項目を足す
        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                                  sharingServicesForItems items: [Any],
                                  proposedSharingServices proposedServices: [NSSharingService]) -> [NSSharingService] {
            guard manager != nil else { return proposedServices }
            let extra = SocialShareTarget.allCases.map { target in
                NSSharingService(title: target.title,
                                 image: target.image,
                                 alternateImage: nil) { [weak self] in
                    self?.open(target)
                }
            }
            return proposedServices + extra
        }

        // メールを選んだ時に、件名へページの題名を入れる
        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                                  didChoose service: NSSharingService?) {
            if let service, !title.isEmpty {
                service.subject = title
            }
        }

        // 投稿画面は共有元のタブのすぐ下に開いて、そちらへ移る。
        // 同じプロファイルで開くので、そのプロファイルのログインがそのまま効く
        private func open(_ target: SocialShareTarget) {
            guard let manager, let intent = target.intentURL(url: url, title: title) else { return }
            let opened = manager.addTabInBackground(url: intent.absoluteString,
                                                    profile: tab?.profileID,
                                                    opener: tab)
            manager.selectedID = opened.id
        }
    }
}

// MARK: - SNS の投稿画面

// どこも「投稿画面を下書き入りで開く」番地を持っている。
// 開くだけで勝手に投稿はされない——送るのは開いた先で本人が押す
enum SocialShareTarget: CaseIterable {
    case x
    case bluesky

    var title: String {
        switch self {
        case .x: String(localized: "Post on X")
        case .bluesky: String(localized: "Post on Bluesky")
        }
    }

    // 各社の印は使わず、SF Symbols で代える (商標の絵を同梱しないため)
    var image: NSImage {
        let name = switch self {
        case .x: "xmark"
        case .bluesky: "cloud"
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: title) ?? NSImage()
    }

    func intentURL(url: URL, title: String) -> URL? {
        var items: [(String, String)]
        let base: String
        switch self {
        case .x:
            // https://docs.x.com/x-for-websites/post-button/guides/web-intent
            // 番地と文は別の札で渡せる
            base = "https://x.com/intent/tweet"
            items = [("url", url.absoluteString)]
            if !title.isEmpty { items.insert(("text", title), at: 0) }
        case .bluesky:
            // https://docs.bsky.app/docs/advanced-guides/intent-links
            // 札は text 一つだけ。上限は 300 字 (書記素で数える) なので、
            // 番地を残して題名の方を削る
            let link = url.absoluteString
            let room = 300 - link.count - 1
            var head = title
            if head.count > room {
                head = room > 1 ? String(head.prefix(room - 1)) + "\u{2026}" : ""
            }
            base = "https://bsky.app/intent/compose"
            items = [("text", head.isEmpty ? link : head + "\n" + link)]
        }
        // 札は自前で符号化する。URLComponents.queryItems は + や & を
        // そのまま通すことがあり、受け手で空白や札の切れ目に化ける。
        // 英数字と -._~ 以外は全部 % にする
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let query = items.compactMap { name, value in
            value.addingPercentEncoding(withAllowedCharacters: allowed).map { "\(name)=\($0)" }
        }.joined(separator: "&")
        return URL(string: base + "?" + query)
    }
}

// MARK: - 共有ボタン

// アドレスバー右端に立つ。見た目は星ボタンと揃えてある (13pt・金・24×24)
struct PageShareButton: View {
    @ObservedObject var tab: Tab
    let manager: TabManager

    private var disabled: Bool { PageShare.url(of: tab) == nil }

    var body: some View {
        Button {
            PageShare.share(tab, in: manager)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 13))
                .foregroundColor(disabled ? Deco.faintGold : Deco.gold)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help("Share…")
        .background(PageShareAnchorView(tab: tab))
    }
}

// MARK: - 共有の盤の足場

// NSSharingServicePicker は「どの NSView から出すか」を要る。
// ボタンの裏に透明な NSView を敷き、タブごとに覚えておく。
// メニューから呼ばれた時も、手前のタブのボタンから盤を垂らせる。
// タブで引くのは、スプリットビューでボタンが二つ並ぶため
@MainActor
final class PageShareAnchorRegistry {
    static let shared = PageShareAnchorRegistry()

    private final class WeakView {
        weak var view: NSView?
        init(_ view: NSView) { self.view = view }
    }

    private var anchors: [ObjectIdentifier: WeakView] = [:]

    func register(_ view: NSView, for tab: Tab) {
        // 同じ足場が前のタブの分として残っていたら外す。
        // BrowserPane はタブを切り替えても作り直されず、足場を使い回すため
        anchors = anchors.filter { $0.value.view != nil && $0.value.view !== view }
        anchors[ObjectIdentifier(tab)] = WeakView(view)
    }

    func anchor(for tab: Tab) -> NSView? {
        guard let view = anchors[ObjectIdentifier(tab)]?.view,
              view.window != nil, !view.isHiddenOrHasHiddenAncestor else { return nil }
        return view
    }
}

private struct PageShareAnchorView: NSViewRepresentable {
    let tab: Tab

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        PageShareAnchorRegistry.shared.register(view, for: tab)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        PageShareAnchorRegistry.shared.register(nsView, for: tab)
    }
}
