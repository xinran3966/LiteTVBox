import SwiftUI
import UIKit
import AVKit
import AVFoundation

struct NativeAVPlayerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.showsPlaybackControls = true
        vc.entersFullScreenWhenPlaybackBegins = false
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}

struct VodDetailPlayerView: View {
    let initialVod: VodItem
    let initialLineIndex: Int
    let initialEpisodeIndex: Int
    let initialResumeMs: Int64

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PersistenceStore.shared

    @State private var fullVod: VodItem
    @State private var isLoadingDetail = false
    @State private var lineIndex: Int
    @State private var episodeIndex: Int
    @State private var player = AVPlayer()
    @State private var playbackRate: Float = 1.0
    @State private var toastMsg: String? = nil
    @State private var progressTimer: Timer? = nil

    private let rates: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

    init(vod: VodItem, lineIndex: Int = 0, episodeIndex: Int = 0, resumeMs: Int64 = 0) {
        self.initialVod = vod
        self.initialLineIndex = lineIndex
        self.initialEpisodeIndex = episodeIndex
        self.initialResumeMs = resumeMs
        self._fullVod = State(initialValue: vod)
        self._lineIndex = State(initialValue: lineIndex)
        self._episodeIndex = State(initialValue: episodeIndex)
    }

    var body: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                // Top Bar
                HStack(spacing: 12) {
                    Button(action: { stopAndDismiss() }) {
                        Label("返回", systemImage: "chevron.left")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(CinemaTheme.cardBg)
                            .cornerRadius(10)
                    }

                    Text(currentTitleText)
                        .font(.headline)
                        .foregroundColor(.white)
                        .lineLimit(1)

                    Spacer()

                    Button(action: { store.toggleFavorite(fullVod) }) {
                        Image(systemName: store.isFavorite(fullVod) ? "star.fill" : "star")
                            .foregroundColor(store.isFavorite(fullVod) ? CinemaTheme.accentGold : .white)
                            .padding(8)
                            .background(CinemaTheme.cardBg)
                            .cornerRadius(10)
                    }

                    Button(action: { Task { await castCurrentToTvBox() } }) {
                        Label("推到电视续播", systemImage: "tv.and.mediabox")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(CinemaTheme.activePillGradient)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(CinemaTheme.accentGold, lineWidth: 1))
                            .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(CinemaTheme.bgMid)

                // Native AVPlayer (PiP + AirPlay + Hardware Decode)
                NativeAVPlayerRepresentable(player: player)
                    .frame(maxWidth: .infinity)
                    .frame(height: UIDevice.current.userInterfaceIdiom == .pad ? 440 : 240)
                    .background(Color.black)

                // Quick Playback Toolbar (Prev / Next / Speed)
                HStack(spacing: 10) {
                    Button(action: { playRelativeEpisode(-1) }) {
                        Label("上一集", systemImage: "backward.end.fill")
                            .font(.caption.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(CinemaTheme.cardBg)
                            .cornerRadius(8)
                    }

                    Button(action: { playRelativeEpisode(1) }) {
                        Label("下一集", systemImage: "forward.end.fill")
                            .font(.caption.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(CinemaTheme.cardBg)
                            .cornerRadius(8)
                    }

                    Spacer()

                    ForEach(rates, id: \.self) { r in
                        Button(action: {
                            playbackRate = r
                            player.rate = r
                        }) {
                            Text(String(format: "%.2gx", r))
                                .font(.caption.bold())
                                .foregroundColor(playbackRate == r ? .black : CinemaTheme.textSub)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(playbackRate == r ? CinemaTheme.accentGold : CinemaTheme.cardBg)
                                .cornerRadius(7)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(CinemaTheme.bgTop)

                // Play Lines & Episodes
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if isLoadingDetail {
                            HStack {
                                ProgressView().tint(CinemaTheme.accentCyan)
                                Text("正在解析播放线路与剧集...")
                                    .foregroundColor(CinemaTheme.accentCyan)
                                    .font(.subheadline)
                            }
                            .padding(.top, 12)
                        }

                        if !fullVod.playLines.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(fullVod.playLines.enumerated()), id: \.offset) { idx, pl in
                                        Button(action: {
                                            lineIndex = idx
                                            episodeIndex = 0
                                            startCurrentEpisode(resumeMs: 0)
                                        }) {
                                            Text(pl.name)
                                                .font(.caption.bold())
                                                .foregroundColor(lineIndex == idx ? .white : CinemaTheme.textSub)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(lineIndex == idx ? CinemaTheme.activePillGradient : LinearGradient(colors: [CinemaTheme.cardBg, CinemaTheme.cardBg], startPoint: .leading, endPoint: .trailing))
                                                .cornerRadius(12)
                                        }
                                    }
                                }
                            }

                            let eps = currentEpisodes
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 95, maximum: 135), spacing: 8)], spacing: 8) {
                                ForEach(Array(eps.enumerated()), id: \.offset) { idx, ep in
                                    Button(action: {
                                        episodeIndex = idx
                                        startCurrentEpisode(resumeMs: 0)
                                    }) {
                                        Text(ep.name)
                                            .font(.caption.bold())
                                            .foregroundColor(episodeIndex == idx ? .white : CinemaTheme.textPrimary)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .padding(.horizontal, 6)
                                            .background(episodeIndex == idx ? Color.blue : CinemaTheme.cardBg)
                                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(episodeIndex == idx ? CinemaTheme.accentGold : CinemaTheme.border, lineWidth: 1))
                                            .cornerRadius(9)
                                    }
                                }
                            }
                        } else if !isLoadingDetail {
                            Text("暂未解析到可直接播放的剧集线路，请尝试在源管理切换其他片源。")
                                .foregroundColor(CinemaTheme.textSub)
                                .font(.subheadline)
                                .padding(.top, 12)
                        }

                        if !fullVod.description.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("影片简介")
                                    .font(.subheadline.bold())
                                    .foregroundColor(CinemaTheme.accentGold)
                                Text(fullVod.description)
                                    .font(.footnote)
                                    .foregroundColor(CinemaTheme.textSub)
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(16)
                }
            }

            if let toast = toastMsg {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.85))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CinemaTheme.accentGold, lineWidth: 1))
                        .cornerRadius(12)
                        .padding(.bottom, 34)
                }
            }
        }
        .onAppear {
            configureAudioSession()
            Task { await loadDetailAndPlay() }
            startHistoryTimer()
        }
        .onDisappear {
            saveCurrentProgress()
            progressTimer?.invalidate()
            player.pause()
        }
    }

    private var currentEpisodes: [EpisodeItem] {
        guard lineIndex >= 0, lineIndex < fullVod.playLines.count else { return [] }
        return fullVod.playLines[lineIndex].episodes
    }

    private var currentTitleText: String {
        let eps = currentEpisodes
        if episodeIndex >= 0, episodeIndex < eps.count {
            return "\(fullVod.title) · \(eps[episodeIndex].name)"
        }
        return fullVod.title
    }

    private func configureAudioSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func loadDetailAndPlay() async {
        isLoadingDetail = true
        var resolved = await SmartSourceEngine.shared.fetchVodDetail(vod: initialVod)
        if resolved.playLines.isEmpty,
           let tvResolved = await LanInterconnectService.shared.fetchTvDetail(ip: store.tvBoxIp, port: store.tvBoxPort, brief: initialVod),
           !tvResolved.playLines.isEmpty {
            resolved = tvResolved
        }
        fullVod = resolved
        isLoadingDetail = false

        var targetResume = initialResumeMs
        if targetResume == 0, let hist = store.findHistory(for: resolved) {
            if hist.lineIndex < resolved.playLines.count {
                lineIndex = hist.lineIndex
                if hist.episodeIndex < resolved.playLines[lineIndex].episodes.count {
                    episodeIndex = hist.episodeIndex
                    targetResume = hist.positionMs
                }
            }
        }
        startCurrentEpisode(resumeMs: targetResume)
    }

    private func startCurrentEpisode(resumeMs: Int64) {
        let eps = currentEpisodes
        guard episodeIndex >= 0, episodeIndex < eps.count,
              let url = URL(string: eps[episodeIndex].url) else { return }
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        if resumeMs > 3000 {
            let cm = CMTime(value: resumeMs, timescale: 1000)
            player.seek(to: cm)
        }
        player.play()
        player.rate = playbackRate
        saveCurrentProgress()
    }

    private func playRelativeEpisode(_ delta: Int) {
        let next = episodeIndex + delta
        guard next >= 0, next < currentEpisodes.count else {
            showToast(delta < 0 ? "已经是第一集了" : "已经是最后一集了")
            return
        }
        episodeIndex = next
        startCurrentEpisode(resumeMs: 0)
    }

    private func startHistoryTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            Task { @MainActor in
                saveCurrentProgress()
            }
        }
    }

    @MainActor
    private func saveCurrentProgress() {
        let eps = currentEpisodes
        let epName = (episodeIndex >= 0 && episodeIndex < eps.count) ? eps[episodeIndex].name : ""
        let curSec = CMTimeGetSeconds(player.currentTime())
        let durSec = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
        let posMs: Int64 = curSec.isFinite && curSec > 0 ? Int64(curSec * 1000) : 0
        let durMs: Int64 = durSec.isFinite && durSec > 0 ? Int64(durSec * 1000) : 0
        store.recordHistory(vod: fullVod, lineIndex: lineIndex, episodeIndex: episodeIndex, episodeName: epName, positionMs: posMs, durationMs: durMs)
    }

    private func castCurrentToTvBox() async {
        let curSec = CMTimeGetSeconds(player.currentTime())
        let posMs: Int64 = curSec.isFinite && curSec > 0 ? Int64(curSec * 1000) : 0
        player.pause()
        let ok = await LanInterconnectService.shared.castToTvBox(
            ip: store.tvBoxIp,
            port: store.tvBoxPort,
            vod: fullVod,
            lineIndex: lineIndex,
            episodeIndex: episodeIndex,
            resumeMs: posMs
        )
        showToast(ok ? "✅ 已推送到电视盒子（同步进度 \(posMs / 1000)s）" : "⚠️ 推送失败，请检查盒子 IP (\(store.tvBoxIp)) 是否在线")
    }

    private func stopAndDismiss() {
        saveCurrentProgress()
        player.pause()
        dismiss()
    }

    private func showToast(_ msg: String) {
        toastMsg = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            if toastMsg == msg { toastMsg = nil }
        }
    }
}
