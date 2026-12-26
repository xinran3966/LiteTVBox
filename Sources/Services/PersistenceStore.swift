import Foundation
import Combine

@MainActor
final class PersistenceStore: ObservableObject {
    static let shared = PersistenceStore()

    @Published var sources: [SourceConfig] = []
    @Published var history: [HistoryItem] = []
    @Published var favorites: [VodItem] = []
    @Published var tvBoxIp: String = "192.168.101.138"
    @Published var tvBoxPort: Int = 9978

    private let fileName = "starscreen_ipad_permanent_config.json"

    private init() {
        load()
    }

    private var configURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return dir.appendingPathComponent(fileName)
    }

    func load() {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return }
        do {
            let data = try Data(contentsOf: configURL)
            let snap = try JSONDecoder().decode(PermanentConfigSnapshot.self, from: data)
            self.sources = snap.sources
            self.history = snap.history
            self.favorites = snap.favorites
            if !snap.tvBoxIp.isEmpty { self.tvBoxIp = snap.tvBoxIp }
            if snap.tvBoxPort > 0 { self.tvBoxPort = snap.tvBoxPort }
        } catch {
            print("[PersistenceStore] load failed: \(error)")
        }
    }

    func save() {
        let snap = PermanentConfigSnapshot(
            sources: sources,
            history: history,
            favorites: favorites,
            tvBoxIp: tvBoxIp,
            tvBoxPort: tvBoxPort
        )
        do {
            let data = try JSONEncoder().encode(snap)
            try data.write(to: configURL, options: .atomic)
        } catch {
            print("[PersistenceStore] save failed: \(error)")
        }
    }

    func mergeSources(_ incoming: [SourceConfig]) -> Int {
        var added = 0
        var existingApis = Set(sources.map { $0.api.lowercased() })
        for sc in incoming {
            let key = sc.api.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, !existingApis.contains(key) else { continue }
            existingApis.insert(key)
            sources.append(sc)
            added += 1
        }
        save()
        return added
    }

    func removeSource(_ sc: SourceConfig) {
        sources.removeAll { $0.id == sc.id }
        save()
    }

    func clearSources() {
        sources.removeAll()
        save()
    }

    func recordHistory(vod: VodItem, lineIndex: Int, episodeIndex: Int, episodeName: String, positionMs: Int64, durationMs: Int64) {
        let item = HistoryItem(
            vod: vod,
            lineIndex: lineIndex,
            episodeIndex: episodeIndex,
            episodeName: episodeName,
            positionMs: max(0, positionMs),
            durationMs: max(0, durationMs),
            updatedAt: Date().timeIntervalSince1970
        )
        history.removeAll { $0.vod.uniqueKey == vod.uniqueKey || ($0.vod.title == vod.title && $0.vod.sourceName == vod.sourceName) }
        history.insert(item, at: 0)
        if history.count > 120 {
            history = Array(history.prefix(120))
        }
        save()
    }

    func findHistory(for vod: VodItem) -> HistoryItem? {
        return history.first { $0.vod.uniqueKey == vod.uniqueKey || ($0.vod.title == vod.title && $0.vod.sourceName == vod.sourceName) }
    }

    func isFavorite(_ vod: VodItem) -> Bool {
        favorites.contains { $0.uniqueKey == vod.uniqueKey || $0.title == vod.title }
    }

    func toggleFavorite(_ vod: VodItem) {
        if isFavorite(vod) {
            favorites.removeAll { $0.uniqueKey == vod.uniqueKey || $0.title == vod.title }
        } else {
            favorites.insert(vod, at: 0)
        }
        save()
    }

    func clearHistory() {
        history.removeAll()
        save()
    }
}
