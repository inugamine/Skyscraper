//
//  PenthouseExport.swift
//  Skyscraper
//
//  ペントハウスのフェーズ4：壁を PDF にして持ち出す。
//
//  ・「Export PDF…」：保存先を訊いて書き出す
//  ・「Share…」：PDF を一時の置き場に作り、共有の盤 (AirDrop・メール・メモ…) に渡す
//
//  中身は表紙と、スクラップ一枚ずつ一ページ (A4 縦)。
//  長い文字のスクラップは、収まらない分を次のページへ送る。
//  メモ・出どころ・日付は、そのスクラップの最後のページの足元に載せる。
//  色は今のカラーテーマのまま (壁で見ているのと同じ姿で持ち出す)。
//
//  ページは SwiftUI で組み、ImageRenderer で PDF の文脈へ描く
//

import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum PenthouseExport {
    // A4 縦 (ポイント)
    static let pageSize = CGSize(width: 595, height: 842)
    // ページの縁から中身までの余白
    static let margin: CGFloat = 64
    // 中身の下に取っておく、メモ・出どころ・ページ番号の場所
    static let footerReserve: CGFloat = 170

    static var contentSize: CGSize {
        CGSize(width: pageSize.width - margin * 2,
               height: pageSize.height - margin * 2 - footerReserve)
    }

    // ── 書き出す ──

    static func savePDF(_ clippings: [Clipping]) {
        guard !clippings.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName()
        panel.message = String(localized: "Choose where to save the Penthouse PDF.")
        panel.prompt = String(localized: "Export")
        guard panel.runModal() == .OK, let file = panel.url else { return }

        guard let data = pdfData(for: clippings) else {
            fail(nil)
            return
        }
        do {
            try data.write(to: file, options: .atomic)
        } catch {
            fail(error)
        }
    }

    // ── 共有 (AirDrop など) ──
    //
    // 一時の置き場に PDF を作って、共有の盤に渡す。
    // 置き場は毎回作り直す (前の分を残しておく理由が無い)
    static func share(_ clippings: [Clipping], from anchor: NSView?) {
        guard !clippings.isEmpty, let anchor else { return }
        guard let data = pdfData(for: clippings) else {
            fail(nil)
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PenthouseShare", isDirectory: true)
        let file = folder.appendingPathComponent(suggestedName())
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            fail(error)
            return
        }
        let picker = NSSharingServicePicker(items: [file])
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    private static func fail(_ error: Error?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "The PDF could not be created.")
        if let error { alert.informativeText = error.localizedDescription }
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    // 名前に日付を入れる。和暦の設定でも綴りが崩れないよう en_US_POSIX に固定
    // (BookmarkExport と同じ)
    private static func suggestedName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "Penthouse \(formatter.string(from: Date())).pdf"
    }

    // ── PDF を組む ──

    static func pdfData(for clippings: [Clipping]) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }

        var pageNumber = 0
        func addPage<V: View>(_ view: V) {
            let renderer = ImageRenderer(
                content: view.frame(width: pageSize.width, height: pageSize.height)
            )
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }

        addPage(PenthouseCoverPage(date: Date()))

        for clipping in clippings {
            switch clipping.kind {
            case .text:
                let chunks = textPages(clipping.text ?? "")
                for (index, chunk) in chunks.enumerated() {
                    pageNumber += 1
                    let isLast = index == chunks.count - 1
                    addPage(PenthouseScrapPage(clipping: clipping,
                                               text: chunk,
                                               image: nil,
                                               showsFooter: isLast,
                                               continues: !isLast,
                                               pageNumber: pageNumber))
                }
            case .image, .snapshot:
                pageNumber += 1
                let image = clipping.imageData.flatMap { NSImage(data: $0) }
                addPage(PenthouseScrapPage(clipping: clipping,
                                           text: nil,
                                           image: image,
                                           showsFooter: true,
                                           continues: false,
                                           pageNumber: pageNumber))
            }
        }

        pdf.closePDF()
        return data as Data
    }

    // 本文の組み。ページの文字とここで測る文字を揃えておく
    static let textSize: CGFloat = 13
    static let textLineSpacing: CGFloat = 7

    // 長い本文を、一ページに収まる分ずつに切り分ける。
    // TextKit で実際に組んで、器 (一ページぶんの広さ) に入った所までを一切れにする。
    // SwiftUI の組みと寸分違わずとはいかないので、器は一割低くして余裕を持たせる
    static func textPages(_ text: String) -> [String] {
        guard !text.isEmpty else { return [""] }
        let font = serifFont(size: textSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = textLineSpacing
        let storage = NSTextStorage(string: text,
                                    attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)

        let box = CGSize(width: contentSize.width, height: contentSize.height * 0.9)
        var pages: [String] = []
        var consumed = 0
        // 一切れも入らない (器が小さすぎる) 時に止まらなくならないよう、上限を置く
        while consumed < storage.length, pages.count < 500 {
            let container = NSTextContainer(size: box)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let glyphs = layout.glyphRange(for: container)
            guard glyphs.length > 0 else { break }
            let chars = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let piece = (text as NSString).substring(with: chars)
            pages.append(piece.trimmingCharacters(in: .whitespacesAndNewlines))
            consumed = NSMaxRange(chars)
        }
        return pages.isEmpty ? [text] : pages
    }

    // .system(design: .serif) と同じ書体を AppKit 側で取る
    static func serifFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size)
        if let descriptor = base.fontDescriptor.withDesign(.serif),
           let font = NSFont(descriptor: descriptor, size: size) {
            return font
        }
        return base
    }
}

