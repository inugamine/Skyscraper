//
//  ContentView.swift
//  Skyscraper
//
//  Created by inugaminé on 2026/07/11.
//

import SwiftUI
import AppKit
import WebKit
import Combine
import Security
import UniformTypeIdentifiers
import Translation

// MARK: - アール・デコ配色
//
// 色の実体と配色の切り替えは Theme.swift に移した

// MARK: - 自作シェイプ

struct Hexagon: Shape {
    var inset: CGFloat = 9
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let i = min(inset, w / 2)
        p.move(to: CGPoint(x: i, y: rect.minY))
        p.addLine(to: CGPoint(x: w - i, y: rect.minY))
        p.addLine(to: CGPoint(x: w, y: rect.midY))
        p.addLine(to: CGPoint(x: w - i, y: rect.maxY))
        p.addLine(to: CGPoint(x: i, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

struct Zigzag: Shape {
    var teeth: Int = 14
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let step = rect.width / CGFloat(max(teeth, 1))
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x = rect.minX
        var top = true
        while x < rect.maxX - 0.5 {
            x = min(x + step, rect.maxX)
            p.addLine(to: CGPoint(x: x, y: top ? rect.minY : rect.maxY))
            top.toggle()
        }
        return p
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// 半円のサンバースト（扇）。下辺中央を要にして上に開く
struct Sunburst: Shape {
    var rays: Int = 5                     // 放射線の本数
    var arcRatios: [CGFloat] = [1.0, 0.62] // 円弧の半径比（外側から）

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let center = CGPoint(x: rect.midX, y: rect.maxY)
        let radius = min(rect.width / 2, rect.height)

        // 円弧（180°→360°、上側を通る）
        for ratio in arcRatios {
            let r = radius * ratio
            p.move(to: CGPoint(x: center.x - r, y: center.y))
            p.addArc(center: center, radius: r,
                     startAngle: .degrees(180), endAngle: .degrees(360),
                     clockwise: false)
        }

        // 要から伸びる放射線（両端は除き、等間隔に並べる）
        for i in 1...rays {
            let angle = Angle.degrees(180 + 180 * Double(i) / Double(rays + 1))
            let end = CGPoint(
                x: center.x + radius * cos(angle.radians),
                y: center.y + radius * sin(angle.radians)
            )
            p.move(to: center)
            p.addLine(to: end)
        }
        return p
    }
}

// 扇を横に連ねた飾り罫 (フリーズ)。ロゴ下の区切りに使う。
// 各扇は根元がすぼまったパルメット形 (釣鐘を逆さにした輪郭)
struct FanFrieze: Shape {
    var fans: Int = 5       // 手前の段の扇の個数
    var rays: Int = 4       // 各扇の放射線の本数
    var overlap: CGFloat = 0.62  // 扇の幅 (step に対する半径の比)
    var tiers: Int = 1      // 段数 (2 で鱗紋になる)

    // 弧の振り幅。深く回して胴を膨らませる (両端は中心から sin150°=0.5r 下)
    private let startDeg = 150.0
    private let endDeg   = 390.0
    // 要 (根元) は円の中心から半径×1.15 下。弧端 (0.5r) との差が絞りの深さになる
    private let pinchDrop: CGFloat = 1.15

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let step = rect.width / CGFloat(max(fans, 1))
        // 扇一つの全高は (1 + pinchDrop) × 半径。段の持ち上げも足して果に収める
        let lift: CGFloat = 0.85   // 奧の段の持ち上げ (半径比)。絞った根元が谷に深く収まる
        let unitH = 1 + pinchDrop
        let maxRadius = tiers > 1 ? rect.height / (unitH + lift) : rect.height / unitH
        let radius = min(step * overlap, maxRadius)

        func arcPoint(_ c: CGPoint, _ deg: Double) -> CGPoint {
            let a = Angle.degrees(deg).radians
            return CGPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
        }

        func drawFan(base: CGPoint) {
            // 円の中心は要の真上
            let c = CGPoint(x: base.x, y: base.y - radius * pinchDrop)
            let left  = arcPoint(c, startDeg)
            // 両脇は )( のように内に凹む曲線。制御点を軸の近く・低めに置くと、
            // 要からはほぼ垂直に立ち上がり、上で外へ翻る
            let waistL = CGPoint(x: base.x - radius * 0.06, y: base.y - radius * 0.50)
            let waistR = CGPoint(x: base.x + radius * 0.06, y: base.y - radius * 0.50)
            p.move(to: base)
            p.addQuadCurve(to: left, control: waistL)
            p.addArc(center: c, radius: radius,
                     startAngle: .degrees(startDeg), endAngle: .degrees(endDeg),
                     clockwise: false)
            p.addQuadCurve(to: base, control: waistR)
            // 放射線：要から弧の全域へ。輪郭と同じ絞りに沿わせて、
            // 根元で束ねられてから外へ開く曲線にする
            for i in 1...rays {
                let t = Double(i) / Double(rays + 1)
                let end = arcPoint(c, startDeg + (endDeg - startDeg) * t)
                let control = CGPoint(
                    x: base.x + (end.x - base.x) * 0.10,
                    y: base.y - radius * 0.50
                )
                p.move(to: base)
                p.addQuadCurve(to: end, control: control)
            }
        }

        // 奧の段：半歩ずらして一段高く
        if tiers > 1 {
            for f in 0..<(fans - 1) {
                drawFan(base: CGPoint(x: rect.minX + step * (CGFloat(f) + 1.0),
                                      y: rect.maxY - radius * lift))
            }
        }

        // 手前の段
        for f in 0..<fans {
            drawFan(base: CGPoint(x: rect.minX + step * (CGFloat(f) + 0.5),
                                  y: rect.maxY))
        }
        return p
    }
}

// MARK: - ロビーの額縁飾り

// 四隅の飾り。入れ子のL字罫＋対角に降りる段々 (ビルの写し)
// 左上向きに描き、他の隅は反転で使い回す
struct CornerOrnament: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height)

        // 入れ子のL字罫（外から3本）
        for i in 0..<3 {
            let inset = s * 0.10 * CGFloat(i)
            p.move(to: CGPoint(x: inset, y: s))
            p.addLine(to: CGPoint(x: inset, y: inset))
            p.addLine(to: CGPoint(x: s, y: inset))
        }

        // 対角に降りる階段 (段々ビルのモチーフを隅に落とし込む)
        let step = s * 0.11
        var pt = CGPoint(x: s * 0.92, y: s * 0.36)
        p.move(to: pt)
        for _ in 0..<4 {
            pt.x -= step
            p.addLine(to: pt)
            pt.y += step
            p.addLine(to: pt)
        }
        return p
    }
}

// ロビー全面に被せる額縁。二重の枠と四隅の飾り
struct LobbyFrame: View {
    private let corner: CGFloat = 58
    private let pad: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle()
                    .stroke(Deco.gold.opacity(0.6), lineWidth: 1.2)
                    .padding(12)
                Rectangle()
                    .stroke(Deco.faintGold, lineWidth: 0.8)
                    .padding(20)

                ornament(flipX: false, flipY: false)
                    .position(x: pad + corner / 2, y: pad + corner / 2)
                ornament(flipX: true, flipY: false)
                    .position(x: geo.size.width - pad - corner / 2, y: pad + corner / 2)
                ornament(flipX: false, flipY: true)
                    .position(x: pad + corner / 2, y: geo.size.height - pad - corner / 2)
                ornament(flipX: true, flipY: true)
                    .position(x: geo.size.width - pad - corner / 2,
                              y: geo.size.height - pad - corner / 2)
            }
        }
        // 飾りはクリックを拾わない (下のボタン操作を邪魔しない)
        .allowsHitTesting(false)
    }

    private func ornament(flipX: Bool, flipY: Bool) -> some View {
        CornerOrnament()
            .stroke(
                LinearGradient(colors: [Deco.gold, Deco.gold.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1
            )
            .frame(width: corner, height: corner)
            .scaleEffect(x: flipX ? -1 : 1, y: flipY ? -1 : 1)
    }
}

// 扇の両脇に置く、外に向かって降りる段々の袖。
// 高い辺が左 (扇寄り) の右袖を描き、左袖は反転で使い回す
struct SteppedWing: Shape {
    var steps: Int = 4
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let sw = rect.width / CGFloat(max(steps, 1))
        let sh = rect.height / CGFloat(max(steps, 1))
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        var x = rect.minX
        var y = rect.minY
        for _ in 0..<max(steps, 1) {
            x += sw
            p.addLine(to: CGPoint(x: x, y: y))
            y += sh
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.closeSubpath()
        return p
    }
}

// ロビー下端中央の扇飾り。既存の Sunburst を流用し、
// 両脇に段々の袖、要にダイヤを一粒置く
struct LobbyBottomFan: View {
    // 袖のグラデーション：内 (扇寄り) が明るく、外に向かって沈む。
    // 左袖は反転で描くので、同じ定義のまま左右対称になる
    private let wingGradient = LinearGradient(
        colors: [Deco.gold, Deco.gold.opacity(0.25)],
        startPoint: .leading, endPoint: .trailing
    )

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 12) {
                SteppedWing(steps: 4)
                    .stroke(wingGradient, lineWidth: 1)
                    .frame(width: 68, height: 32)
                    .scaleEffect(x: -1)

                Sunburst(rays: 7, arcRatios: [1.0, 0.62])
                    .stroke(
                        // 要 (下) を明るく、先端 (上) を闇に沈ませる
                        LinearGradient(colors: [Deco.gold.opacity(0.30), Deco.gold],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
                    .frame(width: 200, height: 68)

                SteppedWing(steps: 4)
                    .stroke(wingGradient, lineWidth: 1)
                    .frame(width: 68, height: 32)
            }

            Rectangle()
                .stroke(Deco.gold, lineWidth: 1)
                .frame(width: 9, height: 9)
                .rotationEffect(.degrees(45))
        }
    }
}

// MARK: - ブックマーク（保存対応）

struct Bookmark: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var url: String
    // 入っているフォルダの道筋。["仕事", "参考"] なら二階層目。
    // nil なら帯の直下に置く。
    //
    // 木を組まず、平坦な配列のまま道筋だけを持たせている。
    // 階層は描く直前に BookmarkTree が組み直すので、
    // 並べ替えも重複判定も今までの仕組みがそのまま生きる。
    //
    // Optional にしてあるのは古い保存を壊さないため。
    // 自動生成の Codable は、非 Optional の項目の鍵が無いと
    // 既定値に落ちず keyNotFound を投げる。下の init は try? で
    // 受けているので、それをやると保存済みが丸ごと消える
    var folder: [String]? = nil
    // ロビー (新規タブの盤) に近道として並べるか。
    // true なら並べる、false なら並べない、nil は「まだ一度も選んでいない」。
    //
    // Optional なのは folder と同じ理由 (古い保存を壊さないため) に加えて、
    // nil に意味を持たせているからだ。誰も選んでいない間は従来通り
    // 先頭の五件を並べ、一度でも選んだら選んだ分だけを並べる
    // (BookmarkStore.lobbyShortcuts)。
    // iCloud へは [Bookmark] の JSON ごと運ばれるので、この印も一緒に揃う
    var pinned: Bool? = nil
}

@MainActor
final class BookmarkStore: ObservableObject {
    @Published var bookmarks: [Bookmark] {
        didSet {
            save()
            sync?.scheduleUpload()
        }
    }

    // iCloud への持ち回り役。こちらが強く持ち、あちらは弱く持ち返す。
    //
    // 下の init で後回しに結んでいるのは、BookmarkSync が self を必要とするから。
    // 全ての持ち物が埋まるまで self は渡せない
    private var sync: BookmarkSync?

    // 設定画面で入り切りされた時の取次ぎ。
    // 設定側は BookmarkSync を直に見ていないので、ここを通す
    func syncSettingChanged() {
        sync?.settingChanged()
    }

    private let key = "skyscraper.bookmarks.v1"

    init() {
        // 保存済みがあれば読み込む。無ければ空から始める
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) {
            bookmarks = decoded
        } else {
            bookmarks = []
        }

        let sync = BookmarkSync(store: self)
        sync.start()
        self.sync = sync
    }

    private func save() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func isBookmarked(_ url: String) -> Bool {
        bookmarks.contains { $0.url == url }
    }

    // 星ボタン用：登録済みなら外す、無ければ足す
    func toggle(title: String, url: String) {
        guard !url.isEmpty else { return }
        if let idx = bookmarks.firstIndex(where: { $0.url == url }) {
            bookmarks.remove(at: idx)
        } else {
            bookmarks.append(Bookmark(title: title.isEmpty ? url : title, url: url))
        }
    }

    func addBlank() {
        bookmarks.append(Bookmark(title: String(localized: "New bookmark"), url: "https://"))
    }

    // 取り込み用：既にある場所と重ならないものだけを後ろに足し、足した数を返す。
    //
    // 一件ずつ append しないのは didSet のため。あれは差し替わるたびに
    // 全件を JSON へ書き出すので、千件を一件ずつ足すと千回書き出す羽目になる。
    // 手元で組み上げてから、最後に一度だけ差し替える
    func merge(_ incoming: [Bookmark]) -> Int {
        var merged = bookmarks
        var seen = Set(merged.map { Self.dedupeKey($0.url) })
        var added = 0

        for bookmark in incoming {
            let key = Self.dedupeKey(bookmark.url)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            merged.append(bookmark)
            added += 1
        }

        if added > 0 { bookmarks = merged }
        return added
    }

    // 重複を見るための均し。scheme と host の大文字小文字、末尾の /
    // の有無だけで同じ場所が二件に割れるのを防ぐ。
    // 保存する URL そのものには手を触れない（表示も遷移も書かれた通りに）
    private static func dedupeKey(_ url: String) -> String {
        var text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        if var components = URLComponents(string: text), let host = components.host {
            components.scheme = (components.scheme ?? "https").lowercased()
            components.host = host.lowercased()
            text = components.string ?? text
        }
        while text.count > 1, text.hasSuffix("/") { text.removeLast() }
        return text
    }

    func remove(_ bm: Bookmark) {
        bookmarks.removeAll { $0.id == bm.id }
    }

    // 取り込みを引っ返す時の逃げ道。
    // 一件ずつ押して消すのは十件で限界
    func deleteAll() {
        guard !bookmarks.isEmpty else { return }
        bookmarks = []
    }

    // 管理の盤の掴み手での並べ替え：id の項目を、並びの index 番目へ運ぶ。
    // index は「運び終えた後の並び」での位置。
    //
    // 手元で組み替えてから一度だけ差し替える (didSet が一度で済む)
    func move(id: UUID, to index: Int) {
        guard let from = bookmarks.firstIndex(where: { $0.id == id }) else { return }
        let dest = max(0, min(index, bookmarks.count - 1))
        guard from != dest else { return }
        var arr = bookmarks
        let moved = arr.remove(at: from)
        arr.insert(moved, at: dest)
        bookmarks = arr
    }

    // MARK: ロビーの近道

    // 誰も選んでいない間にロビーへ並べる件数 (以前の決め打ちと同じ)
    private static let legacyLobbyCount = 5

    // ロビーに並べる相手を、一度でも自分で選んだか
    private var hasLobbyChoice: Bool {
        bookmarks.contains { $0.pinned != nil }
    }

    // ロビーに並べる分。並び順はブックマークの並びのまま。
    // 件数に上限は無い——選んだだけ並ぶ
    var lobbyShortcuts: [Bookmark] {
        if hasLobbyChoice {
            return bookmarks.filter { $0.pinned == true }
        }
        return Array(bookmarks.prefix(Self.legacyLobbyCount))
    }

    // 管理の盤で印を点ける相手。一行ごとに数え直さずに済むよう、まとめて渡す
    var lobbyPinnedIDs: Set<UUID> {
        Set(lobbyShortcuts.map(\.id))
    }

    // ロビーに並べる／外すの切り替え。
    //
    // 初めて触った時に、全件へ true / false を書き込む。
    // 今ロビーに見えている先頭の五件を「選んだ」ことにして、
    // そこから一件だけ入れ替える——押した途端に他が消える、を避けるため
    func toggleLobbyPin(_ id: UUID) {
        var arr = bookmarks
        guard let i = arr.firstIndex(where: { $0.id == id }) else { return }
        if !hasLobbyChoice {
            for j in arr.indices {
                arr[j].pinned = j < Self.legacyLobbyCount
            }
        }
        arr[i].pinned = !(arr[i].pinned ?? false)
        bookmarks = arr
    }

    // ドラッグでの並べ替え：draggedID の項目を targetID の前または後ろに挿す
    func move(draggedID: String, target targetID: UUID, after: Bool) {
        guard draggedID != targetID.uuidString else { return }
        var arr = bookmarks
        guard let from = arr.firstIndex(where: { $0.id.uuidString == draggedID }) else { return }
        let moved = arr.remove(at: from)
        if let base = arr.firstIndex(where: { $0.id == targetID }) {
            arr.insert(moved, at: after ? base + 1 : base)
        } else {
            arr.append(moved)
        }
        bookmarks = arr
    }
}

// MARK: - コンテキストメニューを引き受ける WKWebView

// 素の WKWebView は、右クリックの「画像をダウンロード」「リンク先のファイルをダウンロード」を
// 選んでも WKDownloadDelegate を一切呼ばず、内部で保存先が決まらないまま
// "Could not create a sandbox extension for ''" を吐いて黙って失敗する (WebKit の既知の不具合)。
// そこで右クリック位置を控えておき、該当メニュー項目の飛び先を自前の処理に差し替えて、
// startDownload(using:) で既存のダウンロード経路 (NSSavePanel の流れ) に合流させる。
final class SkyscraperWebView: WKWebView {
    // 直近の右クリック位置 (CSS ピクセル・左上原点)。elementFromPoint に渡す
    private var lastRightClick: CGPoint = .zero

    // 右クリックの「リンクをプライベートウィンドウで開く」の行き先 (Tab が入れる)。
    // プライベートウィンドウのタブでは nil のままにして、項目そのものを出さない——
    // そこで「新しいタブで開く」を選べば、もうプライベートだ
    var openLinkInPrivate: ((URL) -> Void)?

    // 右クリックの「Penthouse に飾る」の行き先 (Tab が入れる)。選んだ文字を渡す。
    // 実体は Penthouse.swift
    var hangInPenthouse: ((String) -> Void)?
    // 右クリックした画像を Penthouse へ (Tab が入れる)。
    // 画像の番地と、ページ上での位置 (CSS ピクセル) を渡す。
    // 位置は元の画像が取れなかった時に、画面の姿を写すのに使う (PenthouseCapture.swift)
    var hangImageInPenthouse: ((_ src: String, _ cssRect: CGRect) -> Void)?
    // 右クリックの「範囲を Penthouse に飾る」。範囲を選ぶ帳を降ろす (Tab が入れる)
    var beginAreaClip: (() -> Void)?

    // 右クリックの「〜を新規ウィンドウで開く」一式。
    // WebKit 任せにすると、これらは window.open() と同じ道
    // (createWebViewWith、navigationType は .other) を通ってくる。
    // するとポップアップの門番が「クリックに便乗した窓」と区別できずに止め、
    // 知らせバーの「開く」はタブで開いてしまう。
    //
    // 以前はリンクの項目だけ自前の処理に差し替えていたが、
    // 画像の上 (X の写真など) では WebKit は別の項目を出すので素通りしていた。
    // 項目ごとに行き先を自前で探すのはやめ、選ばれたという印だけ付けて
    // 元の処理へ回す。行き先の解決は WebKit に任せるので、枠の中のリンクや
    // blob: の画像でも WebKit 自身と同じものが開く
    private static let newWindowItemIDs: Set<String> = [
        "WKMenuItemIdentifierOpenLinkInNewWindow",
        "WKMenuItemIdentifierOpenImageInNewWindow",
        "WKMenuItemIdentifierOpenMediaInNewWindow",
        "WKMenuItemIdentifierOpenFrameInNewWindow",
    ]
    // 付け替えた項目の、元の行き先。メニューを開くたびに作り直す
    private var forwardedNewWindowItems: [ObjectIdentifier: (target: AnyObject?, action: Selector?)] = [:]
    // 「新規ウィンドウで開く」が選ばれた時刻。createWebViewWith が一度だけ使う
    private var newWindowRequestedAt: Date?

    // 直前に「新規ウィンドウで開く」が選ばれていたか。読んだら印は消える。
    // WebKit からの呼び戻しはすぐ来るので、古い印 (2秒超) は無かったことにする——
    // 行き先が開けず呼び戻しが来なかった場合に、後の window.open() を
    // 素通りさせないため
    func consumeNewWindowRequest() -> Bool {
        guard let at = newWindowRequestedAt else { return false }
        newWindowRequestedAt = nil
        return Date().timeIntervalSince(at) < 2
    }

    // 前に居ない窓での一回目のクリックも受け取るか。
    // 浮かぶ小窓に載っている間だけ立てる (FloatingWindow.swift)——
    // 他のアプリを触りながら小窓の動画を一回で止められるように。
    // 普段の窓では立てない。窓を前に出すつもりのクリックが、
    // ページのリンクやボタンを押してしまうから
    var acceptsFirstMouseAlways = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        acceptsFirstMouseAlways || super.acceptsFirstMouse(for: event)
    }

    // スプリットビューで、触っていない側のページを押したらそちらを選ぶ
    // (アドレスバーが付いてくる)。押下そのものは今まで通りページへ渡す
    override func mouseDown(with event: NSEvent) {
        TabManager.focusPane(of: self)
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        TabManager.focusPane(of: self)
        let p = convert(event.locationInWindow, from: nil)
        // ビューの上下向きと拡大率を JS 座標系に合わせる。
        // 拡大率は二段重ね：⌘+ の pageZoom と、ピンチの magnification
        let topY = isFlipped ? p.y : bounds.height - p.y
        let scale = pageZoom * magnification
        lastRightClick = CGPoint(x: p.x / scale, y: topY / scale)
        super.rightMouseDown(with: event)
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        forwardedNewWindowItems.removeAll()
        for item in menu.items {
            if let id = item.identifier?.rawValue, Self.newWindowItemIDs.contains(id) {
                // 識別子はそのまま残る。下のプライベートの項目は
                // これを目印に差し込むので、付け替えても困らない
                forwardedNewWindowItems[ObjectIdentifier(item)] = (item.target, item.action)
                item.target = self
                item.action = #selector(forwardNewWindowItem(_:))
                continue
            }
            switch item.identifier?.rawValue {
            case "WKMenuItemIdentifierDownloadImage":
                item.target = self
                item.action = #selector(downloadImageAtLastClick(_:))
            case "WKMenuItemIdentifierDownloadLinkedFile":
                item.target = self
                item.action = #selector(downloadLinkAtLastClick(_:))
            default:
                break
            }
        }
        // WebKit はリンクの上で右クリックした時だけ「新しいウィンドウで開く」を出す。
        // それを目印にすれば、リンクかどうかを自前で調べずに済む
        if openLinkInPrivate != nil,
           let index = menu.items.firstIndex(where: {
               $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLinkInNewWindow"
           }) {
            let item = NSMenuItem(title: String(localized: "Open Link in Private Window"),
                                  action: #selector(openLinkInPrivateAtLastClick(_:)),
                                  keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: index + 1)
        }
        // WebKit の「リンクをコピー」の直下に、札を剥がしてコピーする項目を足す。
        // 元の項目は残す——札ごと欲しい場面 (配信元に聞かれた時など) もある
        if let index = menu.items.firstIndex(where: {
            $0.identifier?.rawValue == "WKMenuItemIdentifierCopyLink"
        }) {
            let item = NSMenuItem(title: String(localized: "Copy Clean Link"),
                                  action: #selector(copyCleanLinkAtLastClick(_:)),
                                  keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: index + 1)
        }
        // WebKit は文字を選んでいる時だけ「コピー」を出す。
        // それを目印に、すぐ下へ「Penthouse に飾る」を足す
        if hangInPenthouse != nil,
           let index = menu.items.firstIndex(where: {
               $0.identifier?.rawValue == "WKMenuItemIdentifierCopy"
           }) {
            let item = NSMenuItem(title: String(localized: "Hang in Penthouse"),
                                  action: #selector(hangSelectionInPenthouse(_:)),
                                  keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: index + 1)
        }
        // 画像の上では WebKit が「イメージをコピー」を出す。その直下へ足す
        if hangImageInPenthouse != nil,
           let index = menu.items.firstIndex(where: {
               $0.identifier?.rawValue == "WKMenuItemIdentifierCopyImage"
           }) ?? menu.items.firstIndex(where: {
               $0.identifier?.rawValue == "WKMenuItemIdentifierDownloadImage"
           }) {
            let item = NSMenuItem(title: String(localized: "Hang Image in Penthouse"),
                                  action: #selector(hangImageAtLastClick(_:)),
                                  keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: index + 1)
        }
        // 範囲の切り抜きは、どこで右クリックしても出す。
        // 「要素の詳細を表示」の手前に、区切り線で離して置く
        if beginAreaClip != nil {
            let item = NSMenuItem(title: String(localized: "Hang Area in Penthouse…"),
                                  action: #selector(beginAreaClipFromMenu(_:)),
                                  keyEquivalent: "")
            item.target = self
            if let index = menu.items.firstIndex(where: {
                $0.identifier?.rawValue == "WKMenuItemIdentifierInspectElement"
            }) {
                menu.insertItem(item, at: index)
                menu.insertItem(.separator(), at: index + 1)
            } else {
                if let last = menu.items.last, !last.isSeparatorItem {
                    menu.addItem(.separator())
                }
                menu.addItem(item)
            }
        }
    }

    // 右クリック位置の画像を探し、番地と位置を返す JS。
    // 親を辿り、<img> が無ければ背景画像も見る (downloadImageAtLastClick と同じ探し方)
    private var imageAtLastClickJS: String {
        """
        (() => {
            let el = document.elementFromPoint(\(lastRightClick.x), \(lastRightClick.y));
            while (el) {
                let src = null;
                if (el.tagName === 'IMG') {
                    src = el.currentSrc || el.src || null;
                } else {
                    const bg = window.getComputedStyle(el).backgroundImage || '';
                    const m = bg.match(/url\\(["']?([^"')]+)["']?\\)/);
                    if (m) { src = m[1]; }
                }
                if (src) {
                    const r = el.getBoundingClientRect();
                    let href = src;
                    try { href = new URL(src, document.baseURI).href; } catch (e) {}
                    return { src: href, x: r.left, y: r.top, w: r.width, h: r.height };
                }
                el = el.parentElement;
            }
            return null;
        })();
        """
    }

    @objc private func hangImageAtLastClick(_ sender: Any?) {
        evaluateJavaScript(imageAtLastClickJS) { [weak self] result, _ in
            guard let info = result as? [String: Any],
                  let src = info["src"] as? String else {
                NSSound.beep()
                return
            }
            func number(_ key: String) -> CGFloat {
                CGFloat((info[key] as? NSNumber)?.doubleValue ?? 0)
            }
            let rect = CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h"))
            self?.hangImageInPenthouse?(src, rect)
        }
    }

    @objc private func beginAreaClipFromMenu(_ sender: Any?) {
        beginAreaClip?()
    }

    // 選んでいる文字を返す JS。
    // 入力欄の中の選択は getSelection() に出てこないので、そちらは値から切り出す。
    // パスワード欄は相手にしない (type で弾く)
    private static let selectedTextJS = """
    (() => {
        const el = document.activeElement;
        if (el && (el.tagName === 'TEXTAREA' ||
                   (el.tagName === 'INPUT' && /^(text|search|url|email|tel)$/i.test(el.type)))) {
            try {
                const s = el.value.substring(el.selectionStart, el.selectionEnd);
                if (s) { return s; }
            } catch (e) {}
        }
        return window.getSelection().toString();
    })();
    """

    // 選んだ文字を Penthouse へ。
    // 枠 (iframe) の中の選択は一番上の文書からは見えず、空で返ってくる。
    // その時は黙って見送らずに鳴らす——押したのに何も起きないのが一番困る
    @objc private func hangSelectionInPenthouse(_ sender: Any?) {
        evaluateJavaScript(Self.selectedTextJS) { [weak self] result, _ in
            guard let text = result as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                NSSound.beep()
                return
            }
            self?.hangInPenthouse?(text)
        }
    }

    @objc private func downloadImageAtLastClick(_ sender: Any?) {
        // クリック位置から親を辿って画像を探す。<img> が無ければ背景画像も見る
        let js = """
        (() => {
            let el = document.elementFromPoint(\(lastRightClick.x), \(lastRightClick.y));
            while (el) {
                if (el.tagName === 'IMG') { return el.currentSrc || el.src || null; }
                const bg = window.getComputedStyle(el).backgroundImage || '';
                const m = bg.match(/url\\(["']?([^"')]+)["']?\\)/);
                if (m) { return m[1]; }
                el = el.parentElement;
            }
            return null;
        })();
        """
        startDownload(fromJS: js)
    }

    // 右クリック位置のリンク先を返す JS。ダウンロードとプライベートで開くの両方が使う
    private var linkAtLastClickJS: String {
        """
        (() => {
            const el = document.elementFromPoint(\(lastRightClick.x), \(lastRightClick.y));
            const a = el ? el.closest('a[href]') : null;
            return a ? a.href : null;
        })();
        """
    }

    @objc private func downloadLinkAtLastClick(_ sender: Any?) {
        startDownload(fromJS: linkAtLastClickJS)
    }

    @objc private func openLinkInPrivateAtLastClick(_ sender: Any?) {
        resolveLinkAtLastClick { [weak self] url in self?.openLinkInPrivate?(url) }
    }

    // 印を付けてから WebKit 元来の処理へ回す。
    // WebKit は項目の representedObject で何を選ばれたか知るので、
    // sender は受け取った項目をそのまま渡す
    @objc private func forwardNewWindowItem(_ sender: NSMenuItem) {
        guard let original = forwardedNewWindowItems[ObjectIdentifier(sender)],
              let action = original.action else { return }
        newWindowRequestedAt = Date()
        _ = NSApp.sendAction(action, to: original.target, from: sender)
    }

    // 札を剥がしてコピー。実体は CleanLink.swift
    @objc private func copyCleanLinkAtLastClick(_ sender: Any?) {
        resolveLinkAtLastClick { url in CleanLink.copy(url) }
    }

    // 右クリック位置のリンク先を、別の窓で開ける形で返す。
    // http(s) だけを通す。javascript: を別の窓で開いても、
    // 元のページの文脈が無いので何も起きない
    private func resolveLinkAtLastClick(_ completion: @escaping (URL) -> Void) {
        evaluateJavaScript(linkAtLastClickJS) { result, _ in
            guard let urlString = result as? String,
                  let url = URL(string: urlString),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return }
            completion(url)
        }
    }

    private func startDownload(fromJS js: String) {
        evaluateJavaScript(js) { [weak self] result, _ in
            guard let self,
                  let urlString = result as? String,
                  let url = URL(string: urlString) else { return }
            self.startDownload(using: URLRequest(url: url)) { download in
                // 保存先の決定と進捗の把握は DownloadManager に任せる
                download.delegate = DownloadManager.shared
            }
        }
    }
}

// MARK: - WKWebView ラッパー

// SwiftUI と WKWebView の間に挟む器。
// 全画面再生に入ると、WebKit は WKWebView を別ウィンドウへ引っこ抜き、
// 終わったら元の親に戻す。親が SwiftUI の管理下だと、SwiftUI は
// 「子が居ない」と見て即座に引き戻し、WebKit は梯子を外されて
// 全画面を諦める (一瞬だけ大画面になって戻る症状)。
// SwiftUI にはこの器だけを見せ、WKWebView の出入りは見せない。
final class WebViewContainer: NSView {
    // 裏タブの WebView がクリックを拾わないよう、AppKit の層でも遮断する
    var isInteractive = true

    override func hitTest(_ point: NSPoint) -> NSView? {
        isInteractive ? super.hitTest(point) : nil
    }
}

struct WebView: NSViewRepresentable {
    let webView: WKWebView
    var isInteractive: Bool = true

    func makeNSView(context: Context) -> WebViewContainer {
        let container = WebViewContainer()
        container.isInteractive = isInteractive
        container.isHidden = !isInteractive
        mount(webView, in: container)
        return container
    }

    func updateNSView(_ container: WebViewContainer, context: Context) {
        container.isInteractive = isInteractive
        // 裏タブは AppKit の層でも「隠れている」状態にする。
        //
        // opacity(0) だけだと、ビュー階層上は「窓に載ってて hidden でない」
        // ままなので、WebKit は全タブを表示中だと見なす。すると裏タブで
        // 動画が鳴っている間、WebCore が自前で
        // PreventUserIdleDisplaySleep ("HTMLMediaElement playback") を握り続け、
        // こちらが SleepBlocker で手を放しても画面が寝ない。
        // 描画も全タブ分回り続けるので、そもそも無駄が多い。
        //
        // 隠すのは WKWebView 本体ではなくこの器の方。
        // 全画面再生に入ると WebKit は WKWebView を別の窓へ引っこ抜くので、
        // 本体に isHidden を立てると大画面が真っ黒になる。
        // 器なら、引っこ抜かれている間は中身と縁が切れているので影響しない。
        //
        // マウントは外さないので、戻ってきた時の再読み込みは起きない。
        // 裏タブの読み込みと題名の取得もこれまで通り進む
        container.isHidden = !isInteractive

        // ここでは WKWebView の親子関係に一切手を出さない。
        //
        // 全画面の出入りでは WebKit が自分で親を付け替え、終わったら
        // 元の器に戻す。その途中でこちらが付け直しに行くと、全画面が
        // 即座に中断される (一瞬だけ大画面になって戻る症状)。
        //
        // fullscreenState を見て避けようとしたが、引っこ抜きと
        // 状態の切り替わりには隙間があり、そこを踏むと
        // .notInFullscreen なのに superview が器でない状態を
        // 「迷子」と誤判して引き戻してしまう。
        // 再描画が頻繁なページ（X など）でだけ再現するのはこのせい。
        //
        // 後始末は WebKit の仕事なので任せる
    }

    // 制約ではなく autoresizing で押さえる。
    // 制約は親を離れた瞬間に外され、戻ってきても復活しない
    private func mount(_ webView: WKWebView, in container: WebViewContainer) {
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
    }
}

