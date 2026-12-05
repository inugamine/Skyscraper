//
//  Penthouse.swift
//  Skyscraper
//
//  ペントハウス (スクラップブック)。閲覧中のページから好きな部分を切り抜き、
//  最上階の壁に飾って眺める。下の階 (普段のブラウジング) は調べる場所、
//  ここは好きなものを集めて楽しむ場所。
//
//  フェーズ2 で足したもの (PenthouseCapture.swift)：
//  ・右クリックの「画像を Penthouse に飾る」。元の画像ファイルを取りに行く
//  ・右クリックと館内案内板の「範囲を Penthouse に飾る」。ドラッグした四角を写す
//
//  フェーズ1 で持っているもの：
//  ・右クリックの「Penthouse に飾る」で、選んだ文字を元ページの URL・題と一緒に保存
//  ・切り抜いた直後に、枠の隅でエレベーターの針が最上階を指す
//  ・一覧 (タブの上に被せて出す。下のロビーやページは生きたまま)
//  ・入口はロビーのビルのてっぺんと、館内案内板 (⌥⌘K) の 3F
//
//  フェーズ3 で足したもの：
//  ・カードのドラッグで並べ替え (新しく飾った物は先頭)
//  ・一言メモ。切り抜いた直後の札の欄か、見る窓の下端の欄で書く
//  ・石畳み (列ごとに上から詰める並べ方)
//  ・アール・デコの額縁。色はカラーテーマの金から取る
//
//  フェーズ4 で足したもの：
//  ・iCloud 同期 (SwiftData に任せる。型と設定は PenthouseModel.swift、Mezzanine と共通)
//  ・選ぶ (「選ぶ」ボタンの構え、または ⌘クリック)
//  ・PDF の書き出しと共有 (AirDrop など)。選んだ物、無ければ全部 (PenthouseExport.swift)
//

import AppKit
import Combine
import CoreData
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import os

// 一枚ぶんの型 (Clipping) と保存先の設定は PenthouseModel.swift にある

// 外した一枚の控え。取り消しで同じ姿のまま戻すのに使う。
// 消した @Model の実体はもう触れないので、値だけ写し取っておく
struct ClippingDraft {
    let id: UUID
    let kind: ClippingKind
    let text: String?
    let imageData: Data?
    let sourceURL: String
    let sourceTitle: String
    let createdAt: Date
    let note: String
    let position: Double

    init(_ c: Clipping) {
        id = c.id; kind = c.kind; text = c.text; imageData = c.imageData
        sourceURL = c.sourceURL; sourceTitle = c.sourceTitle
        createdAt = c.createdAt; note = c.note; position = c.position
    }
}

// MARK: - 保管庫

@MainActor
final class PenthouseStore: ObservableObject {
    static let shared = PenthouseStore()

    // 壁の並び順 (position の小さい順)。新しく飾った物は先頭に来る
    @Published private(set) var clippings: [Clipping] = []

    private let container: ModelContainer?
    // init の途中 (container が決まる前) でも書けるよう、型の側に持つ
    private static let logger = Logger(subsystem: "net.live-on.inugamine.Skyscraper",
                                       category: "Penthouse")

    // 他の Mac (や Mezzanine) から届いた変更の見張り
    private var remoteChangeObserver: NSObjectProtocol?
    // 変更は細切れに何度も届くので、まとめて一度だけ読み直す
    private var reloadTask: Task<Void, Never>?

