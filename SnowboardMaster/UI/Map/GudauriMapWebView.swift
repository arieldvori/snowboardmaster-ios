import Darwin
import Foundation
import SwiftUI
import UIKit
import WebKit

// MARK: - 127.0.0.1 Loopback Asset Server for MapLibre GL JS + Web Workers

final class LocalAssetServer {
    static let shared = LocalAssetServer()

    private(set) var port: UInt16 = 0
    private var serverSocket: Int32 = -1
    private let acceptQueue = DispatchQueue(label: "com.snowboardmaster.assetserver.accept", qos: .userInteractive)
    private let clientQueue = DispatchQueue(label: "com.snowboardmaster.assetserver.client", qos: .userInitiated, attributes: .concurrent)
    private let fallbackDemPng: Data

    var indexURL: URL {
        URL(string: "http://127.0.0.1:\(port)/assets/map/index.html")!
    }

    private init() {
        self.fallbackDemPng = Self.buildFlatTerrariumPng(elevationMeters: 2200.0)
        startServer()
    }

    private func startServer() {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0, Darwin.listen(fd, 64) == 0 else {
            Darwin.close(fd)
            return
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &len)
            }
        }
        self.port = UInt16(bigEndian: boundAddr.sin_port)
        self.serverSocket = fd

        acceptQueue.async { [weak self] in
            self?.acceptLoop(fd: fd)
        }
    }

    private func acceptLoop(fd: Int32) {
        while true {
            var clientAddr = sockaddr_in()
            var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFd = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(fd, $0, &addrLen)
                }
            }
            if clientFd < 0 { continue }
            var noSigPipe: Int32 = 1
            setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            clientQueue.async { [weak self] in
                self?.handleClient(clientFd)
            }
        }
    }

    private func handleClient(_ fd: Int32) {
        defer { Darwin.close(fd) }

        var buffer = [UInt8](repeating: 0, count: 4096)
        let bytesRead = Darwin.recv(fd, &buffer, buffer.count, 0)
        guard bytesRead > 0,
              let requestText = String(bytes: buffer[0..<bytesRead], encoding: .utf8),
              let firstLine = requestText.components(separatedBy: "\r\n").first else {
            return
        }

        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return }
        let method = String(parts[0])
        if method == "OPTIONS" {
            sendResponse(fd: fd, status: "204 No Content", mime: "text/plain", body: Data())
            return
        }

        var rawPath = String(parts[1])
        if let qIdx = rawPath.firstIndex(of: "?") {
            rawPath = String(rawPath[..<qIdx])
        }
        rawPath = rawPath.removingPercentEncoding ?? rawPath

        guard rawPath.hasPrefix("/assets/"), !rawPath.contains("..") else {
            sendResponse(fd: fd, status: "404 Not Found", mime: "text/plain", body: Data())
            return
        }

        let relativeSubpath = String(rawPath.dropFirst("/".count)) // "assets/..."
        let fileURL = Bundle.main.bundleURL
            .appendingPathComponent("WebAssets", isDirectory: true)
            .appendingPathComponent(relativeSubpath)

        if let data = try? Data(contentsOf: fileURL) {
            sendResponse(fd: fd, status: "200 OK", mime: Self.mimeType(for: rawPath), body: data)
            return
        }

        if rawPath.hasPrefix("/assets/map/terrarium/") && rawPath.hasSuffix(".png") {
            sendResponse(fd: fd, status: "200 OK", mime: "image/png", body: fallbackDemPng)
            return
        }

        sendResponse(fd: fd, status: "404 Not Found", mime: "text/plain", body: Data())
    }

    private func sendResponse(fd: Int32, status: String, mime: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\n" +
            "Content-Type: \(mime)\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Access-Control-Allow-Origin: *\r\n" +
            "Cache-Control: public, max-age=3600\r\n" +
            "Connection: close\r\n\r\n"
        if let headerData = header.data(using: .utf8) {
            writeAll(fd: fd, data: headerData)
        }
        if !body.isEmpty {
            writeAll(fd: fd, data: body)
        }
    }

    private func writeAll(fd: Int32, data: Data) {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }

    private static func mimeType(for path: String) -> String {
        let lower = path.lowercased()
        if lower.hasSuffix(".html") { return "text/html; charset=utf-8" }
        if lower.hasSuffix(".js") { return "application/javascript; charset=utf-8" }
        if lower.hasSuffix(".css") { return "text/css; charset=utf-8" }
        if lower.hasSuffix(".geojson") || lower.hasSuffix(".json") { return "application/json; charset=utf-8" }
        if lower.hasSuffix(".pbf") { return "application/x-protobuf" }
        if lower.hasSuffix(".png") { return "image/png" }
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return "image/jpeg" }
        return "application/octet-stream"
    }

    private static func buildFlatTerrariumPng(elevationMeters: Double) -> Data {
        let raw = Int(elevationMeters + 32768.0)
        let r = CGFloat(min(255, max(0, (raw >> 8) & 0xFF))) / 255.0
        let g = CGFloat(min(255, max(0, raw & 0xFF))) / 255.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256))
        let img = renderer.image { ctx in
            UIColor(red: r, green: g, blue: 0, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        }
        return img.pngData() ?? Data()
    }
}

