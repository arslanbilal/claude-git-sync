import SwiftUI

struct Avatar: View {
    @ObservedObject var model: AppModel
    let account: Account
    var size: CGFloat = 24

    var body: some View {
        let label = model.accountMarks[account.id] ?? String(account.title.prefix(1)).uppercased()
        let tint = model.accountTints[account.id].map { AccountMarks.tints[$0].fill }
        Text(label)
            .font(.system(size: size * (label.count > 1 ? 0.36 : 0.46), weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: size, height: size)
            .background(tint ?? Color(0x8A8F98, 0x6E737C), in: .circle)
            .accessibilityHidden(true)
    }
}

struct AccountRow: View {
    @ObservedObject var model: AppModel
    let account: Account
    var compact = false

    private var note: String {
        model.progress == nil ? model.report?.accounts[account.id].map(Texts.activity) ?? "" : ""
    }

    var body: some View {
        HStack(spacing: compact ? 9 : 12) {
            Avatar(model: model, account: account, size: compact ? 22 : 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(account.title).font(.rowStrong).lineLimit(1).truncationMode(.middle)
                if compact && !note.isEmpty {
                    Text(note).font(.small).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !compact && !note.isEmpty {
                Text(note).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.85)
            }
            if account.isOpen {
                Tag(text: say("Current", "Açık"))
                    .help(say("Claude is signed in to this account", "Claude şu an bu hesapla açık"))
            } else if !model.isSyncing {
                Button(account.canSwitch ? say("Switch", "Geç") : say("Sign In", "Giriş yap")) { model.switchTo(account) }
                    .buttonStyle(.push(height: 22))
                    .disabled(model.busy != nil)
                    .help(account.canSwitch ? say("Quits Claude and reopens it signed in to this account", "Claude'u kapatıp bu hesapla yeniden açar")
                          : say("No saved sign-in for this account; Claude opens on its sign-in page", "Bu hesabın girişi saklı değil; Claude giriş sayfasında açılır"))
            }
        }
        .padding(.vertical, compact ? 5 : 0)
    }
}

struct AccountList: View {
    @ObservedObject var model: AppModel
    var compact = false
    var title: String?

    var body: some View {
        Block(title: title ?? (compact ? "" : say("Accounts", "Hesaplar")), rowHeight: compact ? 36 : 42) {
            ForEach(model.accounts) { account in
                AccountRow(model: model, account: account, compact: compact)
            }
            if model.accounts.isEmpty {
                Text(say("No Claude accounts found on this Mac", "Bu Mac'te Claude hesabı bulunamadı")).foregroundStyle(Palette.muted)
            }
        }
    }
}

enum StatusText {
    static func lastSync(_ model: AppModel) -> String {
        guard let finished = model.report?.finished else { return say("Not synced yet", "Henüz eşitlenmedi") }
        return say("Last sync \(Texts.clock(finished))", "Son eşitleme \(Texts.clock(finished))")
    }

    static func arrivals(_ model: AppModel) -> String {
        say("\(Texts.many(model.arrived, "new session shows", "new sessions show")) up in Claude after it restarts",
            "\(model.arrived) yeni oturum Claude yeniden başlayınca listede görünür")
    }

    static func restart(_ model: AppModel, brief: Bool = false) -> String {
        let report = model.report
        var lines: [String] = []
        if model.appearsAfterRestart { lines.append(arrivals(model) + ".") }
        let held = (report?.removalsWaiting ?? 0) + (report?.recordsWaiting ?? 0)
        if let report, report.removalsWaiting > 0 {
            lines.append(say("\(Texts.many(report.removalsWaiting, "session hasn't", "sessions haven't")) been removed from that account's list yet because Claude is open.",
                             "\(report.removalsWaiting) oturum, Claude açık olduğu için o hesabın listesinden henüz çıkarılmadı."))
        }
        if let report, report.recordsWaiting > 0 {
            lines.append(say("Updates to \(Texts.sessions(report.recordsWaiting)) haven't been written yet because Claude is open.",
                             "\(report.recordsWaiting) oturumun güncellemesi Claude açık olduğu için henüz yazılmadı."))
        }
        if held > 0, !brief {
            lines.append(say("These are handled by a sync that runs while Claude is closed; the button below quits Claude, does that and reopens it.",
                             "Bunlar Claude kapalıyken yapılan eşitlemede işlenir; aşağıdaki düğme Claude'u kapatıp bunu yapar ve yeniden açar."))
        }
        if lines.isEmpty { lines.append(say("The changes show up in Claude after it restarts.", "Değişiklikler Claude yeniden başlayınca görünür.")) }
        return lines.joined(separator: " ")
    }

    static func fraction(_ progress: SyncProgress) -> Double? {
        let total = progress.downloadTotal + progress.uploadTotal
        return total > 0 ? min(1, Double(progress.downloadDone + progress.uploadDone) / Double(total)) : nil
    }

