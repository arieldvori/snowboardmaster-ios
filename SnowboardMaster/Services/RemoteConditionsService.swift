import Foundation

final class OpenMeteoClient {
    private struct BandQuery {
        let name: String
        let lat: Double
        let lon: Double
        let elevationM: Int
    }

    private let bands: [BandQuery] = [
        BandQuery(name: "Base · New Gudauri", lat: 42.478, lon: 44.496, elevationM: 2000),
        BandQuery(name: "Mid · Gudaura", lat: 42.487, lon: 44.495, elevationM: 2700),
        BandQuery(name: "Summit · Sadzele", lat: 42.503, lon: 44.492, elevationM: 3270)
    ]

    func fetchGudauriWeather() async throws -> GudauriWeatherReport {
        var results: [AltitudeWeather] = []
        for band in bands {
            let item = try await fetchBand(band)
            results.append(item)
        }
        let summitGust = results.last?.windGustKmh ?? 0
        let risk: WindHoldRisk
        if summitGust >= 55.0 {
            risk = .HIGH
        } else if summitGust >= 35.0 {
            risk = .MODERATE
        } else {
            risk = .LOW
        }
        return GudauriWeatherReport(
            fetchedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            bands: results,
            windHoldRisk: risk,
            isFromCache: false
        )
    }

