import SwiftUI
import UIKit

// MARK: - Tab 2: Tickets (1–25)

enum TicketFilter: String, CaseIterable {
    case all = "Барлығы"
    case todo = "Жатталмаған"
    case done = "Жатталған"
}

struct TicketsListView: View {
    @EnvironmentObject var store: ExamStore
    @State private var searchText = ""
    @State private var filter: TicketFilter = .all
    @State private var selectedTicket: ExamTicket?

    private var filteredTickets: [ExamTicket] {
        guard let ds = store.dataset else { return [] }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ds.tickets.filter { matchesTicket($0, dataset: ds, query: q) }
    }

    private func matchesTicket(_ t: ExamTicket, dataset ds: ExamDataset, query q: String) -> Bool {
        let d1 = store.learnedIds.contains(t.q1)
        let d2 = store.learnedIds.contains(t.q2)
        let allDone = d1 && d2
        if filter == .done && !allDone { return false }
        if filter == .todo && allDone { return false }
        if q.isEmpty { return true }

        let qa1 = ds.qa[t.q1]
        let qa2 = ds.qa[t.q2]
        var parts: [String] = ["билет \(t.num)", "\(t.num)"]
        parts.append(t.q1Text ?? qa1?.question ?? "")
        parts.append(t.q2Text ?? qa2?.question ?? "")
        if let m1 = qa1?.mnemonic { parts.append(m1) }
        if let m2 = qa2?.mnemonic { parts.append(m2) }
        if let b1 = qa1?.bullets { parts.append(contentsOf: b1) }
        if let b2 = qa2?.bullets { parts.append(contentsOf: b2) }
        return parts.joined(separator: " ").lowercased().contains(q)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Сүзгі", selection: $filter) {
                    ForEach(TicketFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        if filteredTickets.isEmpty {
                            Text("Сұраныс бойынша билет табылмады")
                                .foregroundColor(.secondary)
                                .padding(.top, 40)
                        } else {
                            ForEach(filteredTickets) { ticket in
                                ticketRow(ticket)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 32)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Емтихан билеттері")
            .searchable(text: $searchText, prompt: "Билет № немесе сөз (Python, Excel, БЖБ...)")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ProgressBadgeView()
                }
            }
            .sheet(item: $selectedTicket) { ticket in
                TicketDetailSheet(ticket: ticket)
            }
        }
    }

    private func ticketRow(_ ticket: ExamTicket) -> some View {
        let qa1 = store.qa(for: ticket.q1)
        let qa2 = store.qa(for: ticket.q2)
        let b1Color = Color(hex: store.block(for: qa1?.block ?? 1)?.color ?? "#0A84FF")
        let b2Color = Color(hex: store.block(for: qa2?.block ?? 1)?.color ?? "#0A84FF")
        let doneCount = (store.learnedIds.contains(ticket.q1) ? 1 : 0) + (store.learnedIds.contains(ticket.q2) ? 1 : 0)

        return Button {
            selectedTicket = ticket
            Haptics.light()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("№ \(ticket.num) Емтихан билеті")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.primary)
                    Spacer()
                    Text(doneCount == 2 ? "✓ 2/2" : "\(doneCount)/2")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(doneCount == 2 ? Color.green.opacity(0.15) : (doneCount == 1 ? Color.orange.opacity(0.15) : Color(uiColor: .tertiarySystemFill)))
                        .foregroundColor(doneCount == 2 ? .green : (doneCount == 1 ? .orange : .secondary))
                        .clipShape(Capsule())
                }

                questionPreviewLine(num: "1.", text: ticket.q1Text ?? qa1?.question ?? "", color: b1Color, dupOf: ticket.q1DupOf)
                questionPreviewLine(num: "2.", text: ticket.q2Text ?? qa2?.question ?? "", color: b2Color, dupOf: ticket.q2DupOf)
            }
            .padding(14)
            .background(Color(uiColor: .systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func questionPreviewLine(num: String, text: String, color: Color, dupOf: String?) -> some View {
        let numText = Text(num + " ").bold()
        let bodyText = Text(text)
        let dupText: Text = dupOf.map {
            Text("  [=\($0)]").foregroundColor(Color(hex: "#0A84FF")).font(.caption.bold())
        } ?? Text("")

        return HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .padding(.top, 6)
            (numText + bodyText + dupText)
                .font(.footnote)
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
        }
    }
}

