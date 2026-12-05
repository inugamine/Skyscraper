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
//  額縁と並べ替えとメモ (フェーズ3)、
//  PDF と AirDrop (フェーズ4) はまだ無い。保存の器だけは先に用意してある
//

import AppKit
import Combine
import SwiftData
import SwiftUI
import os

// MARK: - 一枚ぶん

enum ClippingKind: String {
    case text, image, snapshot
}

// 切り抜き一枚。
//
// 将来 iCloud で同期する時に困らないよう、CloudKit の決まりに合わせてある：
// 全ての項目に既定値を持たせ、一意制約 (@Attribute(.unique)) は付けない。
// 種類は文字で持つ (enum のまま持つより、述語で絞る時に素直)
@Model
final class Clipping {
    var id: UUID = UUID()
    var kindRaw: String = ClippingKind.text.rawValue
    // kind が text の時の中身
    var text: String?
    // kind が image / snapshot の時の中身 (フェーズ2)。
    // 元ページが消えても残るよう、URL ではなくデータそのものを持つ
    @Attribute(.externalStorage) var imageData: Data?
    var sourceURL: String = ""
    var sourceTitle: String = ""
    var createdAt: Date = Date()
    // 一言メモ (フェーズ3 で書けるようにする)
    var note: String = ""
    // 壁の上での並び順 (フェーズ3)。今は使っていない
    var position: Double = 0

    var kind: ClippingKind {
        get { ClippingKind(rawValue: kindRaw) ?? .text }
        set { kindRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(),
         kind: ClippingKind,
         text: String? = nil,
         imageData: Data? = nil,
         sourceURL: String,
         sourceTitle: String,
         createdAt: Date = Date(),
         note: String = "",
         position: Double = 0) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.text = text
        self.imageData = imageData
        self.sourceURL = sourceURL
        self.sourceTitle = sourceTitle
        self.createdAt = createdAt
        self.note = note
        self.position = position
    }
}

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

    // 新しい順
    @Published private(set) var clippings: [Clipping] = []

    private let container: ModelContainer?
    // init の途中 (container が決まる前) でも書けるよう、型の側に持つ
    private static let logger = Logger(subsystem: "net.live-on.inugamine.Skyscraper",
                                       category: "Penthouse")

    private init() {
        do {
            // cloudKitDatabase は必ず .none にする。
            // 既定の .automatic だと、アプリが CloudKit の権限 (ブックマーク同期用)
            // を持っているのを見て、SwiftData が勝手に iCloud 同期を始めてしまう。
            // 同期は今回やらない (器の形だけ合わせてある)
            let config = ModelConfiguration("Penthouse",
                                            schema: Schema([Clipping.self]),
                                            cloudKitDatabase: .none)
            container = try ModelContainer(for: Clipping.self, configurations: config)
        } catch {
            Self.logger.error("Could not open the Penthouse store: \(error.localizedDescription, privacy: .public)")
            container = nil
        }
        reload()
    }

    private var context: ModelContext? { container?.mainContext }

    // 選んだ文字を一枚飾る。前後の空白だけ落とす (中の改行は組版に要る)
    @discardableResult
    func addText(_ text: String, sourceURL: String, sourceTitle: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let context else { return false }
        context.insert(Clipping(kind: .text, text: trimmed,
                                sourceURL: sourceURL, sourceTitle: sourceTitle))
        return save()
    }

    // 画像を一枚飾る (image は元の画像ファイル、snapshot は写したページの一部)。
    // 中身はそのまま持つ。元ページが消えても残るように
    @discardableResult
    func addImage(_ data: Data, kind: ClippingKind,
                  sourceURL: String, sourceTitle: String) -> Bool {
        guard kind != .text, !data.isEmpty, let context else { return false }
        context.insert(Clipping(kind: kind, imageData: data,
                                sourceURL: sourceURL, sourceTitle: sourceTitle))
        return save()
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
        let descriptor = FetchDescriptor<Clipping>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        clippings = (try? context.fetch(descriptor)) ?? []
    }
}

// MARK: - 最上階の部屋

