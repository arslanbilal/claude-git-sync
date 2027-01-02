import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case sessions
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sessions: return say("Sessions", "Oturumlar")
        case .settings: return say("Settings", "Ayarlar")
        }
    }

    var icon: String {
        switch self {
        case .sessions: return "list.bullet"
        case .settings: return "gearshape"
        }
    }
}

struct MainWindow: View {
    @ObservedObject var model: AppModel
    @State private var page: Page

    init(model: AppModel, start: Page = .sessions) {
        self.model = model
        _page = State(initialValue: start)
    }

    var body: some View {
        Group {
            switch page {
            case .sessions: SessionsPage(model: model, page: $page)
            case .settings: SettingsPage(model: model, page: $page)
            }
        }
        .id(model.language)
        .ignoresSafeArea(.container, edges: .top)
        .font(.row)
        .foregroundStyle(Palette.ink)
        .background(Palette.page.ignoresSafeArea())
        .frame(minWidth: 620, minHeight: 540)
        .background(WindowSizer(size: SyncApp.windowSize))
        .background {
            Button(say("Sync Now", "Eşitle")) {
                if StatusText.canSync(model) { model.sync() }
            }
            .keyboardShortcut("e")
            .opacity(0)
            .accessibilityHidden(true)
            Button(say("Check", "Kontrol et")) {
                if StatusText.canCheck(model) { model.check() }
            }
            .keyboardShortcut("r")
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onAppear { takeRequestedPage() }
        .onChange(of: model.requestedPage) { takeRequestedPage() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reload()
        }
        .sheet(item: $model.pendingChange) { change in
            RepositoryChangeSheet(model: model, change: change)
        }
    }
}

extension MainWindow {
    func takeRequestedPage() {
        guard let wanted = model.requestedPage else { return }
        page = wanted
        model.requestedPage = nil
    }
}

struct WindowFrame<Trailing: View, Content: View>: View {
    var title = "Claude Git Sync"
    var subtitle = ""
    var back: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    private var heading: some View {
        HStack(spacing: 10) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.push(square: true))
                .accessibilityLabel(say("Back to sessions", "Oturumlara dön"))
                .help(say("Back to sessions (Esc)", "Oturumlara dön (Esc)"))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.barTitle).lineLimit(1).truncationMode(.tail)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.small).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.tail)
                }
            }
            .help(subtitle.isEmpty ? title : "\(title)\n\(subtitle)")
        }
        .padding(.leading, 78)
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    heading.frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 8) { trailing }.fixedSize().layoutPriority(1)
                }
                .padding(.horizontal, 14)
                .frame(height: 51)
                .background { Palette.bar }
                .zIndex(2)
                Hairline(tint: Palette.edge).zIndex(2)
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
    }
}

struct PageColumn<Content: View>: View {
    var width: CGFloat = 660
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 18) { content }
                .frame(maxWidth: width)
                .padding(20)
                .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectHidden(true, for: .all)
    }
}

struct SettingsPage: View {
    @ObservedObject var model: AppModel
    @Binding var page: Page

    private var macs: [MacVersion] {
        let here = MacVersion.here(GitStore.hostName)
        let others = VersionSync(paths: model.paths, layout: Layout(paths: model.paths)).load().filter { $0.host != here.host }
        return [here] + others
    }

