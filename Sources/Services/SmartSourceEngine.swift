import Foundation

final class SmartSourceEngine {
    static let shared = SmartSourceEngine()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        ]
        return URLSession(configuration: cfg)
    }()

    static let standardCategories: [CategoryItem] = [
        CategoryItem(id: "all", name: "全部"),
        CategoryItem(id: "movie", name: "电影"),
        CategoryItem(id: "tv", name: "剧集"),
        CategoryItem(id: "variety", name: "综艺"),
        CategoryItem(id: "anime", name: "动漫"),
        CategoryItem(id: "doc", name: "纪录片"),
        CategoryItem(id: "short", name: "短剧")
    ]

    // MARK: - Smart Import (Single Repo / Multi Repo / CMS URL / M3U / Multi-line TXT)

    func smartImport(input: String) async -> (sources: [SourceConfig], message: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ([], "请输入单仓/多仓链接、CMS 接口或 M3U 文本")
        }

        // Direct single URL
        if !trimmed.contains("\n"), let url = URL(string: trimmed), (url.scheme == "http" || url.scheme == "https") {
            let lower = trimmed.lowercased()
            if lower.contains("provide/vod") {
                let host = url.host ?? "直连点播源"
                let sc = SourceConfig(name: host, api: trimmed, type: .cmsJson)
                return ([sc], "已识别直连 CMS 点播源：\(host)")
            }
            if lower.hasSuffix(".m3u") || lower.hasSuffix(".m3u8") {
                let sc = SourceConfig(name: url.lastPathComponent, api: trimmed, type: .liveM3u)
                return ([sc], "已识别 M3U 直播源")
            }
            if let text = await fetchText(urlString: trimmed) {
                let parsed = await parseRepoOrText(text: text, originUrl: trimmed, depth: 0)
                if !parsed.isEmpty {
                    return (parsed, "智能解析成功，共识别 \(parsed.count) 个可用片源/直播源")
                }
            }
            // Fallback: treat as direct CMS or TXT
            let sc = SourceConfig(name: url.host ?? "自定义源", api: trimmed, type: lower.hasSuffix(".txt") ? .liveTxt : .cmsJson)
            return ([sc], "已添加链接源：\(sc.name)")
        }

        let parsed = await parseRepoOrText(text: trimmed, originUrl: nil, depth: 0)
        if parsed.isEmpty {
            return ([], "未识别到有效片源，请检查链接或 JSON 格式")
        }
        return (parsed, "智能导入完成，共识别 \(parsed.count) 个片源/直播源")
    }

    private func parseRepoOrText(text: String, originUrl: String?, depth: Int) async -> [SourceConfig] {
        let clean = stripJsonComments(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("#EXTM3U") {
            if let origin = originUrl {
                return [SourceConfig(name: URL(string: origin)?.host ?? "M3U直播", api: origin, type: .liveM3u)]
            }
            return []
        }

        if let data = clean.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var results: [SourceConfig] = []

            // Multi-repo: storeHouse / urls
            if depth < 2 {
                var subUrls: [String] = []
                if let storeHouse = obj["storeHouse"] as? [[String: Any]] {
                    for item in storeHouse {
                        if let u = item["sourceUrl"] as? String, u.hasPrefix("http") {
                            subUrls.append(u)
                        }
                    }
                }
                if let urls = obj["urls"] as? [[String: Any]] {
                    for item in urls {
                        if let u = item["url"] as? String, u.hasPrefix("http") {
                            subUrls.append(u)
                        }
                    }
                }
                for sub in subUrls.prefix(5) {
                    if let subText = await fetchText(urlString: sub) {
                        let subSources = await parseRepoOrText(text: subText, originUrl: sub, depth: depth + 1)
                        results.append(contentsOf: subSources)
                    }
                }
            }

            // Single-repo: sites
            if let sites = obj["sites"] as? [[String: Any]] {
                for s in sites {
                    let api = (s["api"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = (s["name"] as? String ?? s["key"] as? String ?? "未命名源").trimmingCharacters(in: .whitespacesAndNewlines)
                    let typeVal = s["type"] as? Int ?? 1
                    // Native iOS supports HTTP CMS JSON/XML APIs (type 0 or 1, http/https URLs)
                    if api.hasPrefix("http://") || api.hasPrefix("https://"), (typeVal == 0 || typeVal == 1) {
                        results.append(SourceConfig(name: name, api: api, type: .cmsJson))
                    }
                }
            }

            // Single-repo: lives
            if let lives = obj["lives"] as? [[String: Any]] {
                for l in lives {
                    let name = (l["name"] as? String ?? "电视直播").trimmingCharacters(in: .whitespacesAndNewlines)
                    if let u = l["url"] as? String, u.hasPrefix("http") {
                        let t: SourceType = u.lowercased().contains(".m3u") ? .liveM3u : .liveTxt
                        results.append(SourceConfig(name: name, api: u, type: t))
                    }
                }
            }
            return deduplicateSources(results)
        }

        // Multi-line text: "名称,https://..." or plain URLs
        var lineSources: [SourceConfig] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.contains(",http") {
                let parts = line.components(separatedBy: ",")
                if parts.count >= 2 {
                    let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let urlStr = parts[1...].joined(separator: ",").trimmingCharacters(in: .whitespacesAndNewlines)
                    if urlStr.hasPrefix("http") {
                        let lower = urlStr.lowercased()
                        let t: SourceType = lower.contains(".m3u") ? .liveM3u : (lower.contains(".txt") ? .liveTxt : .cmsJson)
                        lineSources.append(SourceConfig(name: name.isEmpty ? "自定义源" : name, api: urlStr, type: t))
                    }
                }
            } else if line.hasPrefix("http://") || line.hasPrefix("https://") {
                let host = URL(string: line)?.host ?? "自定义源"
                let lower = line.lowercased()
                let t: SourceType = lower.contains(".m3u") ? .liveM3u : (lower.contains(".txt") ? .liveTxt : .cmsJson)
                lineSources.append(SourceConfig(name: host, api: line, type: t))
            }
        }
        return deduplicateSources(lineSources)
    }

    private func deduplicateSources(_ list: [SourceConfig]) -> [SourceConfig] {
        var seen = Set<String>()
        var out: [SourceConfig] = []
        for s in list {
            let k = s.api.lowercased()
            if !seen.contains(k) {
                seen.insert(k)
                out.append(s)
            }
        }
        return out
    }

    private func stripJsonComments(_ s: String) -> String {
        let lines = s.components(separatedBy: .newlines)
        let filtered = lines.filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("//") && !t.hasPrefix("#")
        }
        return filtered.joined(separator: "\n")
    }

    // MARK: - VOD Home & Concurrent Multi-Source Search

    func loadVodHome(sources: [SourceConfig], categoryId: String) async -> [VodItem] {
        let cmsSources = sources.filter { $0.enabled && $0.type == .cmsJson }.prefix(6)
        guard !cmsSources.isEmpty else { return [] }

        var allItems: [VodItem] = []
        await withTaskGroup(of: [VodItem].self) { group in
            for sc in cmsSources {
                group.addTask {
                    await self.fetchCmsList(source: sc, keyword: nil, page: 1)
                }
            }
            for await batch in group {
                allItems.append(contentsOf: batch)
            }
        }

        let filtered = allItems.filter { matchesCategory($0, categoryId: categoryId) }
        var seen = Set<String>()
        var dedup: [VodItem] = []
        for item in filtered {
            let key = "\(item.title.lowercased())|\(item.sourceName)"
            if !seen.contains(key) {
                seen.insert(key)
                dedup.append(item)
            }
        }
        return dedup
    }

    func searchVod(sources: [SourceConfig], keyword: String) async -> [VodItem] {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return [] }
        let cmsSources = sources.filter { $0.enabled && $0.type == .cmsJson }.prefix(12)
        guard !cmsSources.isEmpty else { return [] }

        var allItems: [VodItem] = []
        await withTaskGroup(of: [VodItem].self) { group in
            for sc in cmsSources {
                group.addTask {
                    await self.fetchCmsList(source: sc, keyword: kw, page: 1)
                }
            }
            for await batch in group {
                allItems.append(contentsOf: batch)
            }
        }

        var seen = Set<String>()
        var dedup: [VodItem] = []
        for item in allItems {
            let key = "\(item.title.lowercased())|\(item.sourceName)"
            if !seen.contains(key) {
                seen.insert(key)
                dedup.append(item)
            }
        }
        return dedup
    }

    func fetchVodDetail(vod: VodItem) async -> VodItem {
        if !vod.playLines.isEmpty { return vod }
        guard !vod.sourceApi.isEmpty, !vod.id.isEmpty else { return vod }
        let sep = vod.sourceApi.contains("?") ? "&" : "?"
        let urlStr = "\(vod.sourceApi)\(sep)ac=detail&ids=\(vod.id)"
        guard let text = await fetchText(urlString: urlStr),
              let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["list"] as? [[String: Any]],
              let first = list.first else {
            return vod
        }
        return parseCmsVodDict(first, sourceName: vod.sourceName, sourceApi: vod.sourceApi) ?? vod
    }

    private func fetchCmsList(source: SourceConfig, keyword: String?, page: Int) async -> [VodItem] {
        let sep = source.api.contains("?") ? "&" : "?"
        var urlStr = "\(source.api)\(sep)ac=detail&pg=\(page)"
        if let kw = keyword, let enc = kw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr += "&wd=\(enc)"
        }
        guard let text = await fetchText(urlString: urlStr),
              let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["list"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap { parseCmsVodDict($0, sourceName: source.name, sourceApi: source.api) }
    }

    private func parseCmsVodDict(_ d: [String: Any], sourceName: String, sourceApi: String) -> VodItem? {
        let title = (d["vod_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let idStr: String
        if let s = d["vod_id"] as? String {
            idStr = s
        } else if let n = d["vod_id"] as? Int {
            idStr = String(n)
        } else {
            idStr = UUID().uuidString
        }

        let playFrom = (d["vod_play_from"] as? String ?? "")
        let playUrl = (d["vod_play_url"] as? String ?? "")
        let lines = parsePlayLines(playFrom: playFrom, playUrl: playUrl)

        return VodItem(
            id: idStr,
            title: title,
            poster: (d["vod_pic"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            remarks: (d["vod_remarks"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            year: (d["vod_year"] as? String ?? ""),
            area: (d["vod_area"] as? String ?? ""),
            actor: (d["vod_actor"] as? String ?? ""),
            director: (d["vod_director"] as? String ?? ""),
            description: stripHtmlTags(d["vod_content"] as? String ?? ""),
            typeName: (d["type_name"] as? String ?? ""),
            sourceName: sourceName,
            sourceApi: sourceApi,
            isLive: false,
            playLines: lines
        )
    }

    private func parsePlayLines(playFrom: String, playUrl: String) -> [PlayLine] {
        guard !playUrl.isEmpty else { return [] }
        let fromParts = playFrom.components(separatedBy: "$$$")
        let urlGroups = playUrl.components(separatedBy: "$$$")
        var lines: [PlayLine] = []

        for (idx, group) in urlGroups.enumerated() {
            let lineName = idx < fromParts.count && !fromParts[idx].isEmpty ? fromParts[idx] : "线路\(idx + 1)"
            let epRawList = group.components(separatedBy: "#")
            var episodes: [EpisodeItem] = []
            for (eIdx, epRaw) in epRawList.enumerated() {
                let trimmed = epRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if let dollar = trimmed.firstIndex(of: "$") {
                    let eName = String(trimmed[..<dollar]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let eUrl = String(trimmed[trimmed.index(after: dollar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if eUrl.hasPrefix("http") {
                        episodes.append(EpisodeItem(name: eName.isEmpty ? "第\(eIdx + 1)集" : eName, url: eUrl))
                    }
                } else if trimmed.hasPrefix("http") {
                    episodes.append(EpisodeItem(name: "第\(eIdx + 1)集", url: trimmed))
                }
            }
            if !episodes.isEmpty {
                lines.append(PlayLine(name: lineName, episodes: episodes))
            }
        }

        // Prioritize lines with direct HLS (.m3u8) / MP4 streams for native AVPlayer
        lines.sort { a, b in
            let aDirect = a.episodes.first?.url.lowercased().contains(".m3u8") == true || a.episodes.first?.url.lowercased().contains(".mp4") == true
            let bDirect = b.episodes.first?.url.lowercased().contains(".m3u8") == true || b.episodes.first?.url.lowercased().contains(".mp4") == true
            if aDirect != bDirect { return aDirect }
            return false
        }
        return lines
    }

    // MARK: - Live TV M3U / TXT Loader

    func loadLiveChannels(sources: [SourceConfig]) async -> [VodItem] {
        let liveSources = sources.filter { $0.enabled && ($0.type == .liveM3u || $0.type == .liveTxt) }
        guard !liveSources.isEmpty else { return [] }

        var channelsByName: [String: [EpisodeItem]] = [:]
        var channelGroup: [String: String] = [:]
        var orderedNames: [String] = []

        for sc in liveSources.prefix(4) {
            guard let text = await fetchText(urlString: sc.api) else { continue }
            var currentGroup = sc.name
            var pendingName: String? = nil

            for rawLine in text.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty { continue }
                if line.hasPrefix("#EXTINF") {
                    if let gRange = line.range(of: "group-title=\""),
                       let endRange = line[gRange.upperBound...].firstIndex(of: "\"") {
                        currentGroup = String(line[gRange.upperBound..<endRange])
                    }
                    if let comma = line.lastIndex(of: ",") {
                        pendingName = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } else if line.contains(",#genre#") {
                    currentGroup = line.replacingOccurrences(of: ",#genre#", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                } else if line.hasPrefix("http") {
                    if let chName = pendingName, !chName.isEmpty {
                        if channelsByName[chName] == nil {
                            orderedNames.append(chName)
                            channelGroup[chName] = currentGroup
                        }
                        channelsByName[chName, default: []].append(EpisodeItem(name: "线路\((channelsByName[chName]?.count ?? 0) + 1)", url: line))
                    }
                    pendingName = nil
                } else if line.contains(",http") {
                    let parts = line.components(separatedBy: ",")
                    if parts.count >= 2 {
                        let chName = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let url = parts[1...].joined(separator: ",").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !chName.isEmpty, url.hasPrefix("http") {
                            if channelsByName[chName] == nil {
                                orderedNames.append(chName)
                                channelGroup[chName] = currentGroup
                            }
                            channelsByName[chName, default: []].append(EpisodeItem(name: "线路\((channelsByName[chName]?.count ?? 0) + 1)", url: url))
                        }
                    }
                }
            }
        }

        return orderedNames.prefix(300).map { chName in
            let eps = channelsByName[chName] ?? []
            return VodItem(
                id: "live_\(chName)",
                title: chName,
                poster: "",
                remarks: channelGroup[chName] ?? "直播",
                typeName: channelGroup[chName] ?? "直播",
                sourceName: "电视直播",
                sourceApi: "",
                isLive: true,
                playLines: [PlayLine(name: "直播线路", episodes: eps)]
            )
        }
    }

    private func matchesCategory(_ vod: VodItem, categoryId: String) -> Bool {
        if categoryId == "all" { return true }
        let t = vod.typeName.lowercased()
        switch categoryId {
        case "movie": return t.contains("电影") || t.contains("片") && !t.contains("纪录")
        case "tv": return t.contains("剧") && !t.contains("短剧")
        case "variety": return t.contains("综艺")
        case "anime": return t.contains("动漫") || t.contains("动画")
        case "doc": return t.contains("纪录")
        case "short": return t.contains("短剧")
        default: return true
        }
    }

    private func stripHtmlTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fetchText(urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii)
        } catch {
            return nil
        }
    }
}
