import SwiftUI
import UIKit

struct SourceManagerView: View {
    @ObservedObject private var store = PersistenceStore.shared

    @State private var importInput: String = ""
    @State private var isImporting = false
    @State private var resultBanner: String = ""
    @State private var tvIpEdit: String = ""

    var body: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Smart Importer Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("📥 智能导入单仓 / 多仓 / M3U / CMS 源")
                            .font(.headline)
                            .foregroundColor(CinemaTheme.accentGold)

                        Text("支持粘贴任意 TVBox 单仓/多仓链接、直连 CMS 接口、M3U/TXT 直播链接或每行「名称,链接」文本。导入后永久保存在 iPad 本地，外出脱离家庭 Wi-Fi 也能独立观影。")
                            .font(.caption)
                            .foregroundColor(CinemaTheme.textSub)

                        TextEditor(text: $importInput)
                            .frame(height: 110)
                            .padding(8)
                            .background(CinemaTheme.bgTop)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(CinemaTheme.border, lineWidth: 1))

                        HStack(spacing: 12) {
                            Button(action: { Task { await runImport() } }) {
                                HStack {
                                    if isImporting {
                                        ProgressView().tint(.white)
                                    }
                                    Text(isImporting ? "正在智能识别与解析..." : "一键导入并永久保存")
                                        .font(.subheadline.bold())
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(CinemaTheme.activePillGradient)
                                .cornerRadius(10)
                            }
                            .disabled(isImporting)

                            Button("粘贴剪贴板") {
                                if let s = UIPasteboard.general.string {
                                    importInput = s
                                }
                            }
                            .font(.subheadline.bold())
                            .foregroundColor(CinemaTheme.accentCyan)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(CinemaTheme.cardBg)
                            .cornerRadius(10)
                        }

                        if !resultBanner.isEmpty {
                            Text(resultBanner)
                                .font(.footnote.bold())
                                .foregroundColor(CinemaTheme.accentCyan)
                                .padding(.top, 4)
                        }
                    }
                    .padding(16)
                    .background(CinemaTheme.cardBg)
                    .cornerRadius(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(CinemaTheme.border, lineWidth: 1))

                    // LAN TV Box Binding Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("📺 家庭电视盒子互联地址 (端口 9978)")
                            .font(.headline)
                            .foregroundColor(CinemaTheme.accentGold)
                        HStack(spacing: 10) {
                            TextField("盒子 IP，例如 192.168.101.138", text: $tvIpEdit)
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(CinemaTheme.bgTop)
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CinemaTheme.border, lineWidth: 1))
                            Button("保存 IP") {
                                store.tvBoxIp = tvIpEdit.trimmingCharacters(in: .whitespacesAndNewlines)
                                store.save()
                                resultBanner = "✅ 已保存电视盒子地址：\(store.tvBoxIp):\(store.tvBoxPort)"
                            }
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(CinemaTheme.activePillGradient)
                            .cornerRadius(8)
                        }
                    }
                    .padding(16)
                    .background(CinemaTheme.cardBg)
                    .cornerRadius(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(CinemaTheme.border, lineWidth: 1))

                    // Saved Sources List
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("已保存片源与直播源 (\(store.sources.count))")
                                .font(.headline)
                                .foregroundColor(.white)
                            Spacer()
                            if !store.sources.isEmpty {
                                Button("清空全部") {
                                    store.clearSources()
                                }
                                .font(.caption.bold())
                                .foregroundColor(.red)
                            }
                        }

                        if store.sources.isEmpty {
                            Text("尚未导入本地片源（当前为空壳安全状态，可随时导入自定义源）。")
                                .font(.footnote)
                                .foregroundColor(CinemaTheme.textSub)
                        } else {
                            ForEach(store.sources) { sc in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(sc.name)
                                                .font(.subheadline.bold())
                                                .foregroundColor(.white)
                                            Text(sc.type.label)
                                                .font(.caption2.bold())
                                                .foregroundColor(CinemaTheme.accentGold)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(CinemaTheme.accentGold.opacity(0.18))
                                                .cornerRadius(5)
                                        }
                                        Text(sc.api)
                                            .font(.caption2)
                                            .foregroundColor(CinemaTheme.textSub)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button(action: { store.removeSource(sc) }) {
                                        Image(systemName: "trash")
                                            .foregroundColor(.red.opacity(0.85))
                                    }
                                }
                                .padding(10)
                                .background(CinemaTheme.bgTop)
                                .cornerRadius(10)
                            }
                        }
                    }
                    .padding(16)
                    .background(CinemaTheme.cardBg)
                    .cornerRadius(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(CinemaTheme.border, lineWidth: 1))
                }
                .padding(16)
            }
        }
        .onAppear {
            tvIpEdit = store.tvBoxIp
        }
    }

    private func runImport() async {
        isImporting = true
        let res = await SmartSourceEngine.shared.smartImport(input: importInput)
        if !res.sources.isEmpty {
            let added = store.mergeSources(res.sources)
            resultBanner = "✅ \(res.message)（新增 \(added) 个，当前共 \(store.sources.count) 个）"
            importInput = ""
        } else {
            resultBanner = "⚠️ \(res.message)"
        }
        isImporting = false
    }
}