    private init() {
        #if DEBUG
        Self.initializeCloudKitSchemaIfRequested()
        #endif
        do {
            // iCloud の自分専用の領域 (private database) と同期する。
            // 設定は Mezzanine と共通 (PenthouseModel.swift)。
            // iCloud に入っていない Mac では、手元だけの壁として普通に動く
            container = try ModelContainer(for: Clipping.self,
                                           configurations: PenthouseSchema.configuration())
        } catch {
            Self.logger.error("Could not open the Penthouse store: \(error.localizedDescription, privacy: .public)")
            container = nil
        }
        reload()

        // 他の端末の変更が手元の保存先へ取り込まれると、Core Data (SwiftData の下回り) が
        // この知らせを出す。主の文脈への取り込みは少し遅れて走るので、間を置いて読み直す
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleReload() }
        }
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            reload()
        }
    }

    // 壁を開いた時に呼ぶ。眠っていた間に届いた変更を拾い直す
    func refresh() {
        reload()
    }

    private var context: ModelContext? { container?.mainContext }

    // 新しく飾る物の並び位置。今の先頭より一つ前 (壁の一番上)
    private var topPosition: Double {
        (clippings.map(\.position).min() ?? 0) - 1
    }

    // 選んだ文字を一枚飾る。前後の空白だけ落とす (中の改行は組版に要る)。
    // 飾れたらその一枚の id を返す (知らせの札がメモを添えるのに使う)
    @discardableResult
    func addText(_ text: String, sourceURL: String, sourceTitle: String) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let context else { return nil }
        let clipping = Clipping(kind: .text, text: trimmed,
                                sourceURL: sourceURL, sourceTitle: sourceTitle,
                                position: topPosition)
        context.insert(clipping)
        return save() ? clipping.id : nil
    }

    // 画像を一枚飾る (image は元の画像ファイル、snapshot は写したページの一部)。
    // 中身はそのまま持つ。元ページが消えても残るように
    @discardableResult
    func addImage(_ data: Data, kind: ClippingKind,
                  sourceURL: String, sourceTitle: String) -> UUID? {
        guard kind != .text, !data.isEmpty, let context else { return nil }
        let clipping = Clipping(kind: kind, imageData: data,
                                sourceURL: sourceURL, sourceTitle: sourceTitle,
                                position: topPosition)
        context.insert(clipping)
        return save() ? clipping.id : nil
    }

    // 一言メモを書く・直す。前後の空白は落とし、空なら消す
    func setNote(_ note: String, for id: UUID) {
        guard let clipping = clippings.first(where: { $0.id == id }) else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clipping.note != trimmed else { return }
        clipping.note = trimmed
        save()
    }

    // 並べ替え。id の一枚を targetID の居た場所へ動かす
    // (下へ動かせば相手の後ろ、上へ動かせば相手の前に入る)。
    // 動かしたら壁全体の並び位置を 0, 1, 2… と振り直す。
    // フェーズ2 までの切り抜きは全部 0 なので、最初の並べ替えで今の見た目のまま番号が付く
    func move(_ id: UUID, to targetID: UUID) {
        guard id != targetID,
              let from = clippings.firstIndex(where: { $0.id == id }),
              let to = clippings.firstIndex(where: { $0.id == targetID }) else { return }
        var order = clippings
        let moved = order.remove(at: from)
        order.insert(moved, at: to)
        for (index, clipping) in order.enumerated() {
            clipping.position = Double(index)
        }
        save()
    }

    // 壁から外す。取り消し用の控えを返す
    @discardableResult
    func remove(_ clipping: Clipping) -> ClippingDraft? {
        guard let context else { return nil }
        let draft = ClippingDraft(clipping)
        context.delete(clipping)
        return save() ? draft : nil
    }

    // 外した一枚を、同じ id・同じ日付のまま掛け直す
    func restore(_ draft: ClippingDraft) {
        guard let context else { return }
        context.insert(Clipping(id: draft.id, kind: draft.kind, text: draft.text,
                                imageData: draft.imageData,
                                sourceURL: draft.sourceURL, sourceTitle: draft.sourceTitle,
                                createdAt: draft.createdAt, note: draft.note,
                                position: draft.position))
        save()
    }

    @discardableResult
    private func save() -> Bool {
        guard let context else { return false }
        defer { reload() }
        do {
            try context.save()
            return true
        } catch {
            Self.logger.error("Could not save the Penthouse: \(error.localizedDescription, privacy: .public)")
            context.rollback()
            return false
        }
    }

    private func reload() {
        guard let context else { return }
        // 並び位置の順。同じ位置 (フェーズ2 までの切り抜きは全部 0) の間は新しい順
        let descriptor = FetchDescriptor<Clipping>(
            sortBy: [SortDescriptor(\.position),
                     SortDescriptor(\.createdAt, order: .reverse)]
        )
        clippings = (try? context.fetch(descriptor)) ?? []
    }
}

// MARK: - CloudKit のスキーマを作る (開発の時だけ)

