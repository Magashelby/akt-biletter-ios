import SwiftUI
import UIKit

struct CourierView: View {
    @EnvironmentObject var store: ExamStore
    @EnvironmentObject var audio: AudioEngine
    @State private var randomTicket: ExamTicket?
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    private let rates: [Float] = [0.85, 1.0, 1.15, 1.25, 1.5]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    randomTicketButton

                    if let blk = audio.activeBlock, let qa = audio.activeQA {
                        livePlayerStage(block: blk, qa: qa)
                        chaptersCard(block: blk)
                    }

                    if let blocks = store.dataset?.blocks {
                        blockPlaylistsSection(blocks: blocks)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Курьер режимі")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 10) {
                        ProgressBadgeView()
                        Button(action: { store.cycleTheme() }) {
                            Image(systemName: themeIcon)
                                .font(.system(size: 16, weight: .semibold))
                        }
                    }
                }
            }
            .sheet(item: $randomTicket) { ticket in
                TicketDetailSheet(ticket: ticket)
            }
        }
    }

    private var themeIcon: String {
        switch store.theme {
        case .system: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }

    private func rateLabel(_ r: Float) -> String {
        switch r {
        case 0.85: return "0.85×"
        case 1.0:  return "1×"
        case 1.15: return "1.15×"
        case 1.25: return "1.25×"
        case 1.5:  return "1.5×"
        default:   return String(format: "%.2f×", r)
        }
    }

    private var randomTicketButton: some View {
        Button {
            if let list = store.dataset?.tickets, let pick = list.randomElement() {
                randomTicket = pick
                Haptics.medium()
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Кездейсоқ билет (1–25)")
                        .font(.headline)
                    Text("Емтихан сияқты тексеру")
                        .font(.caption)
                        .opacity(0.88)
                }
                Spacer()
                Image(systemName: "dice.fill")
                    .font(.title2)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(
                LinearGradient(
                    colors: [Color(hex: "#0A84FF"), Color(hex: "#5E5CE6")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Color(hex: "#0A84FF").opacity(0.28), radius: 10, y: 5)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func livePlayerStage(block: TopicBlock, qa: QAItem) -> some View {
        let blockColor = Color(hex: block.color)
        let isPlayingBlock: Bool = {
            if case .block = audio.mode { return audio.isPlaying }
            return false
        }()
        let shouldHide = store.autoHideAnswer && audio.phase != .answer && !audio.manualReveal
        let isLearned = store.learnedIds.contains(qa.id)

        VStack(alignment: .leading, spacing: 12) {
            // Top Meta Row
            HStack {
                Text("Блок \(block.id) • \(block.title)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(blockColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(blockColor.opacity(0.14))
                    .clipShape(Capsule())
                    .lineLimit(1)

                Spacer()

                Text("Сұрақ \(audio.currentChapterIndex + 1) / \(block.chapters.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }

            // Phase Banner
            phaseBannerView

            // Question Title
            Text(qa.question)
                .font(.system(size: 18, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)

            // Ticket badges
            HStack(spacing: 6) {
                ForEach(qa.tickets, id: \.self) { tk in
                    Text("Билет №\(tk)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }

            // Answer Reveal Box
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(shouldHide ? "Жауап жасырылды (алдымен ойлан)" : "Тірек жауап және мысал")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(shouldHide ? "Көрсету" : "Жасыру") {
                        withAnimation(.easeOut(duration: 0.18)) {
                            audio.manualReveal.toggle()
                        }
                        Haptics.light()
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Capsule())
                }

                AnswerBodyView(qa: qa)
                    .blur(radius: shouldHide ? 7 : 0)
                    .opacity(shouldHide ? 0.35 : 1.0)
                    .allowsHitTesting(!shouldHide)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Scrubber
            VStack(spacing: 2) {
                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubValue : audio.currentTime },
                        set: { newVal in
                            scrubValue = newVal
                            isScrubbing = true
                        }
                    ),
                    in: 0...max(audio.duration, 1),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            if case .clip = audio.mode {
                                audio.loadBlock(audio.currentBlockId, autoplay: false, chapterIndex: audio.currentChapterIndex)
                            }
                            audio.seek(to: scrubValue)
                        }
                    }
                )
                .tint(Color(hex: "#0A84FF"))

                HStack {
                    Text(TimeFmt.mmss(isScrubbing ? scrubValue : audio.currentTime))
                    Spacer()
                    Text(TimeFmt.mmss(audio.duration))
                }
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
                .monospacedDigit()
            }

            // Giant Thumb Transport Controls
            HStack {
                Spacer()
                Button { audio.jumpChapter(delta: -1) } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.title3)
                        .frame(width: 48, height: 48)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Circle())
                }

                Spacer()
                Button { audio.seekBy(-10) } label: {
                    Image(systemName: "gobackward.10")
                        .font(.title3.weight(.semibold))
                        .frame(width: 48, height: 48)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Circle())
                }

                Spacer()
                Button {
                    if case .clip = audio.mode {
                        audio.loadBlock(audio.currentBlockId, autoplay: true, chapterIndex: audio.currentChapterIndex)
                    } else {
                        audio.togglePlayPause()
                    }
                } label: {
                    Image(systemName: isPlayingBlock ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 68, height: 68)
                        .background(Color(hex: "#0A84FF"))
                        .clipShape(Circle())
                        .shadow(color: Color(hex: "#0A84FF").opacity(0.35), radius: 12, y: 5)
                }

                Spacer()
                Button { audio.seekBy(10) } label: {
                    Image(systemName: "goforward.10")
                        .font(.title3.weight(.semibold))
                        .frame(width: 48, height: 48)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Circle())
                }

                Spacer()
                Button { audio.jumpChapter(delta: 1) } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.title3)
                        .frame(width: 48, height: 48)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Circle())
                }
                Spacer()
            }
            .buttonStyle(.plain)
            .padding(.vertical, 4)

            Divider()

            // Speed Pills + Learned Button
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(rates, id: \.self) { r in
                        let selected = abs(audio.playbackRate - r) < 0.01
                        Button {
                            audio.setRate(r)
                        } label: {
                            Text(rateLabel(r))
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(selected ? Color(uiColor: .systemBackground) : Color.clear)
                                .foregroundColor(selected ? .primary : .secondary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color(uiColor: .secondarySystemFill))
                .clipShape(Capsule())

                Spacer()

                Button {
                    store.toggleLearned(qa.id)
                } label: {
                    Label(isLearned ? "Жатталды" : "Жаттадым", systemImage: "checkmark")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(isLearned ? Color.green : Color.green.opacity(0.15))
                        .foregroundColor(isLearned ? .white : .green)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 10, y: 3)
    }

    @ViewBuilder
    private var phaseBannerView: some View {
        switch audio.phase {
        case .question:
            HStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .foregroundColor(.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Сұрақ (Gemini TTS)")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.blue)
                    Text("Сұрақты мұқият тыңда")
                        .font(.caption)
                        .foregroundColor(.blue.opacity(0.85))
                }
                Spacer()
            }
            .padding(12)
            .background(Color.blue.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

        case .think(let rem):
            HStack(spacing: 10) {
                Image(systemName: "brain.head.profile")
                    .foregroundColor(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ойлан! Дауыстап айт")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.orange)
                    Text("10 секундтық үзіліс")
                        .font(.caption)
                        .foregroundColor(.orange.opacity(0.85))
                }
                Spacer()
                Text("\(rem)с")
                    .font(.title3.weight(.heavy))
                    .foregroundColor(.orange)
                    .monospacedDigit()
                Button("Жауап ⏭") {
                    audio.skipThinkToAnswer()
                }
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange)
                .clipShape(Capsule())
            }
            .padding(12)
            .background(Color.orange.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

        case .answer:
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundColor(.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Жауап (Gemini TTS)")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.green)
                    Text("Өз жауабыңмен салыстыр")
                        .font(.caption)
                        .foregroundColor(.green.opacity(0.85))
                }
                Spacer()
            }
            .padding(12)
            .background(Color.green.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func chaptersCard(block: TopicBlock) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Блок \(block.id) сұрақтары (\(block.chapters.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Button(store.autoHideAnswer ? "Жауапты жасыру: ҚОС" : "Жауапты жасыру: ӨШІР") {
                    store.toggleAutoHide()
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(Color(hex: "#0A84FF"))
            }
            .padding(.horizontal, 4)

            VStack(spacing: 6) {
                ForEach(Array(block.chapters.enumerated()), id: \.element.id) { idx, ch in
                    if let qa = store.qa(for: ch.qaId) {
                        let isActive = idx == audio.currentChapterIndex
                        let isDone = store.learnedIds.contains(qa.id)
                        Button {
                            audio.loadBlock(block.id, autoplay: true, chapterIndex: idx)
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(isDone ? Color.green : (isActive ? Color(hex: "#0A84FF") : Color(uiColor: .tertiarySystemFill)))
                                        .frame(width: 26, height: 26)
                                    Text(isDone ? "✓" : "\(idx + 1)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor((isDone || isActive) ? .white : .primary)
                                }
                                Text(qa.question)
                                    .font(.subheadline.weight(isActive ? .semibold : .regular))
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Text(TimeFmt.mmss(ch.qStart))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .monospacedDigit()
                            }
                            .padding(10)
                            .background(isActive ? Color(hex: "#0A84FF").opacity(0.12) : Color(uiColor: .secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(10)
            .background(Color(uiColor: .systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func blockPlaylistsSection(blocks: [TopicBlock]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("9 Аудио-блок (экран өшірулі күйде істейді)")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 4)

            ForEach(blocks) { blk in
                let isCurrent: Bool = {
                    if case .block(let bid) = audio.mode { return bid == blk.id }
                    return false
                }()
                let doneCount = blk.qaIds.filter { store.learnedIds.contains($0) }.count
                let progress = blk.qaIds.isEmpty ? 0 : Double(doneCount) / Double(blk.qaIds.count)

                Button {
                    if isCurrent {
                        audio.togglePlayPause()
                    } else {
                        audio.loadBlock(blk.id, autoplay: true, chapterIndex: 0)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text("\(blk.id)")
                            .font(.headline.weight(.heavy))
                            .foregroundColor(.white)
                            .frame(width: 42, height: 42)
                            .background(Color(hex: blk.color))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(blk.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.leading)
                            HStack(spacing: 6) {
                                Text("\(blk.qaIds.count) сұрақ")
                                Text("•")
                                Text(TimeFmt.minSecLabel(blk.duration))
                                Text("•")
                                Text("\(doneCount)/\(blk.qaIds.count)")
                                    .foregroundColor(doneCount == blk.qaIds.count ? .green : .secondary)
                            }
                            .font(.caption)
                            .foregroundColor(.secondary)

                            ProgressView(value: progress)
                                .tint(.green)
                        }

                        Spacer()

                        Image(systemName: (isCurrent && audio.isPlaying) ? "pause.fill" : "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(isCurrent ? .white : .primary)
                            .frame(width: 36, height: 36)
                            .background(isCurrent ? Color(hex: "#0A84FF") : Color(uiColor: .secondarySystemFill))
                            .clipShape(Circle())
                    }
                    .padding(12)
                    .background(Color(uiColor: .systemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(isCurrent ? Color(hex: "#0A84FF") : Color.clear, lineWidth: 1.5)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Shared Reusable Subviews

struct ProgressBadgeView: View {
    @EnvironmentObject var store: ExamStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark")
                .font(.caption2.weight(.bold))
            Text("\(store.learnedIds.count)/\(store.totalUniqueCount)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
        }
        .foregroundColor(.green)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.green.opacity(0.14))
        .clipShape(Capsule())
    }
}

struct AnswerBodyView: View {
    let qa: QAItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("⚡ \(qa.mnemonic)")
                .font(.footnote.weight(.semibold))
                .foregroundColor(Color(hex: "#0A84FF"))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: "#0A84FF").opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(qa.bullets.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .font(.body.weight(.bold))
                            .foregroundColor(.secondary)
                        Text(line)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !qa.example.isEmpty {
                Text(qa.example)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundColor(Color(white: 0.94))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.1, green: 0.1, blue: 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}
