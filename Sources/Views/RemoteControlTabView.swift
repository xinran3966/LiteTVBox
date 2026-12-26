import SwiftUI
import UIKit

struct RemoteControlTabView: View {
    @ObservedObject private var store = PersistenceStore.shared

    @State private var ipInput: String = ""
    @State private var onlineStatus: String = "点击检测连接"
    @State private var isOnline: Bool = false
    @State private var showLiveScreen: Bool = false
    @State private var screenImage: UIImage? = nil
    @State private var tvSearchText: String = ""
    @State private var screenTimer: Timer? = nil

    var body: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            VStack(spacing: 10) {
                // Connection Header Bar
                HStack(spacing: 10) {
                    Image(systemName: isOnline ? "tv.fill" : "tv")
                        .foregroundColor(isOnline ? .green : CinemaTheme.accentGold)
                    TextField("电视盒子 IP (如 192.168.101.138)", text: $ipInput)
                        .foregroundColor(.white)
                        .keyboardType(.decimalPad)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(CinemaTheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CinemaTheme.border, lineWidth: 1))
                        .cornerRadius(8)
                        .frame(maxWidth: 240)

                    Button("连接") {
                        store.tvBoxIp = ipInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.save()
                        Task { await checkBoxOnline() }
                    }
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(CinemaTheme.activePillGradient)
                    .cornerRadius(8)

                    Text(onlineStatus)
                        .font(.caption)
                        .foregroundColor(isOnline ? .green : CinemaTheme.textSub)
                        .lineLimit(1)

                    Spacer()

                    Toggle(isOn: $showLiveScreen) {
                        Text("实时画面")
                            .font(.caption.bold())
                            .foregroundColor(CinemaTheme.accentGold)
                    }
                    .toggleStyle(SwitchToggleStyle(tint: CinemaTheme.accentCyan))
                    .fixedSize()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(CinemaTheme.bgMid)

                // Optional Aspect-Preserving Live TV Box Screen Preview
                if showLiveScreen {
                    ZStack {
                        Color.black.opacity(0.6)
                        if let img = screenImage {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        } else {
                            Text("正在拉取机顶盒实时画面...")
                                .font(.caption)
                                .foregroundColor(CinemaTheme.textSub)
                        }
                    }
                    .frame(maxWidth: 640, maxHeight: 210)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(CinemaTheme.border, lineWidth: 1))
                    .padding(.horizontal, 16)
                    .onTapGesture {
                        Task { await refreshScreenOnce() }
                    }
                }

                Spacer(minLength: 4)