#if DEBUG
extension PenthouseStore {
    // CloudKit に壁の記録の形 (CD_Clipping) を作る。
    //
    // Developer ID のアプリは本番 (Production) 環境に繋がり、本番では記録の形を
    // その場で作れない。なので一度だけ、開発 (Development) 環境に繋いだ Debug ビルドで
    // これを走らせて形を作り、CloudKit Dashboard で本番へ出す。手順：
    //   1. Skyscraper.entitlements に
    //      com.apple.developer.icloud-container-environment = Development を一時的に足す
    //   2. スキームの Arguments Passed On Launch に `-PenthouseInitSchema YES` を足して起動
    //   3. Console.app で "Penthouse CloudKit schema initialized" が出たのを確かめる
    //   4. CloudKit Dashboard で CD_Clipping ができているのを見て、Deploy Schema Changes
    //   5. 1 と 2 を元に戻す
    //
    // 一時の保存先を作って全項目に値を入れた見本を送り、すぐ捨てる (Apple の勧める手順)。
    // 本物の壁の保存先を開く前に走らせる (同じ箱に二つの同期役が同時に立たないように)
    fileprivate static func initializeCloudKitSchemaIfRequested() {
        guard UserDefaults.standard.bool(forKey: "PenthouseInitSchema") else { return }
        do {
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [Clipping.self]) else {
                logger.error("Could not build the Penthouse managed object model")
                return
            }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("PenthouseSchema-\(UUID().uuidString).store")
            let description = NSPersistentStoreDescription(url: url)
            description.cloudKitContainerOptions =
                NSPersistentCloudKitContainerOptions(containerIdentifier: PenthouseSchema.containerID)
            description.shouldAddStoreAsynchronously = false

            let container = NSPersistentCloudKitContainer(name: "PenthouseSchema",
                                                          managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            if let loadError { throw loadError }

            try container.initializeCloudKitSchema(options: [])
            logger.info("Penthouse CloudKit schema initialized")

            for store in container.persistentStoreCoordinator.persistentStores {
                try container.persistentStoreCoordinator.remove(store)
            }
        } catch {
            logger.error("Could not initialize the Penthouse CloudKit schema: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif

// MARK: - 最上階の部屋

// タブの上に被せて出す (SplitView.swift の PaneContent)。
// 下りる (⌘[・戻るボタン・案内板) と、下のロビーかページへ戻る
struct PenthouseView: View {
    @ObservedObject var tab: Tab
    @ObservedObject private var store = PenthouseStore.shared

    // 大きく広げて見ている一枚
    @State private var viewing: Clipping?
    // ドラッグで動かしている一枚
    @State private var draggingID: UUID?
    // 掴んだ物が壁の上にあるか。ある間だけ、元の場所を空けて見せる
    @State private var dragInside = false
    // 直前に入れ替えた時刻。入れ替えの動きが終わるまでは次を受けない (行ったり来たりを防ぐ)
    @State private var lastMove = Date.distantPast
    // 各カードの壁の上での位置。重なった相手を探すのに使う
    @State private var cardFrames: [UUID: CGRect] = [:]
    // 壁の外で放した時の「掴んでいる」の残りを片付ける見張り
    @State private var clickMonitor: Any?

    // 「選ぶ」ボタンで選ぶ構えに入っているか。入っている間は押すと印が付く
    @State private var selecting = false
    // 印を付けた物 (選ぶ構えでも ⌘クリックでも)。空なら書き出し・共有は全部が相手
    @State private var selected: Set<UUID> = []
    // 共有の盤を出す足場 (操作列の「共有」ボタンの裏の NSView)
    @StateObject private var shareAnchor = PenthouseShareAnchor()

    private static let wallSpace = "penthouse.wall"

    // 外したばかりの一枚。足元に「取り消す」を出している間だけ持つ
    @State private var removed: ClippingDraft?
    @State private var undoExpiry: Task<Void, Never>?

    // ロビーと同じく、額縁の内側の線の内へ中身を引っ込める
    private static let frameInset: CGFloat = 21

    var body: some View {
        ScrollView {
            VStack(spacing: 34) {
                header
                if store.clippings.isEmpty {
                    emptyNote
                } else {
                    VStack(spacing: 22) {
                        toolbar
                        wall
                    }
                }
            }
            .padding(.horizontal, 64)
            .padding(.vertical, 44)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .padding(.vertical, Self.frameInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Deco.ink)
        .overlay { LobbyFrame() }
        .overlay(alignment: .bottom) { undoBar }
        .onAppear {
            startClickWatch()
            store.refresh()
        }
        .onDisappear(perform: stopClickWatch)
        // 外すたびに札を差し替えて滑らせる。「出ているか」だけを見ていると、
        // 札が出ている間に続けて外した時に動きが付かない
        .animation(.easeOut(duration: 0.25), value: removed?.id)
        // 見る窓。壁の上に被せる
        .overlay {
            if let viewing {
                ClippingViewer(clipping: viewing,
                               window: tab.webView.window,
                               onOpen: {
                                   self.viewing = nil
                                   open(viewing)
                               },
                               onClose: { self.viewing = nil })
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: viewing?.id)
    }

    private var header: some View {
        VStack(spacing: 10) {
            Text("PENTHOUSE")
                .font(.system(size: 22, design: .serif))
                .tracking(7)
                .foregroundColor(Deco.cream)
            // 菱形を挟んだ金の罫
            HStack(spacing: 8) {
                Rectangle().fill(Deco.faintGold).frame(width: 48, height: 1)
                Image(systemName: "diamond.fill")
                    .font(.system(size: 5))
                    .foregroundColor(Deco.gold)
                Rectangle().fill(Deco.faintGold).frame(width: 48, height: 1)
            }
            Text("THE TOP FLOOR")
                .font(.system(size: 10, design: .serif))
                .tracking(3)
                .foregroundColor(Deco.faintGold)
        }
    }

    // ── 操作列：選ぶ・書き出す・共有 ──

    // 書き出し・共有の相手。印があればその分 (壁の並び順のまま)、無ければ全部
    private var targets: [Clipping] {
        guard !selected.isEmpty else { return store.clippings }
        return store.clippings.filter { selected.contains($0.id) }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            if selecting {
                toolButton("Done", symbol: "checkmark") {
                    selecting = false
                    selected.removeAll()
                }
            } else {
                toolButton("Select", symbol: "checkmark.circle") { selecting = true }
            }

            // 今何が相手なのかを、ここで言っておく
            Group {
                if !selected.isEmpty {
                    Text("\(selected.count) selected")
                } else if selecting {
                    Text("Click scraps to choose them.")
                }
            }
            .font(.system(size: 11, design: .serif))
            .foregroundColor(Deco.dimGold)

            if !selected.isEmpty {
                toolButton("Deselect All", symbol: "xmark.circle") { selected.removeAll() }
            }

            Spacer(minLength: 12)

            toolButton("Export PDF…", symbol: "doc.richtext") {
                PenthouseExport.savePDF(targets)
            }
            toolButton("Share…", symbol: "square.and.arrow.up") {
                PenthouseExport.share(targets, from: shareAnchor.view)
            }
            .background(PenthouseShareAnchorView(anchor: shareAnchor))
        }
        .frame(maxWidth: 1100)
    }

    private func toolButton(_ title: LocalizedStringKey, symbol: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.system(size: 11, design: .serif))
            .tracking(1)
            .foregroundColor(Deco.gold)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleSelection(_ id: UUID) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    private var emptyNote: some View {
        VStack(spacing: 8) {
            Text("Nothing is hanging here yet.")
                .font(.system(size: 14, design: .serif))
                .foregroundColor(Deco.cream)
            Text("Select some text on a page, right-click, and choose “Hang in Penthouse”.")
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.dimGold)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 40)
    }

    // 石畳み。列ごとに上から詰め、次の一枚は一番短い列に置く。
    // 一枚ずつ自分の高さのままで、行に揃えないので隙間が出ない
    private var wall: some View {
        MasonryLayout(minColumnWidth: 240, maxColumnWidth: 340, spacing: 22) {
            ForEach(store.clippings) { clipping in
                let lifted = draggingID == clipping.id && dragInside
                ClippingCard(clipping: clipping,
                             selecting: selecting,
                             isSelected: selected.contains(clipping.id),
                             onOpen: { open(clipping) },
                             onView: { viewing = clipping },
                             onToggleSelect: { toggleSelection(clipping.id) },
                             onRemove: { remove(clipping) })
                    // 掴んでいる間、元の場所は空けておく (行き先が分かるよう点線の枠だけ残す)
                    .opacity(lifted ? 0 : 1)
                    .overlay {
                        if lifted {
                            Rectangle()
                                .stroke(Deco.faintGold,
                                        style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .allowsHitTesting(false)
                        }
                    }
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(Self.wallSpace))
                    } action: { frame in
                        cardFrames[clipping.id] = frame
                    }
                    // 掴んで動かす (ブックマークの帯と同じく、印として id の文字を運ぶ)
                    .onDrag {
                        draggingID = clipping.id
                        return NSItemProvider(object: clipping.id.uuidString as NSString)
                    }
            }
        }
        .frame(maxWidth: 1100)
        .coordinateSpace(name: Self.wallSpace)
        // 落とし先はカードごとではなく壁一枚で受ける。
        // SwiftUI のドラッグには「どこにも落とされなかった」を知る手段が無い
        // (TabTearOff.swift を参照) が、壁一枚なら「壁から出た」は分かる。
        // 出たら元の場所を見せ直すので、外で放しても、やめても、カードは消えたままにならない
        .onDrop(of: [.text], delegate: WallDropDelegate(
            dragging: $draggingID,
            inside: $dragInside,
            lastMove: $lastMove,
            target: { point in
                cardFrames.first(where: { $0.value.contains(point) })?.key
            }
        ))
    }

    @ViewBuilder
    private var undoBar: some View {
        if let removed {
            HStack(spacing: 14) {
                Text("Removed from the Penthouse.")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Button("Undo") { undo() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundColor(Deco.gold)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Deco.panel)
            .overlay(Rectangle().stroke(Deco.gold.opacity(0.6), lineWidth: 1))
            .padding(.bottom, Self.frameInset + 22)
            // 外した一枚ごとに別の札として扱う。前の札が下へ引っ込み、新しい札が上がってくる
            .id(removed.id)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    // 壁の外で放すと、SwiftUI からは何の知らせも来ず「掴んでいる」が残る。
    // 次にどこかが押されたなら、そのドラッグはもう終わっている (掴んだままでは押せない)
    // ので、そこで片付ける。
    //
    // 「マウスが動いたら」で片付けるのは駄目だった。入れ替えでカードが
    // カーソルの下を動くと、SwiftUI はドラッグの最中でも乗り直しを知らせてくるので、
    // 一度入れ替えた途端に掴んでいる印が消えて、それ以上動かせなくなった (Ken が実機で確認)
    private func startClickWatch() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            if draggingID != nil {
                draggingID = nil
                dragInside = false
            }
            return event
        }
    }

    private func stopClickWatch() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    // 元のページへ。このタブで開くので、そのまま下の階へ降りる
    private func open(_ clipping: Clipping) {
        guard !clipping.sourceURL.isEmpty else { return }
        tab.urlText = clipping.sourceURL
        tab.load()
    }

    private func remove(_ clipping: Clipping) {
        selected.remove(clipping.id)
        guard let draft = store.remove(clipping) else { return }
        removed = draft
        undoExpiry?.cancel()
        // 取り消せるのは少しの間だけ。過ぎたら札を畳む
        undoExpiry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            removed = nil
        }
    }

    private func undo() {
        guard let draft = removed else { return }
        undoExpiry?.cancel()
        store.restore(draft)
        removed = nil
    }
}

// 石畳みの並べ方。
//
// 列の数は幅から決める (一列 240〜340pt)。上限の幅で収まらない時は列を増やし、
// 余った幅は両脇に振り分けて真ん中に寄せる。
// 並び順 (clippings の順) に、その時いちばん短い列の下へ積んでいく。
// 遅延描画 (Lazy) ではないが、壁に掛ける程度の枚数なら困らない
private struct MasonryLayout: Layout {
    var minColumnWidth: CGFloat
    var maxColumnWidth: CGFloat
    var spacing: CGFloat

    private struct Arrangement {
        var columnWidth: CGFloat
        var contentWidth: CGFloat
        var height: CGFloat
        var frames: [CGRect]   // 中身の左上を原点にした各枚の位置
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> Arrangement {
        let count = max(1, Int((width + spacing) / (minColumnWidth + spacing)))
        let columnWidth = max(1, min(maxColumnWidth,
                                     (width - spacing * CGFloat(count - 1)) / CGFloat(count)))
        var heights = Array(repeating: CGFloat(0), count: count)
        var frames: [CGRect] = []
        frames.reserveCapacity(subviews.count)
        for subview in subviews {
            let column = heights.indices.min(by: { heights[$0] < heights[$1] }) ?? 0
            let size = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
            frames.append(CGRect(x: CGFloat(column) * (columnWidth + spacing),
                                 y: heights[column],
                                 width: columnWidth, height: size.height))
            heights[column] += size.height + spacing
        }
        let height = max((heights.max() ?? 0) - spacing, 0)
        let contentWidth = columnWidth * CGFloat(count) + spacing * CGFloat(count - 1)
        return Arrangement(columnWidth: columnWidth, contentWidth: contentWidth,
                           height: height, frames: frames)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (maxColumnWidth * 3 + spacing * 2)
        let arrangement = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: arrangement.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(width: bounds.width, subviews: subviews)
        // 余った幅は両脇へ
        let left = bounds.minX + max(0, (bounds.width - arrangement.contentWidth) / 2)
        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(at: CGPoint(x: left + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

// 壁一枚ぶんの落とし先。掴んだ一枚が別のカードに重なったら、そこへ動かす。
// 動かすたびに保存するので、壁の外で放しても並びはそのまま残る
private struct WallDropDelegate: DropDelegate {
    @Binding var dragging: UUID?
    @Binding var inside: Bool
    @Binding var lastMove: Date
    // 壁の上の位置から、そこにあるカードを探す
    let target: (CGPoint) -> UUID?

    // 入れ替えの動きの長さ。この間は次の入れ替えを受けない
    private static let moveDuration: TimeInterval = 0.22

    // 壁の中で掴んだ物だけ受ける (ページの文字などを落とされても動かない)
    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropEntered(info: DropInfo) {
        inside = true
        follow(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        follow(info)
        return DropProposal(operation: .move)
    }

    // 壁から出た (外へ持ち出した、Esc でやめた)。元の場所を見せ直す
    func dropExited(info: DropInfo) {
        inside = false
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        inside = false
        return true
    }

    private func follow(_ info: DropInfo) {
        guard let dragging,
              Date().timeIntervalSince(lastMove) > Self.moveDuration,
              let over = target(info.location), over != dragging else { return }
        lastMove = Date()
        withAnimation(.easeInOut(duration: Self.moveDuration)) {
            PenthouseStore.shared.move(dragging, to: over)
        }
    }
}

// スクラップの額縁。ロビーの額縁 (LobbyFrame) を小さくした姿で、
// 外の罫・内の淡い罫・四隅の飾り (入れ子の L 字と段々の階段、CornerOrnament) から成る。
// 色はカラーテーマの金から取る。仕様書の「黒×金」をそのまま使うと、
// アイボリーなど明るいテーマの中で額縁だけ浮いてしまうため (Ken の判断)
struct ScrapFrame: View {
    // マウスが乗っている時は、罫と飾りを少し濃くする
    var highlighted: Bool
    // 内の罫までの間と、四隅の飾りの大きさ。PDF のページでは大きめにする
    var innerInset: CGFloat = 5
    var corner: CGFloat = 15

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // 飾りの中心。内の罫の角に沿わせる
            let c = innerInset + 1 + corner / 2
            ZStack {
                Rectangle()
                    .stroke(Deco.gold.opacity(highlighted ? 0.85 : 0.5), lineWidth: 1)
                Rectangle()
                    .stroke(Deco.faintGold.opacity(highlighted ? 1 : 0.7), lineWidth: 0.6)
                    .padding(innerInset)

                ornament(flipX: false, flipY: false).position(x: c, y: c)
                ornament(flipX: true, flipY: false).position(x: w - c, y: c)
                ornament(flipX: false, flipY: true).position(x: c, y: h - c)
                ornament(flipX: true, flipY: true).position(x: w - c, y: h - c)
            }
        }
        // 飾りはクリックを拾わない (カードの操作を邪魔しない)
        .allowsHitTesting(false)
    }

    private func ornament(flipX: Bool, flipY: Bool) -> some View {
        CornerOrnament()
            .stroke(
                LinearGradient(colors: [Deco.gold.opacity(highlighted ? 1 : 0.75),
                                        Deco.gold.opacity(0.2)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 0.8
            )
            .frame(width: corner, height: corner)
            .scaleEffect(x: flipX ? -1 : 1, y: flipY ? -1 : 1)
    }
}

// 文字の切り抜き一枚。カード風に明朝 (セリフ) で組む
private struct ClippingCard: View {
    let clipping: Clipping
    // 壁が選ぶ構えに入っているか。入っている間は、どこを押しても印の付け外しになる
    let selecting: Bool
    let isSelected: Bool
    let onOpen: () -> Void
    // 画像を押した時。見る窓で大きく広げる
    let onView: () -> Void
    let onToggleSelect: () -> Void
    let onRemove: () -> Void

    @State private var hovering = false
    // 出どころを押して元のページへ向かうところか。立ったら指を外してから向かう
    @State private var leaving = false
    // 画像の上で虫眼鏡を積んでいるか。積んだ分だけ降ろすための控え
    @State private var zoomCursorPushed = false
    // 画像の切り抜きの絵。データから起こすのは一度だけにする
    @State private var image: NSImage?
    // 本文の丈 (組んだままの高さ)。これが上限を越えたら、カードの中で転がす
    @State private var textHeight: CGFloat = 0
    // 転がして末尾まで来たか。来たら下端のぼかしを外す
    @State private var atEnd = false

    // 本文を見せる高さの上限 (およそ十行)。越えた分はカードの中で転がす
    private static let maxTextHeight: CGFloat = 260
    // 画像を見せる高さの上限。縦長の物はここで収める
    private static let maxImageHeight: CGFloat = 360

    private var overflowing: Bool { textHeight > Self.maxTextHeight }

    private var sourceName: String {
        if !clipping.sourceTitle.isEmpty { return clipping.sourceTitle }
        return URL(string: clipping.sourceURL)?.host() ?? clipping.sourceURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if clipping.kind == .text {
                textBody
            } else {
                imageBody
            }

            // 一言メモ。引用符を添えて、斜体で控えめに
            if !clipping.note.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 9))
                        .foregroundColor(Deco.gold)
                    Text(clipping.note)
                        .font(.system(size: 12, design: .serif))
                        .italic()
                        .foregroundColor(Deco.dimGold)
                        .lineLimit(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Rectangle().fill(Deco.faintGold).frame(width: 28, height: 1)

            sourceLine
        }
        // 額縁の内側の罫と四隅の飾りに中身が掛からないよう、少し広めに空ける
        .padding(24)
        .background(Deco.panel)
        .overlay { ScrapFrame(highlighted: hovering || isSelected) }
        // 印。選ぶ構えの間は空の丸も出して、押せば付くことを知らせる
        .overlay(alignment: .topTrailing) {
            if isSelected || selecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isSelected ? Deco.gold : Deco.dimGold)
                    .background(Circle().fill(Deco.panel).padding(1))
                    .offset(x: 7, y: -7)
                    .allowsHitTesting(false)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.15), value: isSelected)
        .animation(.easeOut(duration: 0.15), value: selecting)
        // 額縁や余白の所を押した時。選ぶ構えか ⌘クリックなら印の付け外し
        // (中身の画像・本文・出どころは、それぞれ自分で振り分ける)
        .contentShape(Rectangle())
        .onTapGesture {
            if selecting || NSEvent.modifierFlags.contains(.command) {
                onToggleSelect()
            }
        }
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hovering = h }
        }
        // 外した・下りた等でカードごと消えた時の、カーソルの後始末
        .onDisappear {
            setZoomCursor(false)
            PenthouseCursor.reset()
        }
        .task(id: clipping.id) {
            guard clipping.kind != .text, let data = clipping.imageData else { return }
            image = NSImage(data: data)
        }
        .contextMenu {
            Button("Open Original Page", action: onOpen)
                .disabled(clipping.sourceURL.isEmpty)
            // メモは見る窓の下端で書く
            if clipping.note.isEmpty {
                Button("Add Note…") { openForNote() }
            } else {
                Button("Edit Note…") { openForNote() }
            }
            if clipping.kind == .text {
                Button("Copy Text") {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(clipping.text ?? "", forType: .string)
                }
            } else {
                Button("Copy Image") {
                    guard let image else { return }
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([image])
                }
                .disabled(image == nil)
            }
            Divider()
            Button("Remove from Penthouse", role: .destructive, action: onRemove)
        }
    }

    // 押した時の振り分け。選ぶ構えの間と ⌘クリックは印の付け外し、それ以外は普段の動き
    private func tap(_ normal: () -> Void) {
        if selecting || NSEvent.modifierFlags.contains(.command) {
            onToggleSelect()
        } else {
            normal()
        }
    }

    private func openForNote() {
        setZoomCursor(false)
        onView()
    }

    // 虫眼鏡を積む・降ろす。二重に積んだり、積んでいないのに降ろしたりしない
    private func setZoomCursor(_ on: Bool) {
        if on, !zoomCursorPushed {
            NSCursor.zoomIn.push()
            zoomCursorPushed = true
        } else if !on, zoomCursorPushed {
            NSCursor.pop()
            zoomCursorPushed = false
        }
    }

    // 画像は縦横の比を保ったまま、カードの幅に収める
    @ViewBuilder
    private var imageBody: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: Self.maxImageHeight)
                .contentShape(Rectangle())
                .onTapGesture {
                    tap {
                        // 見る窓が上に被さる。虫眼鏡はここで降ろしておく
                        setZoomCursor(false)
                        onView()
                    }
                }
                // 虫眼鏡は SwiftUI の pointerStyle ではなく AppKit の積み重ねで出す。
                // pointerStyle だと、カードがマウスの下に居るまま消えた時
                // (右クリックで外した時、⌘[ で下りた時) に SwiftUI の中に古い覚えが残り、
                // 空の壁やサイドバーで虫眼鏡が蘇る。積み重ねなら、消える時に
                // onDisappear で必ず降ろせる
                .onHover { setZoomCursor($0) }
                .help("View")
        } else {
            // 起こしている間の場所取り
            Rectangle()
                .fill(Deco.ink.opacity(0.4))
                .frame(height: 120)
        }
    }