// MARK: - タブ一枚ぶんの状態

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
final class Tab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    // WKWebView は生成後に configuration を読むとコピーが返るため、
    // 設定は必ず生成前に済ませる。
    //
    // let ではなく var なのは、しばらく触られていないタブを畳む時に
    // 一度捨て、戻ってきた時に作り直すため。
    // 差し替えるのはこのファイルの中からだけ (private(set))
    private(set) var webView: WKWebView

    // WKWebView の器を作る。
    // popup が渡された場合は、WebKit が用意した設定をそのまま使う。
    // 自前の設定で作り直すと window.opener の関係が結ばれず、
    // 「開いた窓が親に結果を返す」流れ (OAuth など) が成立しない
    private static func makeWebView(_ popup: WKWebViewConfiguration?,
                                    dataStore: WKWebsiteDataStore?) -> WKWebView {
        let configuration = popup ?? WKWebViewConfiguration()
        // プライベートウィンドウの非永続ストア。
        //
        // popup には触らない。あれは開いた側の複製で、
        // 既に同じ置き場を指している——差し替えれば
        // クッキーの共有も window.opener の縁も壊れる
        if popup == nil, let dataStore {
            configuration.websiteDataStore = dataStore
        }
        // window.open() から渡される configuration は開いた側の複製だが、
        // userContentController だけは参照ごと共有されている（同じ実体）。
        // そのまま同じ名前のハンドラを足すと
        // "Attempt to add script message handler ... when one already exists" で落ちる。
        // かといって removeAll すると、開いた側のタブのハンドラまで巻き添えで消える。
        // 新しい実体に差し替えて、このタブ専用の注入場所を用意する。
        // processPool と websiteDataStore には触らない——
        // そこを替えるとクッキーの共有も window.opener の関係も壊れる
        if popup != nil {
            configuration.userContentController = WKUserContentController()
        }
        // 拡張機能（Web Extensions）を有効にする。
        // 管理役は全タブ・全ウィンドウで一つを共有する。
        // popup 経由で渡される configuration は開いた側の複製なので、
        // そちらには既に刺さっている——上書きしない
        if configuration.webExtensionController == nil {
            configuration.webExtensionController = WebExtensionManager.shared.controller
        }
        // 動画の全画面ボタン (Fullscreen API) を使えるようにする。
        // macOS の WKWebView はこれが既定で無効で、ページが
        // requestFullscreen() を呼んでも黙って拒否される（おかげで
        // YouTube も X も大画面ボタンが無反応になる）
        configuration.preferences.isElementFullscreenEnabled = true
        // かな漢字変換の確定 Enter がページに素通りするのを塞ぐ。
        // 詳しい事情は IMEGuard.swift に書いた。
        // popup の場合は上で userContentController を差し替えた後なので、
        // どちらの経路で来ても自分の実体に仕込まれる
        configuration.userContentController.addUserScript(IMEGuard.userScript)
        // ピクチャ・イン・ピクチャはここでは開けない。
        // iOS には allowsPictureInPictureMediaPlayback があるが、
        // macOS の WKWebViewConfiguration / WKPreferences には相当する
        // 公開項目が無い。(macOS 26 SDK で確認済み)
        // 標準の requestPictureInPicture() は呼べるが NotSupportedError を返し、
        // 素の <video controls> でさえ WebKit 純正の操作盤に PiP ボタンが出ない。
        // つまり WKWebView 自体で無効化されている。
        // 非公開の _allowsPictureInPictureMediaPlayback を KVC で突く手はあるが、
        // キー名が変われば実行時に例外で落ちるので採用しない
        return SkyscraperWebView(frame: .zero, configuration: configuration)
    }

    @Published var urlText: String = ""
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    // 読み込みの進み具合 (0〜1)。エレベーターの針が指す (ElevatorDial.swift)
    @Published var loadProgress: Double = 0
    @Published var pageTitle: String = ""
    @Published var isHome: Bool = true
    // Penthouse (Penthouse.swift) を被せているか。
    // ロビーにもページにも被せられる。下のページは生きたまま裏で待つので、
    // 下りれば (⌘[・戻るボタン・案内板) 元の場所にそのまま戻る
    @Published var isPenthouse: Bool = false
    // 切り抜いた合図。増えるたびに枠の隅でエレベーターの針が最上階を指す
    @Published var clipSignal: Int = 0
    // 直前に飾った一枚。知らせの札のメモ欄は、この一枚にメモを添える
    private(set) var lastClipID: UUID?
    // 範囲を選ぶ帳 (PenthouseCapture.swift の AreaClipOverlay) を降ろしているか
    @Published var isSelectingArea: Bool = false
    @Published var addressBarFocusTrigger: Int = 0
    // 音を鳴らしているか（🔊インジケータ用）
    @Published var isPlayingAudio: Bool = false
    // ミュート中か
    @Published var isMuted: Bool = false
    // ピン留めしてあるか。
    // 帯の一番上に固まり、⌘W では閉じられない（Safari と同じ）。
    // 並び順の面倒は TabManager が見る——タブは自分が何番目かを知らない。
    //
    // TabGrouper にも pinned という名前があるが、あちらは
    // 「自動グループ化で上書きしない」印で、こことは別物
    @Published var isPinned: Bool = false
    // 疑似大画面 (シアター) 中か。サイドバーやバー類の隠しに使う
    @Published var isVideoFullscreen: Bool = false
    // 浮かぶ小窓に出しているか (FloatingWindow.swift)。
    // 立っている間、元の窓の器はこのタブの WebView を作らず札を出す
    @Published var isFloating: Bool = false
    // リーダーモードが使えるページか (Preprocess.js の判定による)
    @Published var isReaderAvailable: Bool = false
    // リーダーモード表示中か。畳んだら、しおりの記録も止める
    @Published var isReaderActive: Bool = false {
        didSet {
            if !isReaderActive {
                readerProgressTask?.cancel()
                readerProgressTask = nil
            }
        }
    }
    // リーダーの本文を用意している最中か (pixiv の本文や、続きのページを取りに行っている間)。ボタンを脈打たせる
    @Published var isReaderPreparing: Bool = false
    // リーダーを被せたページの鍵 (Reader.pageKey)。読み込み直さずに URL だけ変わったら畳むのに使う
    private var readerPageKey: String?
    // 読み込み直さずに URL が変わった後の、判定のやり直しの予約
    private var readerRedetect: Task<Void, Never>?
    // 読み込みの途中で、読めそうかを 1 秒おきに確かめる仕事 (startReaderLoadCheck)
    private var readerLoadCheck: Task<Void, Never>?
    // リーダー表示中に、数秒おきに読んでいる位置をしおりへ記録する仕事
    private var readerProgressTask: Task<Void, Never>?
    // 文字の設定 (Aa) が変わったら、表示中の紙面を差し替える
    private var readerSettingsSink: AnyCancellable?
    // ページ内検索バーを出しているか
    @Published var isFindBarVisible: Bool = false
    // 検索語
    @Published var findQuery: String = ""
    // 直近の検索が空振りしたか (入力欄の色を落とす合図)
    @Published var findNotFound: Bool = false
    // 検索欄に焦点を移す合図 (⌘F のたびに増える)
    @Published var findFocusTrigger: Int = 0
    // ブロックしたポップアップ (知らせバーに出す)
    @Published var blockedPopups: [BlockedPopup] = []

    // 今マウスが乗っているリンクの飛び先。nil なら帯を出さない。
    //
    // URL そのものではなく、切り分けた後の形で持つ。
    // どこを明るく出し、どこを警告色にするかは見せ方の話なので、
    // 組み立ては LinkHover.swift に置いてある
    @Published var hoveredLink: LinkHoverDisplay?

    // 帯の下敷きになる辺りにリンクが居る。帯を右下へ逃がす合図
    @Published var hoverFlipped: Bool = false

    // このタブのファビコン
    // 器とは別にこちらが持つので、タブを畳んでも絵は消えない
    @Published var favicon: NSImage?

    // 今の絵札がどのホストのものか。
    // 遷移したのに前のサイトの絵を出し続けないための目印
    private var faviconHost: String?

    // 拡張機能のボタンを描き直す合図。
    // アイコンやバッジは WKWebExtension.Action が持っていて、
    // 変わったことはデリゲート（didUpdate action:）でしか分からない。
    // 値そのものを持たず、「変わった」という事実だけを数えて View を起こす
    @Published var extensionActionRevision: Int = 0

    func extensionActionsDidChange() {
        extensionActionRevision &+= 1
    }

    // 読み込みに失敗した顛末。nil なら何も起きていない
    @Published var loadError: PageError?

    // ログイン情報について今その場で訊いていること。nil なら何も出さない
    @Published var passwordPrompt: PasswordPrompt?

    // 送信されたらしい中身の控え。
    // 打った直後は「ログインが通ったか」がまだ分からないので、
    // 次の画面へ移るか入力欄が消えるまで、訊かずに手元へ置いておく
    private var passwordCandidate: PasswordCandidate?
    // 控えを抱えたまま何も起きなかった時のための番人
    private var passwordCandidateTimeout: Task<Void, Never>?
    // 問いを出している間だけ、答えを待つ中身を持つ
    fileprivate var pendingSave: PasswordCandidate?
    // 生成して記入した一件。送信を待って利用者名を付け替える (PasswordFill.swift)
    private var generatedPassword: GeneratedPassword?
    // 「更新」を押されたら捨てる名無しの一件。
    // 変更の画面で、アカウントが分かる前に生成して預けた分がこれになる
    private var orphanAfterUpdate: SavedLogin?

    // 失敗した宛先。やり直しに使う。
    // WKWebView は commit していない読み込みを覚えていないので、
    // reload() を呼んでも何も起きない (＝自前で持つしかない)
    private var failedURL: URL?

    // 前にページを描く係 (WebContent プロセス) が落ちた時刻。
    // 間もなくまた落ちたら「続けて落ちた」とみなし、読み直しを諦めて顛末書を出す
    private var lastContentCrash: Date?

    // ⌘クリックされたリンクを新規タブで開くための連絡先 (TabManager が入れる)
    var openInNewTab: ((String) -> Void)?

    // ⌥クリック (または長押し) されたリンクを覗き窓で開くための連絡先 (TabManager が入れる)。
    // 覗き窓の中で⌥クリックした時は、覗き窓の中で開き直す (Peek.swift)
    var openPeek: ((String) -> Void)?

    // 右クリックの「リンクをプライベートウィンドウで開く」の連絡先 (TabManager が入れる)
    var openInPrivateWindow: ((URL) -> Void)?

    // 右クリックの「〜を新規ウィンドウで開く」で器を求められた時の連絡先 (TabManager が入れる)。
    // openPopup と同じく、返された WKWebView をそのまま WebKit に渡す。違いは置く先が新しい窓なこと
    var openPopupWindow: ((WKWebViewConfiguration) -> WKWebView?)?

    // window.open() で新しい器を求められた時の連絡先 (TabManager が入れる)
    // 返された WKWebView をそのまま WebKit に渡す
    var openPopup: ((WKWebViewConfiguration) -> WKWebView?)?

    // window.close() で自分を畳むための連絡先 (TabManager が入れる)
    var requestClose: (() -> Void)?

    // 自分を前に出してもらうための連絡先。(TabManager が入れる)
    // 裏のタブが alert() を出した時に使う——見えていないページの問いに
    // 答えろと言われても、利用者には何のことか分からない
    var requestActivate: (() -> Void)?

    // セッション復元で作られたが、まだ中身を読みに行っていない URL。
    // 起動時に全タブを一斉に読み込むと回線も CPU も持っていかれるので、
    // 復元直後は URL と題名だけを持たせておき、実際の読み込みは
    // そのタブが選ばれた時まで先送りにする（Safari と同じ方式）
    private var pendingURL: String?

    // 先送りにしている履歴の復元。(interactionState)
    // これを WKWebView に入れた瞬間 WebKit が自分で読み込みを始めるので、
    // 遅延読み込みと併せる場合はここに控えておく
    private var pendingInteractionState: Data?

    // 畳んでいる間の拡大率の控え。器と一緒に捨てられるので手元に持つ
    private var savedZoom: CGFloat = 1.0

    // 最後に見られていた時刻。自動で畳む際の物差しに使う。
    // @Published にしないのは、これが動くたびに盤を描き直す理由が無いから
    private(set) var lastActiveAt = Date()

    func noteActivity() { lastActiveAt = Date() }

    // MARK: - ファビコン

    // 今映しているページのホスト。
    // ロビーや file:// では nil（ファビコンの取りようがない）
    private var faviconTargetHost: String? {
        let text = webView.url?.absoluteString ?? urlText
        guard let url = URL(string: text),
              url.scheme == "http" || url.scheme == "https",
              let host = url.host(), !host.isEmpty else { return nil }
        return host
    }

    // 手元にあるものだけでファビコンを決める。通信はしない。
    //
    // セッション復元の直後はここが効く——まだ何も読んでいないタブでも
    // 番地は持っているので、帯には最初から絵が並ぶ
    private func applyCachedFavicon() {
        let host = faviconTargetHost
        guard host != faviconHost else { return }
        faviconHost = host
        favicon = host.flatMap { FaviconStore.shared.cached(for: $0) }
    }

    // 読み込みが済んだところで、手元に無ければ取りに行く
    private func refreshFavicon() {
        guard let host = faviconTargetHost else {
            faviconHost = nil
            favicon = nil
            return
        }

        // 手元にあっても古びていれば取り直す。
        // 出ている絵はそのままだ——差し替わるのは新しいのが届いてからで、
        // 待っている間に一瞬空欄になることは無い
        var revalidating = false
        if let image = FaviconStore.shared.cached(for: host) {
            faviconHost = host
            favicon = image
            guard FaviconStore.shared.claimRevalidation(host) else { return }
            revalidating = true
        }

        webView.evaluateJavaScript(Self.faviconLinkScript) { [weak self] result, _ in
            // Task に入る前に let へ落とす。
            // weak のまま跨ぐと Swift 6 に叱られる (wire の見張りと同じ理屈)
            guard let self else { return }
            let links = (result as? [String])?.compactMap { URL(string: $0) } ?? []
            Task { @MainActor in
                // プライベートウィンドウではディスクに焼き付けない。
                // ファビコンがディスクに残るのは、訪れたホスト名がディスクに残るということ
                let image = await FaviconStore.shared.icon(for: host,
                                                           candidates: links,
                                                           allowDiskWrite: !self.isPrivate,
                                                           ignoringCache: revalidating)
                // 待っている間に別のページへ移っていたら捨てる
                guard let image, self.faviconTargetHost == host else { return }
                self.faviconHost = host
                self.favicon = image
            }
        }
    }

    // ページから <link rel="icon"> の宛先を拾う。
    //
    // 拾うのは在り処だけ。画像の実体をここで fetch すると
    // CORS で死ぬので、取りに行くのはアプリ側。(FaviconStore.swift の冒頭参照)
    private static let faviconLinkScript = """
    (() => {
        const out = [];
        const seen = new Set();
        const selectors = [
            'link[rel~="icon" i]',
            'link[rel="shortcut icon" i]',
            'link[rel="apple-touch-icon" i]',
            'link[rel="apple-touch-icon-precomposed" i]'
        ];
        for (const selector of selectors) {
            for (const link of document.querySelectorAll(selector)) {
                const href = link.href;
                if (href && !seen.has(href)) { seen.add(href); out.push(href); }
            }
        }
        return out;
    })();
    """

    // window.open() から生まれたタブか。
    // opener の縁は器を作り直すと切れるので、この手のタブは決して畳まない
    private let isPopupBorn: Bool

    // プライベートウィンドウのタブか。
    // パスワードを預かるかどうかの判断に使う
    let isPrivate: Bool

    // どのプロファイルのタブか。nil なら既定。
    // 生まれた時に決まり、後から変わらない。 (置き場が器に焼き付くため)
    // プライベートのタブでは常に nil——あちらの置き場が優先される
    let profileID: UUID?

    // サイトごとの記憶を誰の分として持つか。(Profile.swift の DataScope)
    // 許可・例外・「訊かない」を預かるストアは全部これを受け取る
    var scope: DataScope {
        if isPrivate { return .session }
        if let profileID { return .profile(profileID) }
        return .default
    }

    // このタブが使うデータの置き場。nil なら既定（永続）。
    // 畳んだタブを起こす時に同じ置き場で器を作り直すため、手元に持つ
    private let dataStore: WKWebsiteDataStore?

    // 器を作り直した回数。
    // SwiftUI 側はこれを .id に使う。WebView の器は一度組んだら
    // 中身を付け替えない作り（updateNSView が親子関係に触らない）なので、
    // 差し替えた WKWebView を映すには器ごと組み直させるしかない
    @Published private(set) var webViewGeneration: Int = 0

    // 中身を捨てて眠っているか。
    // サイドバーの色と、二重に畳まないための旗を兼ねる
    @Published private(set) var isUnloaded: Bool = false

    // パスキー（WebAuthn）の橋渡し役。実体は PasskeyManager.swift
    //
    // fileprivate なのは、タブを捨てる側 (TabManager) から進行中の依頼を
    // 取り消したいからだ。OS 側の受付を放り出すと、以後のパスキーが
    // 全部 "Request already in progress" で断られる恐れがある
    fileprivate let passkeyBridge = PasskeyBridge()
    // 位置情報の取次ぎ。タブごとに一人。(CLLocationManager を抱える)
    //
    // passkeyBridge と同じく fileprivate なのは、タブを捨てる側 (TabManager)から
    // 待たせている依頼を畳みたいからだ。放っておいても dealloc で止まるが、
    // それまでメニューバーの位置情報の矢印が点いたままになる
    fileprivate let geolocation = GeolocationProvider()

    // HTTP の認証チャレンジ（Basic / Digest / NTLM）の受け手。実体は HTTPAuth.swift。
    // 一度答えたら同じ場所には訊き直さないので、タブごとに一人持つ
    private let httpAuth = HTTPAuthPrompter()

    // alert() / confirm() / prompt() の受け手。実体は JSDialog.swift。
    // 「このページではもう出すな」を覚えるので、こちらもタブごとに一人持つ
    private let jsDialogs = JSDialogPresenter()

    // 差し出されたサーバ証明書の控え（ホストごと）。
    //
    // ここにあることは「通した」を意味しない。検証は WebKit に任せたままで、
    // こちらは提示された一枚を控えておくだけ。
    // 鍵の盤で中身を見せる時と、顛末書の「危険を承知で続行」を
    // 押された時に、見せる材料が無いと話にならない。
    //
    // ページ一枚でも画像や CDN の分までチャレンジは飛んでくるので、
    // ホストを鍵にして引ける形で持つ。次の読み込みが始まったら捨てる
    private var serverTrusts: [String: SecTrust] = [:]

    // https 優先で持ち上げた読み込みの控え。実体は HTTPSUpgrade.swift。
    //
    // plain は利用者が本来向かっていた http の宛先、secure は
    // こちらが差し替えた https の宛先だ。commit すれば捨て、
    // 転べば plain に落とすかを訊く材料になる。
    // これが入っている間は「持ち上げた読み込みが宙に浮いている」状態
    private var pendingUpgrade: (plain: URL, secure: URL)?

    // 持ち上げた先が黙り込んだ時の見切り役。
    //
    // 443 が閉じているだけなら即座に拒否が返るが、
    // 応答せずパケットを捨てる作りだと URLRequest の既定（60秒）まで
    // 白紙で待たされる。それは道具として使い物にならない
    private var upgradeWatchdog: Task<Void, Never>?

    // 持ち上げた先の返事を待つ猶予（秒）
    private static let upgradeGrace: Double = 5

    // 主フレームが最後に向かった宛先。
    // 応答の中身が抜けて届いた時、どこを読み直すかはこれで知る
    // (その時点の webView.url は前のページを指していることがある)
    private var lastMainFrameRequest: URL?

    // 開く時に札を剥がした元の宛先と、その時刻。(CleanLink.swift)
    //
    // 剥がした先のサーバが札を付け直して跳ね返してくる作りだと、
    // 剥がす→跳ね返る→剥がす…と延々往復する。同じ宛先が
    // 少し前に剥がしたばかりなら、二度目は黙って通す
    private var lastCleaned: (from: URL, at: Date)?

    // Service Worker を剥がして読み直した宛先。
    // 同じ宛先でもう一度抜け殻が来たら諦める (読み直しを繰り返さないため)
    private var serviceWorkerRetry: URL?

    private static let mediaStateMessageHandlerName = "skyscraperMediaState"
    private static let fullscreenMessageHandlerName = "skyscraperFullscreen"
    private static let mediaPlaybackObserverScript = WKUserScript(
        source: """
        (() => {
            if (window.__skyscraperMediaObserverInstalled) {
                window.__skyscraperReportMediaState?.(true);
                return;
            }

            window.__skyscraperMediaObserverInstalled = true;
            let lastState = null;
            let scanScheduled = false;
            let reportScheduled = false;
            // ミュート中のタブなら、didCommit で先に旗が立っている。
            // この仕掛けは atDocumentEnd で入るので、旗が無いと読み込み終わり
            // (Swift 側の貼り直し) までの間、自動再生が音を出してしまう
            let muted = window.__skyscraperInitialMuted === true;

            // ── タブのミュート中は、ページに音を開けさせない ──
            //
            // 開けられてから閉め直す (volumechange) やり方では、閉め直すまでの
            // 数ミリ秒が「ぷつっ」と漏れる。YouTube の 24 時間配信のように
            // プレーヤーが何度も自分で音を開け直す動画では、それが繰り返し聞こえた。
            // なので muted の書き込み口そのものに門番を立て、タブのミュート中に
            // ページが false を書いても素通しせず、「ページは音を出したがっている」とだけ覚える。
            //
            // 読み出しには、ページが望んだ値を返す。本物の値 (true) を返すと、
            // プレーヤーが「まだ黙っている」と見て開け直しを延々繰り返すため。
            // こちらの見張り自身は本物の値を見る (nativeMuted)
            const mutedDescriptor = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'muted');
            const nativeMuted = element => mutedDescriptor.get.call(element);
            // タブのミュートを掛ける時はこちらを使う (ページの望みの控えを書き換えない)
            const hush = element => {
                if (!nativeMuted(element)) { mutedDescriptor.set.call(element, true); }
            };
            Object.defineProperty(HTMLMediaElement.prototype, 'muted', {
                configurable: true,
                enumerable: mutedDescriptor.enumerable,
                get() {
                    if (muted && this.__skyscraperPageMuted !== undefined) {
                        return this.__skyscraperPageMuted;
                    }
                    return mutedDescriptor.get.call(this);
                },
                set(value) {
                    if (muted) {
                        // タブのミュート中：望みだけ控え、本物は黙らせたまま
                        this.__skyscraperPageMuted = !!value;
                        mutedDescriptor.set.call(this, true);
                        return;
                    }
                    this.__skyscraperPageMuted = undefined;
                    mutedDescriptor.set.call(this, value);
                }
            });

            // ── 自動再生の音を黙らせる番人 ──
            // X（Twitter）は「ミュート解除」の設定を覚えていて、スクロールで
            // 次の動画が流れてくるたびに勝手に音を出す。
            // 「利用者が自分の手で外した要素だけ音を許す」規則で押さえ込む。
            // 対象を増やしたければこの配列に足す
            const guardedHosts = ['x.com', 'twitter.com'];
            const autoplayGuard = guardedHosts.some(host =>
                location.hostname === host || location.hostname.endsWith('.' + host)
            );

            // 直近のユーザー操作の時刻。ミュート解除がユーザー由来かページ由来かは
            // これで見分ける（isTrusted なので JS からは詐称できない）
            let lastGestureAt = -Infinity;
            const gestureWindow = 1000;
            const userJustActed = () => Date.now() - lastGestureAt < gestureWindow;
            if (autoplayGuard) {
                ['pointerdown', 'mousedown', 'click', 'keydown'].forEach(eventName => {
                    document.addEventListener(eventName, event => {
                        if (event.isTrusted) { lastGestureAt = Date.now(); }
                    }, true);
                });

                // ── 疑似大画面 (シアター) ──
                // X は本物の全画面に入ると、イベント・getter・Promise・
                // resize・焦点を全て偽装しても約150msでプレイヤーの DOM を
                // 作り直し、全画面中の要素が消えて強制解除される。
                // (経路はページ側 JS から偽装できない場所にある)
                // なので本物の全画面は使わず、requestFullscreen を横取りして
                // CSS で要素をウィンドウいっぱいに広げる。ページには何も
                // 起きていないので、原理的に気付かれない。
                // ウィンドウ自体の全画面化はアプリ側 (skyscraperFullscreen) が担う
                const theaterStyle = document.createElement('style');
                theaterStyle.textContent =
                    '.__skyscraper-theater { position: fixed !important; inset: 0 !important; ' +
                    'width: 100vw !important; height: 100vh !important; ' +
                    'max-width: none !important; max-height: none !important; ' +
                    'margin: 0 !important; padding: 0 !important; transform: none !important; ' +
                    'border-radius: 0 !important; background: #000 !important; ' +
                    'z-index: 2147483647 !important; } ' +
                    '.__skyscraper-theater video { width: 100% !important; height: 100% !important; ' +
                    'object-fit: contain !important; } ' +
                    '.__skyscraper-theater-ancestor { transform: none !important; ' +
                    'filter: none !important; backdrop-filter: none !important; ' +
                    'perspective: none !important; contain: none !important; ' +
                    'will-change: auto !important; z-index: auto !important; ' +
                    'overflow: visible !important; } ' +
                    '.__skyscraper-theater-hidden { visibility: hidden !important; } ' +
                    '.__skyscraper-theater-nocursor, .__skyscraper-theater-nocursor * { ' +
                    'cursor: none !important; }';
                (document.head || document.documentElement).appendChild(theaterStyle);

                let theaterTarget = null;
                let theaterAncestors = [];
                let theaterHidden = [];
                let theaterResumeCleanup = null;
                let theaterScrollX = 0;
                let theaterScrollY = 0;
                // 動画への通り道（先祖の連なり）に居ない兄弟を隠す。
                // 何度呼んでも良い作り（既に隠した奴は飛ばす）にしてあり、
                // 在場中に React が作り直した・新しく生やした要素にも
                // MutationObserver 経由で採用される
                const theaterHide = () => {
                    if (!theaterTarget) { return; }
                    let onPath = theaterTarget;
                    let parent = theaterTarget.parentElement;
                    while (parent && onPath !== document.body) {
                        for (const sibling of parent.children) {
                            if (sibling !== onPath
                                && !sibling.classList.contains('__skyscraper-theater-hidden')) {
                                sibling.classList.add('__skyscraper-theater-hidden');
                                theaterHidden.push(sibling);
                            }
                        }
                        onPath = parent;
                        parent = parent.parentElement;
                    }
                };

                // ── カーソルの自動消灯 ──
                // 映画館方式：止まって2.5秒で消え、動かせば即座に戻る。
                // 一時停止中は消さない (コントロール操作の邪魔になる)
                let theaterCursorTimer = null;
                const theaterCursorHide = () => {
                    if (!theaterTarget) { return; }
                    const video = theaterTarget.querySelector('video');
                    if (video && video.paused) { return; }
                    theaterTarget.classList.add('__skyscraper-theater-nocursor');
                };
                const theaterCursorShow = () => {
                    clearTimeout(theaterCursorTimer);
                    theaterCursorTimer = null;
                    if (!theaterTarget) { return; }
                    theaterTarget.classList.remove('__skyscraper-theater-nocursor');
                    theaterCursorTimer = setTimeout(theaterCursorHide, 2500);
                };
                window.addEventListener('mousemove', () => {
                    if (theaterTarget) { theaterCursorShow(); }
                }, true);

                const theaterEnter = element => {
                    theaterTarget = element;
                    // 退場時に戻すため、今のスクロール位置を控える
                    theaterScrollX = window.scrollX;
                    theaterScrollY = window.scrollY;
                    element.classList.add('__skyscraper-theater');
                    // position: fixed は、先祖に transform 等を持つ要素が居ると
                    // ビューポートではなくその先祖基準になる。
                    // （X はセルの配置transform を使う)
                    // 在場中だけ先祖全員の transform ・ z-index などを無効化して、fixed を本来の意味に戻す。
                    theaterAncestors = [];
                    let node = element.parentElement;
                    while (node && node !== document.documentElement) {
                        node.classList.add('__skyscraper-theater-ancestor');
                        theaterAncestors.push(node);
                        node = node.parentElement;
                    }
                    // X のナビや浮きボタンは別層の fixed で、z-index では
                    // 確実に勝てない。勝負せず、道の外の兄弟を隠す。
                    // レイアウトは動かないので、剥がせば完全に元通り
                    theaterHidden = [];
                    theaterHide();
                    // X は全画面移行の前置きとして動画を一時停止することがある。
                    // 本物の全画面は永遠に来ないので、再開の合図も永遠に来ない。
                    // 入場時に起こし、直後 (移行処理の残り) の一時停止も
                    // 1.2 秒だけ見張って起こし直す。
                    // (その後の一時停止は本人の操作と見なして触らない)
                    const theaterVideo = element.querySelector('video');
                    if (theaterVideo) {
                        const resume = () => { theaterVideo.play().catch(() => {}); };
                        const onPause = () => resume();
                        theaterVideo.addEventListener('pause', onPause, true);
                        const disarm = setTimeout(() => {
                            theaterVideo.removeEventListener('pause', onPause, true);
                        }, 1200);
                        theaterResumeCleanup = () => {
                            clearTimeout(disarm);
                            theaterVideo.removeEventListener('pause', onPause, true);
                        };
                        if (theaterVideo.paused && !theaterVideo.ended) { resume(); }
                    }
                    // カーソルの消灯タイマーを回し始める
                    theaterCursorShow();
                    window.webkit?.messageHandlers?.skyscraperFullscreen?.postMessage(true);
                };
                const theaterExit = () => {
                    if (!theaterTarget) { return; }
                    theaterResumeCleanup?.();
                    theaterResumeCleanup = null;
                    clearTimeout(theaterCursorTimer);
                    theaterCursorTimer = null;
                    theaterTarget.classList.remove('__skyscraper-theater-nocursor');
                    theaterTarget.classList.remove('__skyscraper-theater');
                    theaterTarget = null;
                    theaterAncestors.forEach(node =>
                        node.classList.remove('__skyscraper-theater-ancestor'));
                    theaterAncestors = [];
                    theaterHidden.forEach(node =>
                        node.classList.remove('__skyscraper-theater-hidden'));
                    theaterHidden = [];
                    // 先祖のスタイルを戻した後で、スクロール位置も元に戻す
                    window.scrollTo(theaterScrollX, theaterScrollY);
                    window.webkit?.messageHandlers?.skyscraperFullscreen?.postMessage(false);
                };
                window.__skyscraperExitTheater = theaterExit;

                const origRequestFullscreen = Element.prototype.requestFullscreen;
                Element.prototype.requestFullscreen = function () {
                    // X のボタンは fullscreenElement（常に null）を見て毎回
                    // 「入る」を呼ぶので、ここでトグルにする
                    if (theaterTarget) { theaterExit(); } else { theaterEnter(this); }
                    // 解決を渡すと X が全画面用の組み直しを始めて要素を消すので、永遠に確定しない Promise で黙らせる
                    return new Promise(() => {});
                };

                // Esc で退場 (X には渡さない)
                document.addEventListener('keydown', event => {
                    if (event.key === 'Escape' && theaterTarget) {
                        event.stopImmediatePropagation();
                        theaterExit();
                    }
                }, true);

                // 在場中は背後のページをスクロールさせない。
                // overflow: hidden はスクロール位置を 0 に壊すので使わず、
                // wheel を飲み込むだけにする
                window.addEventListener('wheel', event => {
                    if (theaterTarget) { event.preventDefault(); }
                }, { passive: false, capture: true });

                // 在場中の DOM 変化の見張り。
                // ・対象ノードが差し替えで消えたら、道連れにせず畳む
                // ・新しく生えた・作り直された要素は即座に隠し直す
                //   (クリックで X が右欄などを再生成しても浮いてこない)
                new MutationObserver(() => {
                    if (!theaterTarget) { return; }
                    if (!theaterTarget.isConnected) { theaterExit(); return; }
                    theaterHide();
                }).observe(document.documentElement, { childList: true, subtree: true });
            }

            // 全画面再生の最中は、番人は完全に手を引く。
            // ここで muted を触ると volumechange が飛び、X のプレイヤーが
            // UI を組み直して全画面中の要素を DOM から差し替える。
            // 要素が消えれば WebKit は仕様通り全画面を解除する
            const inFullscreen = () =>
                !!(document.fullscreenElement || document.webkitFullscreenElement);

            // コンソールから番人を止められる非常停止（診断用）。
            // window.__skyscraperDisableAutoplayGuard = true で即座に黙る
            const guardActive = () =>
                autoplayGuard
                && !window.__skyscraperDisableAutoplayGuard
                && !inFullscreen();

            // ページと張り合って無限に往復しないための安全弁
            const correctionLimit = 30;
            const silence = element => {
                if (!guardActive()) { return; }
                element.__skyscraperCorrections = (element.__skyscraperCorrections || 0) + 1;
                if (element.__skyscraperCorrections > correctionLimit) { return; }
                if (!element.muted) { element.muted = true; }
            };

            const muteHoldLimit = 60;

            const applyMuted = () => {
                document.querySelectorAll('audio, video').forEach(element => {
                    element.__skyscraperMuteHolds = 0;
                    if (muted) {
                        hush(element);
                    } else if (!autoplayGuard || element.__skyscraperUnmuteApproved) {
                        // 番人が働く場では、本人が外した要素にだけ音を戻す。
                        // ミュート中にページ自身が「黙りたい」と書いていたなら、その望みを通す
                        element.muted = element.__skyscraperPageMuted === true;
                    }
                });
            };

            const currentState = () => {
                return Array.from(document.querySelectorAll('audio, video')).some(element => {
                    return !element.paused && !element.ended && !nativeMuted(element) && element.volume > 0;
                });
            };

            const report = (force = false) => {
                const isPlayingAudio = currentState();
                if (!force && isPlayingAudio === lastState) { return; }
                lastState = isPlayingAudio;
                window.webkit?.messageHandlers?.skyscraperMediaState?.postMessage(isPlayingAudio);
            };

            const scheduleReport = () => {
                if (reportScheduled) { return; }
                reportScheduled = true;
                setTimeout(() => {
                    reportScheduled = false;
                    report();
                }, 150);
            };

            const attach = element => {
                if (element.__skyscraperMediaObserverAttached) { return; }
                element.__skyscraperMediaObserverAttached = true;
                // ミュート中に現れた・再生を始めた要素にもミュートを適用する
                if (muted) { hush(element); }
                element.addEventListener('play', () => { if (muted) { hush(element); } }, true);
                element.addEventListener('playing', () => { if (muted) { hush(element); } }, true);

                // 門番 (muted の書き込み口) をすり抜けて音が開いた時の、最後の砦。
                // 普通はここまで来ない
                //
                // 張り合いが止まらない相手に備えて回数に上限を設ける。ただし数えるのは
                // 短い間 (1 秒) に立て続けに来た分だけ——24 時間配信のように
                // 何時間もかけて少しずつ溜まった回数で、見張りを降りてはいけない
                element.addEventListener('volumechange', () => {
                    if (!muted || nativeMuted(element)) { return; }
                    const now = Date.now();
                    if (now - (element.__skyscraperMuteHoldAt || 0) > 1000) {
                        element.__skyscraperMuteHolds = 0;
                    }
                    element.__skyscraperMuteHoldAt = now;
                    element.__skyscraperMuteHolds = (element.__skyscraperMuteHolds || 0) + 1;
                    if (element.__skyscraperMuteHolds > muteHoldLimit) { return; }
                    hush(element);
                }, true);
                element.addEventListener('emptied', () => {
                    element.__skyscraperMuteHolds = 0;
                }, true);

                if (autoplayGuard) {
                    // 現れたばかりの要素は、まず黙らせる
                    if (!muted && !element.__skyscraperUnmuteApproved) { silence(element); }

                    // 再生開始：許可の無い要素には音を出させない
                    const enforce = () => {
                        if (muted || element.__skyscraperUnmuteApproved) { return; }
                        silence(element);
                    };
                    ['play', 'playing', 'loadeddata'].forEach(eventName => {
                        element.addEventListener(eventName, enforce, true);
                    });
                    // 中身が入れ替わったら安全弁を戻す（要素は使い回される）
                    element.addEventListener('emptied', () => {
                        element.__skyscraperCorrections = 0;
                    }, true);

                    // ミュート状態が変わった瞬間の見張り
                    element.addEventListener('volumechange', () => {
                        if (muted) { return; }
                        if (element.muted) {
                            // 本人が黙らせたなら許可を取り下げる。
                            // タブミュートなどページ外の都合では取り下げない
                            if (userJustActed()) { element.__skyscraperUnmuteApproved = false; }
                            return;
                        }
                        if (userJustActed()) {
                            // 押した直後の解除＝本人の意思。以後この要素は音を許す
                            element.__skyscraperUnmuteApproved = true;
                            element.__skyscraperCorrections = 0;
                            return;
                        }
                        // 誰も触っていないのに音が開いた＝ページの仕業
                        if (!element.__skyscraperUnmuteApproved) { silence(element); }
                    }, true);
                }

                ['play', 'playing', 'pause', 'ended', 'volumechange', 'emptied', 'abort'].forEach(eventName => {
                    element.addEventListener(eventName, scheduleReport, true);
                });
            };

            // play() を呼ばれた瞬間に黙らせる。
            // new Audio() のように DOM に入らない要素は scan では見つからないし、
            // 生えた直後に再生を始める要素は scan (250ms 後) を待っていられない
            const originalPlay = HTMLMediaElement.prototype.play;
            HTMLMediaElement.prototype.play = function () {
                if (muted) {
                    hush(this);
                    attach(this);
                }
                return originalPlay.apply(this, arguments);
            };

            // ミュート中は、生えた要素をその場で捕まえる (scan の 250ms を待たない)。
            // 全体を探し直すと YouTube のように DOM がよく動くページで重いので、
            // 足された所だけを見る
            const attachAdded = records => {
                if (!muted) { return; }
                for (const record of records) {
                    for (const node of record.addedNodes) {
                        if (node.nodeType !== Node.ELEMENT_NODE) { continue; }
                        if (node.matches('audio, video')) { attach(node); }
                        node.querySelectorAll('audio, video').forEach(attach);
                    }
                }
            };

            const scan = () => {
                scanScheduled = false;
                document.querySelectorAll('audio, video').forEach(attach);
                if (muted) { applyMuted(); }
                scheduleReport();
            };

            const scheduleScan = () => {
                if (scanScheduled) { return; }
                scanScheduled = true;
                setTimeout(scan, 250);
            };

            window.__skyscraperReportMediaState = report;
            window.__skyscraperSetMuted = value => {
                muted = !!value;
                applyMuted();
                report(true);
            };
            if (autoplayGuard) {
                // 全画面から戻ってきたら、改めて見張りを立て直す
                ['fullscreenchange', 'webkitfullscreenchange'].forEach(eventName => {
                    document.addEventListener(eventName, () => {
                        if (inFullscreen()) { return; }
                        document.querySelectorAll('audio, video').forEach(element => {
                            if (!muted && !element.__skyscraperUnmuteApproved) { silence(element); }
                        });
                        scheduleReport();
                    }, true);
                });
            }
            new MutationObserver(records => {
                attachAdded(records);
                scheduleScan();
            }).observe(document.documentElement, { childList: true, subtree: true });
            document.addEventListener('visibilitychange', scheduleReport, true);
            scan();
        })();
        """,
        injectionTime: .atDocumentEnd,
        forMainFrameOnly: true
    )

    private var observers: [NSKeyValueObservation] = []

    // YouTube の動画広告を読み飛ばすスクリプト。
    // 広告は本編と同じ googlevideo.com から来るので通信では遮断できない。
    // 代わりにプレイヤーを監視し、広告中 (.ad-showing) は広告動画を末尾まで早送りしてスキップボタンを押す。
    // クラス名は YouTube の改修で変わりうる (壊れたらここを直す)
    private static let youtubeAdSkipScript = WKUserScript(
        source: """
        (() => {
            const onYouTube = location.hostname === 'youtube.com'
                || location.hostname.endsWith('.youtube.com');
            if (!onYouTube || window.__skyscraperYtAdSkipInstalled) { return; }
            window.__skyscraperYtAdSkipInstalled = true;

            const skip = () => {
                const player = document.querySelector('.html5-video-player');
                if (!player || !player.classList.contains('ad-showing')) { return; }
                // 広告動画を末尾まで飛ばす (連続広告でも1本ずつ処理される)
                const video = player.querySelector('video');
                if (video && isFinite(video.duration) && video.duration > 0) {
                    video.currentTime = video.duration;
                }
                // スキップボタンが出ていれば押す (名前は世代でよく変わる)
                const btn = player.querySelector(
                    '.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern'
                );
                if (btn) { btn.click(); }
            };
            setInterval(skip, 300);
        })();
        """,
        injectionTime: .atDocumentEnd,
        forMainFrameOnly: true
    )

    // deferLoad が真なら、URL は控えるだけで読み込まない (セッション復元用)。
    // title は復元直後のサイドバー表示に使う仮の題名
    // interactionState を渡せば、戻る／進むの履歴ごと引き継ぐ (閉じたタブの復元用)
    init(url: String? = nil,
         title: String = "",
         deferLoad: Bool = false,
         interactionState: Data? = nil,
         popupConfiguration: WKWebViewConfiguration? = nil,
         dataStore: WKWebsiteDataStore? = nil,
         isPrivate: Bool = false,
         profileID: UUID? = nil) {
        isPopupBorn = popupConfiguration != nil
        self.isPrivate = isPrivate
        // プライベートの置き場が来ているなら、プロファイルは名乗らない
        let profile = dataStore == nil ? profileID : nil
        self.profileID = profile
        // 置き場の優先順：プライベート → プロファイル → popup の開いた側 → 既定。
        // popup 生まれなら、開いた側が使っている置き場をそのまま引き継ぐ
        let chosenStore = dataStore
            ?? profile.map { ProfileStore.shared.dataStore(for: $0) }
        self.dataStore = chosenStore ?? popupConfiguration?.websiteDataStore
        webView = Tab.makeWebView(popupConfiguration, dataStore: chosenStore)
        super.init()

        wire()
        start(url: url, title: title, deferLoad: deferLoad,
              interactionState: interactionState,
              isPopup: popupConfiguration != nil)
        // 復元されたタブは、まだ何も読んでいなくても番地を持っている。
        // 手元に絵札があるなら、読み込むより先に出しておく
        applyCachedFavicon()
    }

    // このタブぶんの配線を全て済ませる。
    //
    // init から切り出してあるのは、タブを畳んで器を捨てた後、
    // 戻ってきた時に同じ配線をやり直す必要があるからだ。
    // 経路を二本に割ると、片方にだけ足した仕込みが必ず抜け落ちる。
    // 新しい注入も見張りも、必ずここに足すこと
    private func wire() {
        // 前の器に付けた見張りを畳む。
        // 初回は空なので素通りする（作り直しの時にだけ効く）
        observers.forEach { $0.invalidate() }
        observers.removeAll()

        // 右クリックの「リンクをプライベートウィンドウで開く」。
        // プライベートのタブでは繋がない (項目ごと出さない)
        (webView as? SkyscraperWebView)?.openLinkInPrivate = isPrivate ? nil : { [weak self] url in
            self?.openInPrivateWindow?(url)
        }

        // 右クリックの「Penthouse に飾る」。
        // プライベートのタブでも出す——ブックマークと同じく、自分で選んで残す物だから
        (webView as? SkyscraperWebView)?.hangInPenthouse = { [weak self] text in
            guard let self else { return }
            let url = self.webView.url?.absoluteString ?? self.urlText
            if let id = PenthouseStore.shared.addText(text, sourceURL: url,
                                                      sourceTitle: self.pageTitle) {
                self.didHang(id)
            }
        }
        (webView as? SkyscraperWebView)?.hangImageInPenthouse = { [weak self] src, rect in
            self?.hangImage(src: src, cssRect: rect)
        }
        (webView as? SkyscraperWebView)?.beginAreaClip = { [weak self] in
            self?.beginAreaClip()
        }

        // トラックパッドの2本指スワイプで戻る／進む
        webView.allowsBackForwardNavigationGestures = true
        // ピンチで拡大・縮小、スマートズーム (トラックパッドの2本指ダブルタップ、
        // Magic Mouse の1本指ダブルタップ) で段落に寄る。Safari と同じ挙動。
        //
        // これは ⌘+ の pageZoom とは別物で、文字組みを組み直さず絵として拡大する。
        // 読み込み直すと WebKit が等倍に戻す (Safari と同じ)。
        // スマートズームは システム設定 › トラックパッド／マウス の
        // 「スマートズーム」が入っている時だけ届く
        webView.allowsMagnification = true
        // Safari の「開発」メニューから Web インスペクタを繋げるようにする。
        // WebKit はこれを明示的に許可しない限り外部からの接続を拒む
        webView.isInspectable = true
        // WKWebView 素の UA だと YouTube などに「古いブラウザ」と誤判定される。
        // 実機 Safari (macOS 27 / Version 27.0) の UA を名乗って回避する。
        // OS 部分の 10_15_7 は Safari 自身が凍結している値なので、これで正しい
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15"
        // 広告の空枠を隠す。
        // 通信の遮断自体は拡張機能 (uBOL) が受け持つので、
        // こちらは遮られた後に残る国内サイト固有の枠を掃除する。
        // YouTube には当てない (当てると再生が止まる)。
        // 詳しい分担は AdBlocker.swift の冒頭に書いた
        AdBlocker.shared.apply(to: webView)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.configuration.userContentController.addUserScript(Self.mediaPlaybackObserverScript)
        // youtubeAdSkipScript は刺さない。定義は上に残してあるが、
        // 当てると YouTube の検知に引っかかって再生が止まる。
        // 広告の処理は丸ごと uBOL に任せる（AdBlocker.swift の冒頭参照）
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(delegate: self),
            name: Self.mediaStateMessageHandlerName
        )
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(delegate: self),
            name: Self.fullscreenMessageHandlerName
        )
        // リンクの上に乗った時、左下に飛び先を出す帯。
        // 実用の道具であると同時に、表示された文字と実際の飛び先が
        // 違うリンクを見破る防具でもある。見せ方の作法は LinkHover.swift の冒頭に書いた
        webView.configuration.userContentController.addUserScript(LinkHover.userScript)
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(delegate: self),
            name: LinkHover.messageHandlerName
        )
        // リンクの長押しで覗き窓を開く見張り。
        // ページから叩けないよう、見張りも口も専用の世界に置く (Peek.swift)
        webView.configuration.userContentController.addUserScript(PeekLongPress.userScript)
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(delegate: self),
            contentWorld: PeekLongPress.world,
            name: PeekLongPress.messageHandlerName
        )
        // 動画の再生中はスクリーンセーバーと画面のスリープを止める。
        // 受け口はアプリ共通の一人（SleepBlocker.shared）なので、
        // タブが消えても困らない＝弱参照の包みは要らない。詳しくは SleepBlocker.swift
        webView.configuration.userContentController.addUserScript(SleepBlocker.userScript)
        webView.configuration.userContentController.add(
            SleepBlocker.shared,
            name: SleepBlocker.messageHandlerName
        )
        // パスキー：polyfill の注入と、返信付きハンドラの登録。
        // 横取り対象 (navigator.credentials) はページ本来の世界に居るので .page
        passkeyBridge.webView = webView
        webView.configuration.userContentController.addUserScript(PasskeyBridge.userScript)
        webView.configuration.userContentController.addScriptMessageHandler(
            passkeyBridge,
            contentWorld: .page,
            name: PasskeyBridge.messageHandlerName
        )
        // ログイン欄の見張りと記入。
        // ページ本来の JS から覗けない専用の世界に仕込む（PasswordFill.swift）
        webView.configuration.userContentController.addUserScript(PasswordFill.userScript)
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(delegate: self),
            contentWorld: PasswordFill.world,
            name: PasswordFill.messageHandlerName
        )
        // 位置情報：navigator.geolocation の差し替えと、依頼の受け口。
        // 横取り対象はページ本来の世界に居るので .page (既定) に仕込む。
        // WebKit 素の実装は公開の許可口を持たず即拒否するだけなので、
        // 丸ごとこちらで受ける。詳しくは Geolocation.swift の冒頭に書いた
        geolocation.webView = webView
        geolocation.scope = scope
        // HTTP 認証の窓も同じ射程を見る (「訊かない」の印の照合)
        httpAuth.scope = scope
        webView.configuration.userContentController.addUserScript(GeolocationProvider.userScript)
        // 門番は別の世界に、全フレームへ。
        // こちらはページ側の JS から見えない (見えたら門番にならない)
        webView.configuration.userContentController.addUserScript(GeolocationGuard.userScript)
        // 門番が native にヘッダを訊く口。門番ワールドにしか登録しない。(ページからは叩けない)
        // 受け手はタブごとの provider 自身。強参照で持たれるが、
        // removeAllScriptMessageHandlers で外れるので passkeyBridge と同じ扱い
        webView.configuration.userContentController.addScriptMessageHandler(
            geolocation,
            contentWorld: GeolocationGuard.world,
            name: GeolocationGuard.messageHandlerName
        )
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(delegate: self),
            name: GeolocationProvider.messageHandlerName
        )
        // KVO の通知は nonisolated な場 (KVO が発火したスレッド) で届く。
        // [weak self] は仕組み上 `weak var self` なので、そのまま Task の中で
        // self? を触ると「並行実行のコードが var を跨いで参照している」扱いになり、
        // Swift 6 ではエラーになる。Task に入る前に let へ落としておく
        observers.append(webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            Task { @MainActor in
                self.readerNoticeURLChange(wv.url)
                guard let urlText = wv.url?.absoluteString,
                      self.urlText != urlText else { return }
                self.urlText = urlText
                // 行き先が別のサイトなら、手元にある絵札に差し替える。
                // ここでは取りに行かない——読み込みが済んだ後でやる
                self.applyCachedFavicon()
            }
        })
        observers.append(webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            Task { @MainActor in self.canGoBack = wv.canGoBack }
        })
        observers.append(webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            Task { @MainActor in self.canGoForward = wv.canGoForward }
        })
        observers.append(webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            Task { @MainActor in
                self.isLoading = wv.isLoading
                // ページ遷移で疑似大画面の CSS ごと消えるので、アプリ側も畳む
                if wv.isLoading, self.isVideoFullscreen {
                    self.setVideoFullscreen(false)
                }
                // ページ遷移でリーダー表示も消える。状態と判定を仕切り直し、
                // 読み込み完了時に改めて判定する
                // 読み込みの途中の判定は、新しいページの中身が届いた時 (didCommit) から始める
                self.readerLoadCheck?.cancel()
                if wv.isLoading {
                    // ページを離れたらポップアップの知らせも納める
                    if !self.blockedPopups.isEmpty { self.blockedPopups.removeAll() }
                    if self.isReaderActive { self.isReaderActive = false }
                    if self.isReaderAvailable { self.isReaderAvailable = false }
                } else {
                    self.detectReaderAvailability()
                    self.refreshFavicon()
                }
                // ページ遷移後もミュートを貼り直す (スクリプトはページごとに入れ直るため)
                if !wv.isLoading, self.isMuted {
                    _ = try? await wv.evaluateJavaScript("window.__skyscraperSetMuted?.(true);")
                }
            }
        })
        observers.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            Task { @MainActor in self.pageTitle = wv.title ?? "" }
        })
        observers.append(webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            Task { @MainActor in self.loadProgress = wv.estimatedProgress }
        })
    }

    // 最初に何を映すかを決める。
    //
    // 配線（wire）と別にしてあるのは、畳んだタブを起こす時には
    // 配線だけをやり直し、中身は控えてある interactionState から戻すから。
    // 両方を一つに混ぜると分けられなくなる
    private func start(url: String?, title: String, deferLoad: Bool,
                       interactionState: Data?, isPopup: Bool) {
        if isPopup {
            // window.open() から生まれたタブ。
            // 中身を入れるのは WebKit の仕事なので、こちらからは load しない。
            // ロビーではないので isHome は下ろしておく
            isHome = false
        } else if let interactionState {
            // 履歴ごとの復元。読み込みは WebKit が始めるので load() は呼ばない
            isHome = false
            pageTitle = title
            urlText = url ?? ""
            if deferLoad {
                pendingInteractionState = interactionState
                // 器はあるが中身は無い。畳んだタブと全く同じ状態なので、旗も揃える
                isUnloaded = true
            } else {
                restore(interactionState)
            }
        } else if let url {
            urlText = url
            if deferLoad {
                // 読み込みはまだ。ロビーではないので isHome は下ろし、
                // 題名は保存しておいたものを仮に出しておく
                isHome = false
                pageTitle = title
                pendingURL = url
                isUnloaded = true
            } else {
                load()
            }
        }
    }

    // 先送りにしていた読み込みを始める（そのタブが初めて選ばれた時に呼ぶ）。
    // 読み込み済みなら何もしない
    func activateIfDeferred() {
        if let state = pendingInteractionState {
            pendingInteractionState = nil
            pendingURL = nil
            isUnloaded = false
            restore(state)
            webView.pageZoom = savedZoom
            return
        }
        guard let pending = pendingURL else { return }
        pendingURL = nil
        isUnloaded = false
        urlText = pending
        load()
        webView.pageZoom = savedZoom
    }

    // 畳んでよいタブか。
    //
    // ・ロビー (捨てる中身が無い)
    // ・window.open() 生まれ (opener の縁が切れる)
    // ・音を鳴らしている
    // ・既に畳んである、またはまだ一度も読んでいない
    //
    // 選択中かどうかはここでは見ない——タブは自分が見られているかを知らない。
    // それは TabManager の仕事。
    //
    // ダウンロード進行中の扱いは未検証だ。WKDownload が器の死後も
    // 生きるなら何も要らないし、死ぬならここに一行足すことになる
    var canUnload: Bool {
        !isHome
            && !isPopupBorn
            && !isPlayingAudio
            && !isFloating
            && !isUnloaded
            && pendingURL == nil
            && pendingInteractionState == nil
    }

    // 履歴の控え。
    // 畳んでいる間は WKWebView が空なので、手元の控えを返す。
    // 閉じたタブの復元 (⇧⌘T) がここを見る
    var restorableState: Data? {
        pendingInteractionState ?? webView.interactionState as? Data
    }

    // 中身を捨てて、空の器を据え直す。
    //
    // WKWebView 一枚につき WebContent プロセスが一つ立つので、
    // 実メモリを返すには器そのものを捨てるしかない
    // (about:blank を読ませてもプロセスは残る)。
    //
    // 戻る／進むの履歴とスクロール位置は interactionState に控えるが、
    // フォームの打ちかけは戻らない。ここは割り切る
    func unload() {
        guard canUnload else { return }

        pendingInteractionState = webView.interactionState as? Data
        // 控えが取れなかった場合の保険。番地だけは覚えておく
        if pendingInteractionState == nil {
            pendingURL = webView.url?.absoluteString ?? urlText
        }
        savedZoom = webView.pageZoom

        // 古い器を黙らせてから縁を切る。
        // 順番が肝だ——先に手を放すと、鳴っている音が止まらないまま
        // どこかに掴まれて生き残る余地が出る（closeTab と同じ理屈）
        //
        // 宙に浮いている持ち上げもここで畳む。
        // 見切り役を残したまま器を差し替えると、新しい器を止めに来る
        finishUpgrade()

        let old = webView
        old.stopLoading()
        old.pauseAllMediaPlayback(completionHandler: nil)
        old.closeAllMediaPresentations {}
        // 待たせている位置情報の依頼を先に畳む。
        // 下で受け口を剥すが、こちらの行列はそれでは消えない。
        // この道は器を作り直す道で Tab 自体は生き残るので、
        // 放っておくと古い器へ向けて現在地を押し続ける
        passkeyBridge.cancelPending()
        geolocation.teardown()
        old.configuration.userContentController.removeAllScriptMessageHandlers()
        old.configuration.userContentController.removeAllUserScripts()
        old.navigationDelegate = nil
        old.uiDelegate = nil
        // これを忘れると一切の意味が無くなる。
        // WebViewContainer は addSubview で器を強く掴んでいるので、
        // ここで剥がさない限り、差し替えても古い方が画面に掴まれたまま生き残る
        old.removeFromSuperview()

        // 空の器を据えて配線し直す。
        // ここで作り直しておけば、tab.webView を見る箇所
        // (セッション保存・拡張機能・スリープ抑制) は
        // Optional を気にせず今まで通り動く
        webView = Tab.makeWebView(nil, dataStore: dataStore)
        wire()

        isUnloaded = true
        isLoading = false
        canGoBack = false
        canGoForward = false
        webViewGeneration &+= 1
    }

    // 控えておいた履歴 (戻る／進むの連なりとスクロール位置) を流し込む。
    // interactionState は代入した時点で WebKit が読み込みを始めるので、
    // こちらから load() を重ねると同じページを履歴に積み直すことになる
    private func restore(_ state: Data) {
        webView.interactionState = state
        // 保存形式が合わない等で黙って捨てられた場合の保険。
        // 受け入れられていれば現在項目が入っている
        if webView.backForwardList.currentItem == nil, webView.url == nil {
            load()
            return
        }
        // 矢印の明滅をその場で合わせる。
        // KVO でも届くが、復元は一瞬で終わるので変化を拾い損ねる道理がある
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // ブックマーク一件を開く。
    //
    // javascript: (ブックマークレット) は行き先ではなく命令なので、
    // 番地を書き換えず、今見ているページの上で走らせる。
    // どうして番地として扱わないのかは Bookmarklet.swift に書いた
    func open(bookmark url: String) {
        guard let script = Bookmarklet.source(from: url) else {
            urlText = url
            load()
            return
        }
        // 掴む相手が要る。新規タブの盤を出したまま押した時がこれに当たる。
        // 何も言わずに見送る——走らせたところで空の器に働きかけるだけだ
        guard !isHome, webView.url != nil else { return }
        Bookmarklet.run(script, on: webView)
    }

    func load() {
        guard let url = Tab.resolveURL(from: urlText) else { return }
        isHome = false
        // どこかへ向かうなら最上階からは下りる。範囲を選んでいる最中なら畳む
        isPenthouse = false
        isSelectingArea = false
        // 別の行き先へ向かう。前の持ち上げの控えを連れて行かない
        // (残しておくと、見切り役がこの読み込みを止めに来る)
        finishUpgrade()
        // file:// は load(URLRequest:) だと、同じ階層の CSS や画像すら読めない
        //（WebKit がそのファイル一枚ぶんしかサンドボックス拡張を下ろさないため）。
        // 読み取り許可を親ディレクトリまで広げて渡す loadFileURL を使う
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            return
        }
        webView.load(URLRequest(url: url))
    }

    // 入力をどう受け取ったか。
    // アドレスバーの候補一覧が「Return を押したら何が起きるか」を
    // 一行目に出すために、判断の結果そのものを見せる必要がある
    enum Interpretation {
        case file(URL)      // ローカルの実在するファイル
        case web(URL)       // そのまま開ける URL
        case search(String) // 検索語（均した後の文字列）
    }

    // 入力が URL か検索語かを見分ける。URL ならそのまま、そうでなければ Google 検索にする
    static func resolveURL(from input: String) -> URL? {
        switch interpret(input) {
        case .file(let url), .web(let url):
            return url
        case .search(let text):
            return Self.searchURL(for: text)
        case .none:
            return nil
        }
    }

    // 見分けの本体。resolveURL と候補一覧の両方がここだけを見るので、
    // 「一覧に出た行き先」と「実際に開く場所」は必ず一致する
    static func interpret(_ input: String) -> Interpretation? {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }

        // 絶対パス (/ か ~/ で始まる) が実在するなら file:// として開く。
        // Finder で ⌥⌘C したパスをそのまま貼れる。
        // URL(fileURLWithPath:) は空白入りのパスも正しく扱う。
        // 実在しない場合は検索語に落とすので、
        // "/r/programming" のような入力を取り違えることはない
        if text.hasPrefix("/") || text.hasPrefix("~/") {
            let path = (text as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: path) {
                return .file(URL(fileURLWithPath: path))
            }
        }

        // スキーム付きの入力。
        // ただし "localhost:8080" のようにコロンの後ろが数字だけの場合は
        // ポート番号なので、スキームとは見なさず下のホスト判定へ回す
        if let scheme = Self.schemePrefix(of: text), !Self.hasPortAfterColon(text) {
            // WKWebView が開けるスキームだけ通す。
            // mailto: や javascript: はここで検索に落とす。
            // 下のホスト判定に流すと
            // "https://mailto:test@example.com" に化け、
            // mailto:test が利用者情報、example.com がホストとして
            // 全く別のサイトを開いてしまう
            if Self.loadableSchemes.contains(scheme), let url = URL(string: text) {
                return .web(url)
            }
            return .search(text)
        }

        // 空白が無く、ドットを含む (または localhost) ならホスト名とみなす
        let looksLikeHost = !text.contains(" ")
            && (text.contains(".") || text.hasPrefix("localhost"))
        if looksLikeHost, let url = URL(string: "https://" + text) {
            return .web(url)
        }

        // それ以外は Google 検索に流す
        return .search(text)
    }

    // WKWebView が自分で開けるスキーム。
    // mailto: や javascript: を load() に渡しても何も起きず、
    // 「Return を押したのに無反応」になるだけなので、URL 扱いしない
    private static let loadableSchemes: Set<String> = [
        "http", "https", "file", "about", "data", "blob"
    ]

    // 先頭がスキームの綴り（RFC 3986：英字で始まり、英数字と + - . のみ）に
    // 合っていれば、それを小文字で返す。
    // 綴りを見るだけなので、"192.168.1.5:8080"（数字始まり）はスキームと見なされない
    private static func schemePrefix(of text: String) -> String? {
        guard let colon = text.firstIndex(of: ":"), colon != text.startIndex else { return nil }
        let scheme = text[text.startIndex..<colon]
        guard let first = scheme.first, first.isASCII, first.isLetter else { return nil }
        let wellFormed = scheme.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "+" || ch == "-" || ch == ".")
        }
        return wellFormed ? scheme.lowercased() : nil
    }

    // コロンの直後が数字だけで、その後が末尾か / ? # なら、
    // それはスキームではなくポート番号。
    // "localhost:8080"（ホスト）と "mailto:…"（スキーム）をこれで分ける。
    // schemePrefix と同じ「最初のコロン」を見るので、両者の判断は必ず一致する
    private static func hasPortAfterColon(_ text: String) -> Bool {
        guard let colon = text.firstIndex(of: ":") else { return false }
        let rest = text[text.index(after: colon)...]
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return false }
        let after = rest.dropFirst(digits.count)
        return after.isEmpty || after.first == "/" || after.first == "?" || after.first == "#"
    }

    // セオドア (Theodore.swift) も、棚に無いサイトを検索する時に使う
    static func searchURL(for text: String) -> URL? {
        var comps = URLComponents(string: "https://www.google.com/search")!
        comps.queryItems = [URLQueryItem(name: "q", value: text)]
        return comps.url
    }

    // ── 接続の格 (アドレスバーの鍵)──

    // 今このタブが何に繋がっているか。
    // urlText から見るので、番地が変わればそのまま鍵の色に届く。
    //
    // http は相手が localhost でも .insecure のままにしてある。
    // 実害は無いが「暗号化されていない」のは事実で、
    // 鍵が場所によって別の意味になる方がたちが悪い
    var security: SiteSecurity {
        guard !isHome,
              let url = URL(string: urlText),
              let scheme = url.scheme?.lowercased()
        else { return .none }

        switch scheme {
        case "file":
            return .local
        case "https":
            guard let host = url.host(), !host.isEmpty else { return .secure }
            return CertificateExceptionStore.shared.hasException(host: host, port: url.port ?? 443, scope: scope)
                ? .exception
                : .secure
        case "http":
            return .insecure
        default:
            return .none
        }
    }

    // 控えてある証明書。無ければ nil (鍵の盤がその旨を出す)
    func serverTrust(for host: String) -> SecTrust? {
        serverTrusts[host]
    }

    // Penthouse に居る間の「戻る」は、下の階へ下りること
    func goBack() {
        if isPenthouse {
            leavePenthouse()
            return
        }
        webView.goBack()
    }
    func goForward() {
        isPenthouse = false
        webView.goForward()
    }

    // 最上階へ上がる・下りる (Penthouse.swift)
    func enterPenthouse() {
        isSelectingArea = false
        isPenthouse = true
    }
    func leavePenthouse() { isPenthouse = false }

    // ── Penthouse への切り抜き (PenthouseCapture.swift) ──

    // 右クリックした画像を飾る。
    // 先に画面の姿を写しておき (待っている間にページが動いても困らないように)、
    // 元の画像を取りに行って、取れればそちらを、駄目なら写しを飾る
    func hangImage(src: String, cssRect: CGRect) {
        guard let web = webView as? SkyscraperWebView else { return }
        let pageURL = webView.url?.absoluteString ?? urlText
        let title = pageTitle
        let userAgent = webView.customUserAgent
        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
        let rect = web.topLeftRect(fromCSS: cssRect)
        Task { @MainActor [weak self] in
            let shot = await web.snapshotPNG(topLeft: rect)
            var original: Data?
            if let url = URL(string: src) {
                let cookies = await cookieStore.allCookies()
                original = await PenthouseImageFetcher.fetch(url, referer: pageURL,
                                                             userAgent: userAgent,
                                                             cookies: cookies)
            }
            guard let data = original ?? shot,
                  let id = PenthouseStore.shared.addImage(data, kind: .image,
                                                          sourceURL: pageURL,
                                                          sourceTitle: title) else {
                NSSound.beep()
                return
            }
            self?.didHang(id)
        }
    }

    // 飾れた。知らせの札を出す (札はこの一枚にメモを添えられる)
    private func didHang(_ id: UUID) {
        lastClipID = id
        clipSignal &+= 1
    }

    // 範囲を選ぶ帳を降ろす。ロビーや最上階では写す物が無いので降ろさない
    func beginAreaClip() {
        guard !isHome, !isPenthouse, loadError == nil else { return }
        isSelectingArea = true
    }

    // 帳の上で選んだ四角 (WebView の左上原点の座標) を写して飾る
    func hangArea(_ rect: CGRect) {
        isSelectingArea = false
        guard let web = webView as? SkyscraperWebView else { return }
        let pageURL = webView.url?.absoluteString ?? urlText
        let title = pageTitle
        Task { @MainActor [weak self] in
            guard let data = await web.snapshotPNG(topLeft: rect),
                  let id = PenthouseStore.shared.addImage(data, kind: .snapshot,
                                                          sourceURL: pageURL,
                                                          sourceTitle: title) else {
                NSSound.beep()
                return
            }
            self?.didHang(id)
        }
    }

    // ── 戻る／進むの履歴 (長押しメニュー用)──

    // メニューに並べる上限。深いサイトだと数十件になり、
    // 画面の端まで伸びて選べなくなる
    private static let historyMenuLimit = 15

    // どちらも「近い順」で返す。(先頭が一つ前・一つ先)
    // WKBackForwardList の backList は古い順なので、こちらで引っくり返す。
    // forwardList は元から近い順なのでそのまま
    var backHistory: [WKBackForwardListItem] {
        Array(webView.backForwardList.backList.reversed().prefix(Self.historyMenuLimit))
    }

    var forwardHistory: [WKBackForwardListItem] {
        Array(webView.backForwardList.forwardList.prefix(Self.historyMenuLimit))
    }

    // 履歴の一件へ直接飛ぶ。
    // 既に一覧から外れた項目を渡しても WKWebView が黙って無視するので、
    // メニューを開いてから選ぶまでの間にページが動いても壊れない
    func go(to item: WKBackForwardListItem) {
        isPenthouse = false
        webView.go(to: item)
    }

    // メニューの一行。題名が無ければ URL で代用し、長すぎるものは切る
    static func historyLabel(for item: WKBackForwardListItem) -> String {
        let title = item.title ?? ""
        let text = title.isEmpty ? item.url.absoluteString : title
        return text.count > 60 ? String(text.prefix(60)) + "…" : text
    }

    // 顛末書が出ている間は WKWebView 側に読み込むものが無い。
    // (commit まで至らなかった読み込みは覚えられていない)
    // 控えておいた宛先へ自分で行き直す
    func reload() {
        if let failedURL {
            webView.load(URLRequest(url: failedURL))
            return
        }
        webView.reload()
    }
    // ⇧⌘R：キャッシュを一切当てにせず取り直す。(画像・CSS・JS まで全部)
    // reload() は検証 (If-None-Match 等) で済ませることがあるが、
    // こちらは WebKit のキャッシュを無視してオリジンに取りに行く
    func reloadFromOrigin() {
        if let failedURL {
            webView.load(URLRequest(url: failedURL, cachePolicy: .reloadIgnoringLocalCacheData))
            return
        }
        webView.reloadFromOrigin()
    }

    // アドレスバーにフォーカスを移す合図を送る
    func focusAddressBar() { addressBarFocusTrigger += 1 }

    // ミュートの切り替え。ページ側のスクリプトが状態を記憶し、
    // 新しいメディア要素にも自動で適用する
    func toggleMute() {
        isMuted.toggle()
        webView.evaluateJavaScript("window.__skyscraperSetMuted?.(\(isMuted));")
    }

    // リーダーモードが使えるページかを判定する。(読み込みの途中と、読み込み完了時に呼ぶ)
    // 判定器がバンドルに無い場合は detectJS が "false;" になり、
    // ボタンは永遠に出ない (静かに無効化)
    private func detectReaderAvailability() {
        webView.evaluateJavaScript(Reader.detectJS) { [weak self] result, error in
            if let error {
                print("Reader detect error: \(error.localizedDescription)")
            }
            let answer = result as? [String: Any]
            let available = (answer?["available"] as? Bool) ?? false
            let resume = (answer?["resume"] as? Bool) ?? false
            let active = (answer?["active"] as? Bool) ?? false
            Task { @MainActor in
                guard let self else { return }
                if self.isReaderAvailable != available { self.isReaderAvailable = available }
                // 戻る・進むでキャッシュから戻ったページには、紙面が被さったまま残っていることがある
                if active, !self.isReaderActive {
                    self.isReaderActive = true
                    self.readerPageKey = Reader.pageKey(self.webView.url)
                    self.startReaderProgress()
                }
                // pixiv のシリーズの移動をリーダーから辿ってきたなら、行き先もそのままリーダーで開く
                if resume, !self.isReaderActive { self.toggleReader() }
            }
        }
    }

    // 読み込みの途中で、本文の HTML が届いたら本のボタンを出す。広告やシェアボタンの読み込みを待たない (Mezzanine と同じ)。
    // 新しいページの中身が届いた時 (didCommit) に始め、読み込みが終わるまで 1 秒おきに確かめる。
    // 読めると分かったら止める。本文の HTML を読み終える前は、detectJS が「まだ」と答える。
    // 始めるのを didCommit まで待つのは、読み込みの出だしではまだ前のページが居て、それを判定してしまうから
    private func startReaderLoadCheck() {
        readerLoadCheck?.cancel()
        readerLoadCheck = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled,
                      self.webView.isLoading, !self.isReaderAvailable else { return }
                self.detectReaderAvailability()
            }
        }
    }

    // 読み込み直さずに URL が変わった時 (pixiv のような、画面を JS で描き替えるサイト)。
    // 別のページへ移ったなら紙面を畳み、少し待ってから判定をやり直す (描き替えが済むのを待つ)
    private func readerNoticeURLChange(_ url: URL?) {
        if isReaderActive, let readerPageKey, Reader.pageKey(url) != readerPageKey {
            closeReader()
        }
        readerRedetect?.cancel()
        // 普通の読み込みなら、読み込み完了の時に判定する
        guard !webView.isLoading else { return }
        readerRedetect = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, !Task.isCancelled, !self.webView.isLoading else { return }
            self.detectReaderAvailability()
        }
    }

    // リーダーモードの出入り。入場は本文抽出に成功したときだけ状態を立てる。
    // 本文を取りに行くことがあるので (pixiv・複数ページの記事)、入場は待てる形で呼ぶ
    func toggleReader() {
        if isReaderActive {
            closeReader()
            return
        }
        guard !isReaderPreparing else { return }
        isReaderPreparing = true
        // しおりがあれば、その位置から開く (読み終わった物と、ほとんど頭の物は頭から)
        let key = Reader.pageKey(webView.url)
        let mark = ReadingMarks.mark(forKey: key)
        let arguments: [String: Any] = [
            "settings": ReaderSettingsStore.shared.settings.cssVariables,
            "resume": ReadingMarks.resumePosition(for: mark),
            "finished": mark?.finished ?? false,
        ]
        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = try? await self.webView.callAsyncJavaScript(
                Reader.enterBody,
                arguments: arguments,
                in: nil,
                contentWorld: .page
            )
            self.isReaderPreparing = false
            if (result as? Bool) == true {
                self.isReaderActive = true
                self.readerPageKey = key
                self.watchReaderSettings()
                self.startReaderProgress()
            }
        }
    }

    // 紙面を畳む。畳む前に、読んでいた位置をしおりに残す。
    // 位置を聞いて剥がし終えるまでは準備中にしておく (その間に本のボタンを押されて、被せ直した紙面を剥がさないため)
    private func closeReader() {
        let key = readerPageKey
        isReaderActive = false
        isReaderPreparing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.recordReaderProgress(forKey: key, lastSaved: nil)
            // 剥がし終えるまで待ってから準備中を下ろす (待てる版。結果は使わない)。
            // 終わったら呼ぶ版は async の中で使うと Swift に咎められる
            _ = try? await self.webView.evaluateJavaScript(Reader.exitJS, in: nil, contentWorld: .page)
            self.isReaderPreparing = false
        }
    }

    // ── しおり ──
    // 読んでいる間、2 秒おきに位置を記録する。プライベートウィンドウでは記録しない
    private func startReaderProgress() {
        readerProgressTask?.cancel()
        guard webView.configuration.websiteDataStore.isPersistent else { return }
        let key = readerPageKey
        readerProgressTask = Task { @MainActor [weak self] in
            var lastSaved: Double?
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                if let saved = await self.recordReaderProgress(forKey: key, lastSaved: lastSaved) {
                    lastSaved = saved
                }
            }
        }
    }

    // 紙面から今の位置を聞いて、前回から動いていればしおりに書く。書いた (または変わらなかった) 位置を返す
    @discardableResult
    private func recordReaderProgress(forKey key: String?, lastSaved: Double?) async -> Double? {
        guard key != nil, webView.configuration.websiteDataStore.isPersistent else { return nil }
        let result = try? await webView.callAsyncJavaScript(
            Reader.progressBody,
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let answer = result as? [String: Any],
              let progress = (answer["progress"] as? NSNumber)?.doubleValue
        else { return nil }
        if let lastSaved, abs(lastSaved - progress) < 0.001 { return lastSaved }
        ReadingMarks.save(progress: progress, title: answer["title"] as? String ?? pageTitle, forKey: key)
        return progress
    }

    // ── 文字の設定 (Aa) ──
    // 設定が変わったら、表示中の紙面の CSS 変数だけ差し替える (読み込み直さないので、読んでいる位置はそのまま)
    private func watchReaderSettings() {
        guard readerSettingsSink == nil else { return }
        readerSettingsSink = ReaderSettingsStore.shared.$settings
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] settings in
                // weak な self は Task に持ち込む前に let へ落とす (Swift 6 の並行性の決まり)
                guard let self else { return }
                Task { @MainActor in self.applyReaderSettings(settings) }
            }
    }

    private func applyReaderSettings(_ settings: ReaderSettings) {
        guard isReaderActive else { return }
        Task { @MainActor [weak self] in
            _ = try? await self?.webView.callAsyncJavaScript(
                Reader.applySettingsBody,
                arguments: ["vars": settings.cssVariables],
                in: nil,
                contentWorld: .page
            )
        }
    }

    // 疑似大画面の出入り。ページ側 (skyscraperFullscreen) から合図が来て、
    // ウィンドウの全画面化も連動させる
    func setVideoFullscreen(_ active: Bool) {
        guard active != isVideoFullscreen else { return }
        isVideoFullscreen = active
        guard let window = webView.window else { return }
        let windowIsFullscreen = window.styleMask.contains(.fullScreen)
        if active != windowIsFullscreen {
            window.toggleFullScreen(nil)
        }
    }

    // ズーム (ページの拡大率を 50%〜300% の範囲で変える)
    func zoomIn()    { setZoom(webView.pageZoom + 0.1) }
    func zoomOut()   { setZoom(webView.pageZoom - 0.1) }
    // ⌘0 はピンチの拡大も等倍に戻す (Safari と同じ)
    func zoomReset() {
        setZoom(1.0)
        if webView.magnification != 1.0 {
            webView.setMagnification(1.0, centeredAt: .zero)
        }
    }
    private func setZoom(_ value: CGFloat) {
        webView.pageZoom = min(max(value, 0.5), 3.0)
    }

    // ── ページ内検索 (⌘F)──

    // 検索バーを出して入力欄に焦点を移す。
    // 既に出ている場合も全選択し直す (Safari と同じ)
    func showFindBar() {
        isFindBarVisible = true
        findFocusTrigger += 1
    }

    func hideFindBar() {
        isFindBarVisible = false
        findNotFound = false
        // WebKit が付けた強調 (＝選択)を解いておく
        webView.evaluateJavaScript("window.getSelection()?.removeAllRanges();",
                                   completionHandler: nil)
    }

    // ⌘G / ⇧⌘G。検索語が無ければ、まず入力欄を出す
    func findAgain(backwards: Bool) {
        guard !findQuery.isEmpty else {
            showFindBar()
            return
        }
        isFindBarVisible = true
        find(findQuery, backwards: backwards)
    }

    // WKWebView の検索は一致の有無しか返さない
    // (何件中の何件目かは取れない) ので、
    // 見つからなかった時だけ入力欄の色を落として知らせる
    func find(_ text: String, backwards: Bool = false) {
        guard !text.isEmpty else {
            findNotFound = false
            return
        }
        // WKFindConfiguration は Sendable ではないので、
        // Task の中で組む (外で作って渡すとキャプチャで引っ掛かる)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let configuration = WKFindConfiguration()
            configuration.backwards = backwards
            configuration.wraps = true
            do {
                let result = try await self.webView.find(text, configuration: configuration)
                self.findNotFound = !result.matchFound
            } catch {
                // 検索そのものが失敗した。(ページが無い・破棄された等)
                // 利用者から見れば「見つからない」と同じなので、そう見せる
                print("Find failed: \(error.localizedDescription)")
                self.findNotFound = true
            }
        }
    }

    // ── ポップアップの知らせバー ──

    // 溜めていたものを全部タブで開く
    func openBlockedPopups() {
        let urls = blockedPopups.map(\.url)
        blockedPopups.removeAll()
        for url in urls { openInNewTab?(url) }
    }

    // 今見ているページを許可一覧に加えてから開く。
    // 記録するのは「開かれる先」ではなく「開く側」のページだ
    func allowPopupsForThisSite() {
        PopupAllowList.shared.allow(PopupAllowList.originKey(for: webView.url), scope: scope)
        openBlockedPopups()
    }
}

