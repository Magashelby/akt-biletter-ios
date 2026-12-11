import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

enum PlaybackMode: Equatable {
    case block(Int)
    case clip(qaId: String, isQuestion: Bool)
}

enum CourierPhase: Equatable {
    case question
    case think(remainingSeconds: Int)
    case answer
}

@MainActor
final class AudioEngine: ObservableObject {
    @Published var mode: PlaybackMode = .block(1)
    @Published var currentBlockId: Int = 1
    @Published var currentChapterIndex: Int = 0
    @Published var phase: CourierPhase = .question
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var playbackRate: Float = 1.0
    @Published var manualReveal: Bool = false

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private weak var store: ExamStore?
    private var cachedArtwork: MPMediaItemArtwork?

    private let rateKey = "akt_rate_v1"
    private let lastBlockKey = "akt_lastblock_v1"

    init() {
        let savedRate = UserDefaults.standard.float(forKey: rateKey)
        if savedRate >= 0.75 && savedRate <= 1.75 {
            playbackRate = savedRate
        }
        let savedBlock = UserDefaults.standard.integer(forKey: lastBlockKey)
        if savedBlock >= 1 && savedBlock <= 9 {
            currentBlockId = savedBlock
            mode = .block(savedBlock)
        }
        configureAudioSession()
        loadArtwork()
        setupRemoteCommands()
        setupObservers()
    }