// MARK: - Ticket & Single QA Sheets

struct TicketDetailSheet: View {
    @EnvironmentObject var store: ExamStore
    @Environment(\.dismiss) var dismiss
    @State var currentNum: Int

    init(ticket: ExamTicket) {
        _currentNum = State(initialValue: ticket.num)
    }

    private var ticket: ExamTicket? {
        store.dataset?.tickets.first(where: { $0.num == currentNum })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let t = ticket,
                   let qa1 = store.qa(for: t.q1),
                   let qa2 = store.qa(for: t.q2) {
                    VStack(spacing: 14) {
                        QADetailCard(qa: qa1, label: "\(t.num).1 сұрақ", dupOf: t.q1DupOf)
                        QADetailCard(qa: qa2, label: "\(t.num).2 сұрақ", dupOf: t.q2DupOf)

                        HStack(spacing: 10) {
                            Button {
                                currentNum = currentNum == 1 ? 25 : currentNum - 1
                                Haptics.light()
                            } label: {
                                Text("← №\(currentNum == 1 ? 25 : currentNum - 1)")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color(uiColor: .secondarySystemFill))
                                    .clipShape(Capsule())
                            }
                            Button {
                                currentNum = currentNum == 25 ? 1 : currentNum + 1
                                Haptics.light()
                            } label: {
                                Text("№\(currentNum == 25 ? 1 : currentNum + 1) →")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color(uiColor: .secondarySystemFill))
                                    .clipShape(Capsule())
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("№ \(currentNum) Емтихан билеті")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Жабу") { dismiss() }
                        .font(.body.weight(.semibold))
                }
            }
        }
    }
}

struct SingleQASheet: View {
    let qa: QAItem
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                QADetailCard(qa: qa, label: "Билет №\(qa.tickets.joined(separator: ", "))", dupOf: nil)
                    .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Билет №\(qa.tickets.joined(separator: ", "))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Жабу") { dismiss() }
                        .font(.body.weight(.semibold))
                }
            }
        }
    }
}

struct QADetailCard: View {
    @EnvironmentObject var store: ExamStore
    @EnvironmentObject var audio: AudioEngine
    let qa: QAItem
    let label: String
    let dupOf: String?

    var body: some View {
        let blkColor = Color(hex: store.block(for: qa.block)?.color ?? "#0A84FF")
        let isDone = store.learnedIds.contains(qa.id)
        let playingQ: Bool = {
            if case .clip(let id, let isQ) = audio.mode { return id == qa.id && isQ && audio.isPlaying }
            return false
        }()
        let playingA: Bool = {
            if case .clip(let id, let isQ) = audio.mode { return id == qa.id && !isQ && audio.isPlaying }
            return false
        }()

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(label) • Блок \(qa.block)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(blkColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(blkColor.opacity(0.14))
                    .clipShape(Capsule())

                if let dup = dupOf {
                    Text("Билет \(dup)-мен бірдей")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(Color(hex: "#0A84FF"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: "#0A84FF").opacity(0.12))
                        .clipShape(Capsule())
                }
                Spacer()
            }

            Text(qa.question)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        audio.playClip(qaId: qa.id, isQuestion: true)
                    } label: {
                        Label(
                            playingQ ? "Тоқтату" : "Сұрақ (\(Int(qa.qDuration.rounded()))с)",
                            systemImage: playingQ ? "pause.fill" : "mic.fill"
                        )
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Capsule())
                    }

                    Button {
                        audio.playClip(qaId: qa.id, isQuestion: false)
                    } label: {
                        Label(
                            playingA ? "Тоқтату" : "Жауап (\(Int(qa.aDuration.rounded()))с)",
                            systemImage: playingA ? "pause.fill" : "headphones"
                        )
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(hex: "#0A84FF"))
                        .clipShape(Capsule())
                    }

                    Button {
                        store.toggleLearned(qa.id)
                    } label: {
                        Label(isDone ? "Жатталды" : "Жаттадым", systemImage: "checkmark")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isDone ? Color.green : Color.green.opacity(0.15))
                            .foregroundColor(isDone ? .white : .green)
                            .clipShape(Capsule())
                    }
                }
                .buttonStyle(.plain)
            }

            AnswerBodyView(qa: qa)
        }
        .padding(16)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Tab 3: 9 Blocks + Universal Skeleton