// MARK: - ページ内メディア状態の受け取り

extension Tab: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        // ログイン欄からの知らせは辞書で届く。真偽値への変換より先に捌く
        if message.name == PasswordFill.messageHandlerName {
            handlePasswordMessage(message)
            return
        }
        // 位置情報の依頼も辞書で届く。こちらも真偽値への変換より先に抜く
        if message.name == GeolocationProvider.messageHandlerName {
            geolocation.handle(message)
            return
        }
        // リンクの長押しも辞書で届く (Peek.swift)
        if message.name == PeekLongPress.messageHandlerName {
            handlePeekPress(message.body)
            return
        }

        let boolBody = (message.body as? Bool)
            ?? (message.body as? NSNumber)?.boolValue
            ?? false

        switch message.name {
        case Self.mediaStateMessageHandlerName:
            guard boolBody != self.isPlayingAudio else { return }
            self.isPlayingAudio = boolBody
        case Self.fullscreenMessageHandlerName:
            setVideoFullscreen(boolBody)
        case LinkHover.messageHandlerName:
            // これだけは真偽ではなく辞書が飛んでくるので、body をそのまま渡す
            applyLinkHover(message.body)
        default:
            break
        }
    }
}

// MARK: - リンクの飛び先の帯

extension Tab {
    // ページからの知らせを受けて帯の中身を決める。
    //
    // 出所の照合はしない。ここで扱うのは「今目の前に何があるか」だけで、
    // 入れ子の枠から届いた知らせも同じだけ重みがある——
    // 枠の中のリンクだって押せば同じように飛ぶ
    fileprivate func applyLinkHover(_ body: Any) {
        guard let report = LinkHover.parse(body) else { return }
        guard let href = report.href else {
            clearLinkHover()
            return
        }
        let display = LinkHoverDisplay.make(from: href)
        guard !display.isEmpty else {
            clearLinkHover()
            return
        }
        // 同じ中身で盤を描き直さない。
        // mouseover は子の要素をまたぐたびに飛んでくる
        if hoveredLink != display { hoveredLink = display }
        if hoverFlipped != report.nearBar { hoverFlipped = report.nearBar }
    }

    // 帯を畳む。遷移の始まりでも呼ぶ——
    // 前のページで乗っていたリンクを、新しいページの上に出し続けない
    func clearLinkHover() {
        guard hoveredLink != nil || hoverFlipped else { return }
        hoveredLink = nil
        hoverFlipped = false
    }
}

// MARK: - ログイン情報の受け渡し

extension Tab {
    // 出所はページの申告ではなく WebKit が握っている frameInfo から取る。
    // ページに名乗らせると、いくらでも他所のサイトを騙れる
    private static func origin(of message: WKScriptMessage) -> (host: String, scheme: String, port: Int)? {
        let security = message.frameInfo.securityOrigin
        let scheme = security.protocol.lowercased()
        guard !security.host.isEmpty, scheme == "https" || scheme == "http" else {
            // file:// や about: には預ける先が無い
            return nil
        }
        let port = security.port == 0 ? PasswordStore.defaultPort(for: scheme) : security.port
        return (security.host, scheme, port)
    }

    fileprivate func handlePasswordMessage(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let kind = body["kind"] as? String,
              let origin = Self.origin(of: message)
        else { return }

        switch kind {
        case "focus":
            let rect = CGRect(x: (body["x"] as? Double) ?? 0,
                              y: (body["y"] as? Double) ?? 0,
                              width: (body["width"] as? Double) ?? 0,
                              height: (body["height"] as? Double) ?? 0)
            // 新しいパスワードの欄か。見分けは JS 側 (newPasswordFields)
            let isNewPassword = (body["role"] as? String) == "new"
            offerFill(for: origin, at: rect, isNewPassword: isNewPassword)
        case "dismiss":
            PasswordSuggestionPanel.shared.hide()
        case "submit":
            let typed = (body["username"] as? String) ?? ""
            let password = (body["password"] as? String) ?? ""
            let current = (body["current"] as? String) ?? ""
            let username = resolveAccount(for: origin, username: typed, current: current)
            holdCandidate(host: origin.host, scheme: origin.scheme, port: origin.port,
                          username: username, password: password)
        case "gone":
            // 入力欄が消えた＝画面を移らずにログインが通った合図
            flushPasswordCandidate()
        default:
            break
        }
    }