// MARK: - GeoJSON Bridge Formatter

struct ReplayPointPayload: Codable {
    let lat: Double
    let lon: Double
    let altM: Double
    let speedKmh: Float
    let slopeDeg: Float
    let bearingDeg: Float
    let segmentType: String
}

enum GeoJsonBridgeFormatter {
    static let emptyFeatureCollection = #"{"type":"FeatureCollection","features":[]}"#

    static func jsStringLiteral(_ str: String) -> String {
        if let data = try? JSONEncoder().encode(str), let encoded = String(data: data, encoding: .utf8) {
            return encoded
        }
        return "\"\""
    }

    static func speedColoredTrackGeoJson(_ points: [TrackPoint]) -> String {
        var features: [[String: Any]] = []
        var currentColor: String?
        var currentCoords: [[Double]] = []

        func flush() {
            if currentCoords.count >= 2, let color = currentColor {
                features.append([
                    "type": "Feature",
                    "properties": ["color": color],
                    "geometry": [
                        "type": "LineString",
                        "coordinates": currentCoords
                    ]
                ])
            }
        }

        for pt in points {
            let spdKmh = pt.speedMps * 3.6
            let color: String
            if pt.segmentType == .LIFT {
                color = "#F59E0B"
            } else if pt.segmentType == .HIKE {
                color = "#94A3B8"
            } else if spdKmh >= 55 {
                color = "#EF4444"
            } else if spdKmh >= 35 {
                color = "#F97316"
            } else if spdKmh >= 18 {
                color = "#10B981"
            } else {
                color = "#06B6D4"
            }
            let coord = [pt.lon, pt.lat]
            if let cur = currentColor, cur != color {
                currentCoords.append(coord)
                flush()
                currentCoords = [coord]
            } else {
                currentCoords.append(coord)
            }
            currentColor = color
        }
        flush()
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    static func jumpsGeoJson(_ jumps: [JumpEvent]) -> String {
        let features: [[String: Any]] = jumps.map { j in
            [
                "type": "Feature",
                "properties": ["airtimeSec": j.airtimeSec, "heightM": j.estimatedHeightM],
                "geometry": ["type": "Point", "coordinates": [j.lon, j.lat]]
            ]
        }
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    static func heatmapGeoJson(_ allRidingPoints: [TrackPoint]) -> String {
        guard allRidingPoints.count >= 2 else { return emptyFeatureCollection }
        var features: [[String: Any]] = []
        var chunk: [[Double]] = []
        var lastSessionId = allRidingPoints[0].sessionId
        var lastTime = allRidingPoints[0].timestampMs

        for pt in allRidingPoints {
            if pt.sessionId != lastSessionId || (pt.timestampMs - lastTime) > 30_000 {
                if chunk.count >= 2 {
                    features.append(["type": "Feature", "geometry": ["type": "LineString", "coordinates": chunk]])
                }
                chunk = []
            }
            chunk.append([pt.lon, pt.lat])
            lastSessionId = pt.sessionId
            lastTime = pt.timestampMs
        }
        if chunk.count >= 2 {
            features.append(["type": "Feature", "geometry": ["type": "LineString", "coordinates": chunk]])
        }
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    static func replayPayloadJson(_ points: [TrackPoint]) -> String {
        let payload = points.map {
            ReplayPointPayload(
                lat: $0.lat,
                lon: $0.lon,
                altM: $0.fusedAltM,
                speedKmh: $0.speedMps * 3.6,
                slopeDeg: $0.slopeDeg,
                bearingDeg: $0.bearingDeg,
                segmentType: $0.segmentType.rawValue
            )
        }
        guard let data = try? JSONEncoder().encode(payload),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    static func pisteFeatureGeoJson(_ piste: ResortPiste) -> String {
        let coords = piste.coordinates.map { [$0.lon, $0.lat] }
        return serializeJSON([
            "type": "FeatureCollection",
            "features": [[
                "type": "Feature",
                "properties": ["name": piste.name],
                "geometry": ["type": "LineString", "coordinates": coords]
            ]]
        ])
    }

    static func liftFeatureGeoJson(_ lift: ResortLift) -> String {
        let coords = lift.coordinates.map { [$0.lon, $0.lat] }
        return serializeJSON([
            "type": "FeatureCollection",
            "features": [[
                "type": "Feature",
                "properties": ["name": lift.name],
                "geometry": ["type": "LineString", "coordinates": coords]
            ]]
        ])
    }

    static func liftStatusOverlayGeoJson(lifts: [LiftStatusItem], resort: GudauriResortRepository) -> String {
        var features: [[String: Any]] = []
        for osmLift in resort.lifts where !osmLift.coordinates.isEmpty {
            let anchor = osmLift.coordinates[0]
            let osmLower = osmLift.name.lowercased()
            let osmFirst = String(osmLower.split(separator: " ").first ?? "")
            let matched = lifts.first { item in
                let itemLower = item.name.lowercased()
                let itemFirst = String(itemLower.split(separator: " ").first ?? "")
                return (!itemFirst.isEmpty && osmLower.contains(itemFirst)) || (!osmFirst.isEmpty && itemLower.contains(osmFirst))
            }?.status ?? .UNKNOWN

            let color: String
            let sym: String
            switch matched {
            case .OPEN: color = "#22C55E"; sym = "OK"
            case .WIND_HOLD: color = "#F59E0B"; sym = "W"
            case .CLOSED: color = "#EF4444"; sym = "X"
            case .UNKNOWN: color = "#64748B"; sym = "?"
            }
            features.append([
                "type": "Feature",
                "properties": ["name": osmLift.name, "color": color, "symbol": sym],
                "geometry": ["type": "Point", "coordinates": [anchor.lon, anchor.lat]]
            ])
        }
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    static func savedPlacesGeoJson(_ places: [SavedPlace]) -> String {
        let features: [[String: Any]] = places.map { p in
            [
                "type": "Feature",
                "properties": ["name": p.name, "note": p.note],
                "geometry": ["type": "Point", "coordinates": [p.lon, p.lat]]
            ]
        }
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    static func squadMembersGeoJson(_ members: [SquadMemberState], ownDeviceId: String) -> String {
        let features: [[String: Any]] = members.compactMap { m in
            guard m.deviceId != ownDeviceId, m.sharingEnabled, let lat = m.lat, let lon = m.lon else { return nil }
            var label = m.displayName
            if let alt = m.altitudeM, alt > 0 { label += " · \(Int(alt))m" }
            return [
                "type": "Feature",
                "properties": ["deviceId": m.deviceId, "label": label, "color": m.colorHex.isEmpty ? "#F97316" : m.colorHex],
                "geometry": ["type": "Point", "coordinates": [lon, lat]]
            ]
        }
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    static func meetingSpotGeoJson(_ spot: SquadMeetingSpot?) -> String {
        guard let spot else { return emptyFeatureCollection }
        let label = spot.timeLabel.isEmpty ? spot.name : "\(spot.name) (\(spot.timeLabel))"
        return serializeJSON([
            "type": "FeatureCollection",
            "features": [[
                "type": "Feature",
                "properties": ["label": label],
                "geometry": ["type": "Point", "coordinates": [spot.lon, spot.lat]]
            ]]
        ])
    }

    static func skiNavRouteGeoJson(_ route: SkiNavigationRoute?) -> String {
        guard let route, !route.steps.isEmpty else { return emptyFeatureCollection }
        let features: [[String: Any]] = route.steps.compactMap { step in
            guard step.coords.count >= 2 else { return nil }
            let color: String
            switch step.kind {
            case .LIFT: color = "#F59E0B"
            case .WALK: color = "#CBD5E1"
            case .PISTE:
                switch step.difficulty {
                case .NOVICE: color = "#22C55E"
                case .EASY: color = "#3B82F6"
                case .INTERMEDIATE: color = "#EF4444"
                case .ADVANCED: color = "#E2E8F0"
                case .FREERIDE: color = "#A855F7"
                case .UNKNOWN: color = "#10B981"
                }
            }
            let coords = step.coords.map { [$0.lon, $0.lat] }
            return [
                "type": "Feature",
                "properties": ["kind": step.kind.rawValue, "color": color, "name": step.name],
                "geometry": ["type": "LineString", "coordinates": coords]
            ]
        }
        return serializeJSON(["type": "FeatureCollection", "features": features])
    }

    private static func serializeJSON(_ dict: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else {
            return emptyFeatureCollection
        }
        return str
    }
}

// MARK: - SwiftUI WKWebView Wrapper for MapLibre 3D Gudauri Terrain

struct Gudauri3DMapView: UIViewRepresentable {
    var terrainMode: TerrainLayerMode = .SATELLITE
    var sunHour: Float = 11.0
    var sunMonth: Int = 2
    var lightTheme: Bool = false
    var onlineSatelliteEnabled: Bool = true
    var personalHeatmapGeoJson: String? = nil
    var showPersonalHeatmap: Bool = false
    var liftStatusGeoJson: String? = nil
    var showLiftStatusOverlay: Bool = true
    var savedPlacesGeoJson: String? = nil
    var showSavedPlaces: Bool = true
    var squadMembersGeoJson: String? = nil
    var showSquadMembers: Bool = true
    var meetingSpotGeoJson: String? = nil
    var showMeetingSpot: Bool = true
    var skiNavRouteGeoJson: String? = nil
    var fitSkiNavTrigger: Int = 0
    var meetingPickerEnabled: Bool = false
    var highlightedFeatureGeoJson: String? = nil
    var highlightedFeatureLat: Double = 0
    var highlightedFeatureLon: Double = 0
    var highlightedFeatureTrigger: Int = 0
    var flyToLat: Double = 0
    var flyToLon: Double = 0
    var flyToTrigger: Int = 0
    var savedRouteJsonToLoad: String? = nil
    var savedRouteLoadTrigger: Int = 0
    var resetNorthTrigger: Int = 0
    var sessionTrackGeoJson: String? = nil
    var sessionJumpsGeoJson: String? = nil
    var fitTrackBounds: Bool = false
    var liveLat: Double? = nil
    var liveLon: Double? = nil
    var recenterTrigger: Int = 0
    var sectorCenter: GudauriSectorCenter? = nil
    var sectorJumpTrigger: Int = 0
    var is3D: Bool = true
    var routePlannerEnabled: Bool = false
    var clearRouteTrigger: Int = 0
    var replayPointsJson: String? = nil
    var replayPlaying: Bool = false
    var replaySpeed: Int = 4
    var replay3DMode: Bool = false
    var replaySeekIndex: Int = 0
    var replaySeekTrigger: Int = 0
    var onRouteUpdated: ((String) -> Void)? = nil
    var onMeetingPointPicked: ((Double, Double) -> Void)? = nil
    var onReplayTick: ((Int) -> Void)? = nil
    var onReplayEnded: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        let bridgeJs = """
        window.SnowboardMapBridge = {
          onMapReady: function() {
            window.webkit.messageHandlers.snowboardMapBridge.postMessage({ type: "onMapReady" });
          },
          onRouteUpdated: function(jsonStr) {
            window.webkit.messageHandlers.snowboardMapBridge.postMessage({ type: "onRouteUpdated", payload: jsonStr });
          },
          onMeetingPointPicked: function(lat, lon) {
            window.webkit.messageHandlers.snowboardMapBridge.postMessage({ type: "onMeetingPointPicked", lat: lat, lon: lon });
          },
          onReplayTick: function(index) {
            window.webkit.messageHandlers.snowboardMapBridge.postMessage({ type: "onReplayTick", index: index });
          },
          onReplayEnded: function() {
            window.webkit.messageHandlers.snowboardMapBridge.postMessage({ type: "onReplayEnded" });
          }
        };
        """
        let userScript = WKUserScript(source: bridgeJs, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        contentController.addUserScript(userScript)
        contentController.add(context.coordinator, name: "snowboardMapBridge")
        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 9/255, green: 14/255, blue: 26/255, alpha: 1)
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        context.coordinator.webView = webView

        let url = LocalAssetServer.shared.indexURL
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.syncState()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: Gudauri3DMapView
        weak var webView: WKWebView?
        private var isMapReady = false

        private var lastTerrainMode: TerrainLayerMode?
        private var lastSunHour: Float?
        private var lastSunMonth: Int?
        private var lastLightTheme: Bool?
        private var lastOnlineSat: Bool?
        private var lastHeatmapPayload: String?
        private var lastTrackPayload: String?
        private var lastLiveCoord: String?
        private var lastRecenterTrigger = 0
        private var lastIs3D: Bool?
        private var lastSectorTrigger = 0
        private var lastLiftOverlayKey: String?
        private var lastSavedPlacesKey: String?
        private var lastSquadMembersKey: String?
        private var lastMeetingSpotKey: String?
        private var lastSkiNavKey: String?
        private var lastMeetingPicker: Bool?
        private var lastHighlightTrigger = 0
        private var lastFlyToTrigger = 0
        private var lastSavedRouteTrigger = 0
        private var lastResetNorthTrigger = 0
        private var lastRoutePlannerEnabled: Bool?
        private var lastClearRouteTrigger = 0
        private var lastReplayJson: String?
        private var lastReplay3D: Bool?
        private var lastReplaySeekTrigger = 0
        private var lastReplayPlayKey: String?

        init(parent: Gudauri3DMapView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            switch type {
            case "onMapReady":
                isMapReady = true
                syncState()
            case "onRouteUpdated":
                if let payload = body["payload"] as? String {
                    parent.onRouteUpdated?(payload)
                }
            case "onMeetingPointPicked":
                if let lat = (body["lat"] as? NSNumber)?.doubleValue,
                   let lon = (body["lon"] as? NSNumber)?.doubleValue {
                    parent.onMeetingPointPicked?(lat, lon)
                }
            case "onReplayTick":
                if let idx = (body["index"] as? NSNumber)?.intValue {
                    parent.onReplayTick?(idx)
                }
            case "onReplayEnded":
                parent.onReplayEnded?()
            default:
                break
            }
        }

        private func exec(_ js: String) {
            guard isMapReady, let webView else { return }
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func syncState() {
            guard isMapReady else { return }

            if lastTerrainMode != parent.terrainMode {
                lastTerrainMode = parent.terrainMode
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setTerrainMode(\(GeoJsonBridgeFormatter.jsStringLiteral(parent.terrainMode.rawValue)));")
            }

            if lastSunHour != parent.sunHour || lastSunMonth != parent.sunMonth {
                lastSunHour = parent.sunHour
                lastSunMonth = parent.sunMonth
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setSunTime(\(parent.sunHour), \(parent.sunMonth));")
            }

            if lastLightTheme != parent.lightTheme {
                lastLightTheme = parent.lightTheme
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setLightTheme(\(parent.lightTheme));")
            }

            if lastOnlineSat != parent.onlineSatelliteEnabled {
                lastOnlineSat = parent.onlineSatelliteEnabled
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setSatelliteEnabled(\(parent.onlineSatelliteEnabled));")
            }

            let heatmapPayload = (parent.showPersonalHeatmap && parent.personalHeatmapGeoJson != nil)
                ? parent.personalHeatmapGeoJson!
                : GeoJsonBridgeFormatter.emptyFeatureCollection
            if lastHeatmapPayload != heatmapPayload {
                lastHeatmapPayload = heatmapPayload
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setPersonalHeatmap(\(GeoJsonBridgeFormatter.jsStringLiteral(heatmapPayload)));")
            }

            if let track = parent.sessionTrackGeoJson {
                let jumps = parent.sessionJumpsGeoJson ?? GeoJsonBridgeFormatter.emptyFeatureCollection
                let key = "\(track.hashValue)_\(jumps.hashValue)_\(parent.fitTrackBounds)"
                if lastTrackPayload != key {
                    lastTrackPayload = key
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.setSessionTrack(\(GeoJsonBridgeFormatter.jsStringLiteral(track)), \(GeoJsonBridgeFormatter.jsStringLiteral(jumps)), \(parent.fitTrackBounds));")
                }
            }

            let liveKey = (parent.liveLat != nil && parent.liveLon != nil) ? "\(parent.liveLat!)_\(parent.liveLon!)" : "nil"
            if lastLiveCoord != liveKey {
                lastLiveCoord = liveKey
                if let lat = parent.liveLat, let lon = parent.liveLon {
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.setLiveLocation(\(lat), \(lon), false);")
                } else {
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.clearLiveLocation();")
                }
            }

            if lastRecenterTrigger != parent.recenterTrigger && parent.recenterTrigger > 0 {
                lastRecenterTrigger = parent.recenterTrigger
                if let lat = parent.liveLat, let lon = parent.liveLon {
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.setLiveLocation(\(lat), \(lon), true);")
                }
            }

            if lastIs3D != parent.is3D {
                lastIs3D = parent.is3D
                exec("window.SnowboardMapApi && window.SnowboardMapApi.set3D(\(parent.is3D));")
            }

            if lastSectorTrigger != parent.sectorJumpTrigger && parent.sectorJumpTrigger > 0, let sec = parent.sectorCenter {
                lastSectorTrigger = parent.sectorJumpTrigger
                exec("window.SnowboardMapApi && window.SnowboardMapApi.flyToSector(\(sec.lat), \(sec.lon), \(sec.zoom), \(sec.pitch), \(sec.bearing));")
            }

            let liftPayload = parent.liftStatusGeoJson ?? GeoJsonBridgeFormatter.emptyFeatureCollection
            let liftKey = "\(parent.showLiftStatusOverlay)_\(liftPayload.hashValue)"
            if lastLiftOverlayKey != liftKey {
                lastLiftOverlayKey = liftKey
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setLiftStatusOverlay(\(GeoJsonBridgeFormatter.jsStringLiteral(liftPayload)), \(parent.showLiftStatusOverlay));")
            }

            let placesPayload = parent.savedPlacesGeoJson ?? GeoJsonBridgeFormatter.emptyFeatureCollection
            let placesKey = "\(parent.showSavedPlaces)_\(placesPayload.hashValue)"
            if lastSavedPlacesKey != placesKey {
                lastSavedPlacesKey = placesKey
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setSavedPlaces(\(GeoJsonBridgeFormatter.jsStringLiteral(placesPayload)), \(parent.showSavedPlaces));")
            }

            let squadPayload = parent.squadMembersGeoJson ?? GeoJsonBridgeFormatter.emptyFeatureCollection
            let squadKey = "\(parent.showSquadMembers)_\(squadPayload.hashValue)"
            if lastSquadMembersKey != squadKey {
                lastSquadMembersKey = squadKey
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setSquadMembers(\(GeoJsonBridgeFormatter.jsStringLiteral(squadPayload)), \(parent.showSquadMembers));")
            }

            let meetPayload = parent.meetingSpotGeoJson ?? GeoJsonBridgeFormatter.emptyFeatureCollection
            let meetKey = "\(parent.showMeetingSpot)_\(meetPayload.hashValue)"
            if lastMeetingSpotKey != meetKey {
                lastMeetingSpotKey = meetKey
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setMeetingSpot(\(GeoJsonBridgeFormatter.jsStringLiteral(meetPayload)), \(parent.showMeetingSpot));")
            }

            let navPayload = parent.skiNavRouteGeoJson ?? GeoJsonBridgeFormatter.emptyFeatureCollection
            let navKey = "\(parent.fitSkiNavTrigger)_\(navPayload.hashValue)"
            if lastSkiNavKey != navKey {
                lastSkiNavKey = navKey
                let shouldFit = parent.fitSkiNavTrigger > 0 && parent.skiNavRouteGeoJson != nil
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setSkiNavRoute(\(GeoJsonBridgeFormatter.jsStringLiteral(navPayload)), \(shouldFit));")
            }

            if lastMeetingPicker != parent.meetingPickerEnabled {
                lastMeetingPicker = parent.meetingPickerEnabled
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setMeetingPickerEnabled(\(parent.meetingPickerEnabled));")
            }

            if lastHighlightTrigger != parent.highlightedFeatureTrigger && parent.highlightedFeatureTrigger > 0 {
                lastHighlightTrigger = parent.highlightedFeatureTrigger
                if let geo = parent.highlightedFeatureGeoJson {
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.highlightFeature(\(GeoJsonBridgeFormatter.jsStringLiteral(geo)), \(parent.highlightedFeatureLat), \(parent.highlightedFeatureLon), 14.5);")
                } else {
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.highlightFeature(null, 0, 0, 14.5);")
                }
            }

            if lastFlyToTrigger != parent.flyToTrigger && parent.flyToTrigger > 0 {
                lastFlyToTrigger = parent.flyToTrigger
                exec("window.SnowboardMapApi && window.SnowboardMapApi.flyToPoint(\(parent.flyToLat), \(parent.flyToLon), 15.0);")
            }

            if lastSavedRouteTrigger != parent.savedRouteLoadTrigger && parent.savedRouteLoadTrigger > 0,
               let routeJson = parent.savedRouteJsonToLoad {
                lastSavedRouteTrigger = parent.savedRouteLoadTrigger
                exec("window.SnowboardMapApi && window.SnowboardMapApi.loadSavedRoute(\(GeoJsonBridgeFormatter.jsStringLiteral(routeJson)));")
            }

            if lastResetNorthTrigger != parent.resetNorthTrigger && parent.resetNorthTrigger > 0 {
                lastResetNorthTrigger = parent.resetNorthTrigger
                exec("window.SnowboardMapApi && window.SnowboardMapApi.resetNorth();")
            }

            if lastRoutePlannerEnabled != parent.routePlannerEnabled {
                lastRoutePlannerEnabled = parent.routePlannerEnabled
                exec("window.SnowboardMapApi && window.SnowboardMapApi.setRoutePlannerEnabled(\(parent.routePlannerEnabled));")
            }

            if lastClearRouteTrigger != parent.clearRouteTrigger && parent.clearRouteTrigger > 0 {
                lastClearRouteTrigger = parent.clearRouteTrigger
                exec("window.SnowboardMapApi && window.SnowboardMapApi.clearPlannedRoute();")
            }

            if let replayJson = parent.replayPointsJson {
                if lastReplayJson != replayJson {
                    lastReplayJson = replayJson
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.loadReplay(\(GeoJsonBridgeFormatter.jsStringLiteral(replayJson)));")
                }
                if lastReplay3D != parent.replay3DMode {
                    lastReplay3D = parent.replay3DMode
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.setReplay3D(\(parent.replay3DMode));")
                }
                if lastReplaySeekTrigger != parent.replaySeekTrigger && parent.replaySeekTrigger > 0 {
                    lastReplaySeekTrigger = parent.replaySeekTrigger
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.seekReplay(\(parent.replaySeekIndex));")
                }
                let playKey = "\(parent.replayPlaying)_\(parent.replaySpeed)"
                if lastReplayPlayKey != playKey {
                    lastReplayPlayKey = playKey
                    exec("window.SnowboardMapApi && window.SnowboardMapApi.setReplayPlaying(\(parent.replayPlaying), \(parent.replaySpeed));")
                }
            }
        }
    }
}

// MARK: - Zoomable Offline Official Resort Piste Map (2026 Gudauri & Kobi JPGs)

struct OfficialResortMapView: View {
    let assetSubpath: String
    let title: String
    let palette: AlpinePalette

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private var loadedImage: UIImage? {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("WebAssets/assets")
            .appendingPathComponent(assetSubpath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            palette.background.ignoresSafeArea()

            if let uiImage = loadedImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(
                        SimultaneousGesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    scale = min(5.0, max(1.0, lastScale * val))
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                    if scale <= 1.02 {
                                        offset = .zero
                                        lastOffset = .zero
                                    }
                                },
                            DragGesture()
                                .onChanged { val in
                                    guard scale > 1.02 else { return }
                                    offset = CGSize(
                                        width: lastOffset.width + val.translation.width,
                                        height: lastOffset.height + val.translation.height
                                    )
                                }
                                .onEnded { _ in
                                    lastOffset = offset
                                }
                        )
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if scale > 1.2 {
                                scale = 1.0
                                lastScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            } else {
                                scale = 2.5
                                lastScale = 2.5
                            }
                        }
                    }
            } else {
                Text("Map image not found")
                    .foregroundColor(palette.textMuted)
            }

            HStack(spacing: 10) {
                Text("\(title) · Pinch or double-tap to zoom (Offline)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(palette.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(palette.surface.opacity(0.92))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
                    .cornerRadius(12)

                if scale > 1.05 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = 1.0
                            lastScale = 1.0
                            offset = .zero
                            lastOffset = .zero
                        }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(palette.onPrimary)
                            .frame(width: 44, height: 44)
                            .background(palette.primary)
                            .cornerRadius(12)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }
}