                // Circular D-Pad + OK (Adaptive size)
                let ringSize: CGFloat = showLiveScreen ? 190 : 230
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [CinemaTheme.cardBg, CinemaTheme.bgTop], center: .center, startRadius: 12, endRadius: ringSize / 2))
                        .overlay(Circle().stroke(CinemaTheme.border, lineWidth: 2))
                        .frame(width: ringSize, height: ringSize)

                    VStack {
                        dpadArrow("chevron.up", action: "up")
                        Spacer()
                        dpadArrow("chevron.down", action: "down")
                    }
                    .frame(height: ringSize - 16)

                    HStack {
                        dpadArrow("chevron.left", action: "left")
                        Spacer()
                        dpadArrow("chevron.right", action: "right")
                    }
                    .frame(width: ringSize - 16)

                    Button(action: { sendCmd("ok") }) {
                        Text("OK")
                            .font(.headline.bold())
                            .foregroundColor(.white)
                            .frame(width: ringSize * 0.36, height: ringSize * 0.36)
                            .background(CinemaTheme.activePillGradient)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(CinemaTheme.accentGold, lineWidth: 2))
                    }
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                            sendCmd("ok_long")
                        }
                    )
                }

                Spacer(minLength: 4)

                // Compact Single-Screen Button Rows
                VStack(spacing: 8) {
                    // Playback Transport Row
                    HStack(spacing: 8) {
                        remoteBtn("⏮上集") { sendCmd("prev_ep") }
                        remoteBtn("⏪-15s") { sendCmd("seek_delta", num: -15000) }
                        remoteBtn("⏯播/停", highlight: true) { sendCmd("play_pause") }
                        remoteBtn("⏩+15s") { sendCmd("seek_delta", num: 15000) }
                        remoteBtn("⏭下集") { sendCmd("next_ep") }
                    }

                    // System + Volume Row
                    HStack(spacing: 8) {
                        remoteBtn("↩返回") { sendCmd("back") }
                        remoteBtn("🏠主页") { sendCmd("home") }
                        remoteBtn("☰菜单") { sendCmd("menu") }
                        remoteBtn("🔉音-") { sendCmd("vol_down") }
                        remoteBtn("🔇静音") { sendCmd("mute") }
                        remoteBtn("🔊音+") { sendCmd("vol_up") }
                    }

                    // Quick Player Tools Row
                    HStack(spacing: 8) {
                        remoteBtn("🎞换源") { sendCmd("switch_source") }
                        remoteBtn("📋选集") { sendCmd("episodes") }
                        remoteBtn("⚡倍速") { sendCmd("speed") }
                        remoteBtn("👆长按OK", gold: true) { sendCmd("ok_long") }
                    }

                    // iPad Keyboard -> TV Search Bar
                    HStack(spacing: 8) {
                        TextField("iPad 打字直接发给电视搜片...", text: $tvSearchText)
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(CinemaTheme.cardBg)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(CinemaTheme.border, lineWidth: 1))
                            .cornerRadius(10)
                            .submitLabel(.send)
                            .onSubmit { sendTvSearch() }

                        Button("发给电视") { sendTvSearch() }
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(CinemaTheme.activePillGradient)
                            .cornerRadius(10)
                    }
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .onAppear {
            ipInput = store.tvBoxIp
            Task { await checkBoxOnline() }
        }
        .onDisappear {
            stopScreenTimer()
        }
        .onChange(of: showLiveScreen) { on in
            if on {
                startScreenTimer()
            } else {
                stopScreenTimer()
                screenImage = nil
            }
        }
    }

    private func dpadArrow(_ sysImg: String, action: String) -> some View {
        Button(action: { sendCmd(action) }) {
            Image(systemName: sysImg)
                .font(.title3.bold())
                .foregroundColor(.white)
                .frame(width: 52, height: 44)
        }
    }

    private func remoteBtn(_ title: String, highlight: Bool = false, gold: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .foregroundColor(gold ? CinemaTheme.accentGold : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(highlight ? Color.blue : CinemaTheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(gold ? CinemaTheme.accentGold : CinemaTheme.border, lineWidth: 1))
                .cornerRadius(10)
        }
    }

    private func sendCmd(_ action: String, value: String? = nil, num: Int64? = nil) {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        Task {
            _ = await LanInterconnectService.shared.sendRemoteCommand(
                ip: store.tvBoxIp,
                port: store.tvBoxPort,
                action: action,
                value: value,
                num: num
            )
            if showLiveScreen {
                try? await Task.sleep(nanoseconds: 150_000_000)
                await refreshScreenOnce()
            }
        }
    }

    private func sendTvSearch() {
        let kw = tvSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        sendCmd("search_tv", value: kw)
        tvSearchText = ""
    }

    private func checkBoxOnline() async {
        if let info = await LanInterconnectService.shared.pingTvBox(ip: store.tvBoxIp, port: store.tvBoxPort) {
            isOnline = true
            onlineStatus = "在线 · \(info.deviceName ?? "星幕盒子")"
        } else {
            isOnline = false
            onlineStatus = "未连接"
        }
    }

    private func startScreenTimer() {
        stopScreenTimer()
        Task { await refreshScreenOnce() }
        screenTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
            Task { await refreshScreenOnce() }
        }
    }

    private func stopScreenTimer() {
        screenTimer?.invalidate()
        screenTimer = nil
    }

    private func refreshScreenOnce() async {
        if let img = await LanInterconnectService.shared.fetchLiveScreenImage(ip: store.tvBoxIp, port: store.tvBoxPort) {
            await MainActor.run { self.screenImage = img }
        }
    }
}