    // MARK: 記入

    // 一件しか預かっていなくても黙って入れない。
    // 入力欄に焦点が入った時にだけ、その脇へ一覧を出す。
    //
    // 新しいパスワードの欄では、預かりの一覧を出さず生成だけを勧める。
    // そこへ古い鍵を入れても役に立たないし、欄が一つだけの登録画面では
    // 記入が通ってしまい、古い鍵で口座を作る羽目になる。
    //
    // プライベートウィンドウでは生成も勧めない。生成したものは
    // その場で預ける作りで、跡を残さない窓とは相容れない。
    // かといって預けずに入れれば、窓を閉じた時に誰も知らないパスワードが残る
    private func offerFill(for origin: (host: String, scheme: String, port: Int),
                           at cssRect: CGRect,
                           isNewPassword: Bool) {
        let logins = isNewPassword ? [] : PasswordStore.shared.logins(host: origin.host,
                                                                    scheme: origin.scheme,
                                                                    port: origin.port)
            .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        let strong = (isNewPassword && !isPrivate) ? PasswordGenerator.make() : nil

        guard !logins.isEmpty || strong != nil, let window = webView.window else {
            PasswordSuggestionPanel.shared.hide()
            return
        }

        PasswordSuggestionPanel.shared.show(
            logins: logins,
            strongPassword: strong,
            anchoredTo: anchor(for: cssRect),
            in: window,
            onUseStrongPassword: { [weak self] password in
                self?.useStrongPassword(password, for: origin)
            }
        ) { [weak self] login in
            self?.fill(login)
        }
    }

    // ページの座標（CSS ピクセル、ビューポートの左上が原点、下向き）を
    // 画面の座標 (下から上) へ移す。
    //
    // 上端と下端の両方を渡す。下端だけでは、一覧を上へ返す時に
    // 欄の頭がどこにあるか分からず、欄そのものを覆ってしまう。
    // pageZoom を挟むのを忘れると、拡大しているタブで的外れな場所に出る。
    // ピンチの magnification も掛け算で重なる。
    // ずれ (visualViewport.offsetLeft/Top) を足す必要は無い。どこへ寄っても
    // 欄の真下に出ることを確かめてある (2026-10)
    private func anchor(for cssRect: CGRect) -> NSRect {
        let zoom = webView.pageZoom * webView.magnification

        func screenPoint(fromTop distance: CGFloat, x: CGFloat) -> NSPoint {
            let viewPoint = NSPoint(
                x: x,
                y: webView.isFlipped ? distance : webView.bounds.height - distance
            )
            let windowPoint = webView.convert(viewPoint, to: nil)
            return webView.window?.convertPoint(toScreen: windowPoint) ?? windowPoint
        }

        let left = cssRect.minX * zoom
        let top = screenPoint(fromTop: cssRect.minY * zoom, x: left)
        let bottom = screenPoint(fromTop: (cssRect.minY + cssRect.height) * zoom, x: left)

        return NSRect(x: bottom.x,
                      y: min(top.y, bottom.y),
                      width: cssRect.width * zoom,
                      height: abs(top.y - bottom.y))
    }

    func fill(_ login: SavedLogin) {
        guard let password = PasswordStore.shared.password(for: login),
              let script = PasswordFill.fillScript(username: login.username, password: password)
        else { return }
        webView.evaluateJavaScript(script, in: nil, in: PasswordFill.world) { result in
            if case .failure(let error) = result {
                print("Tab: password fill failed — \(error)")
            }
        }
    }

    // MARK: 生成

    // 生成したパスワードを新しい欄 (確認欄も含む) へ入れ、入ったら預ける。
    // 預けるのは入ったのを確かめてから——入らなかった鍵を預けても無駄な一件が残るだけだ
    private func useStrongPassword(_ password: String,
                                   for origin: (host: String, scheme: String, port: Int)) {
        guard let script = PasswordFill.fillNewScript(password: password) else { return }
        webView.evaluateJavaScript(script, in: nil, in: PasswordFill.world) { [weak self] result in
            var filled = false
            var username = ""
            var current = ""
            switch result {
            case .success(let value):
                let reply = value as? [String: Any]
                filled = (reply?["ok"] as? Bool) ?? (reply?["ok"] as? NSNumber)?.boolValue ?? false
                username = (reply?["username"] as? String) ?? ""
                current = (reply?["current"] as? String) ?? ""
            case .failure(let error):
                print("Tab: strong password fill failed — \(error)")
            }
            // Task に入る前に let へ落とす (wire の見張りと同じ理屈)
            guard filled, let self else { return }
            Task { @MainActor in
                let account = self.resolveAccount(for: origin, username: username, current: current)
                self.keepGeneratedPassword(password, username: account, for: origin)
            }
        }
    }

    // 打たれた利用者名が空の時、今のパスワードからアカウントを当てる。
    //
    // 利用者名の欄が無い変更画面のためのものだ。今のパスワードと中身が
    // 一致する預かりがちょうど一件なら、その利用者名を返す。
    // 二件以上当たる (同じパスワードを使い回している) 時は決め打ちしない——
    // 違うアカウントの鍵を書き換えるくらいなら、名無しのまま訊く方がましだ
    private func resolveAccount(for origin: (host: String, scheme: String, port: Int),
                                username: String, current: String) -> String {
        guard username.isEmpty, !current.isEmpty else { return username }
        let store = PasswordStore.shared
        let matches = store.logins(host: origin.host, scheme: origin.scheme, port: origin.port)
            .filter { !$0.username.isEmpty && store.password(for: $0) == current }
        return matches.count == 1 ? matches[0].username : username
    }

    // 生成した一件を預ける。
    //
    // 生成した瞬間に預けるのは、送信の検知が外れても作ったパスワードを
    // 失わないため。検知が外れたまま登録が通ると、誰も知らないパスワードの
    // 口座が残る。
    //
    // ただし、同じ場所・同じ利用者名の預かりが既にあるなら上書きしない。
    // それはパスワード変更の画面で、サイトが変更を受け付ける前に
    // 預かりを書き換えると、変更が失敗した時に今使えている鍵を失う。
    // この時は送信を待って、いつもの「更新しますか」に任せる
    private func keepGeneratedPassword(_ password: String, username: String,
                                       for origin: (host: String, scheme: String, port: Int)) {
        let store = PasswordStore.shared
        let taken = store.logins(host: origin.host, scheme: origin.scheme, port: origin.port)
            .contains { $0.username == username }

        var savedAs: String?
        if !taken, store.save(host: origin.host, scheme: origin.scheme, port: origin.port,
                              username: username, password: password) {
            savedAs = username
        }
        generatedPassword = GeneratedPassword(host: origin.host, scheme: origin.scheme,
                                              port: origin.port, password: password,
                                              savedAs: savedAs)
    }

    // 送信された中身が、生成して既に預けた一件か。
    // そうなら問いは出さずに片付け、必要なら利用者名を付け替えて true を返す。
    // false なら、いつもの問いに任せる
    private func settleGeneratedPassword(with candidate: PasswordCandidate) -> Bool {
        guard let generated = generatedPassword,
              generated.host == candidate.host,
              generated.scheme == candidate.scheme,
              generated.port == candidate.port,
              generated.password == candidate.password
        else { return false }
        generatedPassword = nil

        // 生成した時に預けなかった (変更の画面)。いつもの「更新しますか」へ
        guard let savedAs = generated.savedAs else { return false }
        // 預けた時と同じ利用者名。もう済んでいる
        guard savedAs != candidate.username else { return true }

        let store = PasswordStore.shared
        // 付け替え先に別の預かりが既にある。黙って上書きはせず、問いに任せる。
        //
        // 変更の画面で、今のパスワードを入れる前に生成した時がこれに当たる。
        // 生成した時はアカウントが分からず名無しで預けてある。
        // 「更新」を押されたらその名無しは用済みなので捨てる。
        // 「今はしない」なら、新しいパスワードの唯一の控えなので残す
        let taken = store.logins(host: candidate.host, scheme: candidate.scheme, port: candidate.port)
            .contains { $0.username == candidate.username }
        if taken {
            orphanAfterUpdate = SavedLogin(host: candidate.host, scheme: candidate.scheme,
                                           port: candidate.port, username: savedAs, modified: nil)
            return false
        }
        guard store.save(host: candidate.host, scheme: candidate.scheme, port: candidate.port,
                         username: candidate.username, password: candidate.password)
        else { return false }

        // 新しい名前で預け終えてから古い方を捨てる。逆にすると、
        // 途中で躓いた時に生成したパスワードがどこにも残らない
        store.delete(SavedLogin(host: candidate.host, scheme: candidate.scheme,
                                port: candidate.port, username: savedAs, modified: nil))
        return true
    }

    // MARK: 保存を訊くまで

    private func holdCandidate(host: String, scheme: String, port: Int,
                               username: String, password: String) {
        // プライベートウィンドウでは何も預からない。
        // ここで控えておくだけなら実害は無いが、
        // 後で「保存しますか」と訊くこと自体が筋違いだ——
        // 跡を残さないと言って開いた窓なのだから
        guard !isPrivate else { return }
        guard !password.isEmpty, !PasswordNeverList.shared.contains(host, scope: scope) else { return }

        passwordCandidate = PasswordCandidate(host: host, scheme: scheme, port: port,
                                              username: username, password: password)

        // 画面も移らず入力欄も残ったまま、という作りのページもある。
        // 取りこぼさないよう、しばらく経ったら自分から訊きに行く
        passwordCandidateTimeout?.cancel()
        passwordCandidateTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.flushPasswordCandidate()
        }
    }

    // 控えを保存の問いに変える。
    // 既に同じ中身を預かっているなら何も訊かない
    fileprivate func flushPasswordCandidate() {
        passwordCandidateTimeout?.cancel()
        passwordCandidateTimeout = nil
        guard let candidate = passwordCandidate else { return }
        passwordCandidate = nil

        // 生成して既に預けた一件なら、訊かずに片付ける
        if settleGeneratedPassword(with: candidate) { return }

        let store = PasswordStore.shared
        let saved = store.logins(host: candidate.host,
                                 scheme: candidate.scheme,
                                 port: candidate.port)

        if let existing = saved.first(where: { $0.username == candidate.username }) {
            guard store.password(for: existing) != candidate.password else { return }
            pendingSave = candidate
            passwordPrompt = .update(host: candidate.host, username: candidate.username)
        } else {
            pendingSave = candidate
            passwordPrompt = .save(host: candidate.host, username: candidate.username)
        }
    }

    // MARK: 問いへの返事

    func acceptPasswordPrompt() {
        guard let save = pendingSave else { return }
        let store = PasswordStore.shared
        let saved = store.save(host: save.host, scheme: save.scheme, port: save.port,
                               username: save.username, password: save.password)
        // 更新できたのを確かめてから名無しを捨てる。
        // 失敗したのに捨てると、新しいパスワードがどこにも残らない
        if saved, let orphan = orphanAfterUpdate {
            store.delete(orphan)
        }
        dismissPasswordPrompt()
    }

    func neverSavePasswordsForThisSite() {
        if let save = pendingSave {
            PasswordNeverList.shared.add(save.host, scope: scope)
        }
        dismissPasswordPrompt()
    }

    func dismissPasswordPrompt() {
        pendingSave = nil
        passwordPrompt = nil
        orphanAfterUpdate = nil
    }
}

// MARK: - ナビゲーションの判断役（⌘クリックを新規タブへ回す）

extension Tab: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // リンクを踏んだ操作で、⌘が押されているか
        let isLinkClick = action.navigationType == .linkActivated
        let commandHeld = action.modifierFlags.contains(.command)
        let url = action.request.url?.absoluteString

        // javascript: のリンクは、ページが自分自身に働きかけているだけだ。
        // 外のアプリへ渡す物でも、新しいタブで開く物でもないので、
        // 何も判断せず WebKit に返す。
        //
        // 下の振り分けに流れると担当アプリの居ないスキームとして
        // 握り潰され、href="javascript:…" の仕掛けが軒並み死ぬ。
        // (棚のブックマークレットを走らせるのは別の道筋だ——Bookmarklet.swift)
        if action.request.url?.scheme?.lowercased() == "javascript" {
            decisionHandler(.allow)
            return
        }

        // WKWebView が自分では開けないスキーム
        // (mailto: / tel: / zoommtg: / itms-apps: など)。
        // load しても何も起きないので、macOS の振り分けに渡す。
        //
        // リンクを踏んだ時限定なのが肝だ。これを外すと、
        // ページを開いただけで任意のローカルアプリを起動できる踏み台になる
        if isLinkClick,
           let target = action.request.url,
           let scheme = target.scheme?.lowercased(),
           !Self.loadableSchemes.contains(scheme) {
            decisionHandler(.cancel)
            Task { @MainActor in
                await ExternalSchemeStore.shared.open(target, in: webView.window)
            }
            return
        }

        if isLinkClick, commandHeld, let url {
            // このタブでは開かず、新規タブへ回す。
            // 札はここでは剥がさない——開いた先のタブの判断役が剥がす
            decisionHandler(.cancel)
            Task { @MainActor in self.openInNewTab?(url) }
            return
        }

        // ⌥クリックは覗き窓へ (Peek.swift)。
        // http(s) に限る——それ以外は上の振り分けで外のアプリへ渡っている
        if isLinkClick,
           action.modifierFlags.contains(.option),
           let url,
           let scheme = action.request.url?.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            decisionHandler(.cancel)
            Task { @MainActor in self.openPeek?(url) }
            return
        }

        // ── きれいなリンク ──
        //
        // 主フレームの GET だけ。https 優先と同じ理由で、POST を
        // 差し替えると本文が落ちる。戻る・進む・再読み込みも見送る——
        // ここで読み込み直すと、履歴の位置がずれる。
        // https 優先より前に置くので、持ち上げは剥がした後の宛先に効く
        if CleanLink.stripsOnOpen,
           let target = action.request.url,
           action.targetFrame?.isMainFrame == true,
           (action.request.httpMethod ?? "GET").uppercased() == "GET",
           action.navigationType != .backForward,
           action.navigationType != .reload,
           !recentlyCleaned(target),
           let clean = CleanLink.cleaned(target) {
            decisionHandler(.cancel)
            lastCleaned = (target, Date())
            webView.load(URLRequest(url: clean))
            return
        }

        // ── https 優先 ──
        //
        // 主フレームの GET だけを見る。
        // 副フレーム (埋め込みの iframe) まで差し替えると、http でしか
        // 出さない埋め込みが軒並み消える。POST を差し替えないのは、
        // ここで .cancel して load し直すと本文が落ちるから。
        // (打ち込んだフォームが黙って空になる)
        if let target = action.request.url,
           action.targetFrame?.isMainFrame == true,
           (action.request.httpMethod ?? "GET").uppercased() == "GET" {

            // 持ち上げた先が http へ跳ね返してきた。
            // もう一度持ち上げれば同じ所を延々と往復することになる。
            // このサーバは平文で喋ると言っているので、落とすかを訊く
            if let pending = pendingUpgrade, target.scheme?.lowercased() == "http" {
                decisionHandler(.cancel)
                finishUpgrade()
                print("Tab: https-first bounced back to http "
                      + "secure=\(pending.secure.absoluteString) plain=\(target.absoluteString)")
                Task { @MainActor in await self.fallBackToPlain(target) }
                return
            }

            if HTTPSFirstStore.shared.shouldUpgrade(target, scope: scope),
               let secure = HTTPSFirstStore.upgraded(target) {
                decisionHandler(.cancel)
                beginUpgrade(plain: target, secure: secure)
                webView.load(URLRequest(url: secure))
                return
            }
        }

        if action.targetFrame?.isMainFrame == true {
            lastMainFrameRequest = action.request.url
        }
        decisionHandler(.allow)
    }

    // 同じ宛先を十秒以内に剥がしたばかりか。跳ね返りの往復止め
    private func recentlyCleaned(_ url: URL) -> Bool {
        guard let lastCleaned, lastCleaned.from == url else { return false }
        return Date().timeIntervalSince(lastCleaned.at) < 10
    }

    // MARK: https 優先の段取り

    // 持ち上げた読み込みを始める。控えを取り、見切り役を仕掛ける
    private func beginUpgrade(plain: URL, secure: URL) {
        pendingUpgrade = (plain, secure)
        upgradeWatchdog?.cancel()
        upgradeWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Tab.upgradeGrace))
            guard !Task.isCancelled, let self else { return }
            // 待っている間に別の読み込みが始まっていたら手を出さない。
            // 宛先まで見比べるのは、控えが差し替わっただけの場合に
            // 新しい方を巻き添えで止めないため。
            guard let pending = self.pendingUpgrade,
                  pending.secure == secure
            else { return }

            print("Tab: https-first timed out secure=\(secure.absoluteString)")
            // stopLoading の取り消しは PageError が日常の失敗として
            // 見送るので、顛末書は出ない
            self.webView.stopLoading()
            self.finishUpgrade()
            await self.fallBackToPlain(pending.plain)
        }
    }

    // 控えと見切り役を畳む。持ち上げが決着した時は必ずここを通す
    private func finishUpgrade() {
        upgradeWatchdog?.cancel()
        upgradeWatchdog = nil
        pendingUpgrade = nil
    }

    // https で駄目だった。平文で行くかを訊き、通れば http のまま開き直す。
    //
    // 断られた場合は何もしない——decidePolicyFor で断った読み込みも、
    // 見切りで止めた読み込みも、前のページを画面に残したままだ。
    // 「戻る」と言われたのだから、そこに留まるのが素直だ
    private func fallBackToPlain(_ plain: URL) async {
        guard await HTTPSFirstStore.shared.confirmFallback(to: plain, in: webView.window) else {
            return
        }
        HTTPSFirstStore.shared.allowPlain(plain, scope: scope)
        webView.load(URLRequest(url: plain))
    }

    // ブラウザが表示できない応答 (PDF以外のファイルなど) はダウンロードに回す
    func webView(_ webView: WKWebView,
                 decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // WebKit が中身 (URLResponse) を付けずに判断を求めてくることがある。
        // ヘッダ上 response は nonnull なので、Swift は nil を想定しておらず
        // 型を調べた瞬間に落ちる (EXC_BAD_ACCESS address=0x0 を実際に踏んだ)。
        // KVC 経由で Optional として受け取り、以降はこの raw だけを触る
        let raw = response.value(forKey: "response") as? URLResponse

        // Permissions-Policy ヘッダを控える。下の判断には関与しない。
        // 枠 (iframe) の応答もここを通る (isForMainFrame が false) ので、
        // 門番 (Geolocation.swift) が枠ごとのヘッダを引ける
        if let http = raw as? HTTPURLResponse {
            geolocation.recordPolicy(from: http, isMainFrame: response.isForMainFrame)
        }

        if response.canShowMIMEType {
            decisionHandler(.allow)
            return
        }

        // 中身の無い応答。youtube.com を開くとこれが来る。
        // サイトの Service Worker が返した応答が、WebKit の中で壊れて届いている
        // (直前に "Unexpectedly missing certificate info" が出て、
        //  後始末で remoteWorkerProcess が名前を出す)。
        // .allow しても WebKit 自身が読み込みを打ち切るので白紙になり、
        // .download に回すと www.youtube.com.html の保存パネルが出る。
        //
        // 主フレームなら、そのサイトの Service Worker の登録を剥がして読み直す。
        // サイトは次の訪問でまた登録し直すので、失う物は無い。
        // 枠なら黙って握り潰す
        guard let raw else {
            print("NavigationResponse: no URLResponse attached "
                  + "mainFrame=\(response.isForMainFrame) "
                  + "target=\(lastMainFrameRequest?.absoluteString ?? "?")")
            decisionHandler(.cancel)
            if response.isForMainFrame, let target = lastMainFrameRequest {
                Task { @MainActor in await self.retryWithoutServiceWorker(target) }
            }
            return
        }
        if response.isForMainFrame {
            serviceWorkerRetry = nil
        }

        // 何がダウンロード判定されたのかを必ず残す (誤判の追跡用)
        let http = raw as? HTTPURLResponse
        let mime = raw.mimeType ?? "(nil)"
        let disposition = http?.value(forHTTPHeaderField: "Content-Disposition") ?? "(none)"
        print("NavigationResponse not showable: url=\(raw.url?.absoluteString ?? "?") "
              + "mime=\(mime) mainFrame=\(response.isForMainFrame) disposition=\(disposition) "
              + "status=\(http.map { String($0.statusCode) } ?? "-")")

        // サブフレーム (広告・計測の iframe など) の変な応答で
        // 保存パネルを出さない。黙って握り潰す
        guard response.isForMainFrame else {
            decisionHandler(.cancel)
            return
        }

        // HTML 文書なのに「表示不可」判定の場合 (Content-Disposition:
        // attachment 付きの応答などで起きる)。文書はダウンロードではなく表示に倒す
        let lowered = (raw.mimeType ?? "").lowercased()
        if lowered == "text/html" || lowered == "application/xhtml+xml" {
            decisionHandler(.allow)
            return
        }

        decisionHandler(.download)
    }

    // 宛先のサイトの Service Worker の登録を剥がして、読み直す。
    // 剥がしても抜け殻が来たら、それ以上は追わない (ログだけ残す)
    private func retryWithoutServiceWorker(_ target: URL) async {
        guard serviceWorkerRetry != target else {
            print("Tab: still no response after dropping service workers url=\(target.absoluteString)")
            serviceWorkerRetry = nil
            return
        }
        serviceWorkerRetry = target

        // 置き場はタブのもの (プロファイル・プライベートを取り違えないため)
        let store = webView.configuration.websiteDataStore
        let types: Set<String> = [WKWebsiteDataTypeServiceWorkerRegistrations]
        let host = target.host()?.lowercased() ?? ""
        // 記録の displayName は登録可能ドメイン (youtube.com) で来る
        let records = await store.dataRecords(ofTypes: types).filter {
            let name = $0.displayName.lowercased()
            return host == name || host.hasSuffix("." + name)
        }
        print("Tab: dropping service workers \(records.map(\.displayName)) "
              + "and reloading url=\(target.absoluteString)")
        await store.removeData(ofTypes: types, for: records)
        webView.load(URLRequest(url: target))
    }

    // ナビゲーションがダウンロードに化けた場合
    func webView(_ webView: WKWebView,
                 navigationAction: WKNavigationAction,
                 didBecome download: WKDownload) {
        download.delegate = DownloadManager.shared
    }

    func webView(_ webView: WKWebView,
                 navigationResponse: WKNavigationResponse,
                 didBecome download: WKDownload) {
        download.delegate = DownloadManager.shared
    }

    // MARK: HTTP の認証要求

    // 401 と共に Basic / Digest / NTLM を求められた。
    // これを実装しない限り WebKit は資格情報を手に入れられず、
    // 白紙かサーバの素の 401 本文が残る。判断と記憶は HTTPAuth.swift に任せる
    func webView(_ webView: WKWebView,
                 didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // サーバ証明書は別の係が受ける（下の handleServerTrust）。
        // 検証そのものはあちらでも WebKit に任せたままだ
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            handleServerTrust(challenge, completionHandler: completionHandler)
            return
        }
        // クライアント証明書は WebKit の既定処理のまま。
        // 選ばせる相手 (キーチェーンの識別情報) が別の話になる
        guard HTTPAuthPrompter.canHandle(challenge) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        Task { @MainActor in
            guard let answer = await httpAuth.answer(for: challenge, in: webView.window) else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            // 預かるのはこちらの仕事 (キーチェーン) なので、
            // WebKit には今回の接続限りのものとして渡す
            completionHandler(.useCredential,
                              URLCredential(user: answer.user,
                                            password: answer.password,
                                            persistence: .forSession))
        }
    }

    // MARK: サーバ証明書

    // 差し出された証明書を、後で見せられるように控えておく係。
    //
    // ここで検証を回し直したりはしない。既定の判断は WebKit に任せたままで、
    // こちらは提示された一枚を控えるだけ。(後で見せるための材料)
    // SecTrustEvaluateWithError をここで回すと、全ての https 接続で
    // メインスレッドが検証の往復 (OCSP 等) を待つことになる。
    //
    // 例外に載っている場所だけは、控えた証明書をそのまま資格情報として返す。
    // 例外は利用者が中身を見た上で自分で作ったもので、
    // アプリを終えば消える（CertificateTrust.swift）
    private func handleServerTrust(_ challenge: URLAuthenticationChallenge,
                                   completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard let trust = space.serverTrust, !space.host.isEmpty else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        serverTrusts[space.host] = trust

        let port = space.port == 0 ? 443 : space.port
        if CertificateExceptionStore.shared.isAllowed(host: space.host,
                                                      port: port,
                                                      matching: trust,
                                                      scope: scope) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    // MARK: 読み込みの失敗

    // 次の読み込みが始まった／中身が届いた。前の顛末書は畳む
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        clearLoadError()
        // 前のページで乗っていたリンクを持ち越さない。
        // 新しいページの上に古い飛び先が出ているのは、単に古いだけではなく危い
        clearLinkHover()
        // 出しっぱなしの一覧を連れて行かない。
        // 小窓は窓の子なので、ページが変わっても自分では消えない
        PasswordSuggestionPanel.shared.hide()
        // 断った記憶を仕切り直す (「もう一度」で訊き直せるように)
        httpAuth.noteNavigationStarted()
        // 前のページの証明書を残さない。
        // この後ちゃんとチャレンジが飛んでくるので、
        // 控えはそこで取り直される
        serverTrusts.removeAll()
        // ダイアログの抑制も前のページ限りだ。ここで解く
        jsDialogs.reset()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        clearLoadError()
        // 新しいページの中身が届き始めた。読み込みの途中でも読めそうかを確かめ始める (ReaderMode.swift)
        startReaderLoadCheck()
        // 中身が届いた。持ち上げていたならそれは成功だ——
        // 控えと見切り役をここで畳む
        finishUpgrade()
        // 送信の後で画面が変わった。ログインが通ったとみて、
        // 控えてあった中身の保存を訊きに行く
        flushPasswordCandidate()
        // 認証を通して中身が届いた──打ったものは正しかった
        httpAuth.noteNavigationSucceeded()
        // ミュート中のタブで新しいページが始まった。
        // 音の見張り (atDocumentEnd) が入った時点で、最初から黙っていられるよう旗を立てる
        if isMuted {
            webView.evaluateJavaScript("window.__skyscraperInitialMuted = true;")
        }
    }

    // 画像や CSS だけが認証を求める作りもある。
    // その場合 didCommit は通らないので、読み終わりでも拾う
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        httpAuth.noteNavigationSucceeded()
    }

    // 相手に届く前に転んだ (名前が引けない、繋がらない、証明書で止まった等)
    // 白紙になるのはほぼこの経路
    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        // 持ち上げた先で転んだなら、顛末書より先に落とすかを訊く。
        //
        // ここを先に見るのがカギ。証明書で止められた場合も同じ経路で来るが、
        // そのまま report に流すと「危険を承知で続行」（証明書の例外）が
        // 出る。利用者は https を頼んでいない——こちらが勝手に持ち上げて
        // 勝手に転んだだけなのに、例外を作らせるのは筋が通らない
        //
        // 見分けに PageError.make を使うのは、直前の .cancel 自体が
        // ここへ WebKitErrorDomain 102 として届くから。
        // 単に -999 を除けるだけだと、持ち上げを始めたその瞬間に
        // 自分の取り消しを「転んだ」と誤読して、https を一度も
        // 叩かないまま平文の確認を出すことになる。
        // 日常の失敗を見送る規則はあちらに集めてある (PageError.swift)
        if let pending = pendingUpgrade,
           PageError.make(from: error, fallback: nil) != nil {
            finishUpgrade()
            let nsError = error as NSError
            print("Tab: https-first failed secure=\(pending.secure.absoluteString) "
                  + "domain=\(nsError.domain) code=\(nsError.code)")
            Task { @MainActor in
                guard await HTTPSFirstStore.shared.confirmFallback(to: pending.plain,
                                                                   in: webView.window)
                else {
                    // 戻ると言われた。https で転んだ事実をそのまま見せる
                    self.report(error, on: webView)
                    return
                }
                HTTPSFirstStore.shared.allowPlain(pending.plain, scope: self.scope)
                webView.load(URLRequest(url: pending.plain))
            }
            return
        }
        report(error, on: webView)
    }

    // 中身が届き始めてから転んだ
    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!,
                 withError error: Error) {
        report(error, on: webView)
    }

    private func report(_ error: Error, on webView: WKWebView) {
        // 行き先が分からない場合の当て。
        // アドレスバーの文字は打ちかけの綴りかもしれないので、
        // WKWebView が握っている URL を先に見る
        let fallback = webView.url ?? Tab.resolveURL(from: urlText)
        guard let pageError = PageError.make(from: error, fallback: fallback) else {
            return
        }
        let nsError = error as NSError
        print("Tab: navigation failed url=\(pageError.url?.absoluteString ?? "?") "
              + "domain=\(nsError.domain) code=\(nsError.code) reason=\(pageError.reason)")

        failedURL = pageError.url
        loadError = pageError
        // 転んだ宛先をアドレスバーに残す。
        // WebKit は commit していない読み込みの url を握らないので、
        // 黙っていると「何を開こうとして失敗したのか」が消える
        if let url = pageError.url, urlText != url.absoluteString {
            urlText = url.absoluteString
        }
    }

    private func clearLoadError() {
        if loadError != nil { loadError = nil }
        failedURL = nil
    }

    // 顛末書に「危険を承知で続行」を出せるか。
    //
    // 証明書を控えていなければ札を出さない。
    // 見せる中身が無いのに「承知で」と言わせるのは筋が通らないし、
    // 指紋を取れなければ例外自体が作れない——
    // 押しても何も起きない札になる
    var canProceedPastCertificateError: Bool {
        guard loadError?.kind == .insecureConnection,
              let url = failedURL ?? loadError?.url,
              let host = url.host(), !host.isEmpty
        else { return false }
        return serverTrusts[host] != nil
    }

    // 顛末書の「危険を承知で続行」。
    //
    // 控えてある証明書の中身を見せ、それでも押し切られた時だけ
    // 例外に加えて開き直す。例外はその場所の、その一枚限りで、
    // アプリを終えば消える。ディスクには何も書かない
    func proceedPastCertificateError() async {
        guard let url = failedURL ?? loadError?.url,
              let host = url.host(), !host.isEmpty
        else { return }

        let port = url.port ?? 443
        let store = CertificateExceptionStore.shared
        guard await store.confirm(host: host,
                                  trust: serverTrusts[host],
                                  in: webView.window)
        else { return }

        // 指紋を取れなければ例外は作らない。
        // このまま読み直しても同じ顛末書が戻るだけなので、何もしない
        guard store.allow(host: host, port: port, trust: serverTrusts[host], scope: scope) else {
            print("Tab: could not pin the certificate for \(host); exception not created")
            return
        }

        loadError = nil
        failedURL = nil
        webView.load(URLRequest(url: url))
    }

    // 顛末書の「もう一度」。控えておいた宛先へ行き直す
    func retryFailedLoad() {
        guard let failedURL else { return }
        loadError = nil
        webView.load(URLRequest(url: failedURL))
    }

    // WebContent プロセスが落ちたとき (WebKit 内部のクラッシュ・メモリが足りない時に OS が片付けた) の立て直し。
    // 放っておくとタブが白紙のままになるので、自動で読み直す。
    //
    // ただし続けて落ちるページ (前に落ちてから 30 秒以内) は、読み直しを繰り返さずに顛末書を出す
    // (Mezzanine と同じ)。読み直せば必ず落ちるページで、落ちる → 読み直す → 落ちる を延々と回さないため。
    // 顛末書の「もう一度」は retryFailedLoad で、failedURL へ行き直す。
    //
    // 最初の読み込みの途中で落ちると webView.url がまだ空なので、そのときは打った宛先から開き直す
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Task { @MainActor in
            let now = Date.now
            defer { self.lastContentCrash = now }
            let url = webView.url ?? self.failedURL ?? Tab.resolveURL(from: self.urlText)
            if let last = self.lastContentCrash, now.timeIntervalSince(last) < 30 {
                print("Tab: WebContent process crashed again, giving up: \(url?.absoluteString ?? "-")")
                self.failedURL = url
                self.loadError = PageError(kind: .crashed, url: url,
                                           reason: "WebContent process terminated")
                return
            }
            print("Tab: WebContent process crashed, reloading: \(url?.absoluteString ?? "-")")
            if webView.url != nil {
                webView.reload()
            } else if let url {
                webView.load(URLRequest(url: url))
            }
        }
    }
}

// MARK: - UI の窓口役 (target="_blank" などの新規ウィンドウ要求をタブで受ける)

extension Tab: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let requestedURL = navigationAction.request.url?.absoluteString

        // 右クリックの「〜を新規ウィンドウで開く」。利用者がはっきり選んだ操作なので
        // 門番を通さず、WebKit が用意した器を新しい窓に置いて返す。
        // 器ごと渡すので、行き先が何であれ WebKit 自身と同じものが開く
        if (webView as? SkyscraperWebView)?.consumeNewWindowRequest() == true,
           let newWindowView = openPopupWindow?(configuration) {
            return newWindowView
        }

        // 利用者が「新しいタブで開け」と明示したか。
        //
        // 素直なページなら ⌘クリックは decidePolicyFor で拾えるが、
        // Bluesky のような SPA は click を自分で横取りして
        // preventDefault してから window.open() を呼ぶ。
        // すると navigationType は .linkActivated ではなく .other になり、
        // 下のポップアップ経路に落ちて前面のタブとして開いてしまう。
        //
        // navigationAction.modifierFlags も、JS 経由で呼ばれた場合は
        // 空になりうる。この判断はクリック処理の真っ最中に同期で走るので、
        // 今この瞬間の修飾キー (NSEvent) も併せて見る
        let commandHeld = navigationAction.modifierFlags.contains(.command)
            || NSEvent.modifierFlags.contains(.command)
        // WebKit の buttonNumber は DOM の流儀（0=左 1=中 2=右）
        let middleClick = navigationAction.buttonNumber == 1
        // 行き先が実在する場合に限る。
        // OAuth の窓は window.open('', 'name') で先に空の器を取り、
        // 後から location を入れる。それをここで横取りすると壊れる
        let hasTarget = !(requestedURL ?? "").isEmpty && requestedURL != "about:blank"
        let byGesture = (commandHeld || middleClick) && hasTarget

        // リンクを踏んだ結果 (target="_blank") とフォーム送信は利用者の意思。
        // 従来通り裏タブで開く
        let byLink = navigationAction.navigationType == .linkActivated
            || navigationAction.navigationType == .formSubmitted

        if byLink || byGesture {
            if let requestedURL {
                Task { @MainActor in self.openInNewTab?(requestedURL) }
            }
            return nil
        }

        // ここからは window.open()。
        // WebKit はユーザー操作を伴わない window.open を既定で弾いているので、
        // ここへ届くのは「クリックに便乗して開かれたもの」
        let opener = PopupAllowList.originKey(for: webView.url)
        guard PopupAllowList.shared.isAllowed(opener, scope: scope) else {
            if let requestedURL {
                print("Popup blocked from \(opener.isEmpty ? "(unknown origin)" : opener): \(requestedURL)")
                blockedPopups.append(BlockedPopup(url: requestedURL))
            }
            return nil
        }

        // 許可済み。WebKit が用意した configuration で器を作って返す。
        // ここで nil を返して自前でタブを開くと window.opener が繋がらず、
        // 開いた窓が親に結果を返せない (OAuth のログインが完了しない)
        return openPopup?(configuration)
    }

    // window.close() の受け皿。
    // これを実装しない限り、WKWebView は window.close() を黙って捨てる。
    // OAuth の窓は親に結果を返したあと自分で閉じにいくので、
    // 受け手が居ないと用済みの白紙タブが残り続ける
    func webViewDidClose(_ webView: WKWebView) {
        requestClose?()
    }

    // macOS ではこれを自分で実装しないと、ファイル選択パネルが出ない
    // (iOS は自動だが、Mac はアプリ側の責任)
    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        Task { @MainActor in
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection

            let result = await panel.begin()
            completionHandler(result == .OK ? panel.urls : nil)
        }
    }

    // カメラ・マイクの使用要求。これを実装しないと WebKit は getUserMedia() を
    // 無条件で拒否する。(ページ側には NotAllowedError しか届かず、原因が見えない)
    // 判断とサイトごとの記憶は MediaPermissionStore に任せる
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        // WKSecurityOrigin は持ち回さず、ここで必要な文字列だけ抜いておく
        let originKey = MediaPermissionStore.storageOrigin(origin)
        let host = origin.host
        // 誰の分として覚えるかはタブが決める (プライベートはメモリだけ。MediaPermission.swift)
        let scope = self.scope
        Task { @MainActor in
            let decision = await MediaPermissionStore.shared.decide(
                origin: originKey,
                host: host,
                type: type,
                in: webView.window,
                scope: scope
            )
            decisionHandler(decision)
        }
    }

    // MARK: JavaScript のダイアログ

    // この三つを実装しない限り、WebKit は alert() を何も出さず、
    // confirm() には常に false、prompt() には常に null を返す。
    // 体裁と判断は JSDialog.swift に任せ、ここでは前口上だけ整える。
    //
    // WKSecurityOrigin は持ち回さず、必要な文字列だけをここで抜く
    //（macOS 26 でメインアクター隔離になった。MediaPermission と同じ作法）。
    // 出所をページの申告ではなく frameInfo から取るのも同じ理由だ

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let host = frame.securityOrigin.host
        Task { @MainActor in
            self.requestActivate?()
            await self.jsDialogs.alert(message: message, host: host, in: webView.window)
            // 途中で抜けてはならない。呼ばない限りページの JS は止まったまま。
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let host = frame.securityOrigin.host
        Task { @MainActor in
            self.requestActivate?()
            let answer = await self.jsDialogs.confirm(message: message,
                                                      host: host,
                                                      in: webView.window)
            completionHandler(answer)
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let host = frame.securityOrigin.host
        Task { @MainActor in
            self.requestActivate?()
            let answer = await self.jsDialogs.prompt(message: prompt,
                                                     defaultText: defaultText ?? "",
                                                     host: host,
                                                     in: webView.window)
            completionHandler(answer)
        }
    }

    // 離脱確認（beforeunload）。
    //
    // これだけは WKUIDelegate に公開の窓口が無い。受け口は
    // _WKUIDelegatePrivate 側にしか無く、実装しなければ WebKit は
    // 問いを飛ばして無条件に離脱を許す。(書きかけの投稿が黙って消える)
    //
    // WebKit は respondsToSelector で見てから呼ぶので、非公開の名前を
    // @objc で名乗るだけでいい。(リンクはしない)
    // 将来 WebKit がこの綴りを変えたら、呼ばれなくなるだけで元の振る舞いに戻る——
    // 落ちはしない。それでも非公開は非公開。
    // 嫌ならこの一つだけ削ればいい（上の三つは公開 API だけで成立する）
    @objc(_webView:runBeforeUnloadConfirmPanelWithMessage:initiatedByFrame:completionHandler:)
    func webView(_ webView: WKWebView,
                 runBeforeUnloadConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let host = frame.securityOrigin.host
        Task { @MainActor in
            self.requestActivate?()
            let leaves = await self.jsDialogs.confirmUnload(host: host, in: webView.window)
            completionHandler(leaves)
        }
    }
}