    static func line(_ model: AppModel) -> (alert: String, pieces: [String], tint: Color) {
        if let progress = model.progress {
            var pieces = [progress.phase.label]
            if !progress.speed.isEmpty { pieces.append(progress.speed) }
            if progress.downloadSessions > 0 { pieces.append(say("pulling \(Texts.sessions(progress.downloadSessions))", "\(progress.downloadSessions) oturum iniyor")) }
            if progress.uploadSessions > 0 { pieces.append(say("pushing \(Texts.sessions(progress.uploadSessions))", "\(progress.uploadSessions) oturum gidiyor")) }
            return ("", pieces, Palette.muted)
        }
        if model.busy != nil { return ("", [], Palette.muted) }
        let note = note(model)
        if model.failure != nil { return ("", note.isEmpty ? [] : [note], Palette.red) }
        guard !model.halted, let report = model.report, report.finished != nil else { return ("", note.isEmpty ? [] : [note], Palette.muted) }
        if let forecast = model.forecast, !forecast.isEmpty { return ("", forecast.pieces + [lastSync(model)], Palette.muted) }
        if model.checking { return ("", note.isEmpty ? [] : [note], Palette.muted) }
        var alert = ""
        var pieces: [String] = []
        if let preview = model.preview { pieces.append(say("Checked", "Kontrol") + " " + Texts.clock(preview.made)) }
        switch model.remoteLook {
        case .ahead?: alert = say("New changes \(Place.on)", "\(Place.on.headed) inmemiş değişiklik var")
        case .failed?: alert = say("Couldn't check \(Place.name)", "\(Place.to.headed) bakılamadı")
        case .same(let at)? where model.preview == nil:
            pieces.append(say("In sync \(Place.with) · checked \(Texts.clock(at))", "\(Place.with.headed) aynı · \(Texts.clock(at)) yoklandı"))
        default: break
        }
        pieces.append(lastSync(model))
        if report.uploadedBytes > 0 { pieces.append(say("\(Texts.size(report.uploadedBytes)) pushed", "\(Texts.size(report.uploadedBytes)) gönderildi")) }
        if report.downloadedBytes > 0 { pieces.append(say("\(Texts.size(report.downloadedBytes)) pulled", "\(Texts.size(report.downloadedBytes)) indi")) }
        return (alert, pieces, Palette.muted)
    }

    static func span(_ report: SyncReport) -> String? {
        guard let finished = report.finished else { return nil }
        let seconds = Int(finished.timeIntervalSince(report.started).rounded())
        guard seconds >= 1 else { return nil }
        let (minutes, rest) = (seconds / 60, seconds % 60)
        return minutes == 0 ? say("\(rest) s", "\(rest) sn") : say("\(minutes) min \(rest) s", "\(minutes) dk \(rest) sn")
    }

    static func headline(_ model: AppModel) -> String {
        if let busy = model.busy { return busy }
        if model.isSyncing { return model.stopping ? say("Stopping…", "Durduruluyor…") : say("Syncing", "Eşitleniyor") }
        if model.halted { return say("Sync stopped", "Durduruldu") }
        if model.failure != nil { return say("Sync failed", "Eşitlenemedi") }
        guard let report = model.report else {
            return model.settings.remote.isEmpty ? say("Not synced yet", "Henüz eşitlenmedi") : say("Not synced with this repo yet", "Bu repoyla henüz eşitlenmedi")
        }
        if !report.problems.isEmpty { return say("Sync finished with issues", "Eşitleme sorunlarla bitti") }
        if !report.secrets.isEmpty { return say("\(Texts.sessions(report.secrets.count)) not pushed", "\(report.secrets.count) oturum gönderilmedi") }
        if let forecast = model.forecast, !forecast.isEmpty {
            return forecast.sessions > 0 ? say("\(Texts.sessions(forecast.sessions)) waiting to sync", "\(forecast.sessions) oturum eşitlenmeyi bekliyor")
                : say("\(Texts.many(forecast.folders, "missing folder", "missing folders")) waiting to be created", "\(forecast.folders) eksik klasör açılmayı bekliyor")
        }
        if !report.live.isEmpty || !report.conflicts.isEmpty { return say("Some sessions are waiting", "Bazı konuşmalar bekliyor") }
        if model.checking { return say("Checking…", "Kontrol ediliyor…") }
        if model.preview != nil { return say("Everything is up to date", "Her şey güncel") }
        return report.uploadedBytes + report.downloadedBytes > 0 ? say("Synced", "Eşitlendi") : say("Last sync completed", "Son eşitleme tamam")
    }

    struct Fact: Identifiable {
        var label: String
        var value: String
        var id: String { label }

        init(_ label: String, _ value: String) {
            self.label = label
            self.value = value
        }
    }

    static func facts(_ model: AppModel) -> [Fact] {
        guard model.busy == nil, model.progress == nil, !model.halted, model.failure == nil,
              let report = model.report, let finished = report.finished else { return [] }
        let last = Fact(say("Last sync", "Son eşitleme"), Texts.clock(finished))
        if let forecast = model.forecast, !forecast.isEmpty { return forecast.facts + [last] }
        var facts: [Fact] = []
        if !model.checking, let preview = model.preview {
            facts.append(Fact(say("Checked", "Kontrol"), Texts.clock(preview.made)))
            facts += model.forecast?.waits ?? []
        }
        facts.append(last)
        if let span = span(report) { facts.append(Fact(say("Duration", "Süre"), span)) }
        if report.uploadedBytes > 0 { facts.append(Fact(say("Pushed", "Gönderilen"), Texts.size(report.uploadedBytes))) }
        if report.downloadedBytes > 0 { facts.append(Fact(say("Pulled", "İnen"), Texts.size(report.downloadedBytes))) }
        if let pusher = report.lastPusher, let pushed = report.lastPushedAt {
            facts.append(Fact(say("Last push \(Place.to)", "\(Place.to.headed) son gönderen"),
                              "\(pusher == GitStore.hostName ? say("this Mac", "bu Mac") : pusher) · \(Texts.clock(pushed))"))
        }
        return facts
    }