struct BlocksOverviewView: View {
    @EnvironmentObject var store: ExamStore
    @EnvironmentObject var audio: AudioEngine
    @Binding var selectedTab: Int

    @State private var skeletonExpanded = true
    @State private var openBlocks: Set<Int> = [1]
    @State private var inspectedQA: QAItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let sk = store.dataset?.skeleton {
                        skeletonCard(sk)
                    }

                    if let blocks = store.dataset?.blocks {
                        ForEach(blocks) { blk in
                            blockAccordion(blk)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("9 Негізгі блок")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ProgressBadgeView()
                }
            }
            .sheet(item: $inspectedQA) { qa in
                SingleQASheet(qa: qa)
            }
        }
    }

    private func skeletonCard(_ sk: UniversalSkeleton) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    skeletonExpanded.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sk.acronym)
                            .font(.headline.weight(.heavy))
                            .foregroundColor(Color(hex: "#0A84FF"))
                        Text(sk.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.primary)
                    }
                    Spacer()
                    Image(systemName: skeletonExpanded ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(Color(hex: "#0A84FF"))
                }
            }
            .buttonStyle(.plain)

            if skeletonExpanded {
                Text(sk.desc)
                    .font(.caption)
                    .foregroundColor(.secondary)

                ForEach(sk.steps) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Text(step.letter)
                            .font(.subheadline.weight(.heavy))
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color(hex: "#0A84FF"))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.name)
                                .font(.footnote.weight(.bold))
                            Text(step.detail)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(14)
        .background(Color(hex: "#0A84FF").opacity(0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(hex: "#0A84FF").opacity(0.25), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func blockAccordion(_ blk: TopicBlock) -> some View {
        let isOpen = openBlocks.contains(blk.id)
        let doneCount = blk.qaIds.filter { store.learnedIds.contains($0) }.count

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    if isOpen { openBlocks.remove(blk.id) } else { openBlocks.insert(blk.id) }
                }
            } label: {
                HStack(spacing: 12) {
                    Text("\(blk.id)")
                        .font(.subheadline.weight(.heavy))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color(hex: blk.color))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(blk.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.leading)
                        Text("\(blk.qaIds.count) сұрақ • Жатталды: \(doneCount)/\(blk.qaIds.count)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if isOpen {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("💡 \(blk.shortTip)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Button {
                        audio.loadBlock(blk.id, autoplay: true, chapterIndex: 0)
                        selectedTab = 0
                    } label: {
                        Label(
                            "Курьер режимінде осы блокты тыңдау (\(TimeFmt.minSecLabel(blk.duration)))",
                            systemImage: "headphones"
                        )
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(hex: "#0A84FF"))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    ForEach(blk.qaIds, id: \.self) { qid in
                        if let qa = store.qa(for: qid) {
                            let isDone = store.learnedIds.contains(qid)
                            HStack(spacing: 10) {
                                Button {
                                    inspectedQA = qa
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text((isDone ? "✅ " : "") + qa.question)
                                            .font(.footnote.weight(.semibold))
                                            .foregroundColor(.primary)
                                            .multilineTextAlignment(.leading)
                                        Text("Билет: \(qa.tickets.joined(separator: ", "))")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    audio.playClip(qaId: qid, isQuestion: false)
                                } label: {
                                    Image(systemName: "headphones")
                                        .font(.footnote.weight(.semibold))
                                        .frame(width: 34, height: 34)
                                        .background(Color(uiColor: .secondarySystemFill))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 6)
                            if qid != blk.qaIds.last {
                                Divider()
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Tab 4: Flashcards (Active Recall)

struct FlashcardsView: View {
    @EnvironmentObject var store: ExamStore
    @EnvironmentObject var audio: AudioEngine

    @State private var selectedFilter: String = "todo" // "todo", "all", or block id string
    @State private var queue: [String] = []
    @State private var flipped: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    filterChipsBar

                    if let qid = queue.first, let qa = store.qa(for: qid) {
                        flashcardBody(qa: qa)
                    } else {
                        VStack(spacing: 14) {
                            Text("🎉").font(.system(size: 48))
                            Text("Керемет! Бұл топтағы барлық сұрақ жатталды!")
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Button("Барлық сұрақтарды қайталау") {
                                selectedFilter = "all"
                                rebuildQueue()
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(Color(hex: "#0A84FF"))
                            .clipShape(Capsule())
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity)
                        .background(Color(uiColor: .systemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Карточки")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ProgressBadgeView()
                }
            }
            .onAppear {
                if queue.isEmpty { rebuildQueue() }
            }
        }
    }

    private var filterChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton(key: "todo", title: "Тек жатталмаған")
                chipButton(key: "all", title: "Барлығы (\(store.totalUniqueCount))")
                if let blocks = store.dataset?.blocks {
                    ForEach(blocks) { b in
                        chipButton(key: "\(b.id)", title: "Блок \(b.id)")
                    }
                }
            }
        }
    }

    private func chipButton(key: String, title: String) -> some View {
        let active = selectedFilter == key
        return Button(title) {
            selectedFilter = key
            rebuildQueue()
            Haptics.light()
        }
        .font(.caption.weight(.bold))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(active ? Color(hex: "#0A84FF") : Color(uiColor: .systemBackground))
        .foregroundColor(active ? .white : .secondary)
        .clipShape(Capsule())
        .buttonStyle(.plain)
    }

    private func flashcardBody(qa: QAItem) -> some View {
        let blkColor = Color(hex: store.block(for: qa.block)?.color ?? "#0A84FF")
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Блок \(qa.block) • Билет №\(qa.tickets.joined(separator: ", "))")
                    .font(.caption.weight(.bold))
                    .foregroundColor(blkColor)
                Spacer()
                Text("Қалды: \(queue.count)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }

            Text(qa.question)
                .font(.title3.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    audio.playClip(qaId: qa.id, isQuestion: true)
                } label: {
                    Label("Сұрақ", systemImage: "mic.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Capsule())
                }
                Button {
                    audio.playClip(qaId: qa.id, isQuestion: false)
                } label: {
                    Label("Жауап", systemImage: "headphones")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(hex: "#0A84FF"))
                        .clipShape(Capsule())
                }
            }
            .buttonStyle(.plain)

            if flipped {
                AnswerBodyView(qa: qa)

                HStack(spacing: 10) {
                    Button {
                        if let first = queue.first {
                            queue.removeFirst()
                            queue.append(first)
                        }
                        flipped = false
                        Haptics.light()
                    } label: {
                        Label("Қайталау", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.orange)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.orange.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button {
                        store.markLearned(qa.id)
                        if !queue.isEmpty { queue.removeFirst() }
                        flipped = false
                    } label: {
                        Label("Білемін", systemImage: "checkmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.green)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            } else {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        flipped = true
                    }
                    Haptics.light()
                } label: {
                    Label("Жауапты ашу (алдымен ойша айт)", systemImage: "eye.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(Color(hex: "#0A84FF"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color(hex: "#0A84FF").opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
            }
        }
        .padding(18)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func rebuildQueue() {
        guard let ds = store.dataset else { return }
        let allIds = Array(ds.qa.keys)
        var items: [String]
        if selectedFilter == "todo" {
            items = allIds.filter { !store.learnedIds.contains($0) }
        } else if selectedFilter == "all" {
            items = allIds
        } else if let bid = Int(selectedFilter) {
            items = allIds.filter { ds.qa[$0]?.block == bid }
        } else {
            items = allIds
        }
        queue = items.shuffled()
        flipped = false
    }
}
