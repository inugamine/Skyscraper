//
//  SettingsView.swift
//  Skyscraper
//
//  設定画面 (⌘, で開く)。
//
//  項目が増えて縦一枚では画面の小さい Mac で下がはみ出すようになったので、
//  「一般」「プライバシー」「ライセンス」の三枚に分けて、
//  それぞれの中を巻物 (ScrollView) にしてある。
//  窓の高さは中身に関係なく固定で、伸びるのは中の巻物だけ。
//

import SwiftUI
import Foundation

struct SettingsView: View {
    @ObservedObject var updater: Updater
    // ブックマークの持ち主。同期の入り切りを伝えるためだけに受け取る
    let bookmarks: BookmarkStore
    @StateObject private var privacy = PrivacyManager()
    @AppStorage(TabManager.restoreSessionKey) private var restoresSession = true
    @AppStorage(SleepBlocker.enabledKey) private var preventsSleepDuringVideo = true
    @AppStorage(BookmarkSync.enabledKey) private var syncsBookmarks = true
    @AppStorage(TabSync.enabledKey) private var syncsTabs = true
    @AppStorage(TabManager.autoUnloadKey) private var autoUnloadMinutes = 30
    @AppStorage(HTTPSFirstStore.enabledKey) private var prefersHTTPS = true
    @AppStorage(CleanLink.enabledKey) private var cleansLinks = true
    @AppStorage(GeolocationStore.enabledKey) private var allowsLocation = true
    @AppStorage(CloseWindowConfirmation.enabledKey) private var confirmsWindowClose = true
    @AppStorage(Theodore.enabledKey) private var theodoreEnabled = false
    @State private var showingPasswords = false
    @State private var showingExtensions = false
    @State private var pane: Pane = .general

    // ── 既定のブラウザ ──
    // 見張る仕組みが無い（LaunchServices は変化を知らせてこない）ので、
    // 盤を開いた時と申し出た後に自分で見に行く
    @State private var isDefaultBrowser = false
    @State private var currentBrowserName: String?
    @State private var defaultBrowserError: String?

    // ── 頁 ──
    //
    // SwiftUI に Section という型が既に居るので、そちらとぶつからない名前にする
    private enum Pane: String, CaseIterable, Identifiable {
        case general, privacy, licenses

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .general:  "General"
            case .privacy:  "Privacy"
            case .licenses: "Licenses"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            paneBar

            // ── 中身 ──
            //
            // 頁を切り替えた時に前の頁の巻き位置が残らないよう、
            // .id で「別の中身になった」と伝えて巻き直させる
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch pane {
                    case .general:  generalPane
                    case .privacy:  privacyPane
                    case .licenses: licensePane
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 24)
                .id(pane)
            }
            .frame(maxHeight: .infinity)