    static func note(_ model: AppModel) -> String {
        if model.busy != nil || model.progress != nil { return "" }
        if model.halted {
            return say("Everything pulled and pushed so far is saved. Press Sync Now to resume where it left off.",
                       "O ana kadar inenler ve gidenler kaydedildi; Eşitle'ye basınca kaldığı yerden sürer")
        }
        if let failure = model.failure { return failure + " · " + say("details: Settings › Logs", "ayrıntı: Ayarlar › Günlük") }
        guard let report = model.report, report.finished != nil else {
            return model.settings.remote.isEmpty ? say("First connect the repo that will hold your sessions", "Önce konuşmaların duracağı repoyu kurun")
                : say("Press Sync Now to start", "Eşitle'ye basınca başlar")
        }
        if let forecast = model.forecast, !forecast.isEmpty { return "" }
        if model.checking { return say("Comparing this Mac \(Place.with)", "Bu Mac \(Place.with) karşılaştırılıyor") }
        if model.preview != nil { return "" }
        if case .failed? = model.remoteLook {
            return say("Couldn't check \(Place.name), so it's unknown whether anything is waiting", "\(Place.to.headed) bakılamadı, bekleyen değişiklik olup olmadığı bilinmiyor")
        }
        return model.remoteLook == nil ? say("Press Check to see what the next sync would change", "Eşitleyince ne değişeceğini görmek için Kontrol et'e basın") : ""
    }

    static func symbol(_ model: AppModel) -> (name: String, color: Color, fill: Color) {
        let soft = Palette.fillDeep
        if model.isSyncing || model.busy != nil { return ("arrow.triangle.2.circlepath", Color.white, Palette.accent) }
        if model.halted { return ("stop.fill", Palette.muted, soft) }
        if model.failure != nil { return ("exclamationmark.triangle.fill", Palette.red, Palette.redSoft) }
        if let report = model.report, !report.problems.isEmpty || !report.secrets.isEmpty { return ("exclamationmark.triangle.fill", Palette.amber, Palette.amberSoft) }
        if let forecast = model.forecast, !forecast.isEmpty { return ("arrow.up.arrow.down", Palette.amber, Palette.amberSoft) }
        if let report = model.report, !report.live.isEmpty || !report.conflicts.isEmpty { return ("hourglass", Palette.muted, soft) }
        if model.report != nil, model.checking { return ("arrow.triangle.2.circlepath", Color.white, Palette.accent) }
        if model.report != nil { return ("checkmark", Color.white, Palette.green) }
        return ("icloud.and.arrow.up", Palette.muted, soft)
    }

    static func canSync(_ model: AppModel) -> Bool {
        !model.isSyncing && model.busy == nil && !model.settings.remote.isEmpty
    }

    static func canCheck(_ model: AppModel) -> Bool {
        !model.isSyncing && model.busy == nil && !model.checking
    }
}

struct CheckButton: View {
    @ObservedObject var model: AppModel
    var height: CGFloat = 28

    var body: some View {
        Button {
            model.check()
        } label: {
            Label(say("Check", "Kontrol et"), systemImage: "arrow.clockwise")
        }
        .buttonStyle(.push(height: height))
        .disabled(!StatusText.canCheck(model))
        .help(say("Check for changes (⌘R): reads this Mac's sessions again and compares them \(Place.with). Nothing is modified.",
                  "Kontrol et (⌘R): bu Mac'teki oturumları yeniden okur ve \(Place.with) karşılaştırır; hiçbir şeyi değiştirmez"))
    }
}

struct SyncButton: View {
    @ObservedObject var model: AppModel
    var primary = false
    var height: CGFloat = 28

    var body: some View {
        Button {
            model.sync()
        } label: {
            Label(say("Sync Now", "Eşitle"), systemImage: "arrow.triangle.2.circlepath")
        }
        .buttonStyle(.push(primary ? .primary : .plain, height: height))
        .disabled(!StatusText.canSync(model))
        .help(model.halted ? say("Resume the stopped sync where it left off (⌘E)", "Durdurulan eşitlemeyi kaldığı yerden sürdür (⌘E)")
              : say("Sync your sessions \(Place.with) (⌘E)", "Oturumları \(Place.with) eşitle (⌘E)"))
    }
}

struct StopButton: View {
    @ObservedObject var model: AppModel
    var height: CGFloat = 24

    var body: some View {
        Button {
            model.stopSync()
        } label: {
            Label(say("Stop", "Durdur"), systemImage: "stop.fill")
        }
        .buttonStyle(.push(height: height))
        .disabled(model.stopping)
        .help(say("Stops the sync now. Everything pulled and pushed so far is kept; Sync Now resumes where it left off.",
                  "Eşitlemeyi şimdi durdurur; o ana kadar inenler ve gidenler kalır, Eşitle'ye basınca kaldığı yerden sürer"))
    }
}

struct StatusHero: View {
    @ObservedObject var model: AppModel
    var compact = false

    private var totals: (done: Int64, total: Int64)? {
        guard let progress = model.progress else { return nil }
        let total = progress.downloadTotal + progress.uploadTotal
        return total > 0 ? (progress.downloadDone + progress.uploadDone, total) : nil
    }

    private var fraction: Double {
        guard let totals else { return 0 }
        return min(1, Double(totals.done) / Double(totals.total))
    }

