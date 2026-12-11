import SwiftUI
import UIKit

@main
struct AKTBiletterApp: App {
    @StateObject private var store = ExamStore()
    @StateObject private var audio = AudioEngine()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .environmentObject(audio)
                .preferredColorScheme(store.theme.colorScheme)
                .onAppear {
                    audio.attach(store: store)
                }
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject var store: ExamStore
    @EnvironmentObject var audio: AudioEngine
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                CourierView()
                    .tabItem {
                        Label("Курьер", systemImage: "headphones")
                    }
                    .tag(0)

                TicketsListView()
                    .tabItem {
                        Label("Билеттер", systemImage: "doc.text.fill")
                    }
                    .tag(1)

                BlocksOverviewView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("9 Блок", systemImage: "square.grid.2x2.fill")
                    }
                    .tag(2)

                FlashcardsView()
                    .tabItem {
                        Label("Карточки", systemImage: "rectangle.stack.fill")
                    }
                    .tag(3)
            }
            .tint(Color(hex: "#0A84FF"))

            if selectedTab != 0 && audio.isPlaying {
                MiniPlayerOverlay(onTapOpen: { selectedTab = 0 })
                    .padding(.horizontal, 12)
                    .padding(.bottom, 58)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

struct MiniPlayerOverlay: View {
    @EnvironmentObject var store: ExamStore
    @EnvironmentObject var audio: AudioEngine
    let onTapOpen: () -> Void

    private var titleText: String {
        switch audio.mode {
        case .block:
            return audio.activeQA?.question ?? audio.activeBlock?.title ?? "АКТ Билеттер"
        case .clip(let qid, _):
            return store.qa(for: qid)?.question ?? "АКТ Билеттер"
        }
    }

    private var subtitleText: String {
        switch audio.mode {
        case .block(let bid):
            let ph: String
            switch audio.phase {
            case .question: ph = "Сұрақ"
            case .think(let r): ph = "Ойлан (\(r)с)"
            case .answer: ph = "Жауап"
            }
            return "Блок \(bid) • \(ph)"
        case .clip(_, let isQ):
            return isQ ? "Сұрақ" : "Жауап"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTapOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleText)
                        .font(.caption.weight(.bold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button { audio.togglePlayPause() } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button { audio.jumpChapter(delta: 1) } label: {
                Image(systemName: "forward.end.fill")
                    .font(.caption.weight(.bold))
                    .frame(width: 32, height: 32)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.14), radius: 12, y: 4)
    }
}
