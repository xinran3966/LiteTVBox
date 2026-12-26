import SwiftUI

struct HistoryFavoritesView: View {
    @ObservedObject private var store = PersistenceStore.shared
    @State private var segment: Int = 0
    @State private var selectedHistory: HistoryItem? = nil
    @State private var selectedFav: VodItem? = nil

    private let columns = [
        GridItem(.adaptive(minimum: 145, maximum: 185), spacing: 14)
    ]

    var body: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Picker("", selection: $segment) {
                        Text("🕒 观看历史 (\(store.history.count))").tag(0)
                        Text("⭐ 我的收藏 (\(store.favorites.count))").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 380)

                    Spacer()

                    if segment == 0 && !store.history.isEmpty {
                        Button("清空历史") {
                            store.clearHistory()
                        }
                        .font(.caption.bold())
                        .foregroundColor(.red)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(CinemaTheme.cardBg)
                        .cornerRadius(8)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(CinemaTheme.bgMid)

                if segment == 0 {
                    if store.history.isEmpty {
                        Spacer()
                        Text("暂无观看历史")
                            .foregroundColor(CinemaTheme.textSub)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(store.history) { h in
                                    VStack(spacing: 0) {
                                        PosterCardView(vod: h.vod)
                                        Text("\(h.episodeName.isEmpty ? "续播" : h.episodeName) · \(formatSeconds(h.positionMs / 1000))")
                                            .font(.caption2.bold())
                                            .foregroundColor(CinemaTheme.accentCyan)
                                            .padding(.vertical, 5)
                                    }
                                    .onTapGesture {
                                        selectedHistory = h
                                    }
                                }
                            }
                            .padding(16)
                        }
                    }
                } else {
                    if store.favorites.isEmpty {
                        Spacer()
                        Text("暂无收藏影片")
                            .foregroundColor(CinemaTheme.textSub)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(store.favorites) { vod in
                                    PosterCardView(vod: vod)
                                        .onTapGesture {
                                            selectedFav = vod
                                        }
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
        }
        .fullScreenCover(item: $selectedHistory) { h in
            VodDetailPlayerView(vod: h.vod, lineIndex: h.lineIndex, episodeIndex: h.episodeIndex, resumeMs: h.positionMs)
        }
        .fullScreenCover(item: $selectedFav) { vod in
            VodDetailPlayerView(vod: vod)
        }
    }

    private func formatSeconds(_ total: Int64) -> String {
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
