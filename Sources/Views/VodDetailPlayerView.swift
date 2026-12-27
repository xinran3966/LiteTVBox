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
    @State private var showSkipSheet: Bool = false
    @State private var customIntroInput: String = ""
    @State private var customOutroInput: String = ""
    @State private var outroTriggered: Bool = false
    @State private var tickCount: Int = 0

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

                    if !fullVod.isLive {
                        Button(action: { showSkipSheet = true }) {
                            Label(skipButtonTitle, systemImage: "forward.frame.fill")
                                .font(.caption.bold())
                                .foregroundColor(CinemaTheme.accentGold)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(CinemaTheme.cardBg)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CinemaTheme.accentGold.opacity(0.6), lineWidth: 1))
                                .cornerRadius(8)
                        }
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
        .sheet(isPresented: $showSkipSheet) {
            skipIntroOutroSheet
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
        outroTriggered = false
        let eps = currentEpisodes
        guard episodeIndex >= 0, episodeIndex < eps.count,
              let url = URL(string: eps[episodeIndex].url) else { return }
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        var effectiveMs = resumeMs
        if !fullVod.isLive && effectiveMs == 0 && store.skipIntroSec > 0 {
            effectiveMs = Int64(store.skipIntroSec) * 1000
            showToast("⏭ 已自动跳过片头 \(store.skipIntroSec) 秒")
        }
        if effectiveMs > 3000 {
            let cm = CMTime(value: effectiveMs, timescale: 1000)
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
        progressTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                tickCount += 1
                if tickCount % 5 == 0 {
                    saveCurrentProgress()
                }
                checkOutroAutoSkip()
            }
        }
    }

    @MainActor
    private func checkOutroAutoSkip() {
        guard !fullVod.isLive, !outroTriggered, store.skipOutroSec > 0 else { return }
        let curSec = CMTimeGetSeconds(player.currentTime())
        let durSec = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
        guard curSec.isFinite, durSec.isFinite, durSec > 120, curSec > 30 else { return }
        if (durSec - curSec) <= Double(store.skipOutroSec) {
            if episodeIndex + 1 < currentEpisodes.count {
                outroTriggered = true
                showToast("⏭ 已跳过片尾 (\(store.skipOutroSec)秒)，自动播放下一集")
                playRelativeEpisode(1)
            }
        }
    }

    private var skipButtonTitle: String {
        if store.skipIntroSec <= 0 && store.skipOutroSec <= 0 { return "片头/尾:关" }
        if store.skipIntroSec > 0 && store.skipOutroSec > 0 { return "头\(store.skipIntroSec)s/尾\(store.skipOutroSec)s" }
        if store.skipIntroSec > 0 { return "片头:\(store.skipIntroSec)s" }
        return "片尾:\(store.skipOutroSec)s"
    }

    private var skipIntroOutroSheet: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("⏭ 片头 / 片尾自定义跳过列表（永久保存）")
                        .font(.headline)
                        .foregroundColor(CinemaTheme.accentGold)
                    Spacer()
                    Button("完成") { showSkipSheet = false }
                        .font(.subheadline.bold())
                        .foregroundColor(CinemaTheme.accentCyan)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Intro Section
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("▶ 跳过片头时长（当前：\(store.skipIntroSec == 0 ? "关闭" : "\(store.skipIntroSec)秒")）")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.white)
                                Spacer()
                                Button("设当前进度为片头") {
                                    let s = Int(CMTimeGetSeconds(player.currentTime()))
                                    if s > 0 && s < 1800 { store.addSkipIntroPreset(s) }
                                }
                                .font(.caption.bold())
                                .foregroundColor(CinemaTheme.accentCyan)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                                ForEach(store.skipIntroPresets, id: \.self) { sec in
                                    HStack(spacing: 4) {
                                        Button(action: { store.setSkipIntro(sec) }) {
                                            Text(sec == 0 ? "关闭(0s)" : "\(sec)秒")
                                                .font(.caption.bold())
                                                .foregroundColor(store.skipIntroSec == sec ? .black : .white)
                                        }
                                        if sec > 0 {
                                            Button(action: { store.removeSkipIntroPreset(sec) }) {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption2)
                                                    .foregroundColor(store.skipIntroSec == sec ? .black.opacity(0.6) : CinemaTheme.textSub)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(store.skipIntroSec == sec ? CinemaTheme.accentGold : CinemaTheme.cardBg)
                                    .cornerRadius(9)
                                }
                            }
                            HStack(spacing: 8) {
                                TextField("输入自定义片头秒数（如 75）", text: $customIntroInput)
                                    .keyboardType(.numberPad)
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .background(CinemaTheme.bgTop)
                                    .cornerRadius(8)
                                Button("+ 添加并启用") {
                                    if let v = Int(customIntroInput.trimmingCharacters(in: .whitespaces)), v > 0 {
                                        store.addSkipIntroPreset(v)
                                        customIntroInput = ""
                                    }
                                }
                                .font(.caption.bold())
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(CinemaTheme.activePillGradient)
                                .cornerRadius(8)
                            }
                        }
                        .padding(14)
                        .background(CinemaTheme.cardBg)
                        .cornerRadius(12)

                        // Outro Section
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("⏭ 跳过片尾时长（当前：\(store.skipOutroSec == 0 ? "关闭" : "\(store.skipOutroSec)秒")）")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.white)
                                Spacer()
                                Button("设剩余时长为片尾") {
                                    let dur = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
                                    let cur = CMTimeGetSeconds(player.currentTime())
                                    let rem = Int(dur - cur)
                                    if dur > 60 && rem > 0 && rem < 1800 { store.addSkipOutroPreset(rem) }
                                }
                                .font(.caption.bold())
                                .foregroundColor(CinemaTheme.accentCyan)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                                ForEach(store.skipOutroPresets, id: \.self) { sec in
                                    HStack(spacing: 4) {
                                        Button(action: { store.setSkipOutro(sec) }) {
                                            Text(sec == 0 ? "关闭(0s)" : "\(sec)秒")
                                                .font(.caption.bold())
                                                .foregroundColor(store.skipOutroSec == sec ? .black : .white)
                                        }
                                        if sec > 0 {
                                            Button(action: { store.removeSkipOutroPreset(sec) }) {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption2)
                                                    .foregroundColor(store.skipOutroSec == sec ? .black.opacity(0.6) : CinemaTheme.textSub)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(store.skipOutroSec == sec ? CinemaTheme.accentCyan : CinemaTheme.cardBg)
                                    .cornerRadius(9)
                                }
                            }
                            HStack(spacing: 8) {
                                TextField("输入自定义片尾秒数（如 120）", text: $customOutroInput)
                                    .keyboardType(.numberPad)
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .background(CinemaTheme.bgTop)
                                    .cornerRadius(8)
                                Button("+ 添加并启用") {
                                    if let v = Int(customOutroInput.trimmingCharacters(in: .whitespaces)), v > 0 {
                                        store.addSkipOutroPreset(v)
                                        customOutroInput = ""
                                    }
                                }
                                .font(.caption.bold())
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(CinemaTheme.activePillGradient)
                                .cornerRadius(8)
                            }
                        }
                        .padding(14)
                        .background(CinemaTheme.cardBg)
                        .cornerRadius(12)
                    }
                }
            }
            .padding(16)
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