// MARK: - タブ全体を束ねる管理役

// セッション (前回終了時のタブ構成) の保存形式
private struct SessionTab: Codable {
    var url: String     // 空文字はロビー
    var title: String   // 復元直後にサイドバーへ出す仮の題名
    // ピン留めされていたか。
    //
    // Optional にしてあるのは Bookmark.folder と全く同じ理由だ。
    // 自動生成の Codable は、非 Optional の項目の鍵が無いと
    // 既定値に落ちず keyNotFound を投げる。restoreSession は
    // try? で受けているので、ここを Bool にすると
    // 前回のタブ構成が丸ごと飛ぶ
    var pinned: Bool? = nil
    // どのプロファイルのタブだったか。既定なら鍵ごと無い。
    // Optional なのは pinned と同じ理由 (古い保存を壊さない)
    var profile: UUID? = nil
}

// スプリットビューの組。タブは並びの番号で指す (UUID は起動のたびに変わる)
private struct SessionSplit: Codable {
    var first: Int
    var second: Int
    var stacked: Bool
    var ratio: Double
}

private struct SessionState: Codable {
    var tabs: [SessionTab]
    var selectedIndex: Int
    // 組が無ければ鍵ごと書かない。Optional なのは SessionTab.pinned と同じ理由
    var splits: [SessionSplit]? = nil
}

@MainActor
final class TabManager: NSObject, ObservableObject {
    @Published var tabs: [Tab] = [] {
        didSet {
            // 拡張機能へ「タブが開いた／閉じた」を知らせる。
            // 挿入経路が六つあるので、個別に差し込まずここで差分を取る
            WebExtensionManager.shared.tabsChanged(from: oldValue, to: tabs, in: self)
            scheduleSave()
        }
    }
    // 今見ているタブを引っ張っている間、ページの領域に代わりに出すタブ (SplitView.swift)。
    // 保存はしない。ドラッグが終われば消える
    @Published var dragStandInID: UUID?

    // スプリットビューの組 (SplitView.swift)。
    // 書き換えたら保存も走らせる (比率や組み合わせも復元する)
    @Published var splits: [TabSplit] = [] {
        didSet { scheduleSave() }
    }

    @Published var selectedID: UUID? {
        didSet {
            guard selectedID != oldValue else { return }
            // 出しっぱなしの資格情報の一覧を、別のタブへ持ち越さない
            PasswordSuggestionPanel.shared.hide()
            // 復元されたまま眠っているタブなら、ここで初めて読みに行く
            selectedTab?.activateIfDeferred()
            // スプリットビューで並ぶ相方も一緒に起こす
            visiblePartner?.activateIfDeferred()
            // 触られた時刻を控える。去るタブも今のタブも、ここが起点になる。
            // 去る側を控えないと、選ばれた時刻のままなので
            // 一日見ていたタブが外した途端に畳まれる
            tabs.first { $0.id == oldValue }?.noteActivity()
            selectedTab?.noteActivity()
            // 拡張機能へ「見ているタブが変わった」を知らせる
            WebExtensionManager.shared.tabDidActivate(
                selectedTab,
                previous: tabs.first { $0.id == oldValue }
            )
            // スリープ抑制は「今見ているタブ」にだけ効かせる。
            // 見張り側からは誰が選ばれているか分からないので、ここから告げる。
            // 窓を閉じた時 (tearDownTabs で nil になる) もここを通る
            SleepBlocker.shared.noteSelection(selectedTab?.webView, in: self)
            // iPad の Mezzanine へ、見ているページを知らせ直す (HandoffPublisher.swift)
            handoff.follow(selectedTab, isPrivate: isPrivate)
            scheduleSave()
        }
    }

    // 見ているページを iPad (中二階 Mezzanine) へ知らせる係 (Handoff)。窓ごとに一人
    let handoff = HandoffPublisher()

    // ── プライベートウィンドウ ──
    //
    // 窓ごとの旗。生まれた瞬間に決まり、後から変わらない。
    //
    // SwiftUI が @StateObject を自分で作る (TabManager() を直に呼ぶ) ので、
    // 引数では渡せない。次に生まれる管理人への預かり所を静的に置く——
    // タブを新しい窓へ渡す pendingAdoption と同じ手だ
    private static var pendingPrivate = false
    // 新しいプライベートウィンドウに最初に開かせる URL。
    // 右クリックの「リンクをプライベートウィンドウで開く」が置いていく
    private static var pendingPrivateURL: String?

    let isPrivate: Bool

    // プライベートウィンドウのデータの置き場。普通の窓では nil。
    // 強く持つのはこちらで、PrivateBrowsing は見張っているだけだ
    private let privateStore: WKWebsiteDataStore?

    // その置き場を今も使っている人数に入れてもらっているか。
    // onAppear / onDisappear は誤発火しうるので、二重に数えない
    private var holdsPrivateStore = false

    // タブの自動グループ化。(Apple Intelligence)
    // 使えない環境では何もせず、従来のフラット表示のまま動く
    let grouper = TabGrouper()

    // タブ検索の盤（⇧⌘A）を出しているか。
    // 盤は窓に一つなので、タブではなくここが持つ
    @Published var isTabSearchVisible = false
    // 打ち込み欄へ焦点を移す合図。(⇧⌘A のたびに増える)
    // 既に出ている時にもう一度押されたら、全選択し直す
    @Published private(set) var tabSearchFocusTrigger = 0

    func showTabSearch() {
        isDirectoryVisible = false
        isTabSearchVisible = true
        tabSearchFocusTrigger &+= 1
    }

    // 館内案内板 (⌥⌘K) を出しているか。盤は窓に一つ (Directory.swift)
    @Published var isDirectoryVisible = false
    // 打ち込み欄へ焦点を移す合図。(⌥⌘K のたびに増える)
    @Published private(set) var directoryFocusTrigger = 0

    func showDirectory() {
        isTabSearchVisible = false
        isDirectoryVisible = true
        directoryFocusTrigger &+= 1
    }

    // タブID だけを鍵に、そのタブを目の前に出す。
    // 別の窓に居たなら、その窓ごと前へ持ってくる
    static func reveal(tabID: UUID) {
        guard let (manager, tab) = owner(of: tabID) else { return }
        manager.select(tab)
        manager.focusHostWindow()
    }

    // この管理人の窓を前に出す。
    //
    // TabManager 自身は NSWindow を持っていない (持ち主は SwiftUI) ので、
    // タブの WebView が載っている窓を借りる。
    // 全タブは ZStack に常時マウントされているので、
    // 畳んだタブでも器自体は窓に居る
    func focusHostWindow() {
        hostWindow?.makeKeyAndOrderFront(nil)
    }

    // この管理人が載っている窓。focusHostWindow と ⇧⌘W が使う
    var hostWindow: NSWindow? {
        // 小窓に出ているタブの WebView は小窓に載っている。
        // それを拾うと、⇧⌘W が小窓を閉じに行く
        let onHost = tabs.filter { !$0.isFloating }
        let selected = selectedTab.flatMap { $0.isFloating ? nil : $0 }
        return selected?.webView.window
            ?? onHost.compactMap { $0.webView.window }.first
    }
    // 各タブのタイトル確定を見張る購読 (タブIDごと)
    private var titleWatchers: [UUID: AnyCancellable] = [:]
    // 各タブの URL 変化を見張る購読 (セッション保存の合図)
    private var urlWatchers: [UUID: AnyCancellable] = [:]
    // 疑似大画面の出入りで ContentView (サイドバーの表示) を更新させる購読
    private var fullscreenWatchers: [UUID: AnyCancellable] = [:]

    // 閉じたタブの復元用スタック(⇧⌘T)。
    // 一件ぶんの形 (ClosedTab) は閉じた窓の控えと共用なので、WindowClosing.swift に移した
    private var recentlyClosed: [ClosedTab] = []

    // この窓の名札。閉じた窓の控えに「誰が閉じたか」を書くのに使う。
    // ObjectIdentifier にしないのは、解放後に同じ番地が使い回されると
    // 別の窓が他人の控えを取り下げてしまうから
    let windowID = UUID()

    // ⇧⌘W の問いを出している最中か。連打で盤を重ねない
    private var isConfirmingClose = false

    // ── セッションの保存 ──
    //
    // 窓ごとに一件、[SessionState] の配列で持つ。
    // v1 は単一の SessionState だったので読めない（初回だけロビーから始まる）
    private static let sessionKey = "skyscraper.session.v2"
    private static let legacySessionKey = "skyscraper.session.v1"
    // 一度に復元する窓の上限
    private static let windowLimit = 10
    // 設定の「次回起動時にタブを開き直す」。既定は有効
    static let restoreSessionKey = "skyscraper.restoreSession"
    // 一度に復元する上限。壊れた保存で限りなくタブが開くのを防ぐ
    private static let restoreLimit = 50
    // 復元が済むまでは保存しない (途中の中途半端な状態で書き潰さないため)
    private var didRestore = false
    private var saveTask: Task<Void, Never>?
    private var terminationObserver: NSObjectProtocol?

    // ── 自動アンロード ──
    //
    // 設定の「何分触らなければ畳むか」。0 なら一切畳まない。
    // 既定を 30 分にしてあるのは、これを短くすると
    // 書きかけのフォームが黙って消える危険が増えるからだ
    static let autoUnloadKey = "skyscraper.autoUnloadMinutes"
    static var autoUnloadMinutes: Int {
        UserDefaults.standard.object(forKey: autoUnloadKey) as? Int ?? 30
    }

    // 見回りの間隔。分単位の話なので、一分に一度で事足りる
    private static let sweepInterval: TimeInterval = 60

    // メモリが足りなくなった時の見逃し幅。
    // 非常時でも、直前まで見ていたタブを落とすのは乱暴だ
    private static let pressureGrace: TimeInterval = 60

    private var idleSweeper: Task<Void, Never>?
    private var memoryPressure: DispatchSourceMemoryPressure?

    // 生きている管理人の名簿。(弱参照)
    //
    // 以前は「最初の窓が受け持つ」形にしていたが、それだと
    // 二枚目でいくら作業しても一枚目のタブが変わらない限り保存が走らず、
    // その間の作業が一切記録されなかった。
    // 受け持ちをやめ、保存はこの名簿を回って全窓ぶんをまとめて書く
    private struct WeakManager {
        weak var manager: TabManager?
    }

    private static var registry: [WeakManager] = []

    // この窓は閉じられたか。
    //
    // 窓を閉じても SwiftUI は @StateObject を温存するので、
    // 弱参照だけでは「もう無い窓」を見分けられない。
    // 解放を待たず、閉じたことを ContentView から明示的に伝えてもらう
    private(set) var isClosed = false

    // 終了処理中か。
    // ⌘Q でも窓は畳まれるので、その onDisappear を「閉じた」と取ると
    // 全窓が除外されて何も保存されなくなる
    static var isTerminating = false

    func markOpen() {
        isClosed = false
        // onDisappear の誤発火で閉じた窓の控えを積んでいたら取り下げる。
        // 生きている窓を ⇧⌘T でもう一枚生やさないため
        ClosedWindowStore.shared.withdraw(owner: windowID)
        // onDisappear の誤発火で数から抜けていたら戻す。
        // 置き場そのものはこちらが強く持っているので死んでいない
        if isPrivate, !holdsPrivateStore {
            holdsPrivateStore = true
            _ = PrivateBrowsing.acquire()
        }
        // 万が一 onDisappear の誤発火で片付けられていた場合の保険
        if tabs.isEmpty { addTab() }
        WebExtensionManager.shared.windowDidOpen(self)
    }

