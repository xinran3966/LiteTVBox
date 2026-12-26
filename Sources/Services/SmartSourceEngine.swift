import Foundation

final class SmartSourceEngine {
    static let shared = SmartSourceEngine()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 16
        cfg.httpAdditionalHeaders = [
            "User-Agent": "okhttp/3.15"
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

    // MARK: - Smart Import (Single Repo / Multi Repo / Multi-line Repo List / CMS JSON & XML / M3U / TXT)

    func smartImport(input: String) async -> (sources: [SourceConfig], message: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ([], "请输入单仓/多仓链接、CMS 接口或 M3U 文本")
        }

        // Single URL input (including LAN http://192.168.x.x:19978/raw)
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
                    let vodCnt = parsed.filter { $0.type == .cmsJson }.count
                    let liveCnt = parsed.count - vodCnt
                    return (parsed, "智能解析成功：提取到 \(vodCnt) 个点播源、\(liveCnt) 个直播源")
                }
            }
            return ([], "已拉取链接内容，但未从中解析到 iPad 原生支持的 HTTP 点播/直播源（注：纯安卓 JAR 爬虫源需在家通过电视盒子共享播放）")
        }

        let parsed = await parseRepoOrText(text: trimmed, originUrl: nil, depth: 0)
        if parsed.isEmpty {
            return ([], "未识别到可用 HTTP 点播/直播源，请检查链接是否有效或是否全为安卓专用 JAR 源")
        }
        let vodCnt = parsed.filter { $0.type == .cmsJson }.count
        let liveCnt = parsed.count - vodCnt
        return (parsed, "智能导入完成：提取到 \(vodCnt) 个点播源、\(liveCnt) 个直播源")
    }

    private func parseRepoOrText(text: String, originUrl: String?, depth: Int) async -> [SourceConfig] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#EXTM3U") {
            if let origin = originUrl {
                return [SourceConfig(name: URL(string: origin)?.host ?? "M3U直播", api: origin, type: .liveM3u)]
            }
            return []
        }

        // Try extracting JSON object even if TVBox config has leading comments/garbage before '{'
        if let jsonObj = extractJsonObject(from: trimmed) {
            var results: [SourceConfig] = []

            // Multi-repo: storeHouse / urls
            if depth < 2 {
                var subUrls: [String] = []
                if let storeHouse = jsonObj["storeHouse"] as? [[String: Any]] {
                    for item in storeHouse {
                        if let u = item["sourceUrl"] as? String, u.hasPrefix("http") {
                            subUrls.append(u.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    }
                }
                if let urls = jsonObj["urls"] as? [[String: Any]] {
                    for item in urls {
                        if let u = item["url"] as? String, u.hasPrefix("http") {
                            subUrls.append(u.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    }
                }
                if !subUrls.isEmpty {
                    let subParsed = await fetchAndParseSubRepos(urls: Array(subUrls.prefix(8)), depth: depth + 1)
                    results.append(contentsOf: subParsed)
                }
            }

            // Single-repo: sites
            if let sites = jsonObj["sites"] as? [[String: Any]] {
                for s in sites {
                    let api = (s["api"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = (s["name"] as? String ?? s["key"] as? String ?? "未命名源").trimmingCharacters(in: .whitespacesAndNewlines)
                    let typeVal = s["type"] as? Int ?? 1
                    // Accept HTTP CMS JSON/XML APIs (type 0 or 1, http/https URLs)
                    if (api.hasPrefix("http://") || api.hasPrefix("https://")), (typeVal == 0 || typeVal == 1) {
                        results.append(SourceConfig(name: name, api: api, type: .cmsJson))
                    }
                }
            }

            // Single-repo: lives
            if let lives = jsonObj["lives"] as? [[String: Any]] {
                for l in lives {
                    let name = (l["name"] as? String ?? "电视直播").trimmingCharacters(in: .whitespacesAndNewlines)
                    if let u = l["url"] as? String, u.hasPrefix("http") {
                        let t: SourceType = u.lowercased().contains(".m3u") ? .liveM3u : .liveTxt
                        results.append(SourceConfig(name: name, api: u.trimmingCharacters(in: .whitespacesAndNewlines), type: t))
                    }
                }
            }

            if !results.isEmpty {
                return deduplicateSources(results)
            }
        }

        // Check if this is a plain TXT live channel list ("CCTV1,http://..." with ",#genre#")
        if trimmed.contains(",#genre#"), let origin = originUrl {
            return [SourceConfig(name: URL(string: origin)?.host ?? "TXT直播", api: origin, type: .liveTxt)]
        }

        // Multi-line text: could contain direct CMS APIs, M3U links, OR single/multi-repo URLs!
        var directSources: [SourceConfig] = []
        var repoCandidates: [(name: String, url: String)] = []

        for rawLine in trimmed.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { continue }

            var itemName = ""
            var itemUrl = ""
            if line.contains(",http") {
                let parts = line.components(separatedBy: ",")
                if parts.count >= 2 {
                    itemName = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    itemUrl = parts[1...].joined(separator: ",").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else if let range = line.range(of: "https?://[^\\s\"'<>]+", options: .regularExpression) {
                itemUrl = String(line[range])
                itemName = URL(string: itemUrl)?.host ?? "自定义源"
            }

            guard itemUrl.hasPrefix("http://") || itemUrl.hasPrefix("https://") else { continue }
            let lower = itemUrl.lowercased()
            if lower.contains("provide/vod") || lower.contains("api.php") {
                directSources.append(SourceConfig(name: itemName.isEmpty ? (URL(string: itemUrl)?.host ?? "点播源") : itemName, api: itemUrl, type: .cmsJson))
            } else if lower.hasSuffix(".m3u") || lower.hasSuffix(".m3u8") {
                directSources.append(SourceConfig(name: itemName.isEmpty ? "M3U直播" : itemName, api: itemUrl, type: .liveM3u))
            } else if depth < 2 {
                // Likely a single-repo or multi-repo JSON URL or live TXT URL -> inspect it!
                repoCandidates.append((name: itemName, url: itemUrl))
            }
        }

        if !repoCandidates.isEmpty && depth < 2 {
            let urlsToInspect = Array(repoCandidates.prefix(12)).map { $0.url }
            let expanded = await fetchAndParseSubRepos(urls: urlsToInspect, depth: depth + 1)
            directSources.append(contentsOf: expanded)
        }

        return deduplicateSources(directSources)
    }

    private func fetchAndParseSubRepos(urls: [String], depth: Int) async -> [SourceConfig] {
        var collected: [SourceConfig] = []
        await withTaskGroup(of: [SourceConfig].self) { group in
            for u in urls {
                group.addTask {
                    guard let text = await self.fetchText(urlString: u) else { return [] }
                    return await self.parseRepoOrText(text: text, originUrl: u, depth: depth)
                }
            }
            for await batch in group {
                collected.append(contentsOf: batch)
            }
        }
        return deduplicateSources(collected)
    }

    private func extractJsonObject(from raw: String) -> [String: Any]? {
        let stripped = stripJsonComments(raw)
        if let data = stripped.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        // Fallback: slice from first '{' to last '}' (handles TVBox image-header disguised JSONs)
        guard let firstBrace = stripped.firstIndex(of: "{"),
              let lastBrace = stripped.lastIndex(of: "}"),
              firstBrace < lastBrace else { return nil }
        let sliced = String(stripped[firstBrace...lastBrace])
        if let data = sliced.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return nil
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

    // MARK: - VOD Home & Concurrent Multi-Source Search (JSON + XML CMS)

    func loadVodHome(sources: [SourceConfig], categoryId: String) async -> [VodItem] {
        let cmsSources = sources.filter { $0.enabled && $0.type == .cmsJson }.prefix(8)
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
        let cmsSources = sources.filter { $0.enabled && $0.type == .cmsJson }.prefix(14)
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
        guard let text = await fetchText(urlString: urlStr) else { return vod }
        let parsed = parseCmsResponse(text: text, sourceName: vod.sourceName, sourceApi: vod.sourceApi)
        return parsed.first ?? vod
    }

    private func fetchCmsList(source: SourceConfig, keyword: String?, page: Int) async -> [VodItem] {
        let sep = source.api.contains("?") ? "&" : "?"
        var urlStr = "\(source.api)\(sep)ac=detail&pg=\(page)"
        if let kw = keyword, let enc = kw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr += "&wd=\(enc)"
        }
        if let text = await fetchText(urlString: urlStr) {
            let items = parseCmsResponse(text: text, sourceName: source.name, sourceApi: source.api)
            if !items.isEmpty { return items }
        }
        // Fallback to ac=list for CMS servers that disable ac=detail listing
        var listUrl = "\(source.api)\(sep)ac=list&pg=\(page)"
        if let kw = keyword, let enc = kw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            listUrl += "&wd=\(enc)"
        }
        if let text = await fetchText(urlString: listUrl) {
            return parseCmsResponse(text: text, sourceName: source.name, sourceApi: source.api)
        }
        return []
    }

    private func parseCmsResponse(text: String, sourceName: String, sourceApi: String) -> [VodItem] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let data = trimmed.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = json["list"] as? [[String: Any]] {
                return list.compactMap { parseCmsVodDict($0, sourceName: sourceName, sourceApi: sourceApi) }
            }
        }
        // XML CMS fallback (<video>...</video>)
        if trimmed.contains("<video>") {
            return parseXmlCmsVideos(xml: trimmed, sourceName: sourceName, sourceApi: sourceApi)
        }
        return []
    }

    private func parseXmlCmsVideos(xml: String, sourceName: String, sourceApi: String) -> [VodItem] {
        var results: [VodItem] = []
        let blocks = xml.components(separatedBy: "<video>")
        for block in blocks.dropFirst() {
            guard let endIdx = block.range(of: "</video>") else { continue }
            let body = String(block[..<endIdx.lowerBound])
            let id = extractXmlTag("id", from: body)
            let name = extractXmlTag("name", from: body)
            guard !name.isEmpty else { continue }
            let pic = extractXmlTag("pic", from: body)
            let note = extractXmlTag("note", from: body)
            let typeName = extractXmlTag("type", from: body)
            let desc = stripHtmlTags(extractXmlTag("des", from: body))

            var lines: [PlayLine] = []
            let ddParts = body.components(separatedBy: "<dd")
            for (idx, dd) in ddParts.dropFirst().enumerated() {
                guard let gt = dd.firstIndex(of: ">"), let endDd = dd.range(of: "</dd>") else { continue }
                let attrPart = String(dd[..<gt])
                var flagName = "线路\(idx + 1)"
                if let fRange = attrPart.range(of: "flag=\""),
                   let fEnd = attrPart[fRange.upperBound...].firstIndex(of: "\"") {
                    flagName = String(attrPart[fRange.upperBound..<fEnd])
                }
                let rawVal = cleanCdata(String(dd[dd.index(after: gt)..<endDd.lowerBound]))
                let parsedLines = parsePlayLines(playFrom: flagName, playUrl: rawVal)
                lines.append(contentsOf: parsedLines)
            }

            results.append(VodItem(
                id: id.isEmpty ? UUID().uuidString : id,
                title: name,
                poster: pic,
                remarks: note,
                description: desc,
                typeName: typeName,
                sourceName: sourceName,
                sourceApi: sourceApi,
                isLive: false,
                playLines: lines
            ))
        }
        return results
    }

    private func extractXmlTag(_ tag: String, from xml: String) -> String {
        guard let start = xml.range(of: "<\(tag)>"),
              let end = xml.range(of: "</\(tag)>", range: start.upperBound..<xml.endIndex) else {
            return ""
        }
        return cleanCdata(String(xml[start.upperBound..<end.lowerBound]))
    }

    private func cleanCdata(_ s: String) -> String {
        var r = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.hasPrefix("<![CDATA[") { r = String(r.dropFirst(9)) }
        if r.hasSuffix("]]>") { r = String(r.dropLast(3)) }
        return r.trimmingCharacters(in: .whitespacesAndNewlines)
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

        // Prioritize direct HLS (.m3u8) / MP4 streams for native AVPlayer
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
        case "movie": return t.contains("电影") || (t.contains("片") && !t.contains("纪录"))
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