    private var amounts: [String] {
        guard let progress = model.progress, totals != nil else { return [] }
        var lines: [String] = []
        if progress.downloadTotal > 0 {
            lines.append(say("Pulled", "İnen") + " \(Texts.size(progress.downloadDone)) / \(Texts.size(progress.downloadTotal))"
                + (progress.downloadSessions > 0 ? " · \(Texts.sessions(progress.downloadSessions))" : ""))
        }
        if progress.uploadTotal > 0 {
            lines.append(say("Pushed", "Giden") + " \(Texts.size(progress.uploadDone)) / \(Texts.size(progress.uploadTotal))"
                + (progress.uploadSessions > 0 ? " · \(Texts.sessions(progress.uploadSessions))" : ""))
        }
        return lines
    }

    var body: some View {
        let symbol = StatusText.symbol(model)
        let side: CGFloat = compact ? 34 : 42
        let percent = Int((fraction * 100).rounded(.down))
        let facts = StatusText.facts(model)
        let note = StatusText.note(model)
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: facts.count > 2 ? .top : .center, spacing: compact ? 11 : 13) {
                Image(systemName: symbol.name)
                    .font(.system(size: side * 0.42, weight: .bold))
                    .foregroundStyle(symbol.color)
                    .symbolEffect(.rotate, isActive: model.isSyncing || model.busy != nil || symbol.name == "arrow.triangle.2.circlepath" && model.checking)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: side, height: side)
                    .background(symbol.fill, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(StatusText.headline(model)).font(compact ? .strong : .headline).lineLimit(2).minimumScaleFactor(0.85)
                    if let progress = model.progress {
                        Text(progress.speed.isEmpty ? progress.phase.label : "\(progress.phase.label) · \(progress.speed)")
                            .foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                        ForEach(0..<2, id: \.self) { line in
                            Text(line < amounts.count ? amounts[line] : " ").monospacedDigit().foregroundStyle(Palette.muted)
                                .lineLimit(1).minimumScaleFactor(0.8).opacity(line < amounts.count ? 1 : 0)
                        }
                    } else {
                        if !facts.isEmpty { FactRows(facts: facts, compact: compact).padding(.top, 2) }
                        if !note.isEmpty {
                            Text(note).font(compact ? .note : .row).monospacedDigit()
                                .foregroundStyle(model.failure != nil && !model.isSyncing ? Palette.red : Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                if model.progress != nil {
                    Text(say("\(percent)%", "%\(percent)"))
                        .font(.system(size: 18, weight: .semibold)).monospacedDigit()
                        .contentTransition(.numericText())
                        .opacity(totals == nil ? 0 : 1)
                }
            }
            if model.progress != nil {
                Meter(value: totals == nil ? nil : fraction)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    StopButton(model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FactRows: View {
    var facts: [StatusText.Fact]
    var compact = false

    private var wide: CGFloat {
        let font = NSFont.systemFont(ofSize: compact ? 12 : 13)
        return (facts.map { ($0.label as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0).rounded(.up) + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 1 : 3) {
            ForEach(facts) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(fact.label).foregroundStyle(Palette.muted).lineLimit(1).frame(width: wide, alignment: .leading)
                    Text(fact.value).monospacedDigit().foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
        }
        .font(compact ? .note : .row)
    }
}

struct AttentionBlock: View {
    @ObservedObject var model: AppModel
    var compact = false
    var onDetails: (() -> Void)?

    var isVisible: Bool {
        if model.notice != nil || model.needsRestart { return true }
        guard let report = model.report else { return false }
        return !report.secrets.isEmpty || !report.forks.isEmpty || report.cutsWaiting > 0 || !report.live.isEmpty || !report.problems.isEmpty
    }

    private var waiting: Int {
        model.report?.sessions.filter { $0.state == "live" }.count ?? 0
    }

    var count: Int {
        let own = (model.notice == nil ? 0 : 1) + (model.needsRestart ? 1 : 0)
        guard let report = model.report else { return own }
        return own + min(report.secrets.count, Self.most + 1) + report.forks.count + (report.cutsWaiting > 0 ? 1 : 0) + (waiting > 0 ? 1 : 0)
            + (report.problems.isEmpty ? 0 : AttentionBlock.grouped(report.problems).count)
    }

    var mark: (symbol: String, tint: Color) {
        if !(model.report?.problems.isEmpty ?? true) { return ("exclamationmark.triangle.fill", Palette.red) }
        if model.notice != nil || !(model.report?.secrets.isEmpty ?? true) || !(model.report?.forks.isEmpty ?? true) { return ("exclamationmark.triangle.fill", Palette.amber) }
        return ("info.circle.fill", model.needsRestart ? Palette.accentInk : Palette.muted)
    }

    var body: some View {
        Block(rowHeight: 38) {
            if let text = model.notice {
                notice("exclamationmark.triangle.fill", Palette.amber) {
                    Text(text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Button(say("OK", "Tamam")) { model.notice = nil }.buttonStyle(.push(height: 22))
                }
            }
            if model.needsRestart {
                notice("info.circle.fill", Palette.accentInk) {
                    Text(StatusText.restart(model)).fixedSize(horizontal: false, vertical: true)
                    Button(say("Restart Claude", "Claude'u yeniden başlat")) { model.restartClaude() }
                        .buttonStyle(.push(height: 22))
                        .disabled(model.busy != nil || model.isSyncing)
                }
            }
            if let report = model.report {
                ForEach(report.secrets.prefix(Self.most)) { hold in
                    notice("key.fill", Palette.amber) {
                        Text(say("Not pushed: “\(hold.title)” contains an access token (\(hold.kinds.joined(separator: ", ")))",
                                 "Gönderilmedi: “\(hold.title)” içinde erişim anahtarı var (\(hold.kinds.joined(separator: ", ")))")).font(.rowStrong)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(say("Once pushed, it stays in the repository's history. If the token still works, revoke it first.",
                                 "Gönderilirse reponun geçmişinde kalır. Anahtar hâlâ geçerliyse önce onu iptal edin."))
                            .font(.note).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                        allow([hold], say("Push Anyway", "Yine de gönder"))
                    }
                }
                if report.secrets.count > Self.most {
                    notice("key.fill", Palette.amber) {
                        Text(say("\(Texts.sessions(report.secrets.count - Self.most)) more with access tokens weren't pushed", "Erişim anahtarı içeren \(report.secrets.count - Self.most) oturum daha gönderilmedi")).font(.rowStrong)
                        allow(report.secrets, say("Push All Anyway", "Hepsini yine de gönder"))
                    }
                }
                if compact && report.forks.count > 1 {
                    notice("arrow.triangle.branch", Palette.amber) {
                        Text(say("\(report.forks.count) sessions diverged in two places", "\(report.forks.count) konuşma iki yerde ayrı ilerlemiş")).font(.rowStrong)
                        Text(say("The newest versions stayed; the others became separate sessions", "En güncel sürümler yerinde kaldı, ötekiler ayrı oturum oldu"))
                            .font(.note).foregroundStyle(Palette.muted)
                    }
                } else {
                    ForEach(report.forks) { fork in
                        notice("arrow.triangle.branch", Palette.amber) {
                            Text(say("A session diverged in two places", "Bir konuşma iki yerde ayrı ilerlemiş")).font(.rowStrong)
                            Text(say("The newest version stayed. The other one was forked into a separate session: \(fork.name)",
                                     "En güncel sürüm yerinde kaldı. Öteki sürüm ayrı oturum oldu: \(fork.name)"))
                                .font(.note).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if report.cutsWaiting > 0 {
                    notice("hourglass", Palette.muted) {
                        Text(say("\(Texts.many(report.cutsWaiting, "rewound message hasn't", "rewound messages haven't")) been deleted from this Mac yet because the session is open. Sync again once it's closed.",
                                 "\(report.cutsWaiting) geri sarılan mesaj, oturumu açık olduğu için bu Mac'ten henüz silinmedi; oturum kapanınca eşitleyin"))
                            .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if waiting > 0 {
                    notice("hourglass", Palette.muted) {
                        Text(say("\(Texts.many(waiting, "open session syncs", "open sessions sync")) once closed", "\(waiting) açık oturum kapanınca eşitlenecek")).foregroundStyle(Palette.muted)
                    }
                }
                if compact && !report.problems.isEmpty {
                    let groups = AttentionBlock.grouped(report.problems)
                    notice("exclamationmark.triangle.fill", Palette.red) {
                        Text(say(Texts.many(report.problems.count, "issue", "issues"), "\(report.problems.count) sorun")
                             + (groups.count < report.problems.count ? say(" (\(groups.count) groups)", " (\(groups.count) başlık)") : ""))
                            .font(.rowStrong).foregroundStyle(Palette.red)
                        Text(groups[0]).font(.note).foregroundStyle(Palette.red).lineLimit(2).truncationMode(.middle)
                        if let onDetails {
                            Button(say("Show Details", "Ayrıntıları gör"), action: onDetails)
                                .buttonStyle(.push(height: 22))
                                .help(say("The window lists every issue per session; full details are in Settings › Logs", "Pencerede bütün sorunlar oturum oturum yazar; ayrıntı Ayarlar › Günlük'te"))
                        }
                    }
                } else {
                    ForEach(Array(AttentionBlock.grouped(report.problems).enumerated()), id: \.offset) { item in
                        notice("exclamationmark.triangle.fill", Palette.red) {
                            Text(item.element).font(.note).foregroundStyle(Palette.red)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .opacity(model.isSyncing ? 0.55 : 1)
    }

    static func grouped(_ problems: [String]) -> [String] {
        var order: [String] = []
        var groups: [String: (owner: String, reason: String, paths: [String])] = [:]
        for problem in problems {
            guard let split = problem.range(of: ": "), ["projects/", "file-history/", "desktop/"].contains(where: problem.hasPrefix) else {
                order.append(problem)
                groups[problem] = (problem, "", [])
                continue
            }
            let path = String(problem[..<split.lowerBound])
            let reason = String(problem[split.upperBound...])
            let pieces = path.split(separator: "/").map(String.init)
            let owner = pieces.first == "projects" && pieces.count > 2 ? String(pieces[2].prefix(36))
                : pieces.first == "file-history" && pieces.count > 1 ? pieces[1] : path
            let key = owner + "\u{1}" + reason
            if groups[key] == nil {
                order.append(key)
                groups[key] = (owner, reason, [])
            }
            groups[key]?.paths.append(path)
        }
        return order.compactMap { key in
            guard let group = groups[key] else { return nil }
            if group.paths.isEmpty { return group.owner }
            if group.paths.count == 1 { return "\(group.paths[0]): \(group.reason)" }
            return say("\(group.paths.count) files in session \(String(group.owner.prefix(8))): \(group.reason) (e.g. \(group.paths[0]))",
                       "\(String(group.owner.prefix(8))) oturumunda \(group.paths.count) dosya: \(group.reason) (ör. \(group.paths[0]))")
        }
    }

    private static let most = 3

    private func allow(_ holds: [SecretHold], _ title: String) -> some View {
        Button(title) { model.allowSecrets(holds) }
            .buttonStyle(.push(height: 22))
            .disabled(!StatusText.canSync(model))
    }

    private func notice<Content: View>(_ symbol: String, _ color: Color, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 6, content: content)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
    }
}

struct ChangedSessions: View {
    let report: SyncReport
    @State private var shows = true

    static func moved(_ report: SyncReport) -> [SessionChange] {
        report.sessions.filter { $0.sent + $0.received > 0 || $0.state == "forked" || $0.state == "conflict" }
    }

    var body: some View {
        let moved = ChangedSessions.moved(report)
        VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(.smooth(duration: 0.2)) { shows.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(say("\(Texts.many(moved.count, "session", "sessions")) changed in the last sync", "Son eşitlemede değişen \(moved.count) oturum")).font(.strong)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Palette.muted)
                        .rotationEffect(.degrees(shows ? 90 : 0))
                }
                .padding(.leading, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(shows ? say("Hide the list", "Listeyi gizle") : say("Show the list", "Listeyi göster"))
            if shows {
                Block(rowHeight: 34) {
                    ForEach(moved) { session in
                        HStack(spacing: 10) {
                            Image(systemName: symbol(session)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.muted).frame(width: 16)
                            Text(session.title ?? String(session.id.prefix(8))).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(movement(session)).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        .help([session.title ?? "", session.folder, movement(session)].filter { !$0.isEmpty }.joined(separator: "\n"))
                    }
                }
            }
        }
    }

    private func symbol(_ session: SessionChange) -> String {
        switch session.state {
        case "forked": return "arrow.triangle.branch"
        case "live": return "hourglass"
        case "conflict": return "exclamationmark.triangle"
        default:
            if session.sent > 0 && session.received == 0 { return "arrow.up" }
            return session.received > 0 && session.sent == 0 ? "arrow.down" : "arrow.up.arrow.down"
        }
    }

    private func movement(_ session: SessionChange) -> String {
        var pieces: [String] = []
        if session.sent > 0 { pieces.append(say("\(Texts.size(session.sent)) pushed", "\(Texts.size(session.sent)) gönderildi")) }
        if session.received > 0 { pieces.append(say("\(Texts.size(session.received)) pulled", "\(Texts.size(session.received)) indi")) }
        if session.state == "forked" { pieces.append(say("forked", "çatallandı")) }
        if session.state == "live" { pieces.append(say("open, waiting", "açık, bekliyor")) }
        if session.state == "conflict" { pieces.append(say("unresolved", "çözülemedi")) }
        if let host = session.host, !host.isEmpty {
            pieces.append(host == GitStore.hostName ? say("last used on this Mac", "son devam bu Mac") : say("last used on \(host)", "son devam \(host)"))
        }
        return pieces.joined(separator: " · ")
    }
}

struct RepositorySection: View {
    @ObservedObject var model: AppModel
    let title: String
    var startsOpen = false
    @State private var address = ""
    @State private var copied = false
    @State private var opened = false

    private static let site = "https://github.com/"

    private var isOpen: Bool {
        opened || startsOpen || model.settings.remote.isEmpty || model.repositoryNeedsChange
    }

    private var stateLine: (text: String, symbol: String, color: Color)? {
        guard !model.settings.remote.isEmpty else { return nil }
        guard model.settings.isGitHub else {
            guard let address = model.settings.address, model.repository == .open, let text = Elsewhere.problem(address, .open) else { return nil }
            return (text, "exclamationmark.triangle.fill", Palette.red)
        }
        let remote = model.settings.remote
        switch model.repository {
        case .ready: return nil
        case .missing: return (say("\(remote) doesn't exist on GitHub (it may have been deleted). Connect to a repo from the list or paste the right address.",
                                   "\(remote) GitHub'da yok (silinmiş olabilir). Listeden bir depoya bağlanın ya da doğru adresi yapıştırın."), "questionmark.circle", Palette.amber)
        case .open: return (say("\(remote) is public: sessions won't be pushed", "\(remote) herkese açık: konuşmalar gönderilmez"), "exclamationmark.triangle.fill", Palette.red)
        case .readOnly: return (say("You don't have write access to \(remote)", "\(remote) reposuna yazma izniniz yok"), "exclamationmark.triangle.fill", Palette.red)
        case .foreign(let entries): return (GitHub.foreignText(remote, entries), "exclamationmark.triangle.fill", Palette.red)
        case .wrongBranch: return (GitHub.problem(remote, model.repository ?? .ready) ?? "", "exclamationmark.triangle.fill", Palette.red)
        case .unknown(let text): return (text, "exclamationmark.triangle.fill", Palette.red)
        case nil: return (say("Checking…", "Denetleniyor…"), "ellipsis.circle", Palette.muted)
        }
    }

    private func fill() {
        if let name = model.settings.githubName {
            address = RepositorySection.site + name
        } else if !model.settings.remote.isEmpty {
            address = model.settings.shown
        } else if let login = model.login {
            address = RepositorySection.site + "\(login)/\(AppModel.suggestedName)"
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }

    private var isIdle: Bool {
        model.busy == nil && !model.isSyncing
    }

    private var kind: String {
        if model.settings.isGitHub { return say("Private repo", "Gizli repo") }
        guard let address = model.settings.address, let host = address.host else { return say("Local repository", "Yerel depo") }
        let plain = address.scheme == "http" ? say(" · unencrypted connection (http)", " · bağlantı şifresiz (http)") : ""
        return say("Git repo on \(host) · who can read it isn't checked here", "\(host) üzerinde git reposu · kimlerin okuyabildiği buradan denetlenemiyor") + plain
    }

    private var mark: (symbol: String, color: Color) {
        guard model.settings.isGitHub else { return ("book.closed", Palette.muted) }
        switch model.repository {
        case .ready: return ("lock.fill", Palette.muted)
        case .open: return ("lock.open.fill", Palette.red)
        default: return ("book.closed", Palette.muted)
        }
    }

    private var connected: some View {
        HStack(spacing: 12) {
            Image(systemName: mark.symbol).font(.system(size: 17)).foregroundStyle(mark.color).frame(width: 26)
                .accessibilityLabel(mark.symbol == "lock.fill" ? say("Private repo", "Gizli repo") : "")
            VStack(alignment: .leading, spacing: 1) {
                Text(model.settings.shown).font(.rowStrong).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text(kind).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button {
                copy(model.settings.githubName.map { RepositorySection.site + $0 } ?? model.settings.remote)
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.push(square: true))
            .accessibilityLabel(say("Copy repo address", "Repo adresini kopyala"))
            .help(say("Copy repo address", "Repo adresini kopyala"))
            if !model.repositoryNeedsChange {
                Button(opened ? say("Done", "Bitti") : say("Change…", "Değiştir…")) { opened.toggle() }
                    .buttonStyle(.push())
                    .help(say("Connect to a different repo", "Başka bir repoya bağlan"))
            }
        }
        .padding(.vertical, 7)
    }

    private var finding: some View {
        HStack(spacing: 8) {
            Text(say("Your GitHub repos created by Claude Git Sync", "GitHub'da Claude Git Sync'in açtığı repolar")).font(.note.weight(.medium)).foregroundStyle(Palette.muted)
            if model.searching { ProgressView().controlSize(.small) }
            Spacer(minLength: 8)
            Button {
                model.findRepositories()
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.push(height: 22, square: true))
            .disabled(model.searching)
            .accessibilityLabel(say("Search GitHub again", "GitHub'daki depoları yeniden ara"))
            .help(say("Search your GitHub repos again", "GitHub'daki depoları yeniden ara"))
        }
    }

    private var entry: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(say("Repo address", "Repo adresi")).font(.note.weight(.medium)).foregroundStyle(Palette.muted)
            HStack(spacing: 6) {
                TextField(say("Repo address", "Repo adresi"), text: $address, prompt: Text(say("https://github.com/owner/repo", "https://github.com/kullanıcı/repo")))
                    .labelsHidden()
                    .modifier(FieldPlate(height: 26))
                    .onSubmit { model.connect(address) }
                Button(say("Connect", "Bağlan")) { model.connect(address) }
                    .buttonStyle(.push())
                    .disabled(!isIdle || address.trimmingCharacters(in: .whitespaces).isEmpty
                        || address.lowercased() == (RepositorySection.site + model.settings.remote).lowercased()
                        || [model.settings.remote, model.settings.shown].contains(address.trimmingCharacters(in: .whitespaces)))
            }
            Text(say("Paste a repo address, owner/repo, or just a repo name to connect to it. Addresses on other git servers work too (https or ssh), such as git@gitlab.example.com:group/repo.git; create the empty private repo there first.",
                     "Başka bir repoya bağlanmak için adresini, kullanıcı/repo ya da yalnız repo adını yazıp Bağlan'a basın. Başka git sunucularındaki adresler de olur (https ya da ssh), örneğin git@gitlab.ornek.com:grup/repo.git; boş ve gizli repoyu önce orada açın."))
                .font(.note).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
    }

    var body: some View {
        Block(title: title, rowHeight: 46) {
            if !model.settings.remote.isEmpty { connected }
            if let stateLine { message(stateLine.text, stateLine.symbol, stateLine.color) }
            if let problem = model.setupProblem { message(problem, "exclamationmark.triangle.fill", Palette.red) }
            if isOpen {
                finding.frame(minHeight: 34)
                ForEach(model.found) { repository in
                    row(repository)
                }
                if let problem = model.searchProblem { message(problem, "exclamationmark.triangle", Palette.muted) }
                entry
            }
        }
        .onAppear { fill() }
        .onChange(of: model.settings) { fill() }
        .onChange(of: model.login) {
            if address.isEmpty { fill() }
        }
        .onChange(of: model.pendingChange) {
            if model.pendingChange == nil { fill() }
        }
    }

    private func row(_ repository: FoundRepository) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                RepositorySection.name(repository)
                Text(say("Created \(Texts.moment(repository.created)) · updated \(Texts.moment(repository.pushed))", "Oluşturuldu \(Texts.moment(repository.created)) · güncellendi \(Texts.moment(repository.pushed))"))
                    .font(.note).foregroundStyle(Palette.muted).lineLimit(1)
                Text(say("Last pushed by \(repository.host ?? "unknown")", "Son gönderen \(repository.host ?? "bilinmiyor")") + " · \(RepositorySection.contents(repository))")
                    .font(.note).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if repository.name.lowercased() == model.settings.remote.lowercased() {
                Tag(text: say("Connected", "Bağlı"), symbol: "checkmark")
            } else {
                Button(say("Connect", "Bağlan")) { model.setUpRepository(repository.name) }
                    .buttonStyle(.push())
                    .disabled(!isIdle || !repository.canWrite)
                    .help(repository.canWrite ? say("Sync your sessions with this repo", "Konuşmaları bu depoyla eşitle") : say("You don't have write access to this repo", "Bu depoya yazma izniniz yok"))
            }
        }
        .padding(.vertical, 8)
    }

    static func name(_ repository: FoundRepository) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.muted)
                .accessibilityLabel(say("Private repo", "Gizli repo"))
                .help(say("Private repo", "Gizli repo"))
            Text(repository.name).font(.rowStrong).lineLimit(1).truncationMode(.middle)
        }
    }

    static func contents(_ repository: FoundRepository) -> String {
        switch repository.hasData {
        case true?: return Texts.size(repository.kilobytes * 1024)
        case false?: return say("empty (template only)", "boş (yalnız şablon)")
        case nil: return say("details unavailable", "ayrıntı alınamadı")
        }
    }

    private func message(_ text: String, _ symbol: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
            Text(text).font(.note).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .foregroundStyle(color)
        .padding(.vertical, 8)
    }
}

struct RepositoryChangeSheet: View {
    @ObservedObject var model: AppModel
    let change: RepositoryChange

    private var others: [FoundRepository] {
        change.exists ? [] : model.found.filter {
            $0.name.lowercased() != change.name.lowercased() && $0.name.lowercased() != change.current.lowercased()
        }
    }

    private func accept(_ name: String) {
        model.pendingChange = nil
        model.setUpRepository(name)
    }

    private func create(_ name: String) {
        model.pendingChange = nil
        model.createRepository(name)
    }

    private var heading: String {
        if !change.exists { return say("No such repo on GitHub", "GitHub'da böyle bir repo yok") }
        return change.current.isEmpty ? say("Connect to this repo?", "Bu repoya bağlanılsın mı?") : say("Change the connected repo?", "Bağlı repo değiştirilsin mi?")
    }

    private var explanation: String {
        if !change.exists {
            return say("You may have mistyped the name. If you continue, a new, empty, private repo is created with this name.",
                       "Adı yanlış yazmış olabilirsiniz. Devam ederseniz bu adla yeni, boş ve gizli bir repo açılır.")
        }
        let base = change.current.isEmpty ? say("Your sessions will sync with this repo.", "Konuşmalar bu repoyla eşitlenecek.")
            : say("From now on your sessions sync with the new repo. Nothing in the old repo is deleted.", "Bundan sonra konuşmalar yeni repoyla eşitlenir. Eski repodaki hiçbir şey silinmez.")
        return base + (change.ours ? "" : say(" This repo wasn't created by Claude Git Sync; a template is added to it (a few README lines and a small identity file).",
                                              " Bu repoyu Claude Git Sync açmadı; içine şablon (README'ye birkaç satır ve küçük bir kimlik dosyası) eklenecek."))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: change.exists ? "arrow.left.arrow.right" : "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(change.exists ? Palette.accentInk : Palette.amber)
                    .frame(width: 40, height: 40)
                    .background(change.exists ? Palette.accentSoft : Palette.amberSoft, in: .circle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(heading).font(.headline)
                    Text(explanation).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Block(rowHeight: 36) {
                if !change.current.isEmpty {
                    HStack {
                        Text(say("Connected now", "Şu an bağlı")).foregroundStyle(Palette.muted)
                        Spacer(minLength: 12)
                        Text(Settings(remote: change.current).shown).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    }
                }
                HStack {
                    Text(change.exists ? say("New", "Yeni") : say("Repo to create", "Açılacak repo")).foregroundStyle(Palette.muted)
                    Spacer(minLength: 12)
                    Text(Settings(remote: change.name).shown).font(.rowStrong).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
            }
            if !others.isEmpty {
                Block(title: say("Did you mean one of these?", "Bunlardan birini mi kastettiniz?"), rowHeight: 46) {
                    ForEach(others) { repository in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                RepositorySection.name(repository)
                                Text(say("Updated \(Texts.moment(repository.pushed))", "Güncellendi \(Texts.moment(repository.pushed))") + " · \(RepositorySection.contents(repository))")
                                    .font(.note).foregroundStyle(Palette.muted)
                            }
                            Spacer(minLength: 12)
                            Button(say("Connect to This", "Buna bağlan")) { accept(repository.name) }
                                .buttonStyle(.push())
                                .disabled(!repository.canWrite)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                if change.exists {
                    Button(say("Cancel", "Vazgeç"), role: .cancel) { model.pendingChange = nil }
                        .buttonStyle(.push(height: 28))
                        .keyboardShortcut(.cancelAction)
                    Button(change.current.isEmpty ? say("Connect", "Bağlan") : say("Change", "Değiştir")) { accept(change.name) }
                        .buttonStyle(.push(.primary, height: 28))
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(say("Create Private Repo", "Yeni gizli repo oluştur")) { create(change.name) }
                        .buttonStyle(.push(height: 28))
                    Button(say("Cancel", "Vazgeç"), role: .cancel) { model.pendingChange = nil }
                        .buttonStyle(.push(.primary, height: 28))
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .font(.row)
        .foregroundStyle(Palette.ink)
        .background(Palette.page)
        .presentationBackground(Palette.page)
        .onExitCommand { model.pendingChange = nil }
    }
}