// MARK: - 表紙

private struct PenthouseCoverPage: View {
    let date: Date

    var body: some View {
        ZStack {
            Deco.ink
            LobbyFrame()

            VStack(spacing: 26) {
                Spacer()
                ZStack(alignment: .bottom) {
                    Sunburst(rays: 9, arcRatios: [])
                        .stroke(LinearGradient(colors: [Deco.gold.opacity(0.5), Deco.gold.opacity(0)],
                                               startPoint: .bottom, endPoint: .top),
                                lineWidth: 0.8)
                        .frame(width: 330, height: 150)
                    SkyscraperMark()
                }
                VStack(spacing: 12) {
                    Text("PENTHOUSE")
                        .font(.system(size: 30, design: .serif))
                        .tracking(10)
                        .foregroundColor(Deco.cream)
                    HStack(spacing: 10) {
                        Rectangle().fill(Deco.faintGold).frame(width: 60, height: 1)
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 6))
                            .foregroundColor(Deco.gold)
                        Rectangle().fill(Deco.faintGold).frame(width: 60, height: 1)
                    }
                    Text("THE TOP FLOOR")
                        .font(.system(size: 11, design: .serif))
                        .tracking(4)
                        .foregroundColor(Deco.faintGold)
                }
                Spacer()
                Text(date, format: .dateTime.year().month().day())
                    .font(.system(size: 11, design: .serif))
                    .tracking(2)
                    .foregroundColor(Deco.dimGold)
                LobbyBottomFan()
                    .padding(.bottom, 44)
            }
        }
    }
}

// MARK: - スクラップ一枚のページ

private struct PenthouseScrapPage: View {
    let clipping: Clipping
    // 文字のスクラップなら、このページに載せる一切れ
    let text: String?
    // 画像・範囲の写しなら、その絵
    let image: NSImage?
    // メモ・出どころ・日付を載せるか (スクラップの最後のページだけ)
    let showsFooter: Bool
    // 次のページへ続くか
    let continues: Bool
    let pageNumber: Int

    private var sourceName: String {
        if !clipping.sourceTitle.isEmpty { return clipping.sourceTitle }
        return URL(string: clipping.sourceURL)?.host() ?? clipping.sourceURL
    }

    var body: some View {
        let content = PenthouseExport.contentSize
        ZStack {
            Deco.ink
            ScrapFrame(highlighted: false, innerInset: 8, corner: 28)
                .padding(28)

            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(maxWidth: content.width, maxHeight: content.height)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(text ?? "")
                            .font(.system(size: PenthouseExport.textSize, design: .serif))
                            .lineSpacing(PenthouseExport.textLineSpacing)
                            .foregroundColor(Deco.cream)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(width: content.width, height: content.height, alignment: .top)

                VStack(alignment: .leading, spacing: 10) {
                    if continues {
                        Text("Continued on the next page")
                            .font(.system(size: 9, design: .serif))
                            .italic()
                            .foregroundColor(Deco.dimGold)
                    }
                    if showsFooter {
                        if !clipping.note.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "text.quote")
                                    .font(.system(size: 9))
                                    .foregroundColor(Deco.gold)
                                Text(clipping.note)
                                    .font(.system(size: 11, design: .serif))
                                    .italic()
                                    .foregroundColor(Deco.dimGold)
                                    .lineLimit(3)
                            }
                        }
                        Rectangle().fill(Deco.faintGold).frame(width: 28, height: 1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sourceName)
                                .font(.system(size: 10, design: .serif))
                                .foregroundColor(Deco.dimGold)
                                .lineLimit(1)
                            if !clipping.sourceURL.isEmpty {
                                Text(clipping.sourceURL)
                                    .font(.system(size: 8, design: .serif))
                                    .foregroundColor(Deco.faintGold)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Text(clipping.createdAt, format: .dateTime.year().month().day())
                                .font(.system(size: 8, design: .serif))
                                .foregroundColor(Deco.faintGold)
                        }
                    }
                    Spacer(minLength: 0)
                    // ページ番号 (表紙は数えない)
                    HStack(spacing: 6) {
                        Spacer()
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 4))
                            .foregroundColor(Deco.gold)
                        Text(pageNumber, format: .number)
                            .font(.system(size: 9, design: .serif))
                            .foregroundColor(Deco.dimGold)
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 4))
                            .foregroundColor(Deco.gold)
                        Spacer()
                    }
                }
                .padding(.top, 18)
                .frame(width: content.width, height: PenthouseExport.footerReserve, alignment: .top)
            }
            .padding(PenthouseExport.margin)
        }
    }
}

// MARK: - 共有の盤の足場

// NSSharingServicePicker は「どの NSView から出すか」を要る。
// SwiftUI のボタンの裏に透明な NSView を敷いて、その場所を覚えておく
@MainActor
final class PenthouseShareAnchor: ObservableObject {
    weak var view: NSView?
}

struct PenthouseShareAnchorView: NSViewRepresentable {
    let anchor: PenthouseShareAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        anchor.view = nsView
    }
}