    func markClosed() {
        guard !Self.isTerminating else { return }
        // 窓ごと開き直す (⇧⌘T) ための控え。
        // 下の tearDownTabs が about:blank を流し込む前に取る。
        // プライベートウィンドウは控えない——下で閉じたタブの控えを消すのと同じ理屈だ
        if !isPrivate { recordClosedWindow() }
        isClosed = true
        closePeek()
        // プライベートウィンドウの後始末。
        // 最後の一枚なら、置き場の中身ごと捨てられる。
        // 閉じたタブの控え (⇧⌘T) もここで消す——
        // 窓を閉じた後も URL と履歴が手元に残るのは筋が通らない
        if isPrivate, holdsPrivateStore {
            holdsPrivateStore = false
            recentlyClosed.removeAll()
            PrivateBrowsing.release(privateStore)
        }
        idleSweeper?.cancel()
        idleSweeper = nil
        memoryPressure?.cancel()
        memoryPressure = nil
        WebExtensionManager.shared.windowDidClose(self)
        Self.saveAll()

        // まずは即座に鳴っているものを止める。
        // pauseAllMediaPlayback は WebContent プロセスへ直接「全メディア停止」を
        // 送るので、解放のタイミングに依存しない
        for tab in tabs {
            tab.webView.stopLoading()
            tab.webView.pauseAllMediaPlayback(completionHandler: nil)
            tab.webView.closeAllMediaPresentations {}
        }

        // その上で、一拍おいて本当に片付ける。
        // ページが生きたままだと YouTube 側の都合で再生が戻る余地があるので、
        // closeTab と同じ水準 (about:blank まで) 落とす。
        // 間を置くのは、onDisappear が誤発火して直後に戻ってくる場合に中身を失わないため。
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let self, self.isClosed else { return }
            self.tearDownTabs()
        }
    }

    // 閉じた窓のタブを完全に片付ける。
    // 窓を閉じても SwiftUI は @StateObject を温存するので、
    // ここで手を下さない限り WebView は永遠に生き残る
    private func tearDownTabs() {
        // 窓を閉じたら、iPad への知らせも取り下げる (HandoffPublisher.swift)
        handoff.stop()
        // この窓のタブが小窓に出ていたら戻しておく (下で一緒に片付く)
        FloatingPlayer.shared.release(manager: self)
        for tab in tabs {
            tab.webView.stopLoading()
            tab.webView.pauseAllMediaPlayback(completionHandler: nil)
            tab.webView.closeAllMediaPresentations {}
            tab.webView.load(URLRequest(url: URL(string: "about:blank")!))
            tab.passkeyBridge.cancelPending()
            tab.geolocation.teardown()
            tab.webView.configuration.userContentController.removeAllScriptMessageHandlers()
            tab.webView.configuration.userContentController.removeAllUserScripts()
            grouper.forget(tab.id)
        }
        // 監視を持ったままだと購読が Tab を掴んで離さない
        titleWatchers.removeAll()
        urlWatchers.removeAll()
        fullscreenWatchers.removeAll()
        splits.removeAll()
        tabs.removeAll()
        selectedID = nil
    }

    // 起動時に一度だけ読む待ち行列。窓が生まれるたびに先頭を一つ取る
    private static var pendingRestores: [SessionState] = []
    private static var didLoadPending = false

    private static func takePendingRestore() -> SessionState? {
        if !didLoadPending {
            didLoadPending = true
            if let data = UserDefaults.standard.data(forKey: sessionKey),
               let states = try? JSONDecoder().decode([SessionState].self, from: data) {
                pendingRestores = Array(states.prefix(windowLimit))
            }
        }
        return pendingRestores.isEmpty ? nil : pendingRestores.removeFirst()
    }

    // まだ開くべき窓が残っているか (ContentView が次の窓を開く合図)
    static var hasPendingRestores: Bool { !pendingRestores.isEmpty }

    // 全窓ぶんをまとめて書く。どの窓で作業してもここを通る
    static func saveAll() {
        guard restoresSession else {
            forgetSavedSession()
            return
        }
        registry.removeAll { $0.manager == nil }
        let states = registry.compactMap { box -> SessionState? in
            // プライベートウィンドウは控えない。
            // 次の起動で開き直されたら、跡を残さない契約が台無しになる
            guard let manager = box.manager,
                  !manager.isClosed,
                  !manager.isPrivate else { return nil }
            return manager.currentState()
        }
        guard !states.isEmpty,
              let data = try? JSONEncoder().encode(states) else { return }
        UserDefaults.standard.set(data, forKey: sessionKey)
    }

    override init() {
        // 預かり所を受け取って即座に空にする。
        // 残しておくと、次に開いた普通の窓までプライベートになる
        isPrivate = Self.pendingPrivate
        Self.pendingPrivate = false
        privateStore = isPrivate ? PrivateBrowsing.acquire() : nil
        super.init()
        holdsPrivateStore = isPrivate
        // 名簿に載る順＝窓が生まれた順。保存もこの順で並ぶ
        Self.registry.append(WeakManager(manager: self))
        restoreSession()
        didRestore = true
        startIdleSweeper()
        startMemoryPressureWatch()
        // 選択中の一枚だけは、待たずに読み込みを始める
        selectedTab?.activateIfDeferred()
        // スプリットビューで並ぶ相方も
        visiblePartner?.activateIfDeferred()

        // 終了時の取りこぼしを防ぐ。デバウンス待ちの変更をここで確実に書く。
        // queue に .main を渡すと addOperation 経由の非同期配送になり、
        // 終了途中ではランループが回らずに捨てられる。
        // nil なら通知を出したスレッドで同期に走るし、
        // willTerminate は AppKit がメインスレッドから出すので assumeIsolated が成立する
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                // 終了で窓が畳まれる際の onDisappear を
                // 「閉じた」と誤解しないよう、先に旗を立ててから書く
                TabManager.isTerminating = true
                TabManager.saveAll()
            }
        }
    }

    // ── セッションの読み書き ──

    // キーが無い (初回起動) 場合も復元する。切りたい人が明示的に切る
    static var restoresSession: Bool {
        UserDefaults.standard.object(forKey: restoreSessionKey) as? Bool ?? true
    }

    // 保存済みのタブ一覧をディスクから消す。
    // 設定で切られた瞬間に設定画面からも呼ぶ
    static func forgetSavedSession() {
        UserDefaults.standard.removeObject(forKey: sessionKey)
        UserDefaults.standard.removeObject(forKey: legacySessionKey)
        pendingRestores.removeAll()
        // removeObject だけだと cfprefsd のメモリ上から消えるだけで、
        // plist への書き出しは遅延する。消したつもりのものが
        // しばらくファイルに残るのはこの設定の趣旨に反するので、
        // 削除の時だけは書き出しを待つ
        UserDefaults.standard.synchronize()
    }

    // 前回のタブ構成を読み直す。保存が無ければ真っ新なロビーを一枚だけ
    private func restoreSession() {
        // 他の窓から渡されたタブがあれば、それだけを持って始める。
        // 復元の待ち行列には手を付けない
        if let handed = Self.pendingAdoption {
            Self.pendingAdoption = nil
            adopt(handed)
            return
        }
        // ⇧⌘T で開き直す窓なら、控えておいたタブで始める。
        // これも復元の待ち行列には手を付けない
        if !isPrivate, let reopened = Self.pendingReopen {
            Self.pendingReopen = nil
            reopen(reopened)
            return
        }
        // プライベートウィンドウは前回の続きから始めない。
        // 保存もしないので、復元の待ち行列にも手を付けない——
        // ここで一つ取ってしまうと、本来開くはずの普通の窓の分が消える
        guard !isPrivate else {
            let url = Self.pendingPrivateURL
            Self.pendingPrivateURL = nil
            addTab(url: url)
            return
        }
        // 設定で切られていれば、保存済みのものも読まずに捨てる
        guard Self.restoresSession else {
            Self.forgetSavedSession()
            addTab()
            return
        }
        // 待ち行列から自分の分を一つ取る。
        // 空ならこの窓は新規（⌘N や、前回より多く開いた場合）
        guard let state = Self.takePendingRestore(), !state.tabs.isEmpty else {
            addTab()
            return
        }
        for entry in state.tabs.prefix(Self.restoreLimit) {
            // 空文字はロビー。それ以外は読み込まずに控えだけしておく
            // 保存後に消されたプロファイルの id なら既定へ倒す。
            // 無い置き場で器を作ると、ディスクに幽霊の領域が生まれる
            let profile = entry.profile.flatMap {
                ProfileStore.shared.contains($0) ? $0 : nil
            }
            let tab = makeTab(url: entry.url.isEmpty ? nil : entry.url,
                              title: entry.title,
                              deferLoad: true,
                              profile: profile)
            tab.isPinned = entry.pinned == true
            tabs.append(tab)
        }
        // スプリットビューの組を戻す。選択より先に戻すのは、
        // 選んだ瞬間に相方も起こすため (selectedID の didSet)
        for pair in state.splits ?? [] {
            guard pair.first != pair.second,
                  let first = tabs[safe: pair.first],
                  let second = tabs[safe: pair.second],
                  !splits.contains(where: { $0.contains(first.id) || $0.contains(second.id) })
            else { continue }
            splits.append(TabSplit(first: first.id, second: second.id,
                                   axis: pair.stacked ? .stacked : .sideBySide,
                                   ratio: min(max(CGFloat(pair.ratio), 0.2), 0.8)))
        }
        selectedID = tabs[safe: state.selectedIndex]?.id ?? tabs.first?.id
        // 保存時点で既にピンが先頭に寄っているはずだが、
        // 壊れた保存を読んだ場合の保険だけ掛けておく。
        // selectedID は ID で持っているので、並べ直しても選択はずれない
        normalizePinnedOrder()
    }

    // 保存は少し待ってからまとめて行う。SPA（X・YouTube など）は
    // スクロールのたびに URL を書き換えるので、都度書くと無駄が多い
    private func scheduleSave() {
        guard didRestore else { return }
        // 開いているタブが動いた。他の Mac へも知らせる (TabSync.swift)。
        // プライベートの窓から呼ばれても、送る一覧には載らない
        TabSync.shared.scheduleUpload()
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveSession()
        }
    }

    private func saveSession() {
        Self.saveAll()
    }

    // この窓一枚ぶんの控え
    private func currentState() -> SessionState {
        let entries = tabs.map { tab -> SessionTab in
            var url = tab.isHome ? "" : (tab.webView.url?.absoluteString ?? tab.urlText)
            // 閉じ際に流し込む about:blank は復元しない（ロビー扱いに倒す）
            if url == "about:blank" { url = "" }
            // ピン留めしていないタブには鍵ごと書かない。
            // 古い保存と同じ形のままになるので、戻した時にも困らない
            return SessionTab(url: url,
                              title: tab.pageTitle,
                              pinned: tab.isPinned ? true : nil,
                              profile: tab.profileID)
        }
        let index = tabs.firstIndex { $0.id == selectedID } ?? 0
        let pairs = splits.compactMap { split -> SessionSplit? in
            guard let first = tabs.firstIndex(where: { $0.id == split.first }),
                  let second = tabs.firstIndex(where: { $0.id == split.second }) else { return nil }
            return SessionSplit(first: first, second: second,
                                stacked: split.axis == .stacked,
                                ratio: Double(split.ratio))
        }
        return SessionState(tabs: entries, selectedIndex: index,
                            splits: pairs.isEmpty ? nil : pairs)
    }

    var selectedTab: Tab? {
        tabs.first { $0.id == selectedID }
    }

    // 作ったタブを返すのは拡張機能 (tabs.create) のため。他の呼び元は捨てていい
    @discardableResult
    func addTab(url: String? = nil, profile: UUID? = nil) -> Tab {
        let tab = makeTab(url: url, profile: profile)
        tabs.append(tab)
        selectedID = tab.id
        return tab
    }

    // ⌘T 用：今見ているタブのすぐ下に新しいタブを開く。
    // 帯の「New Tab」釦や他の入口は addTab のまま (末尾に付く)——
    // 釦は帯の一番下にあるので、その真上に生えるのが自然だ
    func addTabBelowSelected() {
        let tab = makeTab(url: nil, profile: nil)
        // 続けて ⌘T を押した分を順に並べる控え (lastOpened) は使わない。
        // 開いたタブがすぐ選択中になるので、次の ⌘T は自然にその下へ入る
        if let current = selectedTab,
           let index = tabs.firstIndex(where: { $0.id == current.id }) {
            // ピン留めの欄の中には入れない
            let pinnedCount = tabs.prefix { $0.isPinned }.count
            tabs.insert(tab, at: min(max(index + 1, pinnedCount), tabs.count))
        } else {
            tabs.append(tab)
        }
        selectedID = tab.id
    }

    // ⌘クリック用：裏で開いて、今のタブに留まる
    @discardableResult
    func addTabInBackground(url: String, profile: UUID? = nil, opener: Tab? = nil) -> Tab {
        let tab = makeTab(url: url, profile: profile)
        insert(tab, openedFrom: opener)
        return tab
    }

    // 新しいタブを帯に挿す。
    //
    // ページから開かれたタブ (⌘クリック・window.open) は、開いた元のタブの
    // すぐ下に入れる。同じタブから続けて開いた分は、前に開いた分の下へ
    // 順に並べる (Chrome と同じ。逆順に積まない)。
    // 元が分からない時 (ブックマークや拡張機能から) は今まで通り末尾
    private func insert(_ tab: Tab, openedFrom opener: Tab?) {
        guard let opener,
              let openerIndex = tabs.firstIndex(where: { $0.id == opener.id }) else {
            tabs.append(tab)
            return
        }
        var index = openerIndex + 1
        // 同じ元から続けて開いているなら、直前に開いた分の下へ
        if let last = lastOpened, last.opener == opener.id,
           let childIndex = tabs.firstIndex(where: { $0.id == last.child }),
           childIndex > openerIndex {
            index = childIndex + 1
        }
        // ピン留めの欄の中には入れない (新しいタブは留まっていない)
        let pinnedCount = tabs.prefix { $0.isPinned }.count
        index = min(max(index, pinnedCount), tabs.count)
        tabs.insert(tab, at: index)
        lastOpened = (opener.id, tab.id)
    }

    // 直前に「どのタブから、どのタブを開いたか」。続けて開いた分を順に並べるための控え
    private var lastOpened: (opener: UUID, child: UUID)?

    // window.open() 用：WebKit が用意した設定で器を起こし、その WKWebView を返す。
    // 中身を入れるのは WebKit の仕事なので、ここでは load しない。
    // 本物のポップアップ窓に対応するので、開いたらそちらを見せる
    func addPopupTab(configuration: WKWebViewConfiguration,
                     profile: UUID? = nil, opener: Tab? = nil) -> WKWebView {
        // 置き場そのものは configuration が運んでくる。
        // profile を渡すのは、生まれたタブが自分の所属を名乗れるようにするためだ
        let tab = makeTab(url: nil, popupConfiguration: configuration, profile: profile)
        insert(tab, openedFrom: opener)
        selectedID = tab.id
        return tab.webView
    }

    // ⌃Tab / ⌃⇧Tab。画面に並んでいる順で送る。端まで行ったら反対側へ回る
    func selectAdjacentTab(offset: Int) {
        let order = displayOrder
        guard order.count > 1,
              let idx = order.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = ((idx + offset) % order.count + order.count) % order.count
        selectedID = order[next].id
    }

    // ── 並び順 ──

    // グループ見出し付きのセクション一覧。
    // tabs 配列の並び順は変えず、グループは初出順、
    // どこにも属さないタブは末尾に見出し無しでまとめる。
    // 割り当てが空 (Apple Intelligence 無効・タブが少ない) なら
    // セクションは一つだけになり、従来と全く同じ見た目になる。
    //
    // ここに置いてあるのが肝だ。以前は VerticalTabStrip の中で組んでいたため、
    // 送り (⌃Tab) が tabs を直に歩いてしまい、グループ表示中は
    // 画面上で飛び飛びに見えていた。並び順は一箇所に集める。
    //
    // TabSection がこのファイル内の private 型なので fileprivate にする。
    // 見るのは同じファイルの VerticalTabStrip と displayOrder だけ。
    fileprivate var sections: [TabSection] {
        // ピン留めはグループ化の外に置く。
        // 「自分で上に固定したもの」をモデルの都合で
        // 下の方へ流されては、固定した意味が無い
        var pinnedTabs: [Tab] = []
        var grouped: [(name: String, tabs: [Tab])] = []
        var ungrouped: [Tab] = []
        for tab in tabs {
            if tab.isPinned {
                pinnedTabs.append(tab)
            } else if let name = grouper.assignments[tab.id] {
                if let idx = grouped.firstIndex(where: { $0.name == name }) {
                    grouped[idx].tabs.append(tab)
                } else {
                    grouped.append((name, [tab]))
                }
            } else {
                ungrouped.append(tab)
            }
        }
        var result: [TabSection] = []
        if !pinnedTabs.isEmpty {
            result.append(TabSection(id: "__pinned__", name: nil,
                                     tabs: pinnedTabs, isPinned: true))
        }
        result += grouped.map {
            TabSection(id: "group:" + $0.name, name: $0.name, tabs: $0.tabs)
        }
        if !ungrouped.isEmpty {
            result.append(TabSection(id: "__ungrouped__", name: nil, tabs: ungrouped))
        }
        return result
    }

    // 画面に並んでいる順のタブ一覧 (見出しを取り除いたもの)
    var displayOrder: [Tab] {
        sections.flatMap(\.tabs)
    }

    private func makeTab(url: String?,
                         title: String = "",
                         deferLoad: Bool = false,
                         interactionState: Data? = nil,
                         popupConfiguration: WKWebViewConfiguration? = nil,
                         profile: UUID? = nil) -> Tab {
        // プライベートウィンドウにプロファイルは無い。
        // 渡されても捨てる (Tab 側でも同じ判断をするが、意図はこちらに書く)
        let tab = Tab(url: url,
                      title: title,
                      deferLoad: deferLoad,
                      interactionState: interactionState,
                      popupConfiguration: popupConfiguration,
                      dataStore: privateStore,
                      isPrivate: isPrivate,
                      profileID: isPrivate ? nil : profile)
        wire(tab)
        return tab
    }

    // 連絡先と監視をこの管理人に繋ぐ。
    //
    // 新規に作った時も、他の窓から受け取った時も、必ずここを通す。
    // 張り替え忘れがあると、移した先で ⌘クリックやポップアップが
    // 黙って効かなくなる (古い窓に連絡が行ってしまう)
    private func wire(_ tab: Tab) {
        // ⌘クリックされたら、この管理人に連絡が来るようにする
        // 開いた側のプロファイルを継ぐ。値で掴む（let なので変わらない）——
        // tab 本人をクロージャに握らせると、タブが自分を掴む輪になる
        let profile = tab.profileID
        tab.openInNewTab = { [weak self, weak tab] link in
            self?.addTabInBackground(url: link, profile: profile, opener: tab)
        }
        // ⌥クリックは覗き窓へ。覗き窓の中で押されたら、その中で開き直す
        tab.openPeek = { [weak self, weak tab] link in
            guard let self, let tab else { return }
            if tab === self.peek {
                tab.urlText = link
                tab.load()
            } else {
                self.openPeek(url: link, profile: profile)
            }
        }
        // 右クリックの「リンクをプライベートウィンドウで開く」
        tab.openInPrivateWindow = { [weak self] url in
            self?.openInPrivateWindow(url)
        }
        // 右クリックの「〜を新規ウィンドウで開く」。プロファイルも継ぐ
        tab.openPopupWindow = { [weak self] configuration in
            self?.addPopupWindow(configuration: configuration, profile: profile)
        }
        // window.open() で器を求められたら、ここで起こして返す
        tab.openPopup = { [weak self, weak tab] configuration in
            self?.addPopupTab(configuration: configuration, profile: profile, opener: tab)
        }
        // window.close() を受けたら、そのタブを畳む
        tab.requestClose = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.closeTab(tab)
        }
        // ダイアログを出す前に、そのタブを前へ出す。
        // 盤は窓に貼るので、裏のタブの問いをそのまま出すと
        // 全く関係の無いページの前に文句だけが垂れることになる
        tab.requestActivate = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.select(tab)
        }
        // タイトルが確定・変化したらグループを組み直す。
        // デバウンスは grouper 側が持つので、ここは遠慮なく呼ぶ
        titleWatchers[tab.id] = tab.$pageTitle
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self else { return }
                self.grouper.scheduleRegroup(for: self.tabs)
                self.scheduleSave()
            }
        // ページ遷移でもセッションを書き直す
        urlWatchers[tab.id] = tab.$urlText
            .removeDuplicates()
            .sink { [weak self] _ in self?.scheduleSave() }
        // Tab の @Published は Tab を監視する View しか起こさないので、
        // サイドバー (manager を監視) のためにここで中継する
        fullscreenWatchers[tab.id] = tab.$isVideoFullscreen
            .removeDuplicates()
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // ── 窓をまたいだ受け渡し ──

    // 他の窓へ渡すためにタブを外す。
    //
    // closeTab とは別物だ。あちらは再生を止め、about:blank を流し込み、
    // スクリプトハンドラまで外すが、移動でそれをやると中身が死ぬ。
    // WKWebView はそのまま持ち回すので、移した先で読み込み直しは起きない。
    // 閉じたタブの控え (⇧⌘T) にも積まない
    private func detach(_ tab: Tab) -> Tab? {
        // 小窓に出したまま別の窓へは運ばない。先に元へ戻す
        FloatingPlayer.shared.release(tab)
        guard let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return nil }
        // スプリットビューの組に居たら解く (相方はこの窓に残る)
        dissolveSplit(containing: tab.id)
        tabs.remove(at: idx)
        titleWatchers[tab.id] = nil
        urlWatchers[tab.id] = nil
        fullscreenWatchers[tab.id] = nil
        grouper.forget(tab.id)
        grouper.scheduleRegroup(for: tabs)
        if selectedID == tab.id {
            selectedID = tabs[safe: idx]?.id ?? tabs.last?.id
        }
        if tabs.isEmpty { addTab() }
        return tab
    }

    // 他の窓から渡されたタブを受け取る。
    // index を渡せばその位置に挿さる (ドラッグで落とされた位置)
    func adopt(_ tab: Tab, at index: Int? = nil) {
        wire(tab)
        if let index, index >= 0, index <= tabs.count {
            tabs.insert(tab, at: index)
        } else {
            tabs.append(tab)
        }
        selectedID = tab.id
        grouper.scheduleRegroup(for: tabs)
    }

    // このタブを別の窓へ渡す。
    // 元の窓の最後の一枚だった場合は、detach の中でロビーが一枚補充される。
    //
    // 普通の窓とプライベートウィンドウの間では動かせない。
    // WKWebView は生成時の websiteDataStore を抱えたままなので、
    // 運んだ先でも元の置き場を使い続ける——
    // 見た目はプライベートなのに中身は永続、またはその逆になる。
    // これは黙って起きてはいけない種類の食い違いである。
    func moveTab(_ tab: Tab, to other: TabManager, at index: Int? = nil) {
        guard other !== self, other.isPrivate == isPrivate else { return }
        // 最後の一枚を渡すなら、この窓は用済みになる。
        // detach がロビーを一枚補充するので、放っておくと
        // 新規タブだけの窓が残る。渡し終えたら窓ごと閉じる。
        // 窓は detach の前に引いておく (渡した後では WebView がもう相手の窓に居る)
        let window = tabs.count == 1 ? hostWindow : nil
        guard let detached = detach(tab) else { return }
        other.adopt(detached, at: index)
        if let window {
            // 赤い丸と同じ道を歩かせる (onDisappear → markClosed で片付く)。
            // 残っているのはロビーだけなので、閉じた窓の控え (⇧⌘T) には積まれない。
            // 一拍おくのは、ドロップの処理の最中に窓を畳まないため
            DispatchQueue.main.async { window.performClose(nil) }
        }
    }

    // タブID から持ち主の窓を探す。
    // 窓をまたいだドラッグでは、落とされた側は相手の管理人を知らない。
    // 運ばれてくるのは UUID の文字列だけだから、ここで引き直す
    static func owner(of tabID: UUID) -> (manager: TabManager, tab: Tab)? {
        for manager in openWindows {
            if let tab = manager.tabs.first(where: { $0.id == tabID }) {
                return (manager, tab)
            }
        }
        return nil
    }

    // ドロップされたタブを受け入れる。
    //
    // 自分の窓のタブなら並べ替え、他の窓のものなら引き取る。
    // 運ばれてくるのは UUID の文字列だけなので、
    // どちらなのかはここで見分ける
    func acceptDrop(draggedID idString: String, target: Tab, after: Bool) {
        guard let id = UUID(uuidString: idString) else { return }

        // 自分の窓の中の話なら、従来通り並べ替える。
        // ただし、落とした先に合わせてピン留めを切り替える——
        // 上の欄へ放り込めば留まり、下へ戻せば解ける。
        // 境目そのものを操作にするのは Safari も Chrome も同じ流儀。
        if let dragged = tabs.first(where: { $0.id == id }) {
            // 旗を先に立てる。逆だと normalizePinnedOrder が
            // 落とした位置ごと引っくり返す
            setPinned(dragged, target.isPinned)
            moveTab(draggedID: idString, target: target, after: after)
            return
        }

        // 他の窓から来た。持ち主を引いて、落とされた位置に挿す。
        // 普通の窓とプライベートの間では受け取らない（moveTab 参照）
        guard let (source, tab) = Self.owner(of: id), source !== self,
              source.isPrivate == isPrivate,
              let targetIdx = tabs.firstIndex(where: { $0.id == target.id })
        else { return }
        source.moveTab(tab, to: self, at: after ? targetIdx + 1 : targetIdx)
        // 引き取った後で揃える。こちらは挿した位置が既に
        // 正しい側なので、寄せ直しても場所は動かない
        setPinned(tab, target.isPinned)
    }

    // サイドバーの余白に落とされた時。末尾へ回す
    func acceptDropAtEnd(draggedID idString: String) {
        guard let id = UUID(uuidString: idString) else { return }

        // 自分の窓のタブなら、末尾へ動かす。
        // 余白は必ずピン欄の外なので、留めてあれば先に解く
        if let tab = tabs.first(where: { $0.id == id }) {
            setPinned(tab, false)
            guard let idx = tabs.firstIndex(where: { $0.id == id }),
                  idx != tabs.count - 1 else { return }
            let moved = tabs.remove(at: idx)
            tabs.append(moved)
            grouper.scheduleRegroup(for: tabs)
            return
        }

        // 他の窓から来た。index を渡さなければ末尾に付く
        guard let (source, tab) = Self.owner(of: id), source !== self,
              source.isPrivate == isPrivate else { return }
        source.moveTab(tab, to: self)
        setPinned(tab, false)
    }

    // 開いている窓の管理人一覧（名簿順＝窓が生まれた順）。
    // 閉じた窓と、既に解放されたものは除く
    static var openWindows: [TabManager] {
        registry.compactMap { box in
            guard let manager = box.manager, !manager.isClosed else { return nil }
            return manager
        }
    }

    // 他のアプリから渡された URL の行き先（IncomingURL.swift から見る）。
    //
    // プライベートウィンドウは避ける。外から来たリンクが
    // 跡を残さない窓に落ちると、閉じた瞬間に履歴ごと消える——
    // 利用者はそんな選択をしていないのにである。
    //
    // 名簿の後ろから探すのは、新しく開いた窓ほど手前にある可能性が高いから。
    // 本当の手前 (key window) を引くには NSWindow と管理人を
    // 紐付ける仕組みが要るが、そこまでの精度は今は要らない
    static var externalURLTarget: TabManager? {
        openWindows.last { !$0.isPrivate }
    }

    // この窓が外からの URL を引き取れるか
    var acceptsExternalURL: Bool { !isPrivate }

    // 移動先の一覧に出す見出し。
    // 窓に名前が無いので、選択中のタブの題名で代用する（Safari も同じ）
    var windowLabel: String {
        let title = selectedTab?.pageTitle ?? ""
        let name = title.isEmpty ? String(localized: "New Tab") : title
        // 長い題名でメニューが横に伸び切らないようにする
        return name.count > 40 ? String(name.prefix(40)) + "…" : name
    }

    // 新しい窓へ渡すための預かり所。次に生まれる管理人が引き取る
    private static var pendingAdoption: Tab?

    // 窓を開くのは View の仕事 (openWindow が環境にある) なので、
    // ここでは合図を送るだけにする
    @Published private(set) var newWindowRequests = 0

    func moveSelectedTabToNewWindow() {
        guard let tab = selectedTab else { return }
        moveTabToNewWindow(tab)
    }

    // dropPoint は、引っ張って千切った時に放した場所 (画面の座標)。
    // 渡されたら、新しい窓をそこへ出す (TabTearOff.swift)。
    // 右クリックやメニューから来た時は nil で、置き場所は SwiftUI 任せ
    func moveTabToNewWindow(_ tab: Tab, dropPoint: NSPoint? = nil) {
        // 最後の一枚を出しても、元の窓にロビーが一枚残るだけで意味がない
        guard tabs.count > 1 else { return }
        // 元の窓の大きさ。detach の前に控える (外した後では窓を引けないことがある)。
        // 全画面の窓から千切った時は、その大きさを引き継がない
        let sourceWindow = hostWindow
        let isFullScreen = sourceWindow?.styleMask.contains(.fullScreen) == true
        let size = isFullScreen ? nil : sourceWindow?.frame.size
        guard let detached = detach(tab) else { return }
        Self.pendingAdoption = detached
        // プライベートウィンドウのタブは、プライベートの窓で受ける。
        // そうしないと moveTab の所に書いた食い違い (見た目と置き場のずれ) が起きる
        if isPrivate { Self.pendingPrivate = true }
        if let dropPoint {
            // 全画面の窓から千切ったら、新しい窓も全画面で出す
            TabTearOff.shared.requestPlacement(dropPoint: dropPoint, size: size,
                                               fullScreen: isFullScreen)
        }
        newWindowRequests += 1
    }

    // 新しいプライベートウィンドウを開く（⇧⌘N）。
    // 窓を開くのは View の仕事なので、旗を立てて合図を送るだけだ。
    // 旗は次に生まれる管理人が init で取り上げる
    func openPrivateWindow() {
        Self.pendingPrivate = true
        newWindowRequests += 1
    }

    // 右クリックの「リンクをプライベートウィンドウで開く」。
    // プライベートウィンドウが既にあればそこへ一枚足して前に出し、
    // 無ければ新しく開く (Chrome と同じ)。
    // 名簿の後ろから探すのは externalURLTarget と同じ理屈だ
    func openInPrivateWindow(_ url: URL) {
        if let target = Self.openWindows.last(where: { $0.isPrivate }) {
            target.addTab(url: url.absoluteString)
            target.focusHostWindow()
            return
        }
        Self.pendingPrivateURL = url.absoluteString
        openPrivateWindow()
    }

    // 右クリックの「〜を新規ウィンドウで開く」。
    // WebKit には器をこの場で同期に返さねばならないが、窓を開くのは View の仕事で
    // 後から来る。だからタブだけ先に作り、タブを新しい窓へ移す時と同じ
    // 預かり所 (pendingAdoption) に置く。中身は WebKit が流し込むので、
    // 窓が開く前から読み込みは進む。既存の窓は探さず、必ず新しく開く (Safari・Chrome と同じ)。
    // プライベートウィンドウから選ばれたら、受け取る窓もプライベートにする——
    // そうしないと moveTab と同じ食い違い (見た目と置き場のずれ) が起きる
    func addPopupWindow(configuration: WKWebViewConfiguration,
                        profile: UUID? = nil) -> WKWebView {
        let tab = makeTab(url: nil, popupConfiguration: configuration, profile: profile)
        // makeTab はこの管理人に繋いでしまう。このタブは並べないので、
        // 見張りだけ外しておく (連絡先は受け取った窓の adopt が張り替える)
        titleWatchers[tab.id] = nil
        urlWatchers[tab.id] = nil
        fullscreenWatchers[tab.id] = nil
        Self.pendingAdoption = tab
        if isPrivate { Self.pendingPrivate = true }
        newWindowRequests += 1
        return tab.webView
    }

    func closeTab(_ tab: Tab) {
        // 覗き窓の中のページが window.close() を呼んだ
        if tab === peek {
            closePeek()
            return
        }
        guard let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        // 復元用に、閉じるタブを控える。(ロビーなら URL は空文字)控えは最大20件。
        //
        // 履歴 (interactionState) を抜くのは、下で about:blank を流し込む前でなければ
        // ならない。後だと白紙ページまで含んだ履歴を掴むことになる
        recentlyClosed.append(closedRecord(of: tab))
        if recentlyClosed.count > 20 { recentlyClosed.removeFirst() }
        // スプリットビューの組に居たら解く (相方は一枚表示に戻る)
        dissolveSplit(containing: tab.id)
        dismantle(tab)
        tabs.remove(at: idx)
        // 監視とグループ割り当てを片付け、残りのタブで組み直す
        titleWatchers[tab.id] = nil
        urlWatchers[tab.id] = nil
        fullscreenWatchers[tab.id] = nil
        grouper.forget(tab.id)
        grouper.scheduleRegroup(for: tabs)
        if selectedID == tab.id {
            selectedID = tabs[safe: idx]?.id ?? tabs.last?.id
        }
        if tabs.isEmpty { addTab() }
    }

    // タブの中身を止めて退去させる。名簿からは外さない (呼び元の仕事)。
    // 閉じるタブと、閉じる覗き窓の両方がここを通る
    private func dismantle(_ tab: Tab) {
        // 小窓に出ていたら先に戻す。窓だけが残らないように
        FloatingPlayer.shared.release(tab)
        // 動画・音声の再生を確実に止めてから退去させる。
        // about:blank の読み込みだけでは非同期で、WebView がどこかに
        // 保持されて生き残った場合に音が鳴り続ける。(長時間再生したYouTube で顕著)
        // pauseAllMediaPlayback は WebContent プロセスへ
        // 直接「全メディア停止」を送るので、解放のタイミングに依存しない
        tab.webView.stopLoading()
        tab.webView.pauseAllMediaPlayback(completionHandler: nil)
        // PiP・全画面で外に出ている再生面も畳む
        tab.webView.closeAllMediaPresentations {}
        tab.webView.load(URLRequest(url: URL(string: "about:blank")!))
        // スクリプトメッセージハンドラとユーザースクリプトを外す。
        // configuration はタブごとに独立なので、他のタブには影響しない
        tab.passkeyBridge.cancelPending()
        tab.geolocation.teardown()
        tab.webView.configuration.userContentController.removeAllScriptMessageHandlers()
        tab.webView.configuration.userContentController.removeAllUserScripts()
    }

    // ── 覗き窓 ── (Peek.swift)
    //
    // 中身は makeTab で作った本物のタブで、名簿に載せていないだけ
    @Published private(set) var peek: Tab?

    func openPeek(url: String, profile: UUID?) {
        closePeek()
        peek = makeTab(url: url, profile: profile)
    }

    // 閉じる。⇧⌘T の控えには積まない
    func closePeek() {
        guard let tab = peek else { return }
        peek = nil
        dismantle(tab)
        titleWatchers[tab.id] = nil
        urlWatchers[tab.id] = nil
        fullscreenWatchers[tab.id] = nil
    }

    // タブにする。読み込み直さず、今のタブの直後へ差し込む
    func promotePeek() {
        guard let tab = peek else { return }
        peek = nil
        let index = tabs.firstIndex { $0.id == selectedID }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
        selectedID = tab.id
        grouper.scheduleRegroup(for: tabs)
    }

    // 名簿に居ないタブ (覗き窓) を選ぶと selectedTab が空になるので、
    // 名簿に居るものだけを受け付ける
    func select(_ tab: Tab) {
        guard tabs.contains(where: { $0.id == tab.id }) else { return }
        selectedID = tab.id
    }

    // ── ピン留め ──
    //
    // 並び順は表示層だけの話にしない。tabs 配列そのもので持つ。
    // ⌘１〜⌘９ も ⌃Tab も tabs / displayOrder を歩くので、
    // 配列の頭にピンを寄せておけば全部が勝手に揃う

    func togglePin(_ tab: Tab) {
        setPinned(tab, !tab.isPinned)
    }

    func setPinned(_ tab: Tab, _ pinned: Bool) {
        guard tabs.contains(where: { $0.id == tab.id }), tab.isPinned != pinned else { return }
        tab.isPinned = pinned
        if pinned {
            // 自動グループ化の手から外す。
            // assignManually(nil) は「グループ無しで手動確定」なので、
            // 次の組み直しでも拾われない
            grouper.assignManually(tab.id, to: nil)
        } else {
            // 解いたら自動の輪に戻す
            grouper.forget(tab.id)
            grouper.scheduleRegroup(for: tabs)
        }
        normalizePinnedOrder()
    }

    // ピン留めを配列の先頭側へ寄せる。
    // 安定な仕分けなので、それぞれの中の並びは崩れない。
    //
    // 中身が同じでも代入し直すのは、didSet を通して
    // サイドバー (manager を見ている) に描き直させるため。
    // Tab の @Published はその Tab を見ている行しか起こさない
    func normalizePinnedOrder() {
        tabs = tabs.filter(\.isPinned) + tabs.filter { !$0.isPinned }
    }

    // しばらく使わないタブを畳む。
    //
    // 今は右クリックから手で呼ぶだけだ——自動化はこの後。
    // まずは手で畳んで、起こして、実メモリが返るかを目で確かめる。
    //
    // 見ているタブを畳むのは筋が通らないので、ここで弾く
    func unload(_ tab: Tab) {
        // スプリットビューで並んで見えている相方も畳まない
        guard !isOnScreen(tab), tab.canUnload else { return }
        tab.unload()
        // 器を差し替えたことを BrowserPane に伝える。
        // Tab の @Published はその Tab を見ている View しか起こさないので、
        // 一覧を持っている側へはここから告げる（fullscreenWatchers と同じ理屈）
        objectWillChange.send()
    }

    // ── 見回り ──

    // 一分に一度、放っておかれているタブを探して畳む。
    //
    // Timer ではなく Task にしてあるのは、@MainActor の中を
    // そのまま歩けるからだ。窓ごとに一人回る
    private func startIdleSweeper() {
        idleSweeper = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.sweepInterval))
                guard !Task.isCancelled else { return }
                // 窓が閉じられたら見回りも終わりだ
                guard let self, !self.isClosed else { return }
                self.sweepIdleTabs()
            }
        }
    }

    private func sweepIdleTabs() {
        let minutes = Self.autoUnloadMinutes
        guard minutes > 0 else { return }
        unloadIdleTabs(olderThan: TimeInterval(minutes) * 60)
    }

    // 指定した間触られていないタブをまとめて畳む。
    // 見ている一枚と、canUnload ではねられるタブは見送る
    @discardableResult
    private func unloadIdleTabs(olderThan idle: TimeInterval) -> Int {
        let now = Date()
        var count = 0
        for tab in tabs where !isOnScreen(tab) {
            guard tab.canUnload,
                  now.timeIntervalSince(tab.lastActiveAt) >= idle else { continue }
            tab.unload()
            count += 1
        }
        if count > 0 { objectWillChange.send() }
        return count
    }

    // ── メモリが足りなくなった時 ──
    //
    // 分単位の見回りを待っていては間に合わない場面がある。
    // OS が悲鳴を上げたら、その場で空けられるだけ空ける。
    //
    // 設定で「畳まない」を選んでいる人の手元では、ここも動かない。
    // 非常時だからといって、切ってある仕掛けが勝手に動く方がたちが悪い
    private func startMemoryPressureWatch() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        // ソースはこちらが強く持つので、ハンドラは必ず弱く持つこと。
        // 直に self を掴むと輪になり、窓を閉じても管理人が死なない
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                guard Self.autoUnloadMinutes > 0 else { return }
                let freed = self.unloadIdleTabs(olderThan: Self.pressureGrace)
                if freed > 0 {
                    print("TabManager: memory pressure, unloaded \(freed) tab(s)")
                }
            }
        }
        source.resume()
        memoryPressure = source
    }

    func closeSelected() {
        // 覗き窓が開いていれば、⌘W はそちらを閉じる
        if peek != nil {
            closePeek()
            return
        }
        guard let tab = selectedTab else { return }
        // ピン留めしたタブは ⌘W では閉じない。(Safari と同じ)
        // 「うっかり閉じない」がピン留めの目的だから。
        // 閉じたければ先に留めを外す。
        //
        // closeTab の方には関を設けない——
        // window.close() や窓を閉じる際の片付けは通してやる必要がある。
        // 行の × ボタンはピン留め中はそもそも出ない
        guard !tab.isPinned else { return }
        closeTab(tab)
    }

    // 直近に閉じたタブを開き直す。
    // 履歴の控えがあればそれを使うので、開いた直後から戻るが使える
    func reopenClosed() {
        guard let closed = recentlyClosed.popLast() else { return }
        restoreClosed(closed)
    }

    // 案内板の 4F 用。新しい順に並べた控え
    var recentlyClosedTabs: [ClosedTab] { recentlyClosed.reversed() }

    // 案内板の 4F から一枚選んで開き直す。newestIndex は新しい順の番号
    func reopenClosed(newestIndex: Int) {
        let index = recentlyClosed.count - 1 - newestIndex
        guard recentlyClosed.indices.contains(index) else { return }
        restoreClosed(recentlyClosed.remove(at: index))
    }

    private func restoreClosed(_ closed: ClosedTab) {
        guard !closed.url.isEmpty || closed.interactionState != nil else {
            addTab()
            return
        }
        // 閉じた後でプロファイルが消されていたら既定へ倒す (restoreSession と同じ理屈)
        let profile = closed.profile.flatMap { ProfileStore.shared.contains($0) ? $0 : nil }
        let tab = makeTab(url: closed.url.isEmpty ? nil : closed.url,
                          title: closed.title,
                          interactionState: closed.interactionState,
                          profile: profile)
        tabs.append(tab)
        selectedID = tab.id
    }

    // 閉じる一枚ぶんの控え。閉じたタブと閉じた窓の両方がここを通る。
    // 履歴 (interactionState) は about:blank を流し込む前に抜くこと——
    // 後だと白紙ページまで含んだ履歴を掴む
    private func closedRecord(of tab: Tab) -> ClosedTab {
        ClosedTab(url: tab.isHome ? "" : (tab.webView.url?.absoluteString ?? tab.urlText),
                  title: tab.pageTitle,
                  interactionState: tab.isHome ? nil : tab.restorableState,
                  profile: tab.profileID,
                  pinned: tab.isPinned)
    }

    // ── 窓ごと閉じる (⇧⌘W) と、開き直す (⇧⌘T) ──

    // 次に生まれる管理人に渡す、開き直す窓の控え。
    // pendingAdoption と同じ預かり所の手だ
    private static var pendingReopen: ClosedWindow?

    // ⇧⌘W。新規タブの盤しか無い窓は黙って閉じる——
    // 失う物が無いのに問いを挟んでも、手間が増えるだけだ
    func closeWindow() {
        guard !isConfirmingClose, let window = hostWindow else { return }
        guard tabs.contains(where: { !$0.isHome }) else {
            window.performClose(nil)
            return
        }
        isConfirmingClose = true
        let canReopen = !isPrivate
        Task { @MainActor [weak self] in
            let closes = await CloseWindowConfirmation.ask(in: window, canReopen: canReopen)
            self?.isConfirmingClose = false
            // performClose を通すのは、赤い丸を押した時と同じ道を歩かせるため。
            // onDisappear → markClosed で控えが積まれ、タブも片付く
            if closes { window.performClose(nil) }
        }
    }

    // 閉じる窓の控えを積む (markClosed から呼ぶ)。
    // 新規タブの盤しか無い窓は積まない。開き直しても空の盤が出るだけだ
    private func recordClosedWindow() {
        guard tabs.contains(where: { !$0.isHome }) else { return }
        let index = tabs.firstIndex { $0.id == selectedID } ?? 0
        let records = tabs.map { closedRecord(of: $0) }
        // スプリットビューの組も控える (セッション保存と同じく、並びの番号で)
        let pairs = splits.compactMap { split -> ClosedSplit? in
            guard let first = tabs.firstIndex(where: { $0.id == split.first }),
                  let second = tabs.firstIndex(where: { $0.id == split.second }) else { return nil }
            return ClosedSplit(first: first, second: second,
                               stacked: split.axis == .stacked,
                               ratio: Double(split.ratio))
        }
        ClosedWindowStore.shared.record(ClosedWindow(owner: windowID,
                                                     tabs: records,
                                                     selectedIndex: index,
                                                     splits: pairs))
    }

    // 控えておいた窓を、この窓の中身として組み直す (restoreSession から呼ぶ)。
    // 全部を眠らせたまま並べ、選ばれていた一枚だけが init の最後で起きる。
    // セッション復元と同じ段取りだ
    private func reopen(_ closed: ClosedWindow) {
        for entry in closed.tabs {
            // 閉じた後でプロファイルが消されていたら既定へ倒す (restoreSession と同じ理屈)
            let profile = entry.profile.flatMap { ProfileStore.shared.contains($0) ? $0 : nil }
            let tab = makeTab(url: entry.url.isEmpty ? nil : entry.url,
                              title: entry.title,
                              deferLoad: true,
                              interactionState: entry.interactionState,
                              profile: profile)
            tab.isPinned = entry.pinned
            tabs.append(tab)
        }
        guard !tabs.isEmpty else {
            addTab()
            return
        }
        // 組を戻す。選択より先なのは、選んだ瞬間に相方も起こすため (restoreSession と同じ)
        for pair in closed.splits {
            guard pair.first != pair.second,
                  let first = tabs[safe: pair.first],
                  let second = tabs[safe: pair.second],
                  !splits.contains(where: { $0.contains(first.id) || $0.contains(second.id) })
            else { continue }
            splits.append(TabSplit(first: first.id, second: second.id,
                                   axis: pair.stacked ? .stacked : .sideBySide,
                                   ratio: min(max(CGFloat(pair.ratio), 0.2), 0.8)))
        }
        selectedID = tabs[safe: closed.selectedIndex]?.id ?? tabs.first?.id
        normalizePinnedOrder()
    }

    // ⇧⌘T の振り分け。閉じたタブと閉じた窓のうち、後に閉じた方を開き直す。
    // 窓を開くのは View の仕事なので、真を返したら呼び元が一枚開くこと。
    //
    // 窓が一枚も無くても呼ばれる (manager が nil)。その時は窓の控えだけを見る
    static func reopenLastClosed(in manager: TabManager?) -> Bool {
        // プライベートウィンドウからは自分のタブだけを戻す。
        // 跡を残さない窓から、普通の窓の控えを掘り起こすのは筋が違う
        if let manager, manager.isPrivate {
            manager.reopenClosed()
            return false
        }
        let lastTab = manager?.recentlyClosed.last
        if let window = ClosedWindowStore.shared.latest,
           lastTab.map({ window.closedAt > $0.closedAt }) ?? true {
            pendingReopen = ClosedWindowStore.shared.popLast()
            return true
        }
        manager?.reopenClosed()
        return false
    }

    // ── プロファイルの削除 ──

    // この窓にあるそのプロファイルのタブを全部閉じる。
    // 閉じたタブの控えからも抑える——置き場ごと消すのに、開き直す道を残すのは筋が通らない
    func closeTabs(inProfile id: UUID) {
        for tab in tabs where tab.profileID == id {
            closeTab(tab)
        }
        recentlyClosed.removeAll { $0.profile == id }
    }

    // 全ての窓で同じことをする（ProfileStore.remove から呼ぶ）
    static func closeTabsEverywhere(inProfile id: UUID) {
        for manager in openWindows {
            manager.closeTabs(inProfile: id)
        }
        // 閉じた窓の控えからも抜く (窓が残っていなくても控えは残っている)
        ClosedWindowStore.shared.forgetProfile(id)
    }

    // 番号でタブを選ぶ (0始まり)
    func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        selectedID = tabs[index].id
    }

    // ドラッグでの並べ替え：draggedID のタブを target の前または後ろに挿す。
    // グループ表示中は、落とした先のタブと同じグループへ入れる (手動扱い)
    func moveTab(draggedID: String, target: Tab, after: Bool) {
        guard draggedID != target.id.uuidString,
              let from = tabs.firstIndex(where: { $0.id.uuidString == draggedID })
        else { return }
        let moved = tabs.remove(at: from)
        if let base = tabs.firstIndex(where: { $0.id == target.id }) {
            tabs.insert(moved, at: after ? base + 1 : base)
        } else {
            tabs.append(moved)
        }
        // グループが一つも無い (従来表示) なら並び順だけ変える。
        // ピン留めしたタブはグループの外に居るので巻き込まない
        if !grouper.assignments.isEmpty, !moved.isPinned {
            grouper.assignManually(moved.id, to: grouper.assignments[target.id])
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - 段々ビルのイラスト

struct SkyscraperMark: View {
    var color: Color = Deco.gold
    // 胴を背景色で塗り潰し、背後の飾り (サンバースト等) が透けないようにする
    var fill: Color = Deco.ink
    // 窓の灯る割合 (0〜1)。0 なら窓を描かない——昼のロビーの姿 (LobbyTime.swift)
    var litWindows: Double = 0
    // 尖塔の先の灯り。夜だけ点ける
    var beacon: Bool = false
    // 最上階 (Penthouse.swift) を押した時の行き先。nil なら押せない、ただの絵
    var onPenthouse: (() -> Void)? = nil

    // 最上階にマウスが乗っているか。乗っている間は最上階が金に灯る
    @State private var hoveringTop = false
    // エレベーターの籠。押すと一階から最上階まで昇り、着いたら部屋を開ける
    @State private var carVisible = false
    @State private var carProgress: Double = 0

    // 籠が通る高さ (ビルの下端から測る)。一階の中ほどから最上階の中ほどまで。
    // 段の高さ (下の tier の 22・52・18) から割り出してある
    private let carStart: CGFloat = 11
    private let carEnd: CGFloat = 22 + 52 + 9
    private let carSize = CGSize(width: 4, height: 6)

    var body: some View {
        VStack(spacing: 0) {
            Triangle().fill(fill)
                .overlay(Triangle().stroke(color, lineWidth: 1))
                .frame(width: 3, height: 16)
                .overlay(alignment: .top) {
                    if beacon { BeaconLight().offset(y: -3) }
                }
            tier(18, 18, cols: 2, rows: 2, seed: 0,
                 glow: hoveringTop || carProgress >= 1)
            // 胴は縦長の一本柱。高さは以前の二段 (24 + 28) の合計にして、
            // ビル全体の背丈とサンバーストとの位置関係を変えない
            tier(34, 52, cols: 4, rows: 8, seed: 10)
            tier(74, 22, cols: 9, rows: 2, seed: 50)
        }
        // 昇っていく籠。普段は透明にして置いておく (出し入れすると動きが付かない)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(color)
                .frame(width: carSize.width, height: carSize.height)
                .offset(y: -(carStart + (carEnd - carStart) * carProgress - carSize.height / 2))
                .opacity(carVisible ? 1 : 0)
                .allowsHitTesting(false)
        }
        // 最上階の入口。下の段より手前に重ねないと、はみ出した分が胴に隠れて押せない。
        // 当たりの中ほどを最上階の中ほど (上端から 16 + 9) に合わせる
        .overlay(alignment: .top) {
            if onPenthouse != nil {
                penthouseDoor.offset(y: 16 + 9 - 17)
            }
        }
        // 最上階の名札。乗っている間だけ尖塔の上に出す
        .overlay(alignment: .top) {
            Text("PENTHOUSE")
                .font(.system(size: 9, design: .serif))
                .tracking(3)
                .foregroundColor(color)
                .fixedSize()
                .offset(y: -18)
                .opacity(hoveringTop ? 1 : 0)
                .allowsHitTesting(false)
        }
    }

    // 最上階の入口。18pt 四方の段そのままだと狙いにくいので、
    // 尖塔の根元まで含めた一回り大きな見えない当たりを被せる
    private var penthouseDoor: some View {
        Color.clear
            .frame(width: 36, height: 34)
            .contentShape(Rectangle())
            .onHover { h in
                withAnimation(.easeOut(duration: 0.2)) { hoveringTop = h }
            }
            // 押したら指を外す。ロビーごと消える前に SwiftUI に外させておかないと、
            // サイドバーで指が蘇る (PenthouseCapture.swift の PenthouseCursor)
            .pointerStyle(carVisible ? nil : PointerStyle.link)
            .onTapGesture { ascend() }
            .accessibilityElement()
            .accessibilityLabel(Text("Penthouse"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { ascend() }
    }

    private func ascend() {
        guard let onPenthouse, !carVisible else { return }
        carVisible = true
        withAnimation(.easeIn(duration: 0.5)) { carProgress = 1 }
        Task { @MainActor in
            // 籠が着いて最上階が灯るのを、ほんの少し見せてから開ける
            try? await Task.sleep(for: .milliseconds(650))
            onPenthouse()
            carVisible = false
            carProgress = 0
            // 押した所 (指のカーソル) ごとロビーが消えるので、カーソルを矢印へ戻す
            PenthouseCursor.reset()
        }
    }

    private func tier(_ w: CGFloat, _ h: CGFloat,
                      cols: Int, rows: Int, seed: Int,
                      glow: Bool = false) -> some View {
        Rectangle().fill(fill)
            .overlay(Rectangle().fill(color.opacity(glow ? 0.35 : 0)))
            .overlay {
                if litWindows > 0 {
                    WindowGrid(cols: cols, rows: rows, seed: seed, lit: litWindows)
                        .padding(3)
                }
            }
            .overlay(Rectangle().stroke(color, lineWidth: 1))
            .frame(width: w, height: h)
    }
}

// MARK: - 新規タブページ (ロビー)

struct NewTabPage: View {
    @ObservedObject var tab: Tab
    @EnvironmentObject var store: BookmarkStore

    // 額縁 (LobbyFrame) の内側の線は端から 20pt の所に居る。
    // 転がる器をその内側へ引っ込めて、中身が線の上を横切らないようにする
    private static let frameInset: CGFloat = 21

    var body: some View {
        // 近道が増えて窓に収まらなくなったら、盤ごと縦に転がす。
        //
        // minHeight に窓の高さを渡してあるので、収まっている間は
        // Spacer が今まで通りに伸びて、ビルは中央、扇は下端に居る。
        // 溢れた時だけ Spacer が畳まれて、中身の丈で転がる
        GeometryReader { geo in
            ScrollView {
                lobby
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.never)
        }
        .padding(.vertical, Self.frameInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Deco.ink)
        .overlay { LobbyFrame() }
        // ロビーを開くたびに他の Mac の様子を聞く。
        // 三十秒以内に聞いたばかりなら手元の分で済ませる
        .onAppear { TabSync.shared.refreshIfStale() }
    }

    private var lobby: some View {
        VStack(spacing: 22) {
            Spacer()

            // ロゴ背後のサンバースト。ビルの足元から放射する淡い光。
            // 円弧は置かず線だけにして、密度を上げすぎない。
            //
            // 光の色・窓の灯り・夜空は時間帯で変わる (LobbyTime.swift)。
            // 時間帯の切り替わりを拾うため、一分ごとに描き直す
            TimelineView(.everyMinute) { timeline in
                let phase = LobbyPhase.at(timeline.date)
                ZStack(alignment: .bottom) {
                    if phase == .night {
                        NightSky()
                            .frame(width: 330, height: 150)
                            .transition(.opacity)
                    }
                    Sunburst(rays: 9, arcRatios: [])
                        .stroke(
                            // 要（下）から先端（上）に向かって闇に溶ける
                            LinearGradient(colors: phase.rayColors,
                                           startPoint: .bottom, endPoint: .top),
                            lineWidth: 0.8
                        )
                        .frame(width: 330, height: 150)
                    // てっぺんを押すと最上階 (Penthouse.swift) へ上がる
                    SkyscraperMark(litWindows: phase.litWindows, beacon: phase == .night,
                                   onPenthouse: { tab.enterPenthouse() })
                }
                .animation(.easeInOut(duration: 1.2), value: phase)
            }

            VStack(spacing: 6) {
                Text("SKYSCRAPER")
                    .font(.system(size: 16, design: .serif))
                    .tracking(4)
                    .foregroundColor(Deco.cream)
                Text("ASCENDING SINCE MMXXVI")
                    .font(.system(size: 10, design: .serif))
                    .tracking(3)
                    .foregroundColor(Deco.faintGold)
            }

            // ブックマークの近道。管理の盤でピンを点けた分だけ並ぶ
            LobbyShortcuts(tab: tab, bookmarks: store.lobbyShortcuts)
                .padding(.top, 10)
                .padding(.horizontal, 48)

            // 他の Mac で開いているタブ (TabSync.swift)。
            // 他の Mac が無ければ何も出ず、これまでのロビーと同じ姿のまま
            RemoteTabsSection(tab: tab)
                .padding(.top, 14)

            Spacer()

            // 器を額縁の内へ引っ込めた分だけ、下の余白を詰める
            // (扇の位置は今までと変わらない)
            LobbyBottomFan()
                .padding(.bottom, 32 - Self.frameInset)
        }
    }
}

// ロビーに並べるブックマークの近道。
// 横は六つまで。越えた分は段を足して下へ積む
private struct LobbyShortcuts: View {
    @ObservedObject var tab: Tab
    let bookmarks: [Bookmark]

    // 一段に並べる数
    private static let perRow = 6

    private var rows: [[Bookmark]] {
        stride(from: 0, to: bookmarks.count, by: Self.perRow).map { start in
            Array(bookmarks[start..<min(start + Self.perRow, bookmarks.count)])
        }
    }

    var body: some View {
        // 題の長い近道が六つ並ぶと、窓の幅を越える。
        // 題の幅の頭打ちを何通りか用意して、窓に収まる一番ゆったりした物を選ばせる。
        // (どれも収まらない狭さなら、一番詰めた物で我慢する)
        ViewThatFits(in: .horizontal) {
            grid(titleLimit: 170)
            grid(titleLimit: 130)
            grid(titleLimit: 100)
            grid(titleLimit: 74)
            grid(titleLimit: 52)
        }
    }

    private func grid(titleLimit: CGFloat) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 12) {
                    ForEach(row) { bm in
                        shortcut(bm, titleLimit: titleLimit)
                    }
                }
            }
        }
    }

    private func shortcut(_ bm: Bookmark, titleLimit: CGFloat) -> some View {
        Button {
            tab.open(bookmark: bm.url)
        } label: {
            Text(bm.title)
                .font(.system(size: 12, design: .serif))
                .tracking(1)
                .foregroundColor(Deco.gold)
                .lineLimit(1)
                .truncationMode(.tail)
                // 短い題はその幅のまま、長い題だけ頭打ちで切る。
                // maxWidth だけだと短い題まで頭打ちの幅へ広がるので、
                // fixedSize で「欲しい幅」を訊かせてから頭を押さえる
                .frame(maxWidth: titleLimit)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .overlay(Hexagon(inset: 7).stroke(Deco.faintGold, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 切られた題も、乗せれば全部読める
        .help(bm.title)
    }
}

// MARK: - 垂直タブバー

// サイドバーのセクション一つぶん。name が nil なら「グループ無し」のまとまり
private struct TabSection: Identifiable {
    let id: String
    let name: String?
    let tabs: [Tab]
    // ピン留めのまとまりか。
    // 見出しは出さず、下にジグザグ罫を引いて区切る
    var isPinned: Bool = false
}

// グループ見出し。細い罫の間にダイヤとグループ名を挟むアール・デコ調
private struct TabGroupHeader: View {
    let name: String
    var body: some View {
        HStack(spacing: 7) {
            Rectangle().fill(Deco.faintGold).frame(height: 0.7)
            Image(systemName: "diamond.fill")
                .font(.system(size: 4))
                .foregroundColor(Deco.dimGold)
            Text(name)
                .font(.system(size: 10, design: .serif))
                .tracking(2)
                .foregroundColor(Deco.dimGold)
                .lineLimit(1)
                .fixedSize()
            Image(systemName: "diamond.fill")
                .font(.system(size: 4))
                .foregroundColor(Deco.dimGold)
            Rectangle().fill(Deco.faintGold).frame(height: 0.7)
        }
        .padding(.top, 8)
        .padding(.horizontal, 6)
    }
}

struct VerticalTabStrip: View {
    @ObservedObject var manager: TabManager
    @ObservedObject var grouper: TabGrouper

    // タブの挿入位置を示す金の横バー (ブックマークと同じ人感センサー方式)
    @StateObject private var dropModel = DropIndicatorModel()

    // タブの並びの中身の高さ (ScrollView の頭打ちに使う)
    @State private var listHeight: CGFloat = 0

    // 並び順の組み立ては TabManager に集約した。
    // 表示 (ここ) と送り (⌃Tab) が同じ配列を見るので、構造的にずれない
    private var sections: [TabSection] { manager.sections }

    // コンテキストメニュー用：現在あるグループ名の一覧（初出順）
    private var groupNames: [String] {
        sections.compactMap { $0.name }
    }

    // 見出し付きのグループが一つでもあるか。
    // 無ければ「グループ無し」を区切る細罫も要らない。
    //
    // 以前は sections.count > 1 で見ていたが、ピンの欄が
    // 増えた今はそれだと 「ピン + 普通のタブ」だけの盤でも
    // 真だと答えてしまい、ジグザグの真下に細罫が二重に引かれる
    private var hasGroups: Bool {
        sections.contains { $0.name != nil }
    }

    // セクション一つぶん。
    //
    // body から切り出してあるのは型検査を軽くするためだ。
    // ViewBuilder は分岐が一つ増えるごとに型を入れ子に積むので、
    // 見出し・細罫・行・ジグザグを一つの式に積むと膨らむ
    @ViewBuilder
    private func sectionView(_ section: TabSection) -> some View {
        if let name = section.name {
            TabGroupHeader(name: name)
        } else if !section.isPinned, hasGroups {
            // グループ無しのまとまりとの区切り（見出しは無し）
            Rectangle().fill(Deco.faintGold)
                .frame(height: 0.7)
                .padding(.top, 8)
                .padding(.horizontal, 6)
        }

        ForEach(section.tabs) { tab in
            DraggableTabRow(
                manager: manager,
                grouper: grouper,
                indicatorModel: dropModel,
                tab: tab,
                groupNames: groupNames
            )
        }

        // ピンの欄に見出しは付けない——行の頭のダイヤが
        // 既に「留めてある」と言っている。
        // 代わりに下にジグザグを引いて境目をはっきり見せる。
        // この線の上か下かが、そのまま落とし先の目安になる
        if section.isPinned {
            Zigzag(teeth: 12)
                .stroke(Deco.faintGold, lineWidth: 1)
                .frame(height: 4)
                .padding(.horizontal, 6)
                .padding(.top, 4)
        }
    }

    // タブの並びの下に付く段：ジグザグの仕切り + New Tab + 再グループ。
    // body から切り出してあるのは型検査を軽くするため
    private var newTabFooter: some View {
        VStack(alignment: .leading, spacing: 0) {
            // タブの並びと New Tab の段を分けるジグザグ罫
            Zigzag(teeth: 14)
                .stroke(Deco.faintGold, lineWidth: 1)
                .frame(height: 5)
                .padding(.horizontal, 14)
                .padding(.top, 8)

            HStack(spacing: 0) {
                Button(action: { manager.addTab() }) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 12))
                        Text("New Tab")
                            .font(.system(size: 12, design: .serif))
                            .tracking(2)
                    }
                    .foregroundColor(Deco.dimGold)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                // タブグループの再生成ボタン。
                // Apple Intelligence が使えない環境では出さない。
                // ⌥＋クリックで手動割り当てもご破算にして組み直す
                if grouper.isWorking {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Deco.gold)
                        .padding(.trailing, 16)
                } else if grouper.isAvailable {
                    Button {
                        let reset = NSEvent.modifierFlags.contains(.option)
                        grouper.regroupNow(tabs: manager.tabs, clearingManual: reset)
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                            .foregroundColor(Deco.gold)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Regroup Tabs (⌥-click: reset manual grouping)")
                    .padding(.trailing, 12)
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // プライベートウィンドウでは菱形を塗り潰して区別する
                Image(systemName: manager.isPrivate ? "diamond.inset.filled" : "diamond")
                    .font(.system(size: 13))
                    .foregroundColor(Deco.gold)
                Text("SKYSCRAPER")
                    .font(.system(size: 14, design: .serif))
                    .tracking(3)
                    .foregroundColor(Deco.cream)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            // ロゴ下の扇の飾り罫（二段の鱗紋。下に向かって闇に沈む）
            // 横の重なりは浅く（肩が触れる程度）、絞った腿が隠れないようにする
            FanFrieze(fans: 5, rays: 6, overlap: 0.5, tiers: 2)
                .stroke(
                    LinearGradient(
                        colors: [Deco.gold, Deco.gold.opacity(0.35)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
                .frame(height: 34)
                .padding(.horizontal, 14)
                .padding(.bottom, manager.isPrivate ? 8 : 12)

            // プライベートウィンドウの札。
            // 普通の窓と見間違えたまま使われるのが一番まずいので、帯の一番目に入る場所に置く
            if manager.isPrivate {
                Text("PRIVATE")
                    .font(.system(size: 9, design: .serif))
                    .tracking(4)
                    .foregroundColor(Deco.cream)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .overlay(Hexagon(inset: 6).stroke(Deco.gold, lineWidth: 1))
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
            }

            // タブの並びと New Tab の段をひとまとめにして上へ寄せる。
            // 段はタブの末尾にくっ付いて下り、帯が溢れたら底で止まる。
            // (ScrollView の高さを中身の高さで頭打ちにしているので、
            //  溢れるまでは中身ぶんだけ、溢れたら段の残りを全部取る)
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(sections) { section in
                            sectionView(section)
                        }
                    }
                    .padding(.horizontal, 10)
                    // 中身の高さを測る。
                    // ScrollView は放っておくと空いた所を全部取ってしまうので、
                    // この値で頭打ちにして段をタブの真下に付ける
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        listHeight = height
                    }
                }
                .frame(maxHeight: listHeight)
                // 溢れていない時は弾ませない
                .scrollBounceBehavior(.basedOnSize)

                newTabFooter
            }
            .frame(maxHeight: .infinity, alignment: .top)
            // 余白へのドロップをここで受ける (段の下の空きも含めて末尾行き)。
            // 行の上なら行側が先に取るので、二重にはならない
            .contentShape(Rectangle())
            .onDrop(of: [.text], delegate: TabStripDropDelegate(
                manager: manager, indicatorModel: dropModel
            ))
        }
        .frame(width: 200)
        .background(Deco.panel)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Deco.gold).frame(width: 2)
        }
    }
}

