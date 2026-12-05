//
//  Peek.swift
//  Skyscraper
//
//  覗き窓。⌥クリック (または長押し) したリンクを、タブを増やさず今のページの上に浮かべて見る。
//
//  ── 中身は本物のタブ ──
//  覗き窓の中身は TabManager.makeTab で作った Tab そのもので、
//  名簿 (tabs) に載せていないだけだ。だからパスワードの差し込み・
//  広告ブロック・プロファイル・プライベートの置き場は全部そのまま効く。
//  「Open as Tab」は読み込み直さず、この Tab を名簿へ差し込むだけで済む。
//
//  名簿に載っていないので、セッションの保存・タブの見回り (畳む)・AI のグループ分け・拡張の tabs API のどれにも出てこない。
//  タブになった瞬間から、全部に顔を出す。
//
//  ── 閉じ方 ──
//  Esc、外側を押す、× を押す、⌘W。別のタブへ移った時も閉じる。
//  閉じる時は ⇧⌘T の控えに積まない——タブとして開いた物ではないから。
//
//  TabManager の側 (openPeek / closePeek / promotePeek) は、
//  makeTab と後片付けが private なので ContentView.swift に置いてある
//

import AppKit
import SwiftUI
import WebKit

struct PeekOverlay: View {
    @ObservedObject var tab: Tab
    let onClose: () -> Void
    let onPromote: () -> Void

    // Esc を拾う見張り。WKWebView が焦点を持っていても届くよう、
    // SwiftUI の onExitCommand ではなく AppKit の層で拾う
    @State private var escMonitor: Any?

    var body: some View {
        ZStack {
            // 外側の帳。押せば閉じる
            Deco.ink.opacity(0.62)
                .contentShape(Rectangle())
                .onTapGesture { onClose() }

            VStack(spacing: 0) {
                header
                Rectangle().fill(Deco.faintGold).frame(height: 1)
                WebView(webView: tab.webView, isInteractive: true)
                    .id(tab.webViewGeneration)
            }
            .background(Deco.ink)
            // 金の二重罫。外は濃く、内は淡く
            .overlay(Rectangle().stroke(Deco.gold, lineWidth: 1))
            .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 1).padding(-5))
            .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
            .padding(.horizontal, 56)
            .padding(.vertical, 32)
        }
        .onAppear(perform: startEscWatch)
        .onDisappear(perform: stopEscWatch)
    }

    // ── 見出し ──

    private var header: some View {
        HStack(spacing: 10) {
            // 菱形の点。縦タブの見出しと同じ意匠
            Image(systemName: "diamond.fill")
                .font(.system(size: 6))
                .foregroundColor(Deco.gold)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, design: .serif))
                    .tracking(1)
                    .foregroundColor(Deco.cream)
                    .lineLimit(1)
                Text(host)
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            if tab.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(Deco.gold)
            }

            Button(action: onPromote) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.forward.square")
                    Text("Open as Tab")
                }
                .font(.system(size: 11, design: .serif))
                .tracking(1)
                .foregroundColor(Deco.gold)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Open as Tab (⌘↩)")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Deco.gold)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Deco.panel)
    }

    private var title: String {
        tab.pageTitle.isEmpty ? host : tab.pageTitle
    }

    private var host: String {
        tab.webView.url?.host() ?? URL(string: tab.urlText)?.host() ?? tab.urlText
    }

    // ── Esc ──
    //
    // 窓が二枚あってそれぞれ覗き窓を開いていても、押された窓の分だけ閉じる。
    // 全画面再生中は WebView が別の窓へ出ているので、この照合で自然に外れる
    // (全画面を抜ける Esc で覗き窓まで閉じない)
    private func startEscWatch() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53,
                  let window = tab.webView.window,
                  event.window === window else { return event }
            onClose()
            return nil
        }
    }

    private func stopEscWatch() {
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
    }
}

// MARK: - 長押し

// リンクを押さえたまま少し待つと、⌥クリックと同じ覗き窓が開く。
// Force Touch のトラックパッドなら、強く押し込んだ時点ですぐ開く。
//
// ── WebKit 標準の覗き窓は止める ──
// 強く押し込むと、WebKit は自前のリンクの下見 (immediate action) を出す。
// これが長押しとぶつかるので、リンクの上でだけ webkitmouseforcewillbegin を
// preventDefault して黙らせる (Apple が案内している正規の止め方)。
// allowsLinkPreview = false で丸ごと切らないのは、単語の上での「調べる」
// (辞書) やデータ検出まで消えてしまうからだ。
//
// ── なぜ JS で拾うのか ──
// native で mouseDown を見張ると、押された所がリンクかどうかを
// 後から訊きに行くことになり、指を離した時の click も止められない。
// ページ側なら、押された要素も、離した時の click も同じ場所で扱える。
//
// ── なぜ別の世界か ──
// ページと同じ世界に口を開けると、ページの JS が postMessage を叩くだけで
// 利用者の操作なしに覗き窓を開けてしまう (ポップアップ遮断の抜け穴)。
// 見張りも口も専用の世界に置き、ページからは見えないようにする。
// DOM とイベントは共有されるので、押す・離す・click はそのまま見える。
// 加えて native 側でも「今まさに左ボタンが押されている」ことを確かめる。
//
// ── 離した時の click ──
// 覗き窓が開いた後に指を離すと、mouseUp は押された WKWebView に届き、
// そのままだとリンクの click が走って元のタブまで飛んでしまう。
// 開いた直後の click を一度だけ、ページより先に握り潰す
enum PeekLongPress {

    static let world = WKContentWorld.world(name: "SkyscraperPeekPress")

    static let messageHandlerName = "skyscraperPeekPress"