    func attach(store: ExamStore) {
        self.store = store
        if let blk = store.block(for: currentBlockId) {
            loadBlock(blk.id, autoplay: false, chapterIndex: 0)
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true)
        } catch {
            // Keep running even if audio session fails in simulator
        }
    }

    private func loadArtwork() {
        if let url = ExamStore.resourceURL(relativePath: "icon-512.png"),
           let img = UIImage(contentsOfFile: url.path) {
            cachedArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
    }

    private func setupObservers() {
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                self?.handleTimeTick(time.seconds)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handlePlaybackEnded()
            }
        }

        // Pause cleanly for 2GIS/Yandex voice prompts or phone calls, then resume automatically
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let info = notif.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.isPlaying = false
                case .ended:
                    if let optVal = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let opts = AVAudioSession.InterruptionOptions(rawValue: optVal)
                        if opts.contains(.shouldResume) {
                            self.resumePlay()
                        }
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resumePlay() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seekBy(-10) }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seekBy(10) }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.jumpChapter(delta: -1) }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.jumpChapter(delta: 1) }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = posEvent.positionTime
            Task { @MainActor in self?.seek(to: target) }
            return .success
        }
    }

    // MARK: - Playback Controls

    func loadBlock(_ blockId: Int, autoplay: Bool, chapterIndex: Int = 0) {
        guard let store, let blk = store.block(for: blockId),
              let url = ExamStore.resourceURL(relativePath: blk.audio) else { return }

        let safeIdx = max(0, min(chapterIndex, max(0, blk.chapters.count - 1)))
        let startSec = blk.chapters.indices.contains(safeIdx) ? blk.chapters[safeIdx].qStart : 0

        let needsNewItem: Bool
        if case .block(let oldId) = mode, oldId == blockId, player.currentItem != nil {
            needsNewItem = false
        } else {
            needsNewItem = true
        }

        mode = .block(blockId)
        currentBlockId = blockId
        currentChapterIndex = safeIdx
        manualReveal = false
        duration = blk.duration
        UserDefaults.standard.set(blockId, forKey: lastBlockKey)

        if needsNewItem {
            let item = AVPlayerItem(url: url)
            item.audioTimePitchAlgorithm = .timeDomain
            player.replaceCurrentItem(with: item)
        }

        seek(to: startSec)
        if autoplay {
            resumePlay()
        } else {
            pause()
            syncChapterAndPhase(at: startSec)
            updateNowPlaying()
        }
    }

    func playClip(qaId: String, isQuestion: Bool) {
        guard let store, let qa = store.qa(for: qaId) else { return }

        // Toggle pause if tapping the exact same active clip
        if case .clip(let activeId, let activeQ) = mode, activeId == qaId, activeQ == isQuestion {
            togglePlayPause()
            return
        }

        let relPath = isQuestion ? qa.qAudio : qa.aAudio
        guard let url = ExamStore.resourceURL(relativePath: relPath) else { return }

        mode = .clip(qaId: qaId, isQuestion: isQuestion)
        duration = isQuestion ? qa.qDuration : qa.aDuration
        currentTime = 0

        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        resumePlay()
        Haptics.light()
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            if player.currentItem == nil {
                loadBlock(currentBlockId, autoplay: true, chapterIndex: currentChapterIndex)
            } else {
                resumePlay()
            }
        }
        Haptics.medium()
    }

    func resumePlay() {
        try? AVAudioSession.sharedInstance().setActive(true)
        player.playImmediately(atRate: playbackRate)
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        UserDefaults.standard.set(rate, forKey: rateKey)
        if isPlaying {
            player.rate = rate
        }
        updateNowPlaying()
        Haptics.light()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, max(duration, 0.1)))
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        if case .block = mode {
            syncChapterAndPhase(at: clamped)
        }
        updateNowPlaying()
    }

    func seekBy(_ delta: Double) {
        seek(to: currentTime + delta)
        Haptics.light()
    }

    func jumpChapter(delta: Int) {
        guard let store, let blk = store.block(for: currentBlockId) else { return }
        if case .clip = mode {
            loadBlock(currentBlockId, autoplay: true, chapterIndex: currentChapterIndex)
            return
        }
        let targetIdx = currentChapterIndex + delta
        if blk.chapters.indices.contains(targetIdx) {
            currentChapterIndex = targetIdx
            manualReveal = false
            seek(to: blk.chapters[targetIdx].qStart)
            if !isPlaying { resumePlay() }
        } else if delta > 0 {
            let count = store.dataset?.blocks.count ?? 9
            let nextBlock = (currentBlockId % count) + 1
            loadBlock(nextBlock, autoplay: true, chapterIndex: 0)
        } else if delta < 0 {
            let count = store.dataset?.blocks.count ?? 9
            let prevBlock = currentBlockId == 1 ? count : currentBlockId - 1
            loadBlock(prevBlock, autoplay: true, chapterIndex: 0)
        }
        Haptics.light()
    }

    func skipThinkToAnswer() {
        guard let store, let blk = store.block(for: currentBlockId),
              blk.chapters.indices.contains(currentChapterIndex) else { return }
        let chap = blk.chapters[currentChapterIndex]
        seek(to: chap.aStart)
        if !isPlaying { resumePlay() }
        Haptics.light()
    }

    // MARK: - Live Sync & Now Playing

    private func handleTimeTick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        currentTime = seconds
        if let itemDur = player.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
            duration = itemDur
        }
        if case .block = mode {
            syncChapterAndPhase(at: seconds)
        }
    }

    private func syncChapterAndPhase(at t: Double) {
        guard let store, let blk = store.block(for: currentBlockId), !blk.chapters.isEmpty else { return }
        var found = 0
        for (i, ch) in blk.chapters.enumerated() {
            if t >= ch.qStart - 0.15 {
                found = i
            }
        }
        if found != currentChapterIndex {
            currentChapterIndex = found
            manualReveal = false
            updateNowPlaying()
        }

        let chap = blk.chapters[currentChapterIndex]
        if t >= chap.aStart - 0.25 {
            phase = .answer
        } else if t >= chap.thinkStart - 0.15 {
            let rem = max(0, Int(ceil(chap.thinkEnd - t)))
            phase = .think(remainingSeconds: rem)
        } else {
            phase = .question
        }
    }

    private func handlePlaybackEnded() {
        if case .block = mode {
            let count = store?.dataset?.blocks.count ?? 9
            let nextBlock = (currentBlockId % count) + 1
            loadBlock(nextBlock, autoplay: true, chapterIndex: 0)
        } else {
            isPlaying = false
            updateNowPlaying()
        }
    }

    var activeBlock: TopicBlock? {
        store?.block(for: currentBlockId)
    }

    var activeChapter: AudioChapter? {
        guard let blk = activeBlock, blk.chapters.indices.contains(currentChapterIndex) else { return nil }
        return blk.chapters[currentChapterIndex]
    }

    var activeQA: QAItem? {
        guard let chap = activeChapter else { return nil }
        return store?.qa(for: chap.qaId)
    }

    func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyArtist: "АКТ Билеттер • ЕҰУ",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0,
        ]

        switch mode {
        case .block(let bid):
            if let blk = store?.block(for: bid) {
                info[MPMediaItemPropertyAlbumTitle] = "Блок \(blk.id): \(blk.title)"
                if let qa = activeQA {
                    info[MPMediaItemPropertyTitle] = qa.question
                } else {
                    info[MPMediaItemPropertyTitle] = blk.title
                }
            }
        case .clip(let qaId, let isQ):
            if let qa = store?.qa(for: qaId) {
                info[MPMediaItemPropertyTitle] = "\(isQ ? "Сұрақ" : "Жауап"): \(qa.question)"
                info[MPMediaItemPropertyAlbumTitle] = "Билет №\(qa.tickets.joined(separator: ", "))"
            }
        }

        if let art = cachedArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
