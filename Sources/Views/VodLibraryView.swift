import SwiftUI

struct VodLibraryView: View {
    let isLiveMode: Bool
    @ObservedObject private var store = PersistenceStore.shared

    @State private var selectedCatId: String = "all"
    @State private var searchText: String = ""
    @State private var items: [VodItem] = []
    @State private var isLoading = false
    @State private var statusMessage: String = ""
    @State private var selectedVod: VodItem? = nil

    private let columns = [
        GridItem(.adaptive(minimum: 142, maximum: 185), spacing: 14)
    ]

    var body: some View {
        ZStack {
            CinemaTheme.backgroundGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                // Header & Search Bar
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .foregroundColor(CinemaTheme.accentGold)
                        Text(isLiveMode ? "星幕直播" : "星幕影院")
                            .font(.title3.bold())
                            .foregroundColor(.white)
                        Text("PRO")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(CinemaTheme.accentGold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(CinemaTheme.accentGold.opacity(0.2))
                            .cornerRadius(5)
                    }

                    Spacer()

                    if !isLiveMode {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(CinemaTheme.textSub)
                            TextField("输入片名全仓搜片...", text: $searchText)
                                .foregroundColor(.white)
                                .textFieldStyle(.plain)
                                .submitLabel(.search)
                                .onSubmit {
                                    Task { await performSearch() }
                                }
                            if !searchText.isEmpty {
                                Button(action: {
                                    searchText = ""
                                    Task { await loadData() }
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(CinemaTheme.textSub)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(CinemaTheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CinemaTheme.border, lineWidth: 1))
                        .cornerRadius(12)
                        .frame(maxWidth: 320)
                    }

                    Button(action: { Task { await loadData() } }) {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(CinemaTheme.accentCyan)
                            .padding(8)
                            .background(CinemaTheme.cardBg)
                            .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(CinemaTheme.bgMid)

                // Category Pills (VOD Mode)
                if !isLiveMode {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SmartSourceEngine.standardCategories) { cat in
                                Button(action: {
                                    selectedCatId = cat.id
                                    Task { await loadData() }
                                }) {
                                    Text(cat.name)
                                        .font(.subheadline.bold())
                                        .foregroundColor(selectedCatId == cat.id ? .white : CinemaTheme.textSub)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 6)
                                        .background(selectedCatId == cat.id ? CinemaTheme.activePillGradient : LinearGradient(colors: [CinemaTheme.cardBg, CinemaTheme.cardBg], startPoint: .leading, endPoint: .trailing))
                                        .cornerRadius(14)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }

                // Content Grid
                if isLoading {
                    Spacer()
                    VStack(spacing: 12) {
                        ProgressView().scaleEffect(1.3).tint(CinemaTheme.accentCyan)
                        Text(statusMessage.isEmpty ? "正在并发加载多源片库..." : statusMessage)
                            .foregroundColor(CinemaTheme.accentCyan)
                            .font(.subheadline)
                    }
                    Spacer()
                } else if items.isEmpty {
                    Spacer()
                    VStack(spacing: 14) {
                        Image(systemName: isLiveMode ? "tv.slash" : "film.stack")
                            .font(.system(size: 46))
                            .foregroundColor(CinemaTheme.textSub)
                        Text(statusMessage.isEmpty ? "当前片库为空，请先到「片源配置」导入单仓/多仓链接，或从电视盒子同步" : statusMessage)
                            .foregroundColor(CinemaTheme.textSub)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button(action: { Task { await loadFromTvBoxFallback() } }) {
                            Label("从局域网电视盒子拉取片库", systemImage: "arrow.down.circle.fill")
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(CinemaTheme.activePillGradient)
                                .cornerRadius(12)
                        }
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(items) { vod in
                                PosterCardView(vod: vod)
                                    .onTapGesture {
                                        selectedVod = vod
                                    }
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .fullScreenCover(item: $selectedVod) { vod in
            VodDetailPlayerView(vod: vod)
        }
        .onAppear {
            if items.isEmpty {
                Task { await loadData() }
            }
        }
        .onChange(of: store.sources.count) { _ in
            Task { await loadData() }
        }
    }

    private func loadData() async {
        isLoading = true
        statusMessage = isLiveMode ? "正在加载直播频道..." : "正在加载片库..."
        if isLiveMode {
            let liveList = await SmartSourceEngine.shared.loadLiveChannels(sources: store.sources)
            if !liveList.isEmpty {
                items = liveList
            } else {
                items = await LanInterconnectService.shared.fetchTvHomeLibrary(ip: store.tvBoxIp, port: store.tvBoxPort, isLive: true)
            }
        } else {
            let localList = await SmartSourceEngine.shared.loadVodHome(sources: store.sources, categoryId: selectedCatId)
            if !localList.isEmpty {
                items = localList
            } else {
                items = await LanInterconnectService.shared.fetchTvHomeLibrary(ip: store.tvBoxIp, port: store.tvBoxPort, isLive: false, cat: selectedCatId)
            }
        }
        isLoading = false
        statusMessage = items.isEmpty ? "暂无数据：可点击下方直接拉取电视盒子片库，或在「片源配置」导入包含 HTTP CMS/M3U 的多仓链接" : ""
    }

    private func performSearch() async {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else {
            await loadData()
            return
        }
        isLoading = true
        statusMessage = "正在全仓并发搜索「\(kw)」..."
        items = await SmartSourceEngine.shared.searchVod(sources: store.sources, keyword: kw)
        isLoading = false
        statusMessage = items.isEmpty ? "未搜到「\(kw)」，请确认已导入点播源" : ""
    }

    private func loadFromTvBoxFallback() async {
        isLoading = true
        statusMessage = "正在连接电视盒子 \(store.tvBoxIp):\(store.tvBoxPort)..."
        items = await LanInterconnectService.shared.fetchTvHomeLibrary(ip: store.tvBoxIp, port: store.tvBoxPort, isLive: isLiveMode, cat: selectedCatId)
        isLoading = false
        statusMessage = items.isEmpty ? "未能连接到电视盒子 (\(store.tvBoxIp))，请确认盒子已打开星幕影院 Pro" : ""
    }
}