            footer
        }
        .frame(width: 520, height: 580)
        .background(Deco.ink)
        .preferredColorScheme(Deco.scheme)
        .animation(.easeInOut(duration: 0.2), value: privacy.lastClearedMessage)
        .sheet(isPresented: $showingPasswords) {
            PasswordListView()
        }
        .sheet(isPresented: $showingExtensions) {
            WebExtensionListView()
        }
        // 確認ダイアログ
        .confirmationDialog(
            privacy.pendingScope?.title ?? "",
            isPresented: Binding(
                get: { privacy.pendingScope != nil },
                set: { if !$0 { privacy.pendingScope = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let scope = privacy.pendingScope {
                Button(scope.title, role: .destructive) {
                    Task { await privacy.performClear(scope) }
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            if let scope = privacy.pendingScope {
                Text(scope.confirmMessage)
            }
        }
    }

    // ══════════════════════════════════════════════
    //  頁の見出し（六角形の札を横に並べる）
    // ══════════════════════════════════════════════

    private var paneBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Pane.allCases) { item in
                    let isCurrent = (item == pane)

                    Button {
                        pane = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 11, design: .serif))
                            .tracking(2)
                            .foregroundColor(isCurrent ? Deco.ink : Deco.gold)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Hexagon(inset: 7).fill(isCurrent ? Deco.gold : Color.clear))
                            .overlay(Hexagon(inset: 7).stroke(isCurrent ? Deco.gold : Deco.faintGold, lineWidth: 1))
                            .contentShape(Hexagon(inset: 7))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Zigzag(teeth: 26)
                .stroke(Deco.faintGold, lineWidth: 1)
                .frame(height: 5)
                .padding(.horizontal, 24)
        }
    }

    // ══════════════════════════════════════════════
    //  既定のブラウザ
    // ══════════════════════════════════════════════

    // 他のアプリからのリンクをこちらで受けるかの申し出。
    //
    // 外から NSWorkspace を叩いても macOS は通さない——
    // アプリ自身が申し出て、利用者が確認ダイアログで承諾する形しか無い。
    // だからこの口は盤の中に置く必要がある
    private var defaultBrowserSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Default Browser")

            VStack(alignment: .leading, spacing: 3) {
                if isDefaultBrowser {
                    Text("Skyscraper is your default browser.")
                        .font(.system(size: 12, design: .serif))
                        .foregroundColor(Deco.cream)
                } else {
                    Text("Open links from other apps in Skyscraper")
                        .font(.system(size: 12, design: .serif))
                        .foregroundColor(Deco.cream)
                    if let name = currentBrowserName {
                        Text("Links currently open in \(name).")
                            .font(.system(size: 10, design: .serif))
                            .foregroundColor(Deco.dimGold)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // 断られた場合もここに出る。
                // 利用者の判断なので失敗では無いが、
                // 押して何も起きないよりは理由が見えた方がいい
                if let defaultBrowserError {
                    Text(verbatim: defaultBrowserError)
                        .font(.system(size: 10, design: .serif))
                        .foregroundColor(Deco.rust)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }

            if !isDefaultBrowser {
                Button {
                    Task { await requestDefaultBrowser() }
                } label: {
                    Text("Make Default")
                        .font(.system(size: 11, design: .serif))
                        .tracking(1)
                        .foregroundColor(Deco.gold)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .overlay(Hexagon(inset: 5).stroke(Deco.faintGold, lineWidth: 1))
                        .contentShape(Hexagon(inset: 5))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 22)
        .task { refreshDefaultBrowser() }
    }

    private func refreshDefaultBrowser() {
        isDefaultBrowser = DefaultBrowser.isCurrent
        currentBrowserName = isDefaultBrowser ? nil : DefaultBrowser.currentName
    }

    private func requestDefaultBrowser() async {
        defaultBrowserError = nil
        if let error = await DefaultBrowser.request() {
            // 画面には読める一行だけを出し、
            // 下に埋まっている本当の理由は控えへ回す
            defaultBrowserError = error.localizedDescription
            print("Default browser request failed: \(error)")
        }
        refreshDefaultBrowser()
    }

    // ══════════════════════════════════════════════
    //  足元（版数と権利表示）
    // ══════════════════════════════════════════════

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Zigzag(teeth: 26)
                .stroke(Deco.faintGold, lineWidth: 1)
                .frame(height: 5)
                .padding(.bottom, 10)

            HStack(spacing: 12) {
                Text(verbatim: Self.versionLine)
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)

                Spacer()

                Text(verbatim: "© 2026 inugamine — Apache License 2.0")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    // ══════════════════════════════════════════════
    //  一般
    // ══════════════════════════════════════════════

    @ViewBuilder
    private var generalPane: some View {

        // ══ 外観 ══
        sectionHeader("Appearance")

        // ── 配色 ──
        //
        // 押した瞬間に全ての窓が塗り変わる (仕組みは Theme.swift)。
        // 確認や「適用」の札は置かない——気に入らなければもう一方を押せば戻る
        VStack(alignment: .leading, spacing: 8) {
            Text("Color theme")
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.cream)

            HStack(spacing: 10) {
                ForEach(DecoTheme.allCases) { theme in
                    themeChip(theme)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 22)

        // ══ 既定のブラウザ ══
        defaultBrowserSection

        // ══ アップデート ══
        sectionHeader("Updates")

        // ── 自動確認 ──
        Toggle(isOn: $updater.automaticallyChecksForUpdates) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Automatically check for updates")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Skyscraper will periodically look for new versions.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 14)

        // ── 自動ダウンロード ──
        Toggle(isOn: $updater.automaticallyDownloadsUpdates) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Automatically download updates")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(updater.automaticallyChecksForUpdates ? Deco.cream : Deco.faintGold)
                Text("New versions will be downloaded and installed without asking.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(updater.automaticallyChecksForUpdates ? Deco.dimGold : Deco.faintGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .disabled(!updater.automaticallyChecksForUpdates)
        .padding(.bottom, 22)

        // ══ 再生 ══
        sectionHeader("Playback")

        // ── 動画中のスリープ抑制 ──
        Toggle(isOn: $preventsSleepDuringVideo) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Keep the display awake during video")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("The screen saver and display sleep are held off while a video is playing.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)

        // ══ iCloud ══
        sectionHeader("iCloud")

        // ── ブックマークの持ち回り ──
        //
        // iCloud に入っていない人の所では、これを入れても
        // 何も起きない (BookmarkSync が黙って見送る)。
        // それでも札を出すのは、入っている上で
        //「この Mac では持ち回したくない」人の逃げ道になるから
        Toggle(isOn: $syncsBookmarks) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Sync bookmarks across your Macs")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Bookmarks are saved to your iCloud account. If the content differs across multiple Macs, the content from the Mac where the changes were last made takes precedence.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)
        .onChange(of: syncsBookmarks) { _, _ in
            // 入れ直した直後は、手元と向こうが食い違っている見込みが高い。
            // 切られた時は待ちの列を破棄させる
            bookmarks.syncSettingChanged()
        }

        // ── 開いているタブの見せ合い ── (TabSync.swift)
        Toggle(isOn: $syncsTabs) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Share open tabs across your Macs")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("The titles and addresses of your open tabs are saved to your iCloud account, and the tabs open on your other Macs appear in the lobby. Tabs in private windows are never shared.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)
        .onChange(of: syncsTabs) { _, _ in
            // 切った時はこの Mac の分を iCloud から消す
            TabSync.shared.settingChanged()
        }

        // ══ タブ ══
        sectionHeader("Tabs")

        // ── ⇧⌘W の確認 ──
        //
        // 盤の「次回から確認しない」はこの入り切りを倒すだけだ。
        // 専用の「リセット」の札を置かず、ここを入れ直せば元に戻る
        Toggle(isOn: $confirmsWindowClose) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Ask before closing a window")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("When ⇧⌘W would close open tabs, Skyscraper asks first. Turn this back on after choosing “Don't ask again” to be asked again.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 14)

        // ── 未使用タブの解放 ──
        //
        // 入り切りではなく選択式なのは、この仕掛けの価値が
        // 「やるかやらないか」ではなく「どれだけ待つか」にあるから。
        // 短くすればメモリは返るが、書きかけのフォームを失う危険も上がる
        VStack(alignment: .leading, spacing: 8) {
            Text("Unload unused tabs")
                .font(.system(size: 12, design: .serif))
                .foregroundColor(Deco.cream)

            HStack(alignment: .top, spacing: 12) {
                Menu {
                    ForEach(Self.unloadChoices, id: \.self) { minutes in
                        Button {
                            autoUnloadMinutes = minutes
                        } label: {
                            if minutes == autoUnloadMinutes {
                                Label {
                                    Text(Self.unloadLabel(minutes))
                                } icon: {
                                    Image(systemName: "checkmark")
                                }
                            } else {
                                Text(Self.unloadLabel(minutes))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(Self.unloadLabel(autoUnloadMinutes))
                            .font(.system(size: 11, design: .serif))
                            .tracking(1)
                            .foregroundColor(Deco.gold)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8))
                            .foregroundColor(Deco.dimGold)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .overlay(Hexagon(inset: 6).stroke(Deco.faintGold, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                Text("Tabs you have not looked at for a while give up their contents and free the memory they were holding. They load again when you select them, with the scroll position and history intact. Anything typed into a form is lost.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 22)

        // ══ セオドア ══ (Theodore.swift)
        sectionHeader("Theodore")

        // ── 館内案内板のエレベーターボーイ ──
        //
        // 既定は切。Skyscraper は、頼まれもしないのに動く AI を載せない。
        // 入れても、セオドアが動くのは案内板で頼まれた時だけだ。
        // Apple Intelligence が使えない Mac では入れられない (注記を出す)
        Toggle(isOn: $theodoreEnabled) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Ask Theodore in the Directory")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Theodore, the elevator attendant, takes requests typed into the Directory (⌥⌘K): closing tabs, opening bookmarks, reopening closed tabs and working the current tab. Requests are understood on this Mac with Apple Intelligence and are never sent anywhere.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
                if !Theodore.isModelReady {
                    Text("Apple Intelligence is turned off or not available on this Mac.")
                        .font(.system(size: 10, design: .serif))
                        .foregroundColor(Deco.faintGold)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .disabled(!Theodore.isModelReady)
        .padding(.bottom, 22)

        // ══ 拡張機能 ══
        sectionHeader("Extensions")

        actionRow("Manage Extensions…", note: Self.extensionSummary) {
            showingExtensions = true
        }
        .padding(.bottom, 22)

        // ══ プロファイル ══
        // 中身は Profile.swift にある。見出しだけこちらで付ける
        sectionHeader("Profiles")

        ProfileSettingsSection()
    }

    // ══════════════════════════════════════════════
    //  プライバシー
    // ══════════════════════════════════════════════

    @ViewBuilder
    private var privacyPane: some View {

        // ══ セッション ══
        sectionHeader("Session")

        // ── セッション復元 ──
        // 既存のトグルと向きを揃え、「オンにすると何が起きるか」で書く。
        // 「保存しない」にするとオン＝しないの二重否定になる
        Toggle(isOn: $restoresSession) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Reopen tabs on next launch")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Tab addresses are saved on quit. Turning this off also disables recovery after a crash.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)
        .onChange(of: restoresSession) { _, enabled in
            // 切られた瞬間に保存済みのタブ一覧を消す。
            // 次の保存まで待つと、その間ディスクに残り続けてしまう
            if !enabled { TabManager.forgetSavedSession() }
        }

        // ══ 接続 ══
        sectionHeader("Connection")

        // ── https 優先 ──
        //
        // 切られる道を残してあるのは、手元の機械や古い機器の盤を
        // 叩く人が居るからだ。除外は入れてあるが、拾い切れない
        Toggle(isOn: $prefersHTTPS) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Try https first")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Addresses written as http are tried over https first. If the server does not answer securely, Skyscraper asks before falling back. Servers on your own machine and local network are left alone.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)

        // ══ リンク ══
        sectionHeader("Links")

        // ── 追跡用の札を剥がす ── (CleanLink.swift)
        //
        // 切った時に止まるのは「開く時」だけ。
        // 右クリックと ⇧⌘C のコピーは、頼まれた時しか動かないので残す
        Toggle(isOn: $cleansLinks) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Remove tracking from links")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Tags such as utm_ and fbclid, which only report where you came from, are removed when a page is opened. The page itself is not changed. Copy Clean Link works either way.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)

        // ══ 位置情報 ══
        sectionHeader("Location")

        // ── 現在地を許すか ──
        //
        // これは非常停止装置だ。普段はサイトごとに訊くので、
        // ここを切る必要は無い——切った場合は一律で断る。
        // 既定を入にしてあるのは、切った状態を既定にすると
        // 「壊れてるのか仕様なのか」が利用者から見分けられないから。
        // カメラ・マイクも同じ作法で取り扱っている
        Toggle(isOn: $allowsLocation) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Let sites ask for your location")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(Deco.cream)
                Text("Skyscraper asks you before any site is told where you are, and remembers your answer for that site. Turning this off refuses every site without asking. Your location never leaves your Mac unless you allow it.")
                    .font(.system(size: 10, design: .serif))
                    .foregroundColor(Deco.dimGold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(Deco.gold)
        .padding(.bottom, 22)

        // ══ 閲覧データ ══
        sectionHeader("Browsing Data")

        VStack(alignment: .leading, spacing: 10) {
            clearButton(.cache,
                        note: "Removes cached files. Sign-ins are kept.")
            clearButton(.cookies,
                        note: "Removes cookies. You will be signed out of most sites.")
            clearButton(.all,
                        note: "Removes cache, cookies and local storage.")

            // リーダーのしおり (と読み終わりの扇の印) を全部忘れる。
            // 数は描き直しの度に数え直す (消した後は「完了の一言」が出るので、その時に 0 になる)
            actionRow("Clear Reading Positions",
                      note: "Reader remembers where you stopped in \(ReadingMarks.count) articles. Finished marks are cleared too.") {
                privacy.resetReadingMarks()
            }
        }
        .padding(.bottom, 22)

        // ══ パスワード ══
        sectionHeader("Passwords")

        VStack(alignment: .leading, spacing: 10) {
            // 預かっているログイン情報の一覧
            actionRow("Saved Passwords…",
                      note: "Kept in the macOS keychain, not in a file of our own.") {
                showingPasswords = true
            }

            // 「このサイトでは訊かない」の記憶を忘れる
            actionRow("Reset Password Prompts",
                      note: "Sites you told Skyscraper to stop asking will be asked about again.") {
                privacy.resetPasswordNeverList()
            }
        }
        .padding(.bottom, 22)

        // ══ 許可 ══
        sectionHeader("Permissions")

        VStack(alignment: .leading, spacing: 10) {
            // カメラ・マイクのサイト別許可を忘れる
            actionRow("Reset Camera & Microphone Permissions",
                      note: "Sites will be asked about again.") {
                privacy.resetMediaPermissions()
            }

            // 現在地のサイト別許可を忘れる
            actionRow("Reset Location Permissions",
                      note: "Sites will be asked about again.") {
                privacy.resetLocationPermissions()
            }

            // 外部アプリで開く／開かないの記憶を忘れる
            actionRow("Reset External App Permissions",
                      note: "Links will be confirmed again.") {
                privacy.resetExternalSchemes()
            }

            // 「このサイトでは常に許可」したポップアップの記憶を忘れる
            actionRow("Reset Pop-up Permissions",
                      note: "Pop-ups will be blocked again.") {
                privacy.resetPopupAllowList()
            }

            // 「危険を承知で続行」で通した証明書の例外。
            // 元々アプリを終えば消えるので、その旨を記しておく
            actionRow("Clear Certificate Exceptions",
                      note: "Also cleared when you quit Skyscraper.") {
                privacy.resetCertificateExceptions()
            }

            // https で繋がらず平文に落とした場所を忘れる
            actionRow("Clear Plain http Exceptions",
                      note: "Servers will be tried over https again.") {
                privacy.resetHTTPSFallbacks()
            }
        }

        // 完了の一言
        if let message = privacy.lastClearedMessage {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 11))
                Text(message)
                    .font(.system(size: 11, design: .serif))
            }
            .foregroundColor(Deco.gold)
            .padding(.top, 12)
            .transition(.opacity)
        }
    }

    // ══════════════════════════════════════════════
    //  ライセンス
    // ══════════════════════════════════════════════

    @ViewBuilder
    private var licensePane: some View {
        sectionHeader("Acknowledgements")
        AcknowledgementsList()
    }

    // ══════════════════════════════════════════════
    //  部品
    // ══════════════════════════════════════════════

    // 表示用のバージョン。MARKETING_VERSION と CURRENT_PROJECT_VERSION は
    // ビルド時に Info.plist へ流し込まれるので、ここでは読むだけ
    private static var versionLine: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Skyscraper \(short) (\(build))"
    }

    // 設定画面に出す一行の要約。
    // 一覧の中身はシート側で見せるので、ここは数だけでいい。
    //
    // 「～ extensions are on」と書かないのは、英語では単数の時に
    // are / extensions が崩れるため。数だけを並べれば両言語で破綻がない
    private static var extensionSummary: LocalizedStringKey {
        let all = WebExtensionManager.shared.loaded
        guard !all.isEmpty else { return "No extensions are loaded." }
        let active = all.filter(\.isEnabled).count
        return "\(active) of \(all.count) enabled."
    }

    // 未使用タブを畳むまでの選択肢 (分)。0 は「畳まない」。
    //
    // ここに無い値でも defaults 経由で入れば動く（試験用）。
    // その場合は下の unloadLabel が分数をそのまま出す
    private static let unloadChoices = [0, 15, 30, 60]

    private static func unloadLabel(_ minutes: Int) -> LocalizedStringKey {
        switch minutes {
        case 0:  "Never"
        case 60: "After 1 hour"
        default: "After \(minutes) minutes"
        }
    }

    // 配色を選ぶ六角形の札。
    // 札の頭に、その配色の地と金で塗った菱形を一粒添えて見本にする。
    // 今の配色の札だけ縁と文字を金にする (塗りつぶすと見本の菱形が埋もれる)
    private func themeChip(_ theme: DecoTheme) -> some View {
        let isCurrent = DecoThemeStore.shared.theme == theme
        let swatch = theme.palette

        return Button {
            DecoThemeStore.shared.theme = theme
        } label: {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(DecoPalette.color(swatch.panel))
                    .overlay(Rectangle().stroke(DecoPalette.color(swatch.gold), lineWidth: 1))
                    .frame(width: 8, height: 8)
                    .rotationEffect(.degrees(45))
                    .padding(2)
                Text(theme.title)
                    .font(.system(size: 11, design: .serif))
                    .tracking(1)
                    .foregroundColor(isCurrent ? Deco.gold : Deco.dimGold)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .overlay(Hexagon(inset: 6).stroke(isCurrent ? Deco.gold : Deco.faintGold, lineWidth: 1))
            .contentShape(Hexagon(inset: 6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "diamond")
                    .font(.system(size: 11))
                    .foregroundColor(Deco.gold)
                Text(title)
                    .font(.system(size: 14, design: .serif))
                    .tracking(3)
                    .foregroundColor(Deco.cream)
            }
            .padding(.bottom, 10)

            Zigzag(teeth: 18)
                .stroke(Deco.gold, lineWidth: 1)
                .frame(height: 5)
                .padding(.bottom, 16)
        }
    }

    // 六角形の札と、その右に添える説明。
    // 同じ形が何度も並ぶので一つにまとめてある。
    //
    // 見出しを Text で受け取るのは、Scope.title が
    // String(localized:) で訳し終わった String だからだ。
    // LocalizedStringKey に詰め直すと、訳文をもう一度鍵として
    // 引きに行くことになる
    private func actionRow(_ title: LocalizedStringKey,
                           note: LocalizedStringKey,
                           action: @escaping () -> Void) -> some View {
        actionRow(label: Text(title), note: note, action: action)
    }

    private func actionRow(label: Text,
                           note: LocalizedStringKey,
                           action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: action) {
                label
                    .font(.system(size: 11, design: .serif))
                    .tracking(1)
                    .foregroundColor(Deco.gold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .overlay(Hexagon(inset: 6).stroke(Deco.faintGold, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .fixedSize()

            // HStack の中の Text は、幅が足りないと黙って一行に切り詰められる。
            // 縦だけ理想の高さを使わせて、折り返しを許す
            Text(note)
                .font(.system(size: 10, design: .serif))
                .foregroundColor(Deco.dimGold)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }

    private func clearButton(_ scope: PrivacyManager.Scope, note: LocalizedStringKey) -> some View {
        actionRow(label: Text(scope.title), note: note) {
            privacy.requestClear(scope)
        }
    }
}

#Preview {
    SettingsView(updater: Updater(), bookmarks: BookmarkStore())
}