// タブ一行にドラッグ＆ドロップを着せる包み。
// 上半分に落とせば前、下半分なら後ろに挿さる (ブックマークの左右判定の縦版)
private struct DraggableTabRow: View {
    @ObservedObject var manager: TabManager
    @ObservedObject var grouper: TabGrouper
    @ObservedObject var indicatorModel: DropIndicatorModel
    let tab: Tab
    let groupNames: [String]

    // プロファイルの一覧。右クリックの「New Tab in Profile」に並べる
    @ObservedObject private var profiles = ProfileStore.shared

    @State private var rowHeight: CGFloat = 1
    // 行の幅 (引っ張っている間の札の大きさに使う)
    @State private var rowWidth: CGFloat = 1

    // 自分以外の窓。名簿順（窓が生まれた順）で並ぶ。
    // 普通の窓とプライベートの間ではタブを動かせないので、
    // 選べない先を並べても仕方がない
    private var moveTargets: [TabMoveTarget] {
        TabManager.openWindows
            .filter { $0 !== manager && $0.isPrivate == manager.isPrivate }
            .map { other in
                TabMoveTarget(id: ObjectIdentifier(other), label: other.windowLabel) {
                    manager.moveTab(tab, to: other)
                }
            }
    }

    private var showBefore: Bool { indicatorModel.indicator == DropIndicator(id: tab.id, side: .before) }
    private var showAfter:  Bool { indicatorModel.indicator == DropIndicator(id: tab.id, side: .after) }

    var body: some View {
        DecoTabRow(
            tab: tab,
            grouper: grouper,
            groupNames: groupNames,
            moveTargets: moveTargets,
            isSelected: tab.id == manager.selectedID,
            onSelect: { manager.select(tab) },
            onClose:  { manager.closeTab(tab) },
            onMoveToNewWindow: { manager.moveTabToNewWindow(tab) },
            onUnload: { manager.unload(tab) },
            onTogglePin: { manager.togglePin(tab) },
            // プライベートウィンドウにプロファイルは無いので、選択肢も出さない
            profiles: manager.isPrivate ? [] : profiles.profiles,
            onOpenInProfile: { id in manager.addTab(profile: id) },
            inSplit: manager.split(containing: tab.id) != nil,
            isSplitPartner: manager.visiblePartner?.id == tab.id,
            // 今見ているタブ自身は、並べる相手が居ない
            onSplit: tab.id == manager.selectedID
                ? nil : { edge in manager.makeSplitWithSelected(tab, on: edge) },
            onExitSplit: manager.split(containing: tab.id) != nil
                ? { manager.dissolveSplit(containing: tab.id) } : nil
        )
        // 高さを測っておく（上下判定に使う）。
        //
        // GeometryReader を背景に敷いて @State へ書き戻すと、
        // レイアウト計算の真っ最中に状態が変わり、SwiftUI の
        // 依存グラフが輪になる。 (AttributeGraph: cycle detected の山)
        // onGeometryChange は測定結果を安全な時点で渡すための口だ
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            rowHeight = size.height
            rowWidth = size.width
        }
        // ドラッグの開始は AppKit の側でやる (TabTearOff.swift)。
        //
        // SwiftUI の .onDrag / .draggable には「どこにも落とされなかった」を
        // 知る手段が無く、窓の外へ引っ張り出して千切る操作が作れない。
        // macOS 26 の onDragSessionUpdated(_:) も、.draggable と
        // .dragConfiguration(DragConfiguration(allowMove: true)) の併用まで
        // 試したが、クロージャが一度も呼ばれなかった。 (2026-07 実測)
        //
        // ここでやるのは「今マウスがこの行のどこに乗っているか」を教えることだけ。
        // 落とす側 (下の .onDrop) は今まで通り SwiftUI のまま
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let point):
                TabTearOff.shared.hover(tab, in: manager, at: point,
                                        size: CGSize(width: rowWidth, height: rowHeight))
            case .ended:
                TabTearOff.shared.hoverEnded(tab)
            }
        }
        .onDrop(of: [.text], delegate: TabDropDelegate(
            tab: tab, manager: manager, height: rowHeight, indicatorModel: indicatorModel
        ))
        .overlay(alignment: .top) {
            if showBefore {
                Rectangle().fill(Deco.gold).frame(height: 2)
                    .offset(y: -1).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if showAfter {
                Rectangle().fill(Deco.gold).frame(height: 2)
                    .offset(y: 1).allowsHitTesting(false)
            }
        }
    }
}

// 各タブ行のドロップ (上半分＝前、下半分＝後ろ)
private struct TabDropDelegate: DropDelegate {
    let tab: Tab
    let manager: TabManager
    let height: CGFloat
    let indicatorModel: DropIndicatorModel

    private func side(_ info: DropInfo) -> DropSide {
        info.location.y < height / 2 ? .before : .after
    }

    func dropEntered(info: DropInfo) {
        indicatorModel.show(DropIndicator(id: tab.id, side: side(info)))
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        indicatorModel.show(DropIndicator(id: tab.id, side: side(info)))
        return DropProposal(operation: .move)
    }
    func performDrop(info: DropInfo) -> Bool {
        let after = side(info) == .after
        indicatorModel.clear()
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { obj, _ in
            guard let idString = obj as? String else { return }
            Task { @MainActor in
                manager.acceptDrop(draggedID: idString, target: tab, after: after)
            }
        }
        return true
    }
}

// サイドバーの余白へのドロップ。
// 行の上に落とした時は行側の drop が先に取るので、
// ここへ来るのは「どの行の上でもない」時だけだ
private struct TabStripDropDelegate: DropDelegate {
    let manager: TabManager
    let indicatorModel: DropIndicatorModel

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        indicatorModel.clear()
    }

    func performDrop(info: DropInfo) -> Bool {
        indicatorModel.clear()
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { obj, _ in
            guard let idString = obj as? String else { return }
            Task { @MainActor in
                manager.acceptDropAtEnd(draggedID: idString)
            }
        }
        return true
    }
}

// 右クリックの「ウィンドウへ移動」に並べる一件。
// DecoTabRow は管理人も窓も知らずに済むよう、見出しと動作だけを受け取る
// (onSelect / onClose と同じ流儀)
struct TabMoveTarget: Identifiable {
    let id: ObjectIdentifier
    let label: String
    let move: () -> Void
}

struct DecoTabRow: View {
    @ObservedObject var tab: Tab
    @ObservedObject var grouper: TabGrouper
    let groupNames: [String]
    let moveTargets: [TabMoveTarget]
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onMoveToNewWindow: () -> Void
    // 診断用：このタブを手で畳む
    let onUnload: () -> Void
    // ピン留めの切り替え
    let onTogglePin: () -> Void
    // プロファイルの一覧と、そのどれかで新しいタブを開く合図。
    // 今のタブを移すのではない——置き場は器に焼き付いていて、後から変えられない。
    // 空ならメニュー自体を出さない
    var profiles: [BrowserProfile] = []
    var onOpenInProfile: (UUID) -> Void = { _ in }
    // スプリットビュー (SplitView.swift)。
    // inSplit: どこかの組に居る (印を出す)。
    // isSplitPartner: 選択中のタブと並んで見えている (枠を金にする)。
    // onSplit: 今見ているタブの隣に並べる。nil なら選べない (自分が選択中など)。
    // onExitSplit: 組を解く。組に居なければ nil
    var inSplit = false
    var isSplitPartner = false
    var onSplit: ((SplitEdge) -> Void)? = nil
    var onExitSplit: (() -> Void)? = nil

    @State private var hovering = false
    @State private var showingNewGroup = false
    @State private var newGroupName = ""
    private let shape = Hexagon(inset: 9)

    var body: some View {
        HStack(spacing: 6) {
            // ファビコン。
            // 枠の色がピン留めを兼ねる——金なら留めてある。
            //
            // 以前はここに金の菱形を置いて、押すと留めが外れる作りだった。
            // 絵札と並べると頭が混むので菱形はやめた。
            // 留めの入切は右クリックか Tabs メニューからやる
            FaviconBadge(image: tab.favicon, isPinned: tab.isPinned,
                         profileName: profiles.first { $0.id == tab.profileID }?.name)

            // 音を鳴らしている／ミュート中のインジケータ
            if tab.isMuted || tab.isPlayingAudio {
                Button {
                    tab.toggleMute()
                } label: {
                    Image(systemName: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 9))
                        .foregroundColor(tab.isMuted ? Deco.faintGold : Deco.gold)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tab.isMuted ? "Unmute Tab" : "Mute Tab")
            }

            (tab.pageTitle.isEmpty ? Text("New Tab") : Text(verbatim: tab.pageTitle))
                .font(.system(size: 12, design: .serif))
                // 畳んでいる間は一段沈める。
                // 選べないわけではない (押せば起きる) ので、消したりはしない
                .foregroundColor(tab.isUnloaded
                                 ? Deco.faintGold
                                 : (isSelected ? Deco.cream : Deco.dimGold))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 2)

            // スプリットビューの組に居る印
            if inSplit {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 9))
                    .foregroundColor(isSelected || isSplitPartner ? Deco.gold : Deco.dimGold)
            }

            // ピン留め中は × を出さない。
            // ⌘W を封じておいて、行には一発で閉じる札が残っている
            // というのは筋が通らない。閉じたければ先に留めを外す
            if !tab.isPinned, hovering || isSelected {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9))
                        .foregroundColor(Deco.dimGold)
                        // 見た目は小さな×のまま、押せる範囲だけを 20×20 に広げる
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(shape.fill(isSelected ? Deco.ink : (hovering ? Deco.panel2 : Color.clear)))
        .overlay(shape.stroke(isSelected || isSplitPartner ? Deco.gold : Deco.faintGold,
                              lineWidth: isSelected ? 1 : 0.5))
        .contentShape(shape)
        .onTapGesture { onSelect() }
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.12), value: hovering)
        .contextMenu {
            Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") { onTogglePin() }
            Divider()
            Button(tab.isMuted ? "Unmute Tab" : "Mute Tab") { tab.toggleMute() }
            Button("Unload Tab") { onUnload() }
                .disabled(!tab.canUnload)
            Menu("Move to Group") {
                ForEach(groupNames, id: \.self) { name in
                    Button {
                        grouper.assignManually(tab.id, to: name)
                    } label: {
                        if grouper.assignments[tab.id] == name {
                            Label { Text(verbatim: name) } icon: { Image(systemName: "checkmark") }
                        } else {
                            Text(verbatim: name)
                        }
                    }
                }
                if !groupNames.isEmpty { Divider() }
                Button("New Group…") { showingNewGroup = true }
                Button("No Group") { grouper.assignManually(tab.id, to: nil) }
            }
            // ピン留めしたタブはグループ化の外に居る。
            // 選べてしまうと、入れたつもりなのに上の欄から動かない
            .disabled(tab.isPinned)
            if !profiles.isEmpty {
                Menu("New Tab in Profile") {
                    ForEach(profiles) { profile in
                        Button {
                            onOpenInProfile(profile.id)
                        } label: {
                            // 今このタブが居るプロファイルに印を付ける
                            if tab.profileID == profile.id {
                                Label { Text(verbatim: profile.name) } icon: { Image(systemName: "checkmark") }
                            } else {
                                Text(verbatim: profile.name)
                            }
                        }
                    }
                }
            }
            Menu("Split View") {
                Button("Left") { onSplit?(.left) }
                Button("Right") { onSplit?(.right) }
                Button("Top") { onSplit?(.top) }
                Button("Bottom") { onSplit?(.bottom) }
            }
            .disabled(onSplit == nil)
            if let onExitSplit {
                Button("Exit Split View") { onExitSplit() }
            }
            Menu("Move to Window") {
                Button("New Window") { onMoveToNewWindow() }
                if !moveTargets.isEmpty { Divider() }
                ForEach(moveTargets) { target in
                    Button { target.move() } label: { Text(verbatim: target.label) }
                }
            }
        }
        .alert("New Group", isPresented: $showingNewGroup) {
            TextField("Group name", text: $newGroupName)
            Button("Create") {
                grouper.assignManually(tab.id, to: newGroupName)
                newGroupName = ""
            }
            Button("Cancel", role: .cancel) { newGroupName = "" }
        }
    }
}

// MARK: - ナビゲーションボタン

struct NavButton: View {
    let system: String
    let disabled: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 13))
                .foregroundColor(disabled ? Deco.faintGold : Deco.gold)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

// 押しっぱなしで履歴のメニューを出すボタン (戻る／進む)。
//
// SwiftUI だけでは組めない。Button に長押しのジェスチャを重ねると、
// 指を離した拍子に本来の動作 (戻る) も一緒に走るし、
// Menu は押した瞬間に開いてしまって「短く押せば戻る」が成立しない。
// 押してから離すまでの一部始終を自分で握るために AppKit まで降りる——
// アドレスバー (AddressField) と同じ判断だ。
//
// 見た目は NavButton に合わせてある。 (13pt の記号・金・24×24)
// 並べて置いても差は出ない
final class HoldNavButtonView: NSView {
    // 短く押した時の動作（戻る／進む）
    var onClick: @MainActor () -> Void = {}
    // メニューを開く直前に呼ぶ。その場の履歴を並べてもらう
    var titles: @MainActor () -> [String] = { [] }
    // 何番目を選んだか
    var onSelect: @MainActor (Int) -> Void = { _ in }

    var isDisabled = false {
        didSet { imageView.contentTintColor = tint }
    }

    // 「押しっぱなし」と見なすまでの間 (秒)
    private let holdDelay: TimeInterval = 0.35

    private let imageView = NSImageView()
    private var holdTimer: Timer?
    // この押下はメニューが食った (離しても戻らない)
    private var consumed = false

    init(symbol: String) {
        super.init(frame: .zero)
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        imageView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        imageView.imageScaling = .scaleNone
        imageView.contentTintColor = tint
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // メニューを下へ垂らすので、原点を左上に揃えておく
    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) }

    // 窓が手前に無い時の一発目も拾う (道具帯のボタンはそうあるべきだと考える)
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var tint: NSColor {
        NSColor(isDisabled ? Deco.faintGold : Deco.gold)
    }

    override func mouseDown(with event: NSEvent) {
        guard !isDisabled else { return }
        consumed = false
        holdTimer?.invalidate()
        // モードに .common を使う。既定の .default だけだと、
        // 追跡中 (eventTracking) に入った途端に時計が止まる
        let timer = Timer(timeInterval: holdDelay,
                          target: self,
                          selector: #selector(holdFired),
                          userInfo: nil,
                          repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    override func mouseUp(with event: NSEvent) {
        holdTimer?.invalidate()
        holdTimer = nil
        guard !isDisabled, !consumed else { return }
        // 押した後で外へ逃げて離した場合は何もしない (AppKit の作法)
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick()
    }

    // 右クリックでも同じメニューを出す (Safari と同じ)
    override func rightMouseDown(with event: NSEvent) {
        guard !isDisabled else { return }
        showMenu()
    }

    @objc private func holdFired() {
        holdTimer = nil
        consumed = true
        showMenu()
    }

    private func showMenu() {
        let entries = titles()
        guard !entries.isEmpty else { return }

        let menu = NSMenu()
        // 盤全体の体裁に揃えてセリフ体にする
        let size: CGFloat = 12
        let serif = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
        menu.font = serif.flatMap { NSFont(descriptor: $0, size: size) }
            ?? NSFont.systemFont(ofSize: size)
        for (index, title) in entries.enumerated() {
            let item = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        // 押したまま開くので、そのまま下へ滑らせて離せば選べる。
        // すぐ離しても AppKit がメニューを留めてくれる
        _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }

    @objc private func pick(_ sender: NSMenuItem) {
        onSelect(sender.tag)
    }
}

struct HoldNavButton: NSViewRepresentable {
    let system: String
    let disabled: Bool
    let action: @MainActor () -> Void
    let titles: @MainActor () -> [String]
    let onSelect: @MainActor (Int) -> Void

    func makeNSView(context: Context) -> HoldNavButtonView {
        let view = HoldNavButtonView(symbol: system)
        apply(to: view)
        return view
    }

    // クロージャは body の評価のたびに作り直される。
    // 古いものを握ったままだと、切り替えた後のタブの履歴を見に行けない
    func updateNSView(_ view: HoldNavButtonView, context: Context) {
        apply(to: view)
    }

    private func apply(to view: HoldNavButtonView) {
        view.onClick = action
        view.titles = titles
        view.onSelect = onSelect
        view.isDisabled = disabled
    }
}

// MARK: - ブックマークバー

struct BookmarkBar: View {
    @ObservedObject var tab: Tab
    @ObservedObject var manager: TabManager
    @EnvironmentObject var store: BookmarkStore
    @State private var showingManager = false
    // 挿入位置の金の縦バー。信号が途切えたら自動で消える (人感センサー方式)
    @StateObject private var indicatorModel = DropIndicatorModel()

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "diamond")
                .font(.system(size: 8))
                .foregroundColor(Deco.faintGold)
                .padding(.trailing, 6)

            strip

            if entries.count > Self.overflowThreshold {
                allBookmarksMenu
            }

            Button {
                showingManager = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11))
                    .foregroundColor(Deco.dimGold)
            }
            .buttonStyle(.plain)
            .help("Edit bookmarks")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Deco.panel)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Deco.faintGold).frame(height: 1)
        }
        .sheet(isPresented: $showingManager) {
            BookmarkManager()
                .environmentObject(store)
        }
    }

    // この件数を越えたら、全件を引けるメニューも出す。
    // 数えるのは帯に立つ数 (フォルダは中身が何件でも一つ)
    private static let overflowThreshold = 8

    // 描く直前に階層へ組み直す。
    // 保存されているのは今まで通り平坦な一列だ
    private var entries: [BookmarkEntry] {
        BookmarkTree.build(store.bookmarks)
    }

    // 帯の中身。横に溢れさせない。
    //
    // 素の HStack は、中身が求める幅をそのまま親へ差し出す。
    // ブックマークが八十件もあれば「この帯には数千ポイント要る」と
    // 申告し、それが BrowserPane → ウィンドウまで押し上げられる。
    // 結果、縦タブの帯は幅ゼロまで潰され、帯自体も画面の外へ出る。
    // (件数を増やした途端に盤全体が崩れるのはこれが原因)
    // ScrollView は差し出された幅を素直に受けるので、何件あっても崩れない。
    //
    // fixedSize で縦だけを固めるのは、横スクロールの器が
    // 縦にも伸びて Web の中身を食うのを止めるため
    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(entries) { entry in
                    switch entry {
                    case .item(let bm):
                        // 並べ替えのドラッグは平の一件だけが受ける。
                        // フォルダごと抱えて動かすのは、道筋の付け替えが
                        // 絡むので管理シート側の仕事にしてある
                        BookmarkBarItem(bm: bm, tab: tab, manager: manager,
                                        indicatorModel: indicatorModel)
                    case .folder(let folder):
                        BookmarkFolderMenu(folder: folder, open: open)
                    }
                }
            }
            .padding(.trailing, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // 帯に収まりきらない数になったら、全件をメニューからも引けるようにする。
    // 横に引っ張って探すより、一覧から選ぶ方が早い
    private var allBookmarksMenu: some View {
        Menu {
            BookmarkMenuItems(entries: entries, open: open)
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 10))
                .foregroundColor(Deco.dimGold)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("All bookmarks")
    }

    // 帯の一件と同じ規則。⌘ を押しながらなら裏の新規タブで開く。
    // ブックマークレットだけは ⌘ を無視する——新しいタブには
    // 働きかける相手が居らず、開いた先で空振りするだけだからだ
    private func open(_ bm: Bookmark) {
        if NSEvent.modifierFlags.contains(.command), !Bookmarklet.isBookmarklet(bm.url) {
            manager.addTabInBackground(url: bm.url)
        } else {
            tab.open(bookmark: bm.url)
        }
    }
}

enum DropSide { case before, after }

// どの項目のどっち側にバーを立てるか
struct DropIndicator: Equatable {
    let id: UUID
    let side: DropSide
}

// 挿入バーの自動消灯モデル。
// 「立てろ」の信号 (dropUpdated) が来続ける間は点いたまま、
// 信号が途絶えたら0.25秒で勝手に消える。「消せ」の信号には一切頼らない。
@MainActor
final class DropIndicatorModel: ObservableObject {
    @Published var indicator: DropIndicator? = nil
    private var generation = 0

    // バーを立てる/立て直す。呼ばれるたびに寿命が延長される
    func show(_ new: DropIndicator) {
        if indicator != new { indicator = new }
        generation += 1
        let current = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self else { return }
            // 寝てる間に新しい信号が来ていたら、この消灯は無効
            if self.generation == current {
                self.indicator = nil
            }
        }
    }

    // 即時消灯（ドロップ成立時など、確実に消せる場面用）
    func clear() {
        generation += 1
        indicator = nil
    }
}

// ブックマークバーの一項目 (左右判定付きドラッグ＆ドロップ)
struct BookmarkBarItem: View {
    let bm: Bookmark
    @ObservedObject var tab: Tab
    @ObservedObject var manager: TabManager
    @EnvironmentObject var store: BookmarkStore
    @ObservedObject var indicatorModel: DropIndicatorModel

    @State private var itemWidth: CGFloat = 1

    private var showBefore: Bool { indicatorModel.indicator == DropIndicator(id: bm.id, side: .before) }
    private var showAfter:  Bool { indicatorModel.indicator == DropIndicator(id: bm.id, side: .after) }

    var body: some View {
        Button {
            // ⌘を押しながらなら、裏の新規タブで開く。
            // ブックマークレットは今見ているページに用があるので ⌘ を無視する
            if NSEvent.modifierFlags.contains(.command), !Bookmarklet.isBookmarklet(bm.url) {
                manager.addTabInBackground(url: bm.url)
            } else {
                tab.open(bookmark: bm.url)
            }
        } label: {
            Text(bm.title)
                .font(.system(size: 11, design: .serif))
                .foregroundColor(Deco.dimGold)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Delete", role: .destructive) { store.remove(bm) }
        }
        // 幅を測っておく (左右判定に使う)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { itemWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in itemWidth = w }
            }
        )
        .onDrag { NSItemProvider(object: bm.id.uuidString as NSString) }
        .onDrop(of: [.text], delegate: BookmarkDropDelegate(
            bm: bm, store: store, width: itemWidth, indicatorModel: indicatorModel
        ))
        .overlay(alignment: .leading) {
            if showBefore {
                Rectangle().fill(Deco.gold).frame(width: 2, height: 18)
                    .offset(x: -1).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .trailing) {
            if showAfter {
                Rectangle().fill(Deco.gold).frame(width: 2, height: 18)
                    .offset(x: 1).allowsHitTesting(false)
            }
        }
    }
}

// 各項目のドロップ (左半分＝前、右半分＝後ろ)
struct BookmarkDropDelegate: DropDelegate {
    let bm: Bookmark
    let store: BookmarkStore
    let width: CGFloat
    let indicatorModel: DropIndicatorModel

    private func side(_ info: DropInfo) -> DropSide {
        info.location.x < width / 2 ? .before : .after
    }

    func dropEntered(info: DropInfo) {
        indicatorModel.show(DropIndicator(id: bm.id, side: side(info)))
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        // カーソルが乗っている間、連続で呼ばれ続ける＝バーの寿命が延び続ける
        indicatorModel.show(DropIndicator(id: bm.id, side: side(info)))
        return DropProposal(operation: .move)
    }
    func performDrop(info: DropInfo) -> Bool {
        let after = side(info) == .after
        indicatorModel.clear()
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { obj, _ in
            guard let idString = obj as? String else { return }
            Task { @MainActor in
                store.move(draggedID: idString, target: bm.id, after: after)
            }
        }
        return true
    }
}

// MARK: - ブックマーク管理シート

struct BookmarkManager: View {
    @EnvironmentObject var store: BookmarkStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDeleteAll = false

    // --- 掴み手 (三本線) での並べ替え ---
    //
    // 掴んでいる間、配列には手を触れない。掴んだ行は指に付いて動き、
    // 間の行は一行ぶんずれて「ここへ入る」隙間を見せる。どれも見た目
    // (offset) だけの話で、配列を組み替えるのは放した時の一度きり。
    // 動かすたびに差し替えると、そのたびに保存と iCloud への送りが走る

    // 掴んでいる行。nil なら何も掴んでいない
    @State private var dragID: UUID? = nil
    // 掴んだ時の位置と、今放せば入る位置
    @State private var dragFrom = 0
    @State private var dragTo = 0
    // 掴んでから指が縦に動いた量
    @State private var dragTranslation: CGFloat = 0
    // 掴んだ時の、一覧の転がり具合
    @State private var dragStartScroll: CGFloat = 0
    // 指の今の高さ (盤の座標)。端に寄ったら一覧を転がすのに使う
    @State private var pointerY: CGFloat = 0

    // 一行の高さ。実物を測って入れる
    @State private var rowHeight: CGFloat = 28
    // 一覧の転がり具合と、その行き止まり
    @State private var scrollY: CGFloat = 0
    @State private var scrollMax: CGFloat = 0
    // 一覧の窓の枠 (盤の座標)
    @State private var listFrame: CGRect = .zero
    @State private var scrollPosition = ScrollPosition(edge: .top)
    // 端に寄せている間、一覧を転がし続ける係
    @State private var autoScroll: Task<Void, Never>? = nil

    private static let rowSpacing: CGFloat = 8
    // 行から次の行までの歩幅
    private var pitch: CGFloat { rowHeight + Self.rowSpacing }

    var body: some View {
        VStack(spacing: 0) {
            // ヘッダー
            HStack {
                Text("Bookmarks")
                    .font(.system(size: 15, design: .serif))
                    .tracking(2)
                    .foregroundColor(Deco.cream)
                Text(verbatim: "\(store.bookmarks.count)")
                    .font(.system(size: 11, design: .serif))
                    .foregroundColor(Deco.dimGold)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12))
                        .foregroundColor(Deco.dimGold)
                }
                .buttonStyle(.plain)
            }
            .padding(16)

            Zigzag(teeth: 20)
                .stroke(Deco.gold, lineWidth: 1)
                .frame(height: 5)
                .padding(.horizontal, 16)

            // 一覧
            ScrollView {
                // ロビーに並んでいる分。一行ごとに数え直さないよう、ここで一度だけ引く
                let pinnedIDs = store.lobbyPinnedIDs
                VStack(spacing: Self.rowSpacing) {
                    ForEach($store.bookmarks) { $bm in
                        let idx = store.bookmarks.firstIndex(where: { $0.id == bm.id }) ?? 0
                        row($bm, index: idx, pinned: pinnedIDs.contains(bm.id))
                    }
                }
                .padding(16)
            }
            .scrollPosition($scrollPosition)
            // 転がり具合を控える。掴んだまま一覧が転がると、指は止まっていても
            // 行は中身の上を進んだことになるので、入る位置も数え直す
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y
            } action: { _, offset in
                scrollY = offset
                updateDropIndex()
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentSize.height - geometry.containerSize.height)
            } action: { _, limit in
                scrollMax = limit
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                listFrame = frame
            }
            .onDisappear { autoScroll?.cancel() }

            // フッター
            HStack {
                Button { store.addBlank() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 11))
                        Text("Add").font(.system(size: 12, design: .serif)).tracking(1)
                    }
                    .foregroundColor(Deco.gold)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .overlay(Hexagon(inset: 7).stroke(Deco.faintGold, lineWidth: 1))
                }
                .buttonStyle(.plain)

                // 他所のブラウザからの引き取り。File メニューにも同じ口が
                // 居るが、棚を整えに来た人がまず開くのはこの盤だ。
                // Safari も Chrome も管理画面から取り込める
                Button { BookmarkImport.chooseFile(into: store) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down").font(.system(size: 11))
                        Text("Import…").font(.system(size: 12, design: .serif)).tracking(1)
                    }
                    .foregroundColor(Deco.gold)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .overlay(Hexagon(inset: 7).stroke(Deco.faintGold, lineWidth: 1))
                }
                .buttonStyle(.plain)

                // 他所へ渡す口。取り込みと対にして並べる。
                // 棚が空の時は押しても断られるだけなので、ここで隠す
                if !store.bookmarks.isEmpty {
                    Button { BookmarkExport.chooseFile(from: store) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 11))
                            Text("Export…").font(.system(size: 12, design: .serif)).tracking(1)
                        }
                        .foregroundColor(Deco.gold)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .overlay(Hexagon(inset: 7).stroke(Deco.faintGold, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if !store.bookmarks.isEmpty {
                    Button { confirmingDeleteAll = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "trash").font(.system(size: 11))
                            Text("Delete All").font(.system(size: 12, design: .serif)).tracking(1)
                        }
                        .foregroundColor(Deco.dimGold)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .overlay(Hexagon(inset: 7).stroke(Deco.faintGold, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 660, minHeight: 420)
        .background(Deco.ink)
        .confirmationDialog("Delete every bookmark?",
                            isPresented: $confirmingDeleteAll,
                            titleVisibility: .visible) {
            Button("Delete All", role: .destructive) { store.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The bookmark bar will be emptied. This cannot be undone.")
        }
    }

    // MARK: 一覧の一行

    // body から切り出してあるのは型検査を軽くするため。
    // 掴み手・ピン・三つの欄・ゴミ箱を一つの式に積むと膨らむ
    private func row(_ bm: Binding<Bookmark>, index: Int, pinned: Bool) -> some View {
        let id = bm.wrappedValue.id
        let isDragged = dragID == id
        return HStack(spacing: 8) {
            // 掴み手。ここを掴んで上下に運ぶと並べ替えになる
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12))
                .foregroundColor(isDragged ? Deco.gold : Deco.dimGold)
                .frame(width: 18, height: 24)
                .contentShape(Rectangle())
                .pointerStyle(isDragged ? PointerStyle.grabActive : PointerStyle.grabIdle)
                .gesture(reorderGesture(id: id, index: index))
                .help("Drag to reorder")

            // ロビー (新規タブの盤) に近道として並べるか
            Button { store.toggleLobbyPin(id) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundColor(pinned ? Deco.gold : Deco.dimGold)
                    .frame(width: 16, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(pinned ? String(localized: "Remove from Lobby")
                         : String(localized: "Show in Lobby"))

            TextField("Name", text: bm.title)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.cream)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Deco.field)
                .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 0.5))
                .frame(width: 130)

            // フォルダの道筋。スラッシュ区切りで階層になる。
            // ("仕事/参考") 空にすれば帯の直下へ戻る。
            // 同じ名前を打てばそのフォルダに入る——
            // フォルダは実体を持たず、道筋の一致で束ねているから。
            TextField("Folder", text: Binding(
                get: { (bm.wrappedValue.folder ?? []).joined(separator: "/") },
                set: { bm.wrappedValue.folder = Self.folderPath(from: $0) }
            ))
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.dimGold)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Deco.field)
                .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 0.5))
                .frame(width: 120)

            TextField("URL", text: bm.url)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.gold)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Deco.field)
                .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 0.5))

            Button { store.remove(bm.wrappedValue) } label: {
                Image(systemName: "trash").font(.system(size: 11))
                    .foregroundColor(Deco.dimGold)
            }
            .buttonStyle(.plain)
        }
        // 歩幅を出すために、行の実寸を測っておく (どの行も同じ高さ)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            if height > 0 { rowHeight = height }
        }
        // 掴んでいる行は地を塗って金の枠で囲み、下を通る行が透けないようにする
        .background {
            if isDragged {
                Rectangle().fill(Deco.ink).padding(-4)
            }
        }
        .overlay {
            if isDragged {
                Rectangle().stroke(Deco.gold, lineWidth: 0.8).padding(-4)
                    .allowsHitTesting(false)
            }
        }
        .offset(y: rowOffset(id: id, index: index))
        .zIndex(isDragged ? 1 : 0)
        // 掴んでいる行は指にぴったり付ける。
        // 周りの行をずらすアニメーションに巻き込まれると、指から遅れる
        .transaction { transaction in
            if isDragged { transaction.animation = nil }
        }
    }

    // MARK: 掴み手での並べ替え

    // 掴んでいる行が、元の位置からどれだけずれて見えるか。
    // 指の動きに、掴んでから一覧が転がった分を足す。並びの外へは出さない
    private var dragOffset: CGFloat {
        let raw = dragTranslation + (scrollY - dragStartScroll)
        let lower = -CGFloat(dragFrom) * pitch
        let upper = CGFloat(max(store.bookmarks.count - 1 - dragFrom, 0)) * pitch
        return min(max(raw, lower), upper)
    }

    // 各行の見た目のずれ。
    // 掴んだ行は指に付き、元の位置と入る位置の間に居る行は一行ぶん道を空ける
    private func rowOffset(id: UUID, index: Int) -> CGFloat {
        guard let dragID else { return 0 }
        if id == dragID { return dragOffset }
        if dragFrom < dragTo, index > dragFrom, index <= dragTo { return -pitch }
        if dragTo < dragFrom, index >= dragTo, index < dragFrom { return pitch }
        return 0
    }

    // 掴み手のドラッグ。
    //
    // 座標を盤全体 (.global) で取っているのは、行そのものが offset で
    // 動くからだ。行の中の座標で測ると、動いた行に釣られて値が揺れる
    private func reorderGesture(id: UUID, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                if dragID != id {
                    dragFrom = index
                    dragTo = index
                    dragTranslation = 0
                    dragStartScroll = scrollY
                    pointerY = value.location.y
                    dragID = id
                    startAutoScroll()
                }
                dragTranslation = value.translation.height
                pointerY = value.location.y
                updateDropIndex()
            }
            .onEnded { _ in
                finishDrag()
            }
    }

    // 今放せば何番目に入るかを数え直す。
    // 変わった時だけ、道を空ける行を滑らせる
    private func updateDropIndex() {
        guard dragID != nil, pitch > 0 else { return }
        let steps = Int((dragOffset / pitch).rounded())
        let last = max(store.bookmarks.count - 1, 0)
        let target = min(max(dragFrom + steps, 0), last)
        if target != dragTo {
            withAnimation(.easeOut(duration: 0.15)) {
                dragTo = target
            }
        }
    }

    // 放した。ここで初めて配列を組み替える。
    //
    // アニメーションを切ってあるのは、ずらしていた見た目を戻すのと
    // 配列の組み替えが同時に起きるからだ。両方が一瞬で入れ替われば
    // 画面の上では何も動かないが、片方だけ滑ると行が跳ねて見える
    private func finishDrag() {
        autoScroll?.cancel()
        autoScroll = nil
        guard let id = dragID else { return }
        let target = dragTo
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dragID = nil
            dragTranslation = 0
            store.move(id: id, to: target)
        }
    }

    // 掴んだまま一覧の上端・下端へ寄せたら、そちらへ転がす。
    // 窓に収まらない数のブックマークでも、端から端まで運べるように。
    // 端に深く入るほど速く転がる
    private func startAutoScroll() {
        autoScroll?.cancel()
        autoScroll = Task {
            let edge: CGFloat = 36
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, dragID != nil else { break }
                var delta: CGFloat = 0
                if pointerY < listFrame.minY + edge {
                    delta = -min(16, (listFrame.minY + edge - pointerY) / 3 + 2)
                } else if pointerY > listFrame.maxY - edge {
                    delta = min(16, (pointerY - (listFrame.maxY - edge)) / 3 + 2)
                }
                guard delta != 0 else { continue }
                let next = min(max(scrollY + delta, 0), scrollMax)
                guard abs(next - scrollY) > 0.5 else { continue }
                scrollPosition.scrollTo(y: next)
            }
        }
    }

    // "仕事 / 参考" を ["仕事", "参考"] にする。
    // 前後の空白と空の段は落とすので、"/仕事//" も受ける
    private static func folderPath(from text: String) -> [String]? {
        let parts = text
            .split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts
    }
}

// MARK: - アドレスバー本体 (AppKit 直書き)

// SwiftUI の TextField は macOS 26 で AppKit の NSTextField として階層に
// 現れず、first responder の動きも観測不能になったため、「クリックで全選択」を
// SwiftUI 側から確実に実装する手段が無い。
// (TapGesture・イベントモニタ・hitTest ・リトライすべて検証済みで不成立)
// アドレスバーだけ NSTextField に置き換えて、クリックの一部始終を自前で握る。

// フォーカスを得るクリックで全選択する NSTextField。
// mouseDown がここに届く＝フィールドエディタがまだ無い＝未編集、なので
// フォーカスを立てて全選択し、クリック自体は飲み込む
// (super に流すとカーソル配置が選択を壊す)
// 編集中のクリックはフィールドエディタが直接受けるためここには来ない。
// レースもリトライも無い、決定論的な実装。
final class ClickSelectTextField: NSTextField {
    // 編集の開始/終了を親 (SwiftUI 側) へ知らせる
    var onEditingChanged: ((Bool) -> Void)?

    // ユーザーが実際にこの欄へ関わったか。
    // AppKit は起動時に initialFirstResponder としてこの欄を「静かに」
    // フォーカスさせることがあり、その状態を「編集中」と誤認すると
    // 最初のクリックで全選択されなくなる。engaged で両者を区別する
    private var engaged = false

    // 利用者が自分の意思でこの欄に関わっているか。
    // 受け身でフォーカスが回ってきただけの状態は「編集中」ではないので、
    // 外 (タブ) からの URL 反映を止めてはいけない
    var isEngaged: Bool { engaged }

    override func mouseDown(with event: NSEvent) {
        // 未編集、または「静かなフォーカス」中の最初のクリック：
        // フォーカスを立てて全選択し、クリック自体は飲み込む
        // (super に流すとカーソル配置が選択を壊す)
        if currentEditor() == nil || !engaged {
            focusAndSelectAll()
            return
        }
        super.mouseDown(with: event)
    }

    // フォーカスを立てて全選択し、engaged にする（⌘L とクリックの共通処理）
    func focusAndSelectAll() {
        engaged = true
        window?.makeFirstResponder(self)
        // makeFirstResponder 直後にエディタが未設置なら selectText で強制設置
        if currentEditor() == nil { selectText(nil) }
        currentEditor()?.selectAll(nil)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            if engaged {
                // ユーザー操作 (クリック・⌘L) は engaged が先に立っている
                onEditingChanged?(true)
            } else {
                // 受け身でフォーカスが回ってきた場合。(タブ切り替えで直前の first responder だった WebView が隠れた等)
                // NSTextField 既定の全選択は解いてカーソルだけにする。
                // ここで編集開始を名乗ると、新しいタブのアドレスバーに
                // 前のタブの URL が残りっぱなしになるので黙っている
                currentEditor()?.selectedRange = NSRange(location: stringValue.count, length: 0)
            }
        }
        return ok
    }

    // 受け身のフォーカスのまま打ち始めた場合も、そこからは本人の編集。
    // 以後は外からの上書きを拒む
    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        if !engaged {
            engaged = true
            onEditingChanged?(true)
        }
    }

    // タブ切り替え時の仕切り直し：編集を破棄し、engaged も下ろす。
    // abortEditing は textDidEndEditing を通らないので、編集終了の通知は手動で流す
    func resetForTabSwitch() {
        // 編集中でなければ abortEditing には触らない。
        // あの中で AppKit が入力メソッド (別プロセス・Default QoS) とやり取りするので、
        // メインスレッドが格下の返事を待つ形になり、
        // Xcode の Thread Performance Checker が優先度の逆転を警告する。
        // 待ちが起きているのは Apple 側の中なのでこちらからは直せないが、
        // 用の無い時に踏み込むのはやめられる。
        // タブ切り替えの大半はアドレスバーを触っていない
        let wasEditing = currentEditor() != nil
        if wasEditing { abortEditing() }
        engaged = false
        if wasEditing { onEditingChanged?(false) }
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        engaged = false
        onEditingChanged?(false)
    }
}

