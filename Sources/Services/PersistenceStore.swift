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
    @Published var skipIntroSec: Int = 0
    @Published var skipOutroSec: Int = 0
    @Published var skipIntroPresets: [Int] = [0, 30, 60, 90, 120, 150, 180]
    @Published var skipOutroPresets: [Int] = [0, 30, 60, 90, 120, 150, 180]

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
            if let si = snap.skipIntroSec { self.skipIntroSec = max(0, si) }
            if let so = snap.skipOutroSec { self.skipOutroSec = max(0, so) }
            if let ip = snap.skipIntroPresets, !ip.isEmpty { self.skipIntroPresets = ip }
            if let op = snap.skipOutroPresets, !op.isEmpty { self.skipOutroPresets = op }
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
            tvBoxPort: tvBoxPort,
            skipIntroSec: skipIntroSec,
            skipOutroSec: skipOutroSec,
            skipIntroPresets: skipIntroPresets,
            skipOutroPresets: skipOutroPresets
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

    func setSkipIntro(_ sec: Int) {
        skipIntroSec = max(0, sec)
        save()
    }

    func setSkipOutro(_ sec: Int) {
        skipOutroSec = max(0, sec)
        save()
    }

    func addSkipIntroPreset(_ sec: Int) {
        guard sec > 0 && sec <= 3600 else { return }
        if !skipIntroPresets.contains(sec) {
            skipIntroPresets.append(sec)
            skipIntroPresets.sort()
        }
        skipIntroSec = sec
        save()
    }

    func removeSkipIntroPreset(_ sec: Int) {
        guard sec > 0 else { return }
        skipIntroPresets.removeAll { $0 == sec }
        if skipIntroSec == sec { skipIntroSec = 0 }
        save()
    }

    func addSkipOutroPreset(_ sec: Int) {
        guard sec > 0 && sec <= 3600 else { return }
        if !skipOutroPresets.contains(sec) {
            skipOutroPresets.append(sec)
            skipOutroPresets.sort()
        }
        skipOutroSec = sec
        save()
    }

    func removeSkipOutroPreset(_ sec: Int) {
        guard sec > 0 else { return }
        skipOutroPresets.removeAll { $0 == sec }
        if skipOutroSec == sec { skipOutroSec = 0 }
        save()
    }
}
