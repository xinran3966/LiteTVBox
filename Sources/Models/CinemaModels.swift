import Foundation

enum SourceType: Int, Codable, CaseIterable {
    case cmsJson = 0
    case liveM3u = 1
    case liveTxt = 2

    var label: String {
        switch self {
        case .cmsJson: return "点播接口"
        case .liveM3u: return "M3U直播"
        case .liveTxt: return "TXT直播"
        }
    }
}

struct SourceConfig: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var api: String
    var type: SourceType
    var enabled: Bool = true
    var lastLatencyMs: Int = 0

    init(id: String = UUID().uuidString, name: String, api: String, type: SourceType = .cmsJson, enabled: Bool = true, lastLatencyMs: Int = 0) {
        self.id = id
        self.name = name
        self.api = api
        self.type = type
        self.enabled = enabled
        self.lastLatencyMs = lastLatencyMs
    }
}

struct CategoryItem: Identifiable, Codable, Equatable {
    var id: String
    var name: String
}

struct EpisodeItem: Identifiable, Codable, Equatable {
    var id: String { "\(name)_\(url)" }
    var name: String
    var url: String

    enum CodingKeys: String, CodingKey {
        case name, url
    }
}

struct PlayLine: Identifiable, Codable, Equatable {
    var id: String { name }
    var name: String
    var episodes: [EpisodeItem]

    enum CodingKeys: String, CodingKey {
        case name, episodes
    }
}

struct VodItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var poster: String
    var remarks: String
    var year: String
    var area: String
    var actor: String
    var director: String
    var description: String
    var typeName: String
    var sourceName: String
    var sourceApi: String
    var isLive: Bool
    var playLines: [PlayLine]

    var uniqueKey: String {
        "\(sourceApi)|\(id)|\(title)"
    }

    init(
        id: String = UUID().uuidString,
        title: String = "",
        poster: String = "",
        remarks: String = "",
        year: String = "",
        area: String = "",
        actor: String = "",
        director: String = "",
        description: String = "",
        typeName: String = "",
        sourceName: String = "",
        sourceApi: String = "",
        isLive: Bool = false,
        playLines: [PlayLine] = []
    ) {
        self.id = id
        self.title = title
        self.poster = poster
        self.remarks = remarks
        self.year = year
        self.area = area
        self.actor = actor
        self.director = director
        self.description = description
        self.typeName = typeName
        self.sourceName = sourceName
        self.sourceApi = sourceApi
        self.isLive = isLive
        self.playLines = playLines
    }

    enum CodingKeys: String, CodingKey {
        case id, title, poster, remarks, year, area, actor, director, description, typeName, sourceName, sourceApi, isLive, playLines
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        poster = (try? c.decode(String.self, forKey: .poster)) ?? ""
        remarks = (try? c.decode(String.self, forKey: .remarks)) ?? ""
        year = (try? c.decode(String.self, forKey: .year)) ?? ""
        area = (try? c.decode(String.self, forKey: .area)) ?? ""
        actor = (try? c.decode(String.self, forKey: .actor)) ?? ""
        director = (try? c.decode(String.self, forKey: .director)) ?? ""
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        typeName = (try? c.decode(String.self, forKey: .typeName)) ?? ""
        sourceName = (try? c.decode(String.self, forKey: .sourceName)) ?? ""
        sourceApi = (try? c.decode(String.self, forKey: .sourceApi)) ?? ""
        isLive = (try? c.decode(Bool.self, forKey: .isLive)) ?? false
        playLines = (try? c.decode([PlayLine].self, forKey: .playLines)) ?? []
    }
}

struct HistoryItem: Identifiable, Codable, Equatable {
    var id: String { vod.uniqueKey }
    var vod: VodItem
    var lineIndex: Int
    var episodeIndex: Int
    var episodeName: String
    var positionMs: Int64
    var durationMs: Int64
    var updatedAt: TimeInterval
}

struct CastPlayPayload: Codable {
    var vod: VodItem
    var lineIndex: Int
    var episodeIndex: Int
    var resumeMs: Int64
    var fromDevice: String
}

struct RemoteCommandPayload: Codable {
    var action: String
    var value: String?
    var num: Int64?
}

struct TvDeviceIdentity: Codable {
    var deviceName: String?
    var appVersion: String?
    var isTvMode: Bool?
    var ip: String?
    var port: Int?
}

struct PermanentConfigSnapshot: Codable {
    var sources: [SourceConfig]
    var history: [HistoryItem]
    var favorites: [VodItem]
    var tvBoxIp: String
    var tvBoxPort: Int
    var skipIntroSec: Int?
    var skipOutroSec: Int?
    var skipIntroPresets: [Int]?
    var skipOutroPresets: [Int]?
}
