//
//  Penthouse.swift
//  Skyscraper
//
//  ペントハウス (スクラップブック)。閲覧中のページから好きな部分を切り抜き、
//  最上階の壁に飾って眺める。下の階 (普段のブラウジング) は調べる場所、
//  ここは好きなものを集めて楽しむ場所。
//
//  フェーズ1 で持っているもの：
//  ・右クリックの「Penthouse に飾る」で、選んだ文字を元ページの URL・題と一緒に保存
//  ・切り抜いた直後に、枠の隅でエレベーターの針が最上階を指す
//  ・一覧 (タブの上に被せて出す。下のロビーやページは生きたまま)
//  ・入口はロビーのビルのてっぺんと、館内案内板 (⌥⌘K) の 3F
//
//  画像・範囲のスナップショット (フェーズ2)、額縁と並べ替えとメモ (フェーズ3)、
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
        .animation(.easeOut(duration: 0.25), value: removed == nil)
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
                             onRemove: { remove(clipping) })
            }
        }
        .frame(maxWidth: 1100)
    }

    @ViewBuilder
    private var undoBar: some View {
        if removed != nil {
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
    let onRemove: () -> Void

    @State private var hovering = false
    // 本文の丈 (組んだままの高さ)。これが上限を越えたら、カードの中で転がす
    @State private var textHeight: CGFloat = 0
    // 転がして末尾まで来たか。来たら下端のぼかしを外す
    @State private var atEnd = false

    // 本文を見せる高さの上限 (およそ十行)。越えた分はカードの中で転がす
    private static let maxTextHeight: CGFloat = 260

    private var overflowing: Bool { textHeight > Self.maxTextHeight }

    private var sourceName: String {
        if !clipping.sourceTitle.isEmpty { return clipping.sourceTitle }
        return URL(string: clipping.sourceURL)?.host() ?? clipping.sourceURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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

            Rectangle().fill(Deco.faintGold).frame(width: 28, height: 1)

            // 出どころ。押すと元のページへ
            Button(action: onOpen) {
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
            .pointerStyle(.link)
            .help(clipping.sourceURL)
        }
        .padding(18)
        .background(Deco.panel)
        .overlay(
            Rectangle().stroke(Deco.gold.opacity(hovering ? 0.75 : 0.35), lineWidth: 1)
        )
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hovering = h }
        }
        .contextMenu {
            Button("Open Original Page", action: onOpen)
                .disabled(clipping.sourceURL.isEmpty)
            Button("Copy Text") {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(clipping.text ?? "", forType: .string)
            }
            Divider()
            Button("Remove from Penthouse", role: .destructive, action: onRemove)
        }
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