    // 全フレームに仕込む。枠の中のリンクも⌥クリックなら覗けるので揃える
    static let userScript = WKUserScript(
        source: source,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: false,
        in: world
    )

    // 飛び先を取り出す。⌥クリックと同じく http(s) に限る
    static func parse(_ body: Any) -> String? {
        guard let dict = body as? [String: Any],
              let href = dict["href"] as? String,
              let url = URL(string: href),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url.absoluteString
    }

    private static let source = """
    (() => {
        if (window.__skyPeekPress) { return; }
        window.__skyPeekPress = true;

        // 押さえる長さ。短いと普通のクリックを取り違え、長いと待たされる
        const HOLD_MS = 500;
        // これ以上動いたら長押しではなく、ドラッグか文字の選択とみなす
        const SLOP = 5;

        let timer = null;
        let startX = 0;
        let startY = 0;
        // この時刻までに来た click を一度だけ握り潰す
        let swallowUntil = 0;

        const cancel = () => {
            if (timer !== null) {
                clearTimeout(timer);
                timer = null;
            }
        };

        // リンクの拾い方は LinkHover と同じ。
        // composedPath で Shadow DOM の中も見る
        const anchorFrom = (event) => {
            const path = typeof event.composedPath === 'function' ? event.composedPath() : [];
            for (const node of path) {
                if (!node || node.nodeType !== 1) { continue; }
                const tag = (node.tagName || '').toUpperCase();
                if (tag === 'A' || tag === 'AREA') { return node; }
            }
            const target = event.target;
            return (target && target.closest) ? target.closest('a[href], area[href]') : null;
        };

        const hrefOf = (el) => {
            if (!el.hasAttribute || !el.hasAttribute('href')) { return null; }
            if (typeof el.href === 'string') { return el.href || null; }
            try {
                return new URL(el.getAttribute('href'), el.baseURI || document.baseURI).href;
            } catch (e) {
                return null;
            }
        };

        // 覗き窓で開ける飛び先か。⌥クリックと同じく http(s) に限る
        const peekable = (anchor) => {
            if (!anchor) { return null; }
            const href = hrefOf(anchor);
            return (href && /^https?:/i.test(href)) ? href : null;
        };

        // 覗き窓を開く。長押しが満ちた時と、強く押し込んだ時の両方がここへ来る。
        // 押している間にページが href を書き換えることがある
        // (検索結果の飛び先の差し替えなど) ので、読むのはこの時点
        const fire = (anchor) => {
            cancel();
            const href = peekable(anchor);
            if (!href) { return; }
            swallowUntil = Date.now() + 3000;
            window.webkit?.messageHandlers?.skyscraperPeekPress?.postMessage({ href: href });
        };

        document.addEventListener('mousedown', (event) => {
            cancel();
            // 左ボタンだけ。修飾キー付きはそれぞれの役目 (⌘ = 新規タブ、⌥ = 覗き窓、
            // ⌃ = 右クリック) があるので邪魔しない
            if (event.button !== 0) { return; }
            if (event.metaKey || event.altKey || event.ctrlKey || event.shiftKey) { return; }
            const anchor = anchorFrom(event);
            if (!anchor) { return; }
            startX = event.screenX;
            startY = event.screenY;
            timer = setTimeout(() => {
                timer = null;
                fire(anchor);
            }, HOLD_MS);
        }, true);

        // ── 強い押し込み (Force Touch) ──
        //
        // 前触れ (mousedown より先に来る) で、リンクの上なら WebKit の下見を止める。
        // リンク以外 (単語・住所・日付など) は素通しして「調べる」を残す
        document.addEventListener('webkitmouseforcewillbegin', (event) => {
            if (peekable(anchorFrom(event))) {
                event.preventDefault();
            }
        }, true);

        // 押し込みきった所で、長押しを待たずに開く
        document.addEventListener('webkitmouseforcedown', (event) => {
            if (event.metaKey || event.altKey || event.ctrlKey || event.shiftKey) { return; }
            const anchor = anchorFrom(event);
            if (!peekable(anchor)) { return; }
            fire(anchor);
        }, true);

        document.addEventListener('mousemove', (event) => {
            if (timer === null) { return; }
            if (Math.abs(event.screenX - startX) > SLOP
                || Math.abs(event.screenY - startY) > SLOP) {
                cancel();
            }
        }, true);

        document.addEventListener('mouseup', () => {
            cancel();
            // click は mouseup の直後に同じ流れで来る。
            // 来なかった時 (指が別の要素の上で離れた等) に札が残らないよう、次の番で畳む
            if (swallowUntil > 0) {
                setTimeout(() => { swallowUntil = 0; }, 0);
            }
        }, true);

        // ページの登録より先に走るよう、window の捕捉段で受ける
        window.addEventListener('click', (event) => {
            if (Date.now() >= swallowUntil) { return; }
            swallowUntil = 0;
            event.preventDefault();
            event.stopImmediatePropagation();
        }, true);

        for (const type of ['dragstart', 'wheel', 'scroll', 'contextmenu', 'blur']) {
            window.addEventListener(type, cancel, true);
        }
        document.addEventListener('visibilitychange', cancel, true);
    })();
    """
}

extension Tab {
    // 見張りからの知らせ。⌥クリックと同じ連絡先へ回すので、
    // 覗き窓の中で長押しした時は覗き窓の中で開き直す
    func handlePeekPress(_ body: Any) {
        // 本当に押さえている最中か。口はページからは叩けないが、
        // 指の状態でも裏を取っておく
        guard NSEvent.pressedMouseButtons & 1 != 0,
              webView.window?.isKeyWindow == true,
              let href = PeekLongPress.parse(body) else { return }
        openPeek?(href)
    }
}
