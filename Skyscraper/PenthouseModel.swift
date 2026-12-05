//
//  PenthouseModel.swift
//  Skyscraper
//
//  ペントハウスの切り抜き一枚ぶんの型と、保存先 (iCloud と同期する SwiftData) の設定。
//
//  ── Mezzanine と同じ壁を見るために ──
//  このファイルは Skyscraper の他の部品に一切頼らない (Foundation と SwiftData だけ)。
//  Mezzanine (iPad) にはこのファイルを一字も変えずに持っていけば、同じ iCloud の箱を
//  読み書きして同じ壁が並ぶ。型の名前・項目の名前と型・既定値は、CloudKit 側の記録の形
//  (CD_Clipping) そのものなので、片方だけ変えると同期が壊れる。変える時は両方同時に。
//
//  Mezzanine 側で要るもの：
//  ・iCloud (CloudKit) の capability と、コンテナ iCloud.net.live-on.inugamine.Skyscraper
//  ・Background Modes の Remote notifications (他の端末の変更を早く受け取るため)
//
//  ── CloudKit の決まり ──
//  全ての項目に既定値を持たせ、一意制約 (@Attribute(.unique)) と必須の関連は持たない。
//  項目を足すのは構わない (既定値付きで)。消す・名前を変える・型を変えるのは、
//  本番のスキーマに残り続けるので実質できない
//

import Foundation
import SwiftData

enum ClippingKind: String {
    case text, image, snapshot
}

// 切り抜き一枚。種類は文字で持つ (enum のまま持つより、述語で絞る時に素直)
@Model
final class Clipping {
    var id: UUID = UUID()
    var kindRaw: String = ClippingKind.text.rawValue
    // kind が text の時の中身
    var text: String?
    // kind が image / snapshot の時の中身。
    // 元ページが消えても残るよう、URL ではなくデータそのものを持つ。
    // 大きいので本体の外に置く (CloudKit では CKAsset になる)
    @Attribute(.externalStorage) var imageData: Data?
    var sourceURL: String = ""
    var sourceTitle: String = ""
    var createdAt: Date = Date()
    // 一言メモ
    var note: String = ""
    // 壁の上での並び順。小さい順に並べる。同じ値の間は新しい順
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

// 保存先の設定。Skyscraper と Mezzanine で同じ物を使う
enum PenthouseSchema {
    // ブックマーク・タブの同期と同じ箱。SwiftData は自分専用の区画
    // (com.apple.coredata.cloudkit.zone) を作るので、ブックマークの記録とは混ざらない
    static let containerID = "iCloud.net.live-on.inugamine.Skyscraper"

    static func configuration() -> ModelConfiguration {
        ModelConfiguration("Penthouse",
                           schema: Schema([Clipping.self]),
                           cloudKitDatabase: .private(containerID))
    }
}