    private func fetchBand(_ band: BandQuery) async throws -> AltitudeWeather {
        let urlStr = "https://api.open-meteo.com/v1/forecast" +
            "?latitude=\(band.lat)&longitude=\(band.lon)&elevation=\(band.elevationM)" +
            "&current=temperature_2m,apparent_temperature,wind_speed_10m,wind_gusts_10m,wind_direction_10m,snow_depth,weather_code" +
            "&hourly=freezing_level_height,snowfall" +
            "&daily=temperature_2m_max,temperature_2m_min,snowfall_sum,wind_gusts_10m_max,weather_code" +
            "&past_days=3&forecast_days=7&timezone=Asia%2FTbilisi"

        guard let url = URL(string: urlStr) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("SnowboardMasterGudauri-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }

        guard let root = (try JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let current = root["current"] as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        let hourly = root["hourly"] as? [String: Any]
        let daily = root["daily"] as? [String: Any]

        let tempC = (current["temperature_2m"] as? NSNumber)?.doubleValue ?? -4.0
        let apparentC = (current["apparent_temperature"] as? NSNumber)?.doubleValue ?? tempC
        let windSpeed = (current["wind_speed_10m"] as? NSNumber)?.doubleValue ?? 0.0
        let windGust = (current["wind_gusts_10m"] as? NSNumber)?.doubleValue ?? windSpeed
        let windDir = (current["wind_direction_10m"] as? NSNumber)?.intValue ?? 0
        let snowDepthM = (current["snow_depth"] as? NSNumber)?.doubleValue ?? 0.0
        let weatherCode = (current["weather_code"] as? NSNumber)?.intValue ?? 0

        let tbilisiFmt = DateFormatter()
        tbilisiFmt.locale = Locale(identifier: "en_US_POSIX")
        tbilisiFmt.timeZone = TimeZone(identifier: "Asia/Tbilisi")
        tbilisiFmt.dateFormat = "yyyy-MM-dd'T'HH"
        let currentHourPrefix = tbilisiFmt.string(from: Date())

        let hourlyTimes = hourly?["time"] as? [String] ?? []
        let matchedIdx = hourlyTimes.firstIndex { $0.hasPrefix(currentHourPrefix) }

        let freezingArr = hourly?["freezing_level_height"] as? [Any] ?? []
        let hourlySnow = hourly?["snowfall"] as? [Any] ?? []
        let maxIdx = max(0, max(freezingArr.count, hourlySnow.count) - 1)
        let curIdx = min(maxIdx, max(0, matchedIdx ?? 72))

        let freezingLevelM = numberAt(freezingArr, curIdx)?.intValue
            ?? numberAt(freezingArr, 0)?.intValue
            ?? 1800

        var snow24h = 0.0
        var snow72h = 0.0
        if !hourlySnow.isEmpty {
            let endIdx = min(curIdx, hourlySnow.count - 1)
            let start72 = max(0, endIdx - 71)
            let start24 = max(0, endIdx - 23)
            for idx in start72...endIdx {
                let cm = numberAt(hourlySnow, idx)?.doubleValue ?? 0.0
                snow72h += cm
                if idx >= start24 { snow24h += cm }
            }
        }

        var dailyDays: [DailySnowDay] = []
        if let times = daily?["time"] as? [String], times.count > 3 {
            let tMaxArr = daily?["temperature_2m_max"] as? [Any] ?? []
            let tMinArr = daily?["temperature_2m_min"] as? [Any] ?? []
            let snowArr = daily?["snowfall_sum"] as? [Any] ?? []
            let gustArr = daily?["wind_gusts_10m_max"] as? [Any] ?? []
            let codeArr = daily?["weather_code"] as? [Any] ?? []
            for i in 3..<times.count {
                dailyDays.append(
                    DailySnowDay(
                        dateIso: times[i],
                        tempMinC: numberAt(tMinArr, i)?.doubleValue ?? -6.0,
                        tempMaxC: numberAt(tMaxArr, i)?.doubleValue ?? 0.0,
                        snowfallCm: numberAt(snowArr, i)?.doubleValue ?? 0.0,
                        maxWindGustKmh: numberAt(gustArr, i)?.doubleValue ?? 20.0,
                        weatherCode: numberAt(codeArr, i)?.intValue ?? 0
                    )
                )
            }
        }

        return AltitudeWeather(
            bandName: band.name,
            elevationM: band.elevationM,
            tempC: tempC,
            apparentTempC: apparentC,
            windSpeedKmh: windSpeed,
            windGustKmh: windGust,
            windDirDeg: windDir,
            snowDepthCm: snowDepthM * 100.0,
            freshSnow24hCm: snow24h,
            freshSnow72hCm: snow72h,
            freezingLevelM: freezingLevelM,
            weatherCode: weatherCode,
            conditionLabel: Self.wmoCodeLabel(weatherCode),
            dailyForecast: dailyDays
        )
    }

    private func numberAt(_ arr: [Any], _ idx: Int) -> NSNumber? {
        guard idx >= 0, idx < arr.count else { return nil }
        return arr[idx] as? NSNumber
    }

    static func wmoCodeLabel(_ code: Int) -> String {
        switch code {
        case 0: return "Clear Sky"
        case 1, 2: return "Partly Cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Alpine Fog"
        case 51, 53, 55, 61, 63: return "Rain / Wet Snow"
        case 56, 57, 66, 67: return "Freezing Rain"
        case 65, 80, 81, 82: return "Heavy Rain / Showers"
        case 71, 73: return "Snowfall"
        case 75, 77: return "Heavy Snow"
        case 85, 86: return "Snow Showers"
        case 95, 96, 99: return "Storm / Thunder"
        default: return "Mountain Clouds"
        }
    }
}

final class GudauriConditionsScraper {
    private let knownLifts: [LiftStatusItem] = [
        LiftStatusItem(name: "Pirveli", sector: "Pirveli", elevationRange: "1,990–2,150 m", status: .UNKNOWN),
        LiftStatusItem(name: "Soliko", sector: "Soliko", elevationRange: "2,150–2,700 m", status: .UNKNOWN),
        LiftStatusItem(name: "Shino", sector: "New Gudauri", elevationRange: "2,150–2,640 m", status: .UNKNOWN),
        LiftStatusItem(name: "Gudaura Gondola (Night Skiing)", sector: "Gudaura", elevationRange: "2,180–2,760 m", status: .UNKNOWN),
        LiftStatusItem(name: "New Goodaura", sector: "New Gudauri", elevationRange: "2,160–2,390 m", status: .UNKNOWN),
        LiftStatusItem(name: "Kikilo", sector: "Kudebi", elevationRange: "2,350–2,766 m", status: .UNKNOWN),
        LiftStatusItem(name: "Kudebi", sector: "Kudebi", elevationRange: "2,700–3,006 m", status: .UNKNOWN),
        LiftStatusItem(name: "Sadzele", sector: "Sadzele", elevationRange: "2,700–3,279 m", status: .UNKNOWN),
        LiftStatusItem(name: "2026 New T-Bars & Covered Carpet", sector: "Gudaura", elevationRange: "2,640–2,840 m", status: .UNKNOWN),
        LiftStatusItem(name: "Firni / Kobi 1 & 2 Gondolas", sector: "Kobi", elevationRange: "2,010–2,963 m", status: .UNKNOWN)
    ]

    func fetchLiveStatus(windHoldRisk: WindHoldRisk?) async -> GudauriLiveStatus {
        if let scraped = try? await scrapeGudauriCom(),
           scraped.lifts.contains(where: { $0.status != .UNKNOWN }) {
            return scraped
        }

        let fallbackLifts = knownLifts.map { item -> LiftStatusItem in
            var copy = item
            if (item.name.contains("Sadzele") || item.name.contains("Kudebi") || item.name.contains("Kobi")) && windHoldRisk == .HIGH {
                copy.note = "High summit wind risk — verify before heading up"
            } else if (item.name.contains("Sadzele") || item.name.contains("Kudebi")) && windHoldRisk == .MODERATE {
                copy.note = "Watch summit gusts"
            } else {
                copy.note = "Tap 'Open Live Page' for live MTA operator feed"
            }
            return copy
        }
        return GudauriLiveStatus(
            fetchedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            sourceLabel: "Wind-Aware Baseline (tap Open Live Page for MTA feed)",
            lifts: fallbackLifts,
            liveUrl: "https://gudauri.com/winter/lifts-today.html",
            isFallback: true
        )
    }

    private func aliases(for name: String) -> [String] {
        if name.contains("Pirveli") { return ["pirveli"] }
        if name.contains("Soliko") { return ["soliko"] }
        if name.contains("Shino") { return ["shino"] }
        if name.contains("New Goodaura") { return ["new goodaura", "goodaura 2"] }
        if name.contains("Gudaura") { return ["gudaura", "goodaura gondola"] }
        if name.contains("Kikilo") { return ["kikilo"] }
        if name.contains("Kudebi") { return ["kudebi"] }
        if name.contains("Sadzele") { return ["sadzele"] }
        if name.contains("T-Bars") { return ["t-bar", "covered carpet", "magic carpet"] }
        if name.contains("Kobi") { return ["kobi", "firni"] }
        return [name.lowercased()]
    }

    private func scrapeGudauriCom() async throws -> GudauriLiveStatus {
        guard let url = URL(string: "https://gudauri.com/winter/lifts-today.html") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) SnowboardMasterGudauri/1.0", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let html = String(data: data, encoding: .utf8) ?? ""
        let plain = html
            .replacingOccurrences(of: "(?is)<script.*?>.*?</script>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style.*?>.*?</style>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()

        let parsed: [LiftStatusItem] = knownLifts.map { base in
            var copy = base
            var foundState: LiftOperationalState = .UNKNOWN
            for alias in aliases(for: base.name) {
                if let range = plain.range(of: "\\b\(NSRegularExpression.escapedPattern(for: alias))\\b", options: .regularExpression) {
                    let tailStart = range.upperBound
                    let maxEnd = plain.index(range.lowerBound, offsetBy: 120, limitedBy: plain.endIndex) ?? plain.endIndex
                    let window = String(plain[tailStart..<maxEnd])
                    if window.range(of: "\\b(wind hold|wind|high wind)\\b", options: .regularExpression) != nil {
                        foundState = .WIND_HOLD
                    } else if window.range(of: "\\b(closed|stopped|shut|out of service)\\b", options: .regularExpression) != nil {
                        foundState = .CLOSED
                    } else if window.range(of: "\\b(open|working|operating)\\b", options: .regularExpression) != nil {
                        foundState = .OPEN
                    }
                    break
                }
            }
            copy.status = foundState
            copy.note = foundState == .UNKNOWN ? "Check live resort page" : "Parsed from gudauri.com"
            return copy
        }

        return GudauriLiveStatus(
            fetchedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            sourceLabel: "gudauri.com/winter/lifts-today.html",
            lifts: parsed,
            liveUrl: "https://gudauri.com/winter/lifts-today.html",
            isFallback: parsed.allSatisfy { $0.status == .UNKNOWN }
        )
    }
}