    private var textBody: some View {
        VStack(spacing: 0) {
            // 長い切り抜きも省略せずに、カードの中で転がして読めるようにする。
            // 短いものは丈ぴったりで、転がす余地も無い
            ScrollView {
                Text(clipping.text ?? "")
                    .font(.system(size: 14, design: .serif))
                    .lineSpacing(5)
                    .foregroundColor(Deco.cream)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        textHeight = $0
                    }
            }
            .frame(height: min(textHeight, Self.maxTextHeight))
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(overflowing ? .automatic : .never)
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 2
            } action: { _, end in
                atEnd = end
            }
            // 続きがあることを、下端を淡くぼかして知らせる。末尾まで来たら外す
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: overflowing && !atEnd ? 28 : 0)
                }
            }
            .animation(.easeOut(duration: 0.2), value: atEnd)
        }
        // 押せば見る窓で大きく読める (メモもそこで書く)
        .contentShape(Rectangle())
        .onTapGesture {
            tap {
                setZoomCursor(false)
                onView()
            }
        }
        .onHover { setZoomCursor($0) }
        .help("View")
    }

    // 出どころ。押すと元のページへ
    private var sourceLine: some View {
        Button {
            tap {
                // 指を外し、SwiftUI が見届けてから向かう (壁ごと消えるので)
                leaving = true
                PenthouseCursor.afterLeaving(onOpen)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(sourceName)
                    .font(.system(size: 11, design: .serif))
                    .foregroundColor(hovering ? Deco.gold : Deco.dimGold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(clipping.createdAt, format: .dateTime.year().month().day())
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.faintGold)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(leaving ? nil : PointerStyle.link)
        .help(clipping.sourceURL)
    }
}

// MARK: - 見る窓

// 切り抜きを大きく広げて見る、壁の上の窓。下端の欄で一言メモを書く・直す。
// 画像・範囲の写しは、窓に収まる物は元の大きさで、収まらない物はまず窓に合わせて
// 縮めて出し、「Actual Size」で元の大きさにして縦横に転がせる。画像を二度押しでも切り替わる。
// 文字は大きめに組み直して、転がして読む。
// 閉じ方は Esc、外側を押す、× (覗き窓 Peek.swift と同じ)
private struct ClippingViewer: View {
    let clipping: Clipping
    // Esc を拾う窓。押された窓の分だけ閉じる
    let window: NSWindow?
    let onOpen: () -> Void
    let onClose: () -> Void

    @State private var image: NSImage?
    // 元の大きさで見ているか。窓に収まる物は、これに関係なく元の大きさ
    @State private var actualSize = false
    @State private var escMonitor: Any?
    // メモ欄の中身。閉じる時と ↩ で預ける
    @State private var noteText = ""

    // 絵の周りの余白
    private static let inset: CGFloat = 20
    // 見出しの丈 (罫を含む) と、メモ欄の丈 (罫を含む)
    private static let headerHeight: CGFloat = 47
    private static let noteHeight: CGFloat = 49

    private var sourceName: String {
        if !clipping.sourceTitle.isEmpty { return clipping.sourceTitle }
        return URL(string: clipping.sourceURL)?.host() ?? clipping.sourceURL
    }

    var body: some View {
        ZStack {
            // 外側の帳。押せば閉じる
            Deco.ink.opacity(0.78)
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)

            GeometryReader { geo in
                // 見出しとメモ欄の丈を引いた、中身を置ける広さ
                let area = CGSize(width: geo.size.width,
                                  height: max(geo.size.height - Self.headerHeight - Self.noteHeight, 0))
                VStack(spacing: 0) {
                    header(area: area)
                    Rectangle().fill(Deco.faintGold).frame(height: 1)
                    Group {
                        if clipping.kind == .text {
                            textContent
                        } else {
                            picture(in: area)
                        }
                    }
                    .frame(width: area.width, height: area.height)
                    .clipped()
                    Rectangle().fill(Deco.faintGold).frame(height: 1)
                    noteBar
                }
            }
            .background(Deco.ink)
            // 金の二重罫。外は濃く、内は淡く
            .overlay(Rectangle().stroke(Deco.gold, lineWidth: 1))
            .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 1).padding(-5))
            .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
            .padding(.horizontal, 56)
            .padding(.vertical, 40)
        }
        .task(id: clipping.id) {
            image = clipping.imageData.flatMap { NSImage(data: $0) }
        }
        .onAppear {
            noteText = clipping.note
            startEscWatch()
            // 押したカードの虫眼鏡が窓の上に残らないように
            PenthouseCursor.reset()
        }
        .onDisappear {
            stopEscWatch()
            // Esc・外側・× のどれで閉じても、書いた分は預ける
            saveNote()
        }
    }

    // 文字の切り抜き。読みやすい幅に収めて、大きめの明朝で組む。選んでコピーもできる
    private var textContent: some View {
        ScrollView {
            Text(clipping.text ?? "")
                .font(.system(size: 17, design: .serif))
                .lineSpacing(8)
                .foregroundColor(Deco.cream)
                .textSelection(.enabled)
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, 36)
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity)
        }
    }

    // 一言メモの欄
    private var noteBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.quote")
                .font(.system(size: 11))
                .foregroundColor(Deco.dimGold)
            TextField(text: $noteText,
                      prompt: Text("Add a note…").foregroundStyle(Deco.dimGold)) {
                Text("Note")
            }
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: .serif))
            .foregroundColor(Deco.cream)
            .onSubmit(saveNote)
        }
        .padding(.horizontal, 16)
        .frame(height: Self.noteHeight - 1)
        .background(Deco.panel)
    }

    private func saveNote() {
        PenthouseStore.shared.setNote(noteText, for: clipping.id)
    }

    // 窓に合わせた時の倍率。元より大きくはしない
    private func fitScale(_ natural: CGSize, in area: CGSize) -> CGFloat {
        guard natural.width > 0, natural.height > 0 else { return 1 }
        let w = (area.width - Self.inset * 2) / natural.width
        let h = (area.height - Self.inset * 2) / natural.height
        return max(min(w, h, 1), 0.01)
    }

    @ViewBuilder
    private func picture(in area: CGSize) -> some View {
        if let image {
            let natural = image.size
            let fit = fitScale(natural, in: area)
            if actualSize || fit >= 1 {
                // 元の大きさ。はみ出す分は縦横に転がす。収まる物は真ん中に
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: natural.width, height: natural.height)
                        .padding(Self.inset)
                        .frame(minWidth: area.width, minHeight: area.height)
                        .onTapGesture(count: 2) { if fit < 1 { actualSize = false } }
                }
            } else {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: natural.width * fit, height: natural.height * fit)
                    .frame(width: area.width, height: area.height)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { actualSize = true }
            }
        } else {
            Color.clear
        }
    }

    private func header(area: CGSize) -> some View {
        HStack(spacing: 10) {
            // 菱形の点。覗き窓の見出しと同じ意匠
            Image(systemName: "diamond.fill")
                .font(.system(size: 6))
                .foregroundColor(Deco.gold)

            VStack(alignment: .leading, spacing: 1) {
                Text(sourceName)
                    .font(.system(size: 12, design: .serif))
                    .tracking(1)
                    .foregroundColor(Deco.cream)
                    .lineLimit(1)
                Text(clipping.createdAt, format: .dateTime.year().month().day())
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
            }

            Spacer(minLength: 12)

            // 窓に収まらない物だけ、倍率と切り替えを出す
            if let image {
                let fit = fitScale(image.size, in: area)
                if fit < 1 {
                    Text(Double(actualSize ? 1 : fit),
                         format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 11, design: .serif))
                        .monospacedDigit()
                        .foregroundColor(Deco.dimGold)
                    headerButton(actualSize ? "Fit to Window" : "Actual Size",
                                 symbol: actualSize
                                    ? "arrow.down.right.and.arrow.up.left"
                                    : "arrow.up.left.and.arrow.down.right") {
                        actualSize.toggle()
                    }
                }
            }

            if !clipping.sourceURL.isEmpty {
                headerButton("Open Original Page", symbol: "arrow.up.forward.square",
                             action: onOpen)
            }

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
        .frame(height: 46)
        .background(Deco.panel)
    }

    private func headerButton(_ title: LocalizedStringKey, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.system(size: 11, design: .serif))
            .tracking(1)
            .foregroundColor(Deco.gold)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(Rectangle().stroke(Deco.faintGold, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // ── Esc ──
    //
    // 窓が二枚あっても、押された窓の分だけ閉じる
    private func startEscWatch() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53,
                  let window,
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

// MARK: - 切り抜いた知らせ

// 切り抜くと、枠の右上でエレベーターの針が最上階まで振れる。
// 札の下にはメモ欄があり、その場で一言添えられる。
// 触らなければ数秒で消える。欄を押したら、書き終えるまで (↩ か、他所を押すまで) 残る。
// Esc は書きかけを捨てて閉じる。
// 文字盤は ElevatorDial.swift の部品を借りる
struct PenthouseClipBadge: View {
    @ObservedObject var tab: Tab

    @State private var shown = false
    @State private var needle: Double = 0
    @State private var hideTask: Task<Void, Never>?
    // メモを添える相手 (直前に飾った一枚)
    @State private var targetID: UUID?
    @State private var note = ""
    @State private var hovering = false
    @FocusState private var noteFocused: Bool

    // 触らなかった時に札が残る長さ
    private static let lingering: Duration = .seconds(4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ZStack {
                    DialFace()
                        .stroke(Deco.faintGold, lineWidth: 1)
                    DialTicks()
                        .stroke(Deco.dimGold, style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    DialNeedle(value: needle)
                        .stroke(Deco.gold, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    DialHub()
                        .fill(Deco.gold)
                }
                .frame(width: 26, height: 15)
                Text("Hung in the Penthouse")
                    .font(.system(size: 11, design: .serif))
                    .tracking(1)
                    .foregroundColor(Deco.cream)
            }

            HStack(spacing: 6) {
                TextField(text: $note,
                          prompt: Text("Add a note…").foregroundStyle(Deco.dimGold)) {
                    Text("Note")
                }
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.cream)
                .focused($noteFocused)
                .onSubmit(commit)
                .onExitCommand(perform: discard)
                Image(systemName: "return")
                    .font(.system(size: 9))
                    .foregroundColor(Deco.dimGold)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Deco.field)
            .overlay(Rectangle().stroke(noteFocused ? Deco.gold : Deco.faintGold, lineWidth: 1))
        }
        .frame(width: 250, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Deco.panel)
        .overlay(Rectangle().stroke(Deco.gold.opacity(0.6), lineWidth: 1))
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : -6)
        .padding(.top, 14)
        .padding(.trailing, 16)
        // 見えている間だけ触れる。消えている時はページの邪魔をしない
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
        // マウスが乗っている間は消さない
        .onHover { inside in
            hovering = inside
            if inside { hideTask?.cancel() } else { scheduleHide() }
        }
        .onChange(of: noteFocused) { _, focused in
            if focused {
                hideTask?.cancel()
            } else {
                // 他所を押して欄を離れた。書いた分は預けて、すぐ畳む
                saveNote()
                scheduleHide(after: .milliseconds(600))
            }
        }
        .onChange(of: tab.clipSignal) { _, _ in play() }
        // 別のタブへ移るなどで札ごと消える時も、書いた分は預ける
        .onDisappear { saveNote() }
    }

    private func play() {
        // 前の一枚に書きかけのメモがあれば、先に預けておく
        saveNote()
        targetID = tab.lastClipID
        withAnimation(.easeOut(duration: 0.2)) { shown = true }
        // 一階から最上階へ
        withAnimation(.easeInOut(duration: 0.7).delay(0.1)) { needle = 1 }
        scheduleHide()
    }

    // 少し置いて札を畳む。乗っている間・書いている間は畳まない
    private func scheduleHide(after delay: Duration = lingering) {
        hideTask?.cancel()
        guard shown, !hovering, !noteFocused else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            hide()
        }
    }

    private func hide() {
        hideTask?.cancel()
        withAnimation(.easeIn(duration: 0.4)) { shown = false }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            // 見えなくなってから一階へ戻しておく。次の知らせでまた振れるように
            needle = 0
        }
    }

    // ↩：預けて閉じ、ページへ焦点を返す (続けてスペースで送ったりできるように)
    private func commit() {
        saveNote()
        leaveField()
        hide()
    }

    // Esc：書きかけを捨てて閉じる
    private func discard() {
        note = ""
        leaveField()
        hide()
    }

    private func leaveField() {
        noteFocused = false
        tab.webView.window?.makeFirstResponder(tab.webView)
    }

    // 書いた分を、直前に飾った一枚へ預ける。預けたら欄は空にする (二重に預けない)
    private func saveNote() {
        guard let targetID,
              !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        PenthouseStore.shared.setNote(note, for: targetID)
        note = ""
    }
}