    private func option<Control: View>(_ title: String, @ViewBuilder _ control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.rowStrong)
            Spacer(minLength: 12)
            control()
        }
    }

    private var appearance: some View {
        Block(title: say("General", "Genel"), rowHeight: 42) {
            option(say("Language", "Dil")) {
                Segments(items: Language.allCases.map { .init(value: $0, title: $0.title) }, selection: model.language, height: 24, inset: 14) { model.language = $0 }
            }
            option(say("Appearance", "Görünüm")) {
                Segments(items: Theme.allCases.map { .init(value: $0, title: $0.title) }, selection: model.theme, height: 24, inset: 14) { model.theme = $0 }
            }
            option(say("Sync by itself", "Kendiliğinden eşitle")) {
                Toggle(say("Sync by itself", "Kendiliğinden eşitle"), isOn: $model.syncsByItself)
                    .toggleStyle(SwitchStyle())
                    .help(say("Syncs when a Claude session closes and when the Mac wakes up", "Bir Claude oturumu kapanınca ve Mac uyanınca eşitler"))
            }
            option(say("Update by itself", "Kendiliğinden güncelle")) {
                Toggle(say("Update by itself", "Kendiliğinden güncelle"), isOn: $model.updatesByItself)
                    .toggleStyle(SwitchStyle())
                    .help(say("Looks for a new release on GitHub and installs it when the app is idle", "GitHub'da yeni sürüm arar ve uygulama boştayken kurar"))
            }
            option(say("Open at login", "Girişte aç")) {
                Toggle(say("Open at login", "Girişte aç"), isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                    .toggleStyle(SwitchStyle())
                    .help(say("Opens in the menu bar, without the window, when you log in to this Mac", "Bu Mac'e giriş yapınca pencere açmadan menü çubuğunda açılır"))
                    .onAppear { model.lookAtLoginItem() }
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.lookAtLoginItem() }
            }
        }
    }

    private var accounts: some View {
        let all = (model.accounts + model.hiddenAccounts).sorted { $0.title < $1.title }
        return Block(title: say("Accounts", "Hesaplar"),
                     note: say("A hidden account disappears from the list, the filters, the status details and the menu bar. Nothing is deleted from Claude or \(Place.name), and it keeps syncing. Your other Macs follow after their next sync.",
                               "Gizlediğiniz hesap tablodan, filtrelerden, durum ayrıntısından ve menüden kalkar. Claude'dan ve \(Place.from) hiçbir şey silinmez, eşitlemesi sürer. Öteki Mac'te de orada eşitleyince geçerli olur."),
                     rowHeight: 46) {
            ForEach(all) { account in
                HStack(spacing: 12) {
                    Avatar(model: model, account: account, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(account.title).font(.rowStrong).lineLimit(1)
                            if account.isOpen {
                                Circle().fill(Palette.green).frame(width: 7, height: 7).help(say("Claude is signed in to this account", "Claude şu an bu hesapla açık"))
                            }
                        }
                        Text(facts(account)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    Toggle(say("Show \(account.title)", "\(account.title) hesabını göster"), isOn: Binding(get: { !account.hidden }, set: { model.setHidden(account, !$0) }))
                        .toggleStyle(SwitchStyle())
                        .disabled(model.busy != nil || model.isSyncing)
                        .help(account.hidden ? say("Show this account again", "Bu hesabı yeniden göster") : say("Hide this account", "Bu hesabı gizle"))
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func facts(_ account: Account) -> String {
        let alone = model.rows.filter { row in
            account.hidden ? row.on.isEmpty && row.aside.contains(account.id) : row.on == [account.id] && row.aside.isEmpty
        }.count
        let count = say(Texts.sessions(account.sessions), "\(account.sessions) oturum açık")
        guard account.hidden else {
            return alone > 0 ? count + " · " + say("\(alone) only in this account; hiding it lists them under Deleted", "\(alone) oturum yalnız bu hesapta açık; gizlerseniz Silinen sekmesinde görünür") : count
        }
        let hidden = count + " · " + say("Hidden, still syncing", "Gizli, eşitlenmeye devam ediyor")
        return alone > 0 ? hidden + " · " + say("\(alone) only in this account, listed under Deleted", "\(alone) oturum yalnız burada açık, Silinen sekmesinde görünüyor") : hidden
    }

    private var versions: some View {
        let newest = macs.map(\.built).max()
        return Block(title: say("Macs", "Mac'ler"), note: say("Another Mac's version shows up after its first sync with this release.", "Öteki Mac'in sürümü, orada bu sürümle ilk eşitlemeden sonra görünür."), rowHeight: 46) {
            ForEach(macs) { mac in
                HStack(spacing: 12) {
                    Image(systemName: "laptopcomputer").font(.system(size: 17)).foregroundStyle(Palette.muted).frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mac.host).font(.rowStrong).lineLimit(1)
                        Text([mac.host == GitStore.hostName ? say("This Mac", "Bu Mac") : nil, "macOS \(mac.system)", say("version \(mac.version)", "sürüm \(mac.version)"), say("build \(mac.built)", "derleme \(mac.built)")]
                            .compactMap { $0 }.joined(separator: " · "))
                            .monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    if mac.built == newest {
                        Tag(text: say("Up to date", "Güncel"))
                    } else {
                        Tag(text: say("Outdated", "Eski"), tint: Palette.amber, fill: Palette.amberSoft)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private var support: some View {
        Block(title: say("Troubleshooting", "Sorun giderme"), rowHeight: 46) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(say("Logs", "Günlük")).font(.rowStrong)
                    Text(say("Every step of each sync and full error details, kept for \(Log.keptDays) days", "Her eşitlemenin adımları ve hataların tamamı; son \(Log.keptDays) gün tutulur"))
                        .font(.note).foregroundStyle(Palette.muted).lineLimit(2)
                }
                Spacer(minLength: 12)
                Button(say("Open", "Aç")) { model.openLog() }.buttonStyle(.push())
                Button(say("Show in Finder", "Finder'da göster")) { model.reveal(model.paths.state.appendingPathComponent("logs", isDirectory: true)) }.buttonStyle(.push())
            }
            .padding(.vertical, 7)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(say("Safety copies", "Güvenlik kopyaları")).font(.rowStrong)
                    Text(say("Files a sync replaced on this Mac, and snapshots of Claude's session records taken before they were changed",
                             "Eşitlemenin bu Mac'te yerine yenisini koyduğu dosyaların eskileri ve Claude'un oturum kayıtlarının değişmeden önceki anlık görüntüleri"))
                        .font(.note).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button(say("Show in Finder", "Finder'da göster")) { model.reveal(model.paths.trash, model.paths.snapshots) }.buttonStyle(.push())
            }
            .padding(.vertical, 7)
        }
    }

    var body: some View {
        WindowFrame(title: Page.settings.title, subtitle: StatusText.lastSync(model), back: leave) {
            EmptyView()
        } content: {
            PageColumn {
                appearance
                RepositorySection(model: model, title: model.settings.address == nil ? say("GitHub repo", "GitHub reposu") : say("Git repo", "Git reposu"))
                accounts
                versions
                support
            }
        }
        .background {
            Button(say("Back", "Geri"), action: leave)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private func leave() {
        page = .sessions
    }
}
