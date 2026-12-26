import Foundation
import UIKit

final class LanInterconnectService {
    static let shared = LanInterconnectService()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 3.5
        cfg.timeoutIntervalForResource = 5.0
        return URLSession(configuration: cfg)
    }()

    func baseURL(ip: String, port: Int) -> String {
        let cleanIp = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        return "http://\(cleanIp):\(port)"
    }

    func pingTvBox(ip: String, port: Int) async -> TvDeviceIdentity? {
        guard let url = URL(string: "\(baseURL(ip: ip, port: port))/cast/ping") else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return try? JSONDecoder().decode(TvDeviceIdentity.self, from: data)
        } catch {
            return nil
        }
    }

    func castToTvBox(ip: String, port: Int, vod: VodItem, lineIndex: Int, episodeIndex: Int, resumeMs: Int64) async -> Bool {
        guard let url = URL(string: "\(baseURL(ip: ip, port: port))/cast/play") else { return false }
        let payload = CastPlayPayload(
            vod: vod,
            lineIndex: lineIndex,
            episodeIndex: episodeIndex,
            resumeMs: max(0, resumeMs),
            fromDevice: "Apple iPad (原生版)"
        )
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONEncoder().encode(payload) else { return false }
        req.httpBody = body
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return false }
            let txt = String(data: data, encoding: .utf8) ?? ""
            return txt.contains("true")
        } catch {
            return false
        }
    }

    func sendRemoteCommand(ip: String, port: Int, action: String, value: String? = nil, num: Int64? = nil) async -> Bool {
        guard let url = URL(string: "\(baseURL(ip: ip, port: port))/remote/cmd") else { return false }
        let payload = RemoteCommandPayload(action: action, value: value, num: num)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONEncoder().encode(payload) else { return false }
        req.httpBody = body
        do {
            let (_, resp) = try await session.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func fetchLiveScreenImage(ip: String, port: Int) async -> UIImage? {
        let ts = Int64(Date().timeIntervalSince1970 * 1000)
        guard let url = URL(string: "\(baseURL(ip: ip, port: port))/remote/screen.jpg?t=\(ts)") else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else { return nil }
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    func fetchTvHomeLibrary(ip: String, port: Int, isLive: Bool, cat: String = "all") async -> [VodItem] {
        guard let url = URL(string: "\(baseURL(ip: ip, port: port))/api/ipad/home?live=\(isLive ? 1 : 0)&cat=\(cat)") else {
            return []
        }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            return (try? JSONDecoder().decode([VodItem].self, from: data)) ?? []
        } catch {
            return []
        }
    }

    func fetchTvDetail(ip: String, port: Int, brief: VodItem) async -> VodItem? {
        guard let url = URL(string: "\(baseURL(ip: ip, port: port))/api/ipad/detail") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONEncoder().encode(brief) else { return nil }
        req.httpBody = body
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return try? JSONDecoder().decode(VodItem.self, from: data)
        } catch {
            return nil
        }
    }
}