// タブの上に被せて出す (SplitView.swift の PaneContent)。
// 下りる (⌘[・戻るボタン・案内板) と、下のロビーかページへ戻る
struct PenthouseView: View {
    @ObservedObject var tab: Tab
    @ObservedObject private var store = PenthouseStore.shared

    // 大きく広げて見ている一枚 (画像・範囲の写し)
    @State private var viewing: Clipping?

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
                    wall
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

    // 最初は素直な格子。自由配置と額縁はフェーズ3
    private var wall: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 340),
                                     spacing: 22, alignment: .top)],
                  spacing: 22) {
            ForEach(store.clippings) { clipping in
                ClippingCard(clipping: clipping,
                             onOpen: { open(clipping) },
                             onView: { viewing = clipping },
                             onRemove: { remove(clipping) })
            }
        }
        .frame(maxWidth: 1100)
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

    // 元のページへ。このタブで開くので、そのまま下の階へ降りる
    private func open(_ clipping: Clipping) {
        guard !clipping.sourceURL.isEmpty else { return }
        tab.urlText = clipping.sourceURL
        tab.load()
    }

    private func remove(_ clipping: Clipping) {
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

// 文字の切り抜き一枚。カード風に明朝 (セリフ) で組む
private struct ClippingCard: View {
    let clipping: Clipping
    let onOpen: () -> Void
    // 画像を押した時。見る窓で大きく広げる
    let onView: () -> Void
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

            Rectangle().fill(Deco.faintGold).frame(width: 28, height: 1)

            sourceLine
        }
        .padding(18)
        .background(Deco.panel)
        .overlay(
            Rectangle().stroke(Deco.gold.opacity(hovering ? 0.75 : 0.35), lineWidth: 1)
        )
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
                    // 見る窓が上に被さる。虫眼鏡はここで降ろしておく
                    setZoomCursor(false)
                    onView()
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
    }

    // 出どころ。押すと元のページへ
    private var sourceLine: some View {
        Button {
            // 指を外し、SwiftUI が見届けてから向かう (壁ごと消えるので)
            leaving = true
            PenthouseCursor.afterLeaving(onOpen)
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

// 画像・範囲の写しを大きく広げて見る、壁の上の窓。
// 窓に収まる物は元の大きさで、収まらない物はまず窓に合わせて縮めて出し、
// 「Actual Size」で元の大きさにして縦横に転がせる。画像を二度押しでも切り替わる。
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

    // 絵の周りの余白
    private static let inset: CGFloat = 20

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
                // 見出しの丈 (罫を含む) を引いた、絵を置ける広さ
                let area = CGSize(width: geo.size.width, height: max(geo.size.height - 47, 0))
                VStack(spacing: 0) {
                    header(area: area)
                    Rectangle().fill(Deco.faintGold).frame(height: 1)
                    picture(in: area)
                        .frame(width: area.width, height: area.height)
                        .clipped()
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
            startEscWatch()
            // 押したカードの虫眼鏡が窓の上に残らないように
            PenthouseCursor.reset()
        }
        .onDisappear(perform: stopEscWatch)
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

// 切り抜くと、枠の右上でエレベーターの針が最上階まで振れて消える。
// 文字盤は ElevatorDial.swift の部品を借りる
struct PenthouseClipBadge: View {
    @ObservedObject var tab: Tab

    @State private var shown = false
    @State private var needle: Double = 0
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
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
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Deco.panel)
        .overlay(Rectangle().stroke(Deco.gold.opacity(0.6), lineWidth: 1))
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : -6)
        .padding(.top, 14)
        .padding(.trailing, 16)
        .allowsHitTesting(false)
        .accessibilityHidden(!shown)
        .onChange(of: tab.clipSignal) { _, _ in play() }
    }

    private func play() {
        hideTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { shown = true }
        // 一階から最上階へ
        withAnimation(.easeInOut(duration: 0.7).delay(0.1)) { needle = 1 }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.4)) { shown = false }
            try? await Task.sleep(for: .seconds(0.45))
            guard !Task.isCancelled else { return }
            // 見えなくなってから一階へ戻しておく。次の知らせでまた振れるように
            needle = 0
        }
    }
}