struct AddressField: NSViewRepresentable {
    @Binding var text: String
    // タブの印。変わったら「別のタブに移った」ので編集を仕切り直す
    let tabToken: UUID
    // タブ本人が持つ URL。切り替え直後はこちらを正とする
    // (上の text は親の @State なので、切り替わった一回目はまだ前のタブの URL が入っている)
    let tabURL: String
    // ⌘L の合図。値が変わったらフォーカスして全選択する
    let focusTrigger: Int
    // 「編集を切り上げろ」の合図。候補を選んで移動した後に使う。
    // 焦点を握ったままだと、打ちかけの語が欄に残って
    // 行き先と表示が食い違う
    let endEditingTrigger: Int
    let onSubmit: () -> Void
    let onEditingChanged: (Bool) -> Void
    // ↑↓ で候補を選ぶ。候補が出ていない時は false を返してもらい、
    // AppKit 既定の動き (単行の欄では何も起きない) に任せる
    let onMove: (Int) -> Bool
    // Esc。候補が出ていればそれを閉じるだけに留め、
    // 二度目で既定の「打ちかけを捨てて URL に戻す」へ落とす
    let onCancel: () -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> ClickSelectTextField {
        let field = ClickSelectTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.delegate = context.coordinator

        // 見た目は SwiftUI 版と同じ：セリフ体 12pt・金文字
        let size: CGFloat = 12
        let serif = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
        let font = serif.flatMap { NSFont(descriptor: $0, size: size) }
            ?? NSFont.systemFont(ofSize: size)
        field.font = font
        field.applyDecoColors(text: Deco.gold,
                              placeholder: String(localized: "Search or enter address"),
                              font: font)
        field.onEditingChanged = { editing in
            DispatchQueue.main.async { context.coordinator.parent.onEditingChanged(editing) }
        }
        return field
    }

    func updateNSView(_ field: ClickSelectTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        // 配色を切り替えた時の塗り直し (Theme.swift)
        field.applyDecoColors(text: Deco.gold,
                              placeholder: String(localized: "Search or enter address"),
                              font: field.font)
        // タブが切り替わった：編集を破棄して、新しいタブの URL を強制反映する。
        //
        // ここで text (親の @State) を映してはいけない。
        // 切り替わった一回目の body 評価の時点では、親の @State は
        // まだ前のタブの URL を持っている。(更新は onChange 経由で後から届く)
        // それを書き込むと、直後に受け身のフォーカスが回ってきた場合に
        // 「編集中は上書きしない」の規則に守られて、前のタブの URL が
        // 新しいタブに居座る。タブ本人が持つ tabURL を正とする
        if coordinator.lastTabToken != tabToken {
            let isFirstUpdate = coordinator.lastTabToken == nil
            // 去るタブの「どこまで ⌘L を消化したか」を控え、
            // 次のタブの控えを取り出す。
            // 合図の数えはタブごとなので、切り替えでは必ず値が飛ぶ。
            // そのまま比べると、切り替えそのものを ⌘L と誤解して
            // 焦点を奪い、前のタブの URL を抱えたまま編集中にしてしまう。
            // 逆に、新規タブが生まれながらに求めた焦点 (⌘T など) は
            // この控えとの差として残るので、下の ⌘L 処理で叶う
            if let previous = coordinator.lastTabToken {
                coordinator.seenFocusTriggers[previous] = coordinator.lastFocusTrigger
            }
            coordinator.lastTabToken = tabToken
            coordinator.lastFocusTrigger = isFirstUpdate
                ? focusTrigger                                   // 初回表示では奪わない
                : (coordinator.seenFocusTriggers[tabToken] ?? 0)
            if !isFirstUpdate {
                field.resetForTabSwitch()
            }
            field.stringValue = tabURL
            // 親の控えも揃えておく (描画中の更新になるので次の回に回す)
            if text != tabURL {
                let newText = tabURL
                DispatchQueue.main.async { coordinator.parent.text = newText }
            }
        } else if !field.isEngaged, field.stringValue != text {
            // 本人が編集している間だけ外の値を弾く。
            // 受け身のフォーカス (currentEditor は居るが engaged ではない) で
            // 弾くと、ページ遷移やタブ切り替えの結果が映らなくなる
            field.stringValue = text
        }
        // ⌘L：フォーカスして全選択 (engaged も立つので直後のクリックはカーソル配置)
        if coordinator.lastFocusTrigger != focusTrigger {
            coordinator.lastFocusTrigger = focusTrigger
            coordinator.seenFocusTriggers[tabToken] = focusTrigger
            DispatchQueue.main.async {
                field.focusAndSelectAll()
            }
        }
        // 候補を選び終えた：編集を畳む。
        // タブ切り替えと同じ仕切り直しで足りる。(打ちかけを捨て、engaged を下ろし、編集終了を親へ知らせる)
        // ⌘L の合図と違ってタブごとに数える必要はない——
        // 候補一覧も欄も、窓に一つしか無いため
        if coordinator.lastEndEditingTrigger != endEditingTrigger {
            coordinator.lastEndEditingTrigger = endEditingTrigger
            DispatchQueue.main.async {
                field.resetForTabSwitch()
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AddressField
        var lastFocusTrigger: Int
        var lastEndEditingTrigger: Int
        var lastTabToken: UUID?
        // タブごとの「消化済みの ⌘L の数え」。
        // 欄は窓に一つしか無いので、ここでタブ別に覚えておかないと
        // 切り替えと ⌘L を見分けられない (中身は Int 一つなので、閉じたタブの分が残っても実害は無い)
        var seenFocusTriggers: [UUID: Int] = [:]

        init(_ parent: AddressField) {
            self.parent = parent
            // 初回表示で勝手にフォーカスを奪わないよう、現在値で初期化
            self.lastFocusTrigger = parent.focusTrigger
            // 同じ理由で、初回に編集を畳みに行かないよう現在値から始める
            self.lastEndEditingTrigger = parent.endEditingTrigger
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        // Return で確定、↑↓ で候補選び、Esc で候補を閉じる。
        // それ以外のキー操作は既定に任せる。
        //
        // かな漢字変換の最中は、この窓口自体が呼ばれない。
        // (変換候補の選択と確定はフィールドエディタが先に食う)
        // 変換中の ↑↓ で候補一覧が動く心配は要らない
        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
                return true
            case #selector(NSResponder.moveDown(_:)):
                return parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)):
                return parent.onMove(-1)
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.onCancel()
            default:
                return false
            }
        }
    }
}

// MARK: - アドレスバーの候補一覧

// アドレスバーの真下に垂らす候補の一覧。
//
// 行の当たり判定に Button を使わないのは、押した拍子に
// first responder が欄から奪われるため。そうなると欄が編集終了を名乗り、
// 候補が消えてから押した先の処理が走る。(＝何も起きない)
// onTapGesture は焦点を動かさないので、順番の心配が要らない
struct SuggestionList: View {
    let suggestions: [AddressSuggestion]
    let selected: Int
    let onHover: (Int) -> Void
    let onChoose: (AddressSuggestion) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                if index > 0 {
                    Rectangle()
                        .fill(Deco.faintGold.opacity(0.4))
                        .frame(height: 1)
                }
                row(index, suggestion)
            }
        }
        .background(Deco.panel2)
        .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        .padding(.horizontal, 16)
    }

    private func row(_ index: Int, _ suggestion: AddressSuggestion) -> some View {
        let isSelected = index == selected
        return HStack(spacing: 10) {
            Image(systemName: suggestion.symbol)
                .font(.system(size: 11))
                .foregroundColor(isSelected ? Deco.cream : Deco.dimGold)
                .frame(width: 16)

            Text(verbatim: suggestion.title)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(isSelected ? Deco.cream : Deco.gold)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(verbatim: suggestion.detail)
                .font(.system(size: 10, design: .serif))
                .tracking(1)
                .foregroundColor(Deco.dimGold)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(isSelected ? Deco.gold.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { onChoose(suggestion) }
        .onHover { inside in
            if inside { onHover(index) }
        }
    }
}

// MARK: - ページ内検索バー

// 検索語の入力欄。アドレスバーと同じ ClickSelectTextField を土台にする
//（macOS 26 の SwiftUI TextField は AppKit 階層に現れず、焦点も観測できない）。
// Return で次、⇧Return で前、Esc で閉じる
struct FindField: NSViewRepresentable {
    @Binding var text: String
    // 値が変わったら焦点を移して全選択する (⌘F の合図)
    let focusTrigger: Int
    let onSubmit: (Bool) -> Void   // 真なら後方検索 (⇧Return)
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> ClickSelectTextField {
        let field = ClickSelectTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.delegate = context.coordinator

        let size: CGFloat = 12
        let serif = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
        let font = serif.flatMap { NSFont(descriptor: $0, size: size) }
            ?? NSFont.systemFont(ofSize: size)
        field.font = font
        field.applyDecoColors(text: Deco.cream,
                              placeholder: String(localized: "Find in page"),
                              font: font)
        return field
    }

    func updateNSView(_ field: ClickSelectTextField, context: Context) {
        context.coordinator.parent = self
        // 配色を切り替えた時の塗り直し (Theme.swift)
        field.applyDecoColors(text: Deco.cream,
                              placeholder: String(localized: "Find in page"),
                              font: field.font)
        // 編集中の打鍵を潰さないよう、編集していないときだけ外の値を反映する
        if field.currentEditor() == nil, field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async { field.focusAndSelectAll() }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: FindField
        var lastFocusTrigger: Int

        init(_ parent: FindField) {
            self.parent = parent
            // アドレスバーと違い、出た瞬間に焦点が欲しい。
            // 現在値と違う値で始めて、最初の updateNSView で必ず焦点合わせを走らせる
            self.lastFocusTrigger = parent.focusTrigger - 1
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                // 単行の欄では ⇧Return も insertNewline に来るので、
                // 修飾キーは NSEvent から直に見る
                parent.onSubmit(NSEvent.modifierFlags.contains(.shift))
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            default:
                return false
            }
        }
    }
}

struct FindBar: View {
    @ObservedObject var tab: Tab

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundColor(Deco.gold)

            FindField(
                text: $tab.findQuery,
                focusTrigger: tab.findFocusTrigger,
                onSubmit: { backwards in tab.find(tab.findQuery, backwards: backwards) },
                onCancel: { tab.hideFindBar() }
            )
            .frame(width: 240)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Hexagon(inset: 5).fill(Deco.field))
            .overlay(Hexagon(inset: 5)
                .stroke(tab.findNotFound ? Deco.dimGold : Deco.faintGold, lineWidth: 1))

            // WKWebView は「何件中の何件目」を教えてくれないので、
            // 出せるのは見つからなかったという事実だけ
            if tab.findNotFound {
                Text("Not found")
                    .font(.system(size: 10, design: .serif))
                    .tracking(1)
                    .foregroundColor(Deco.dimGold)
            }

            NavButton(system: "chevron.up", disabled: tab.findQuery.isEmpty) {
                tab.find(tab.findQuery, backwards: true)
            }
            NavButton(system: "chevron.down", disabled: tab.findQuery.isEmpty) {
                tab.find(tab.findQuery)
            }

            Spacer()

            Button { tab.hideFindBar() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .foregroundColor(Deco.dimGold)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Deco.panel2)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Deco.faintGold).frame(height: 1)
        }
        // 打つそばから探す。空にしたら知らせも消える
        .onChange(of: tab.findQuery) { _, query in
            tab.find(query)
        }
    }
}

// MARK: - ポップアップの知らせバー

// 黙って捨てると OAuth のログイン窓や決済窓が壊れた時に手がない。
// 必ず知らせて、その場で開き直せる道を残す
struct PopupNoticeBar: View {
    @ObservedObject var tab: Tab

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "rectangle.on.rectangle.slash")
                .font(.system(size: 11))
                .foregroundColor(Deco.gold)

            Text("Pop-ups blocked: \(tab.blockedPopups.count)")
                .font(.system(size: 11, design: .serif))
                .foregroundColor(Deco.cream)

            Spacer()

            noticeButton("Open") { tab.openBlockedPopups() }
            noticeButton("Always allow on this site") { tab.allowPopupsForThisSite() }

            Button { tab.blockedPopups.removeAll() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .foregroundColor(Deco.dimGold)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Deco.panel2)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Deco.faintGold).frame(height: 1)
        }
    }

    private func noticeButton(_ title: LocalizedStringKey,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, design: .serif))
                .tracking(1)
                .foregroundColor(Deco.gold)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .overlay(Hexagon(inset: 4).stroke(Deco.faintGold, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - ログイン情報の知らせバー

// ポップアップの知らせと同じ様式。ダイアログで手を止めさせず、
// 画面の中に控えめに出して、無視して先へ進める形にする
struct PasswordNoticeBar: View {
    @ObservedObject var tab: Tab

    var body: some View {
        if let prompt = tab.passwordPrompt {
            HStack(spacing: 12) {
                Image(systemName: "key")
                    .font(.system(size: 11))
                    .foregroundColor(Deco.gold)

                switch prompt {
                case .save(let host, let username):
                    Text("Save the password for \(host)?")
                        .font(.system(size: 11, design: .serif))
                        .foregroundColor(Deco.cream)
                    account(username)
                    Spacer()
                    noticeButton("Save") { tab.acceptPasswordPrompt() }
                    noticeButton("Not Now") { tab.dismissPasswordPrompt() }
                    noticeButton("Never for This Site") { tab.neverSavePasswordsForThisSite() }

                case .update(let host, let username):
                    Text("Update the saved password for \(host)?")
                        .font(.system(size: 11, design: .serif))
                        .foregroundColor(Deco.cream)
                    account(username)
                    Spacer()
                    noticeButton("Update") { tab.acceptPasswordPrompt() }
                    noticeButton("Not Now") { tab.dismissPasswordPrompt() }
                }

                Button { tab.dismissPasswordPrompt() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10))
                        .foregroundColor(Deco.dimGold)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Deco.panel2)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Deco.faintGold).frame(height: 1)
            }
        }
    }

    // 利用者名。空 (名前欄の無いログイン)の時は何も出さない
    @ViewBuilder
    private func account(_ username: String) -> some View {
        if !username.isEmpty {
            Text(verbatim: username)
                .font(.system(size: 11, design: .serif))
                .foregroundColor(Deco.gold)
                .lineLimit(1)
        }
    }

    private func noticeButton(_ title: LocalizedStringKey,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) { chip(Text(title)) }
            .buttonStyle(.plain)
    }

    private func chip(_ label: Text) -> some View {
        label
            .font(.system(size: 10, design: .serif))
            .tracking(1)
            .foregroundColor(Deco.gold)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .overlay(Hexagon(inset: 4).stroke(Deco.faintGold, lineWidth: 1))
    }
}

// MARK: - 選択中タブの中身

struct BrowserPane: View {
    @ObservedObject var tab: Tab
    // ダウンロードはタブに属さないので、アプリ共通の一つを見る
    @ObservedObject private var downloads = DownloadManager.shared
    @ObservedObject var manager: TabManager
    @EnvironmentObject var store: BookmarkStore
    @State private var addressText: String = ""
    // アドレスバーを編集中か (AddressField からの通知で更新)
    @State private var addressEditing = false
    // 打った文字から組み立てた候補と、今どれを選んでいるか。
    // 先頭 (0 番) は必ず「Return を押したら何が起きるか」なので、
    // 候補を見ずに打ち続ける限り、これまでと同じ動きになる
    @State private var suggestions: [AddressSuggestion] = []
    @State private var suggestionIndex = 0
    // 候補を選び終えたら編集を畳む合図（AddressField が受ける）
    @State private var addressEndEditingTrigger = 0
    // アドレスバー行の高さ。候補一覧をその真下へ落とすのに使う
    @State private var addressBarHeight: CGFloat = 0
    // エレベーターの針を出しているか。読み終わってもしばらく残す (updateDial)
    @State private var showsDial = false
    @State private var dialHideTask: Task<Void, Never>?
    // ブックマークバーを出すか（⌘B）。
    // 窓ごとの @State ではなく UserDefaults に置くのは、
    // 帯そのものが窓をまたいで同じ中身だから——片方の窓だけ
    // 出ている状態は、見た目の統一より混乱の方が大きい。
    // メニュー側 (BrowserCommands) も同じ鍵を見ている
    @AppStorage("bookmarkBarVisible") private var showsBookmarkBar = true

    // 編集中で、かつ出すものがある時だけ垂らす
    private var showsSuggestions: Bool {
        addressEditing && !suggestions.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            // アドレスバーとブックマークバーは、
            // 疑似大画面(動画がウィンドウを占有) 中は隠して、
            // 全面を Web の中身に明け渡す
            if !tab.isVideoFullscreen {
            // ── アドレスバー ──
            HStack(spacing: 10) {
                historyButtons
                NavButton(system: "arrow.clockwise", disabled: false)           { tab.reload() }

                // アドレスバーは AppKit 直書き。 (AddressField)
                // 確定は delegate の insertNewline でのみ行い、
                // target/action は使わない。
                // (action は編集終了でも発火し、ページをクリックしただけで再読み込みが走る事故の再演になるため)
                // クリックでの全選択 (Safari と同じ挙動) は AddressField 内の
                // AppKit 実装が決定論的に行う。編集終了時は打ちかけを捨てて
                // 現在の URL に戻す (Return 確定時は submitAddress が先に urlText を更新しているので影響なし)
                addressBar

                trailingControls
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Deco.panel)
            // ── 候補一覧 ──
            //
            // アドレスバーの下へ垂らす。位置は行の高さを実測して下げるだけで、
            // alignmentGuide の解決には頼らない——overlay の .bottom に
            // 「自分の上端」を差し出す手は効かず、一覧の下端が行の下端に
            // 揃えられて上へ伸び、二行目からタイトルバーに切られていた。
            //
            // fixedSize が要るのは、overlay の子には親 (＝アドレスバー行) の
            // 高さしか差し出されないため。そのままだと数十ポイントに
            // 押し込められて、行が潰れる。
            //
            // zIndex はブックマークバーや Web の中身より前に出すため
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                addressBarHeight = height
            }
            .overlay(alignment: .top) {
                if showsSuggestions {
                    SuggestionList(
                        suggestions: suggestions,
                        selected: suggestionIndex,
                        onHover: { suggestionIndex = $0 },
                        onChoose: choose
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: addressBarHeight)
                }
            }
            .zIndex(1)

            // ── ブックマークバー ──
            if showsBookmarkBar {
                BookmarkBar(tab: tab, manager: manager)
            }

            // ── ページ内検索バー (⌘F)──
            // タブごとに作り直す。使い回すと、前のタブで編集中だった
            // フィールドエディタが残って打ちかけの語が混ざる
            if tab.isFindBarVisible {
                FindBar(tab: tab).id(tab.id)
            }

            // ── ポップアップを止めた知らせ ──
            if !tab.blockedPopups.isEmpty {
                PopupNoticeBar(tab: tab)
            }

            // ── ログイン情報の預かりについての問い ──
            PasswordNoticeBar(tab: tab)

            // ── ダウンロードの棚 ──
            if downloads.isShelfVisible, !downloads.items.isEmpty {
                DownloadShelf(downloads: downloads)
            }
            }

            // ── 中身：ロビー or Web ──
            // 全タブの WebView を常に画面に置き、見せる分だけを表に出す。
            // スプリットビューで二枚並べる割り付けもこの中 (SplitView.swift)
            PaneArea(tab: tab, manager: manager)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // リンクの飛び先の帯は PaneArea の中へ移した (SplitView.swift)。
            // スプリットビューで並ぶ二枚それぞれが、自分の枠の下端に出す
            // ── 覗き窓 ── (Peek.swift)
            .overlay {
                if let peek = manager.peek {
                    PeekOverlay(tab: peek,
                                onClose: { manager.closePeek() },
                                onPromote: { manager.promotePeek() })
                }
            }
        }
        .navigationTitle(windowTitle)
        .onAppear {
            addressText = tab.urlText
            showsDial = tab.isLoading
        }
        .onChange(of: tab.id) { _, _ in
            addressText = tab.urlText
            clearSuggestions()
            manager.closePeek()
            // 別のタブへ移った。前のタブの振り切りを待たず、今のタブに揃える
            dialHideTask?.cancel()
            dialHideTask = nil
            showsDial = tab.isLoading
        }
        .onChange(of: tab.isLoading) { _, loading in
            updateDial(loading: loading)
        }
        .onChange(of: tab.urlText) { _, newValue in
            if !addressEditing {
                addressText = newValue
            }
        }
        // 打つそばから組み立て直す。
        // 編集中かどうかで絞らないのは、受け身の焦点のままいきなり
        // 打ち始めた場合、編集開始の知らせが一拍遅れて届くため
        // (出す・出さないは showsSuggestions が持つ)
        .onChange(of: addressText) { _, _ in
            refreshSuggestions()
        }
        .onChange(of: tab.addressBarFocusTrigger) { _, _ in
            // フォーカスと全選択は AddressField 側が focusTrigger の変化で行う。
            // ここでは表示文字列を現在の URL に揃えるだけ
            addressText = tab.urlText
        }
    }

    // 窓の題名。プライベートウィンドウはタイトルバーでも分かるようにする。
    // Mission Control や Dock の窓一覧に出るのはこれ
    private var windowTitle: String {
        let base = tab.pageTitle.isEmpty ? "Skyscraper" : tab.pageTitle
        return manager.isPrivate ? String(localized: "\(base) \u{2014} Private") : base
    }

    // ── 戻る／進む ──
    //
    // 短く押せば普段どおり。押しっぱなし（か右クリック）で履歴の一覧が垂れる。
    // 一覧を作るのはメニューを開く直前だけ——
    // 描き直しのたびに WKBackForwardList をなぞる理由は無い
    @ViewBuilder
    private var historyButtons: some View {
        HStack(spacing: 10) {
            HoldNavButton(
                system: "chevron.left",
                disabled: !(tab.canGoBack || tab.isPenthouse),
                action: { tab.goBack() },
                titles: { tab.backHistory.map { Tab.historyLabel(for: $0) } },
                onSelect: { index in
                    let items = tab.backHistory
                    guard items.indices.contains(index) else { return }
                    tab.go(to: items[index])
                }
            )
            .frame(width: 24, height: 24)

            HoldNavButton(
                system: "chevron.right",
                disabled: !tab.canGoForward,
                action: { tab.goForward() },
                titles: { tab.forwardHistory.map { Tab.historyLabel(for: $0) } },
                onSelect: { index in
                    let items = tab.forwardHistory
                    guard items.indices.contains(index) else { return }
                    tab.go(to: items[index])
                }
            )
            .frame(width: 24, height: 24)
        }
    }

    // ── アドレスバー本体と、その左に立つ鍵 ──
    //
    // 切り出してあるのは下の trailingControls と同じ理由だ。
    // 鍵と欄を HStack で束ねたのは、六角形の枠を二つに割らないため——
    // 鍵は欄の外に置かれた別のボタンではなく、同じ一枚の札の上にある
    private var addressBar: some View {
        HStack(spacing: 8) {
            // 接続の格を示す鍵。押すとサイトの調書が垂れる (SiteInfo.swift)
            SiteSecurityButton(tab: tab)

            AddressField(
                text: $addressText,
                tabToken: tab.id,
                tabURL: tab.urlText,
                focusTrigger: tab.addressBarFocusTrigger,
                endEditingTrigger: addressEndEditingTrigger,
                onSubmit: submitAddress,
                onEditingChanged: { editing in
                    addressEditing = editing
                    if !editing {
                        addressText = tab.urlText
                        clearSuggestions()
                    }
                },
                onMove: moveSelection,
                onCancel: dismissSuggestions
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Hexagon(inset: 6).fill(Deco.field))
        .overlay(Hexagon(inset: 6).stroke(Deco.faintGold, lineWidth: 1))
    }

    // ── アドレスバー右端の道具 ──
    //
    // body から切り出してあるのは、型検査を軽くするため。
    // 条件分岐が一つ増えるたびに ViewBuilder は分岐の型を
    // 入れ子に積むので、三つ並べて上に三項演算子を重ねると
    // 式全体が膨らんで、型検査が時間切れを起こす。
    // 見た目も動きも変わらない——置き場所を移しただけだ
    @ViewBuilder
    private var trailingControls: some View {
        // 拡張機能のボタン。
        // 拡張が無ければ何も出ないので、幅を食わない
        WebExtensionActionBar(tab: tab)

        // 家の Cast 端末で再生するボタン。YouTube の動画ページでだけ現れる (Cast.swift)
        CastButton(tab: tab)

        // 浮かぶ小窓 (FloatingWindow.swift)。音が鳴っているタブか、浮いている間だけ出る
        if tab.isPlayingAudio || tab.isFloating {
            Button {
                FloatingPlayer.shared.toggle(tab, in: manager)
            } label: {
                Image(systemName: tab.isFloating ? "pip.exit" : "pip.enter")
                    .font(.system(size: 13))
                    .foregroundColor(tab.isFloating ? Deco.cream : Deco.gold)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(tab.isFloating ? "Return Floating Tab" : "Float Tab")
        }

        // リーダーモードボタン。本文のあるページでだけ現れる
        if tab.isReaderAvailable {
            Button {
                tab.toggleReader()
            } label: {
                Image(systemName: tab.isReaderActive ? "book.fill" : "book")
                    .font(.system(size: 13))
                    .foregroundColor(tab.isReaderActive ? Deco.cream : Deco.gold)
                    // 本文を用意している間 (pixiv や続きのページを取りに行っている間) は脈打たせる
                    .symbolEffect(.pulse, isActive: tab.isReaderPreparing)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(tab.isReaderActive ? "Hide Reader" : "Show Reader")
        }

        // 文字の設定 (Aa)。リーダー表示中だけ現れる (ReaderSettings.swift)
        ReaderTypographyButton(tab: tab)

        // 星ボタン：現在のページを登録/解除
        Button {
            store.toggle(title: tab.pageTitle, url: tab.urlText)
        } label: {
            Image(systemName: store.isBookmarked(tab.urlText) ? "star.fill" : "star")
                .font(.system(size: 13))
                .foregroundColor(tab.isHome ? Deco.faintGold : Deco.gold)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(tab.isHome)

        // 共有ボタン：今のページを共有の盤に渡す (PageShare.swift)
        PageShareButton(tab: tab, manager: manager)

        // ダウンロードの棚を開け閉めする。
        // 今回の起動で何か落としていれば現れる
        if !downloads.items.isEmpty {
            Button {
                downloads.isShelfVisible.toggle()
            } label: {
                Image(systemName: downloads.hasActive
                      ? "arrow.down.circle.fill" : "arrow.down.circle")
                    .font(.system(size: 13))
                    .foregroundColor(downloads.isShelfVisible ? Deco.cream : Deco.gold)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Downloads")
        }

        // エレベーターの針 (ElevatorDial.swift)。
        // 出し入れは tab.isLoading を直に見ず showsDial で持つ——
        // 読み終わった後、針が最上階へ振り切るのを見せてから引っ込めたいから
        if showsDial {
            ElevatorDial(isLoading: tab.isLoading, progress: tab.loadProgress)
                .transition(.opacity)
        }
    }

    // 読み込みの始まり・終わりに合わせて針を出し入れする
    private func updateDial(loading: Bool) {
        dialHideTask?.cancel()
        dialHideTask = nil
        if loading {
            showsDial = true
            return
        }
        dialHideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { showsDial = false }
        }
    }

    private func submitAddress() {
        // 選んでいる候補があればそれに従う。
        // 何も触っていなければ選択は先頭＝入力そのものの解釈なので、
        // 結局は下の道と同じ場所へ行く
        if showsSuggestions, suggestions.indices.contains(suggestionIndex) {
            choose(suggestions[suggestionIndex])
            return
        }
        let targetTab = manager.selectedTab ?? tab
        targetTab.urlText = addressText
        targetTab.load()
    }

    // 候補を実行する (Return でも、行を押した時でも通る)
    private func choose(_ suggestion: AddressSuggestion) {
        let targetTab = manager.selectedTab ?? tab
        switch suggestion.kind {
        case .navigate(let text), .search(let text):
            // 整形していない入力をそのまま渡す。
            // load() が resolveURL に通すので、一覧に出したのと同じ判断になる
            targetTab.urlText = text
            targetTab.load()
        case .bookmark(let url):
            targetTab.open(bookmark: url)
        case .openTab(let id):
            if let target = manager.tabs.first(where: { $0.id == id }) {
                manager.select(target)
            }
        }
        clearSuggestions()
        // 欄に打ちかけを残さない。畳んだ拍子に現在の URL が映る
        addressEndEditingTrigger += 1
    }

    private func refreshSuggestions() {
        let query = addressText.trimmingCharacters(in: .whitespaces)
        // ⌘L で全選択しただけの状態では出さない。
        // 今いる場所をなぞった候補が出ても邪魔になるだけ
        guard !query.isEmpty, query != tab.urlText else {
            clearSuggestions()
            return
        }
        let others = manager.tabs
            .filter { $0.id != tab.id }
            .map { TabCandidate(id: $0.id, title: $0.pageTitle, url: $0.urlText) }
        suggestions = AddressSuggestions.build(query: query,
                                               bookmarks: store.bookmarks,
                                               tabs: others)
        suggestionIndex = 0
    }

    // ↑↓。端まで来たら巻き戻す (候補は数行なので、行き止まりより回った方が速い)
    private func moveSelection(_ offset: Int) -> Bool {
        guard showsSuggestions else { return false }
        let count = suggestions.count
        suggestionIndex = ((suggestionIndex + offset) % count + count) % count
        return true
    }

    // Esc の一度目。候補を閉じるだけで、打ちかけの語は残す。
    // 二度目は false を返すので、AppKit 既定の「捨てて URL に戻す」へ落ちる
    private func dismissSuggestions() -> Bool {
        guard showsSuggestions else { return false }
        clearSuggestions()
        return true
    }

    private func clearSuggestions() {
        suggestions = []
        suggestionIndex = 0
    }
}

// MARK: - 翻訳パネル

// 右端に引き出す縦長の盤。原文と訳文を上下に並べる。
// 縦タブの帯と左右対称になる位置だ
//
// 幅を固定にしてあるのは、Web の中身の幅が開け閉めのたびに
// 跡形もなく変わると、ページ側の再レイアウトが重いため
struct TranslationPanel: View {
    @ObservedObject var translator: Translator

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Zigzag(teeth: 16)
                .stroke(Deco.gold, lineWidth: 1)
                .frame(height: 5)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            languageRow
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    caption("Original")
                    Text(verbatim: translator.sourceText)
                        .font(.system(size: 12, design: .serif))
                        .foregroundColor(Deco.dimGold)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(Deco.faintGold)
                        .frame(height: 1)
                        .padding(.vertical, 4)

                    caption("Translation")
                    result
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }

            footer
        }
        .frame(width: 320)
        .background(Deco.panel)
        // 左端に一本罫を引いて、Web の中身との境をはっきりさせる
        .overlay(alignment: .leading) {
            Rectangle().fill(Deco.faintGold).frame(width: 1)
        }
    }

    // ── 見出し ──

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 11))
                .foregroundColor(Deco.gold)

            Text("Translation")
                .font(.system(size: 12, design: .serif))
                .tracking(2)
                .foregroundColor(Deco.cream)

            Spacer()

            Button { translator.close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .foregroundColor(Deco.dimGold)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // ── 判定された言語 → 訳先 ──

    private var languageRow: some View {
        HStack(spacing: 8) {
            // 原文の言語。判別できなかった時や、判別が外れている時に手で選べる
            Menu {
                Button("Automatic") { translator.setSourceLanguage(nil) }
                Divider()
                ForEach(translator.availableLanguages, id: \.self) { language in
                    Button(Translator.displayName(of: language)) {
                        translator.setSourceLanguage(language)
                    }
                }
            } label: {
                languageLabel(translator.sourceLanguageName)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Image(systemName: "arrow.right")
                .font(.system(size: 9))
                .foregroundColor(Deco.faintGold)

            Menu {
                ForEach(translator.availableLanguages, id: \.self) { language in
                    Button(Translator.displayName(of: language)) {
                        translator.targetLanguage = language
                    }
                }
            } label: {
                languageLabel(Translator.displayName(of: translator.targetLanguage))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer(minLength: 0)
        }
    }

    private func languageLabel(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.system(size: 11, design: .serif))
            .foregroundColor(Deco.cream)
            .lineLimit(1)
    }

    // ── 訳文 (もしくは途中経過)──

    @ViewBuilder
    private var result: some View {
        switch translator.phase {
        case .idle:
            EmptyView()

        case .preparing:
            // 初回の言語はここでシステムのダウンロード確認が出る。
            // 無言で待たせると壊れたように見えるので、別の文言にする
            busy("Preparing the language…")

        case .translating:
            busy("Translating…")

        case .done(let text):
            Text(verbatim: text)
                .font(.system(size: 13, design: .serif))
                .foregroundColor(Deco.cream)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: message)
                    .font(.system(size: 11, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                chipButton("Try Again") { translator.retry() }
            }
        }
    }

    private func busy(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(Deco.gold)
            Text(title)
                .font(.system(size: 11, design: .serif))
                .tracking(1)
                .foregroundColor(Deco.dimGold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ── 足元 ──

    @ViewBuilder
    private var footer: some View {
        if let text = translator.translatedText {
            VStack(spacing: 0) {
                Rectangle().fill(Deco.faintGold).frame(height: 1)
                HStack {
                    Spacer()
                    chipButton("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    // ── 部品 ──

    private func caption(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 9, design: .serif))
            .tracking(2)
            .foregroundColor(Deco.faintGold)
    }

    private func chipButton(_ title: LocalizedStringKey,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, design: .serif))
                .tracking(1)
                .foregroundColor(Deco.gold)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .overlay(Hexagon(inset: 4).stroke(Deco.faintGold, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 全体

struct ContentView: View {
    // 管理人は窓ごとに一人。ここを App 直下から移したことで、
    // ⌘N で窓を増やせばタブも別々になる
    @StateObject private var manager = TabManager()
    // 翻訳も窓ごと。盤が窓の右端に一つだから、タブではなく窓に付ける
    @StateObject private var translator = Translator()
    // ブックマークは窓をまたいで共通なので、外から受け取る
    @ObservedObject var bookmarks: BookmarkStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 0) {
            // 疑似大画面中はサイドバーも隠す (復帰は Esc。⌘1〜⌘9 は効く)
            if manager.selectedTab?.isVideoFullscreen != true {
                VerticalTabStrip(manager: manager, grouper: manager.grouper)
            }

            if let tab = manager.selectedTab {
                BrowserPane(tab: tab, manager: manager)
            } else {
                Spacer()
            }

            // 翻訳の盤。疑似大画面中はサイドバーと同じく引っ込める
            if translator.isPresented, manager.selectedTab?.isVideoFullscreen != true {
                TranslationPanel(translator: translator)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeOut(duration: 0.18), value: translator.isPresented)
        .frame(minWidth: 900, minHeight: 600)
        .background(Deco.ink)
        // 題名の帯 (タイトルバー) を透かして、地の色に溶け込ませる。
        // 既定のままだと帯だけ系統色の灰色で塗られ、窓の上に一本線が走る。
        // (タブを新しい窓へ移した時だけ溶けていたのは偶然で、それを正式な姿にした)
        // 窓そのものの地も同じ色にしておくと、伸縮の一瞬に灰色が覗かない。
        // Deco.ink は @Observable の配色を読むので、配色を替えれば帯も追って変わる
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(Deco.ink, for: .window)
        // 透かした帯は空いた所のダブルクリックを拾わなくなるので、見張りを置く。
        // 窓を知るための目印なので、クリックは受けない (TitlebarClickArea.swift)
        .background { TitlebarClickArea() }
        // 千切って生まれた窓を、放した場所へ運ぶための目印 (TabTearOff.swift)
        .background { TearOffWindowAnchor() }
        // タブ検索の盤。(⇧⌘A)
        // 盤は全ての窓のタブを並べるが、出すのは押された窓だけだ
        .overlay {
            if manager.isTabSearchVisible {
                TabSearchPanel(manager: manager)
            }
        }
        // 館内案内板。(⌥⌘K、Directory.swift)
        .overlay {
            if manager.isDirectoryVisible {
                DirectoryPanel(manager: manager, translator: translator)
            }
        }
        .environmentObject(bookmarks)
        .preferredColorScheme(Deco.scheme)
        // この窓が手前に来たら、自分の管理人と翻訳役をメニューに差し出す
        .focusedSceneValue(\.tabManager, manager)
        .focusedSceneValue(\.translator, translator)
        // TranslationSession は自前で作れない。このモディファイアからしか
        // 降ってこないので、翻訳の本体はここで受け取って Translator に渡す。
        // configuration の中身が変わるか、invalidate() されると発火する
        .translationTask(translator.configuration) { session in
            await translator.perform(with: session)
        }
        .onAppear {
            manager.markOpen()
            // 他のアプリから URL が来た時、窓が一枚も無ければ開かせる。
            // openWindow は環境の値なので、ここで渡すしか無い
            IncomingURL.registerWindowOpener { openWindow(id: "browser") }
            // 窓が無い間に積まれた分を引き取る。
            // プライベートウィンドウは受け取らない
            if manager.acceptsExternalURL {
                IncomingURL.drain(into: manager)
            }
            // 復元待ちがまだ残っていれば、次の窓を開く。
            // 開いた先も同じことをするので、必要な枚数まで数珠つなぎに続く。
            // この窓の分は既に manager の初期化で取り出されている
            if TabManager.hasPendingRestores {
                openWindow(id: "browser")
            }
        }
        .onDisappear {
            // 窓を閉じたことを伝える。
            // SwiftUI は閉じても @StateObject を温存するので、
            // 解放されるのを待っても名簿から消えない
            manager.markClosed()
        }
        // タブを新しい窓へ移す合図。
        // openWindow は環境にしか無いので、窓を開くのはここの仕事だ
        .onChange(of: manager.newWindowRequests) { _, _ in
            openWindow(id: "browser")
        }
        // Handoff：この窓が手前に来たら、選んでいるタブを iPad (Mezzanine) に知らせ直す。
        // 窓が何枚もあると最後に知らせた窓が勝つので、手前に来た窓で上書きする。
        // 起動して最初の窓が手前に来た時も、ここで初めて知らせる (HandoffPublisher.swift)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            guard let window = note.object as? NSWindow, window === manager.hostWindow else { return }
            manager.handoff.follow(manager.selectedTab, isPrivate: manager.isPrivate)
        }
    }
}

#Preview {
    ContentView(bookmarks: BookmarkStore())
}
