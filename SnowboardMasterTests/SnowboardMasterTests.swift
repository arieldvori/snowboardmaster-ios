import XCTest
@testable import SnowboardMasterGudauri

final class SnowboardMasterTests: XCTestCase {
    func testSimulatorAndGpxAndHighlightsPdfExport() throws {
        let repo = GudauriResortRepository.loadFromBundle()
        XCTAssertFalse(repo.pistes.isEmpty, "Bundled resort.geojson pistes should load")
        XCTAssertFalse(repo.lifts.isEmpty, "Bundled resort.geojson lifts should load")

        let analytics = SessionAnalyticsEngine(resortRepository: repo)
        let simulator = GudauriSimulator(resortRepository: repo, analyticsEngine: analytics)

        var details = simulator.buildInstantFullDaySession(
            sessionId: 1,
            discipline: .SNOWBOARD,
            gearId: 10,
            gearName: "Custom 158"
        )
        details.session.title = "יום פאודר גודאורי"
        details.session.notes = "שלג עמוק בסדזלה!"

        let runs = details.segments.filter { $0.type == .RUN }
        let lifts = details.segments.filter { $0.type == .LIFT }
        XCTAssertGreaterThanOrEqual(runs.count, 2)
        XCTAssertGreaterThanOrEqual(lifts.count, 2)
        XCTAssertGreaterThan(details.session.verticalDropM, 900.0)

        let gpx = GpxExporter.exportSession(details: details)
        XCTAssertTrue(gpx.contains("<gpx version=\"1.1\""))
        XCTAssertTrue(gpx.contains("<trkpt "))

        let records = analytics.computePersonalRecords(sessions: [details.session], runSegments: runs, jumps: details.jumps)
        let sessionReport = HighlightsReportBuilder.build(
            details: details,
            unitSystem: .METRIC,
            personalRecords: records,
            includeNotes: true
        )
        XCTAssertEqual(sessionReport.heroMetrics.count, 6)
        XCTAssertEqual(sessionReport.highlights.count, 4)
        XCTAssertEqual(sessionReport.notesText, "שלג עמוק בסדזלה!")
        XCTAssertEqual(sessionReport.heroMetrics.first(where: { $0.label == "TOP SPEED" })?.badgeText, "PR")

        let pdfData = HighlightsPdfExporter.renderPdfData(report: sessionReport, resortRepository: repo)
        XCTAssertGreaterThan(pdfData.count, 1000, "Generated PDF poster should be non-empty")
        let pdfHeader = String(data: pdfData.prefix(5), encoding: .ascii)
        XCTAssertEqual(pdfHeader, "%PDF-")

        // Single-run report without notes
        let singleRunReport = HighlightsReportBuilder.build(
            details: details,
            unitSystem: .IMPERIAL,
            personalRecords: PersonalRecords(),
            segmentFilter: runs[0],
            runNumber: 1,
            includeNotes: false
        )
        XCTAssertTrue(singleRunReport.isSingleRun)
        XCTAssertNil(singleRunReport.notesText)
    }

    func testElevationFusionAndImuJumpDetection() {
        let fusion = ElevationFusionEngine()
        let anchored = fusion.onGpsAltitude(2700.0, accuracyM: 6.0)
        XCTAssertEqual(anchored, 2700.0, accuracy: 0.1)
        _ = fusion.onPressureSample(730.0)
        let dropped = fusion.onPressureSample(731.5)
        XCTAssertNotNil(dropped)
        XCTAssertLessThan(dropped!, 2700.0)

        let imu = ImuTelemetryDetector()
        _ = imu.onAccelerometerSampleG(gx: 0.05, gy: 0.05, gz: 0.05, timestampMs: 1000, activeSegment: .RUN, lat: 42.49, lon: 44.49, speedMps: 12.0)
        let landing = imu.onAccelerometerSampleG(gx: 0.2, gy: 0.2, gz: 2.6, timestampMs: 1650, activeSegment: .RUN, lat: 42.49, lon: 44.49, speedMps: 12.0)
        XCTAssertNotNil(landing.jump)
        XCTAssertEqual(landing.jump!.airtimeSec, 0.65, accuracy: 0.02)
    }

    func testGudauriSkiRouter() {
        let repo = GudauriResortRepository.loadFromBundle()
        let router = GudauriSkiRouter(resortRepository: repo)

        let upRoute = router.findRoute(
            startLat: 42.4782, startLon: 44.4961,
            destLat: 42.4938, destLon: 44.5024,
            destinationName: "Kudebi Peak",
            maxDifficulty: .ALL
        )
        XCTAssertNotNil(upRoute)
        XCTAssertTrue(upRoute!.steps.contains { $0.kind == .LIFT })

        let downEasy = router.findRoute(
            startLat: 42.4938, startLon: 44.5024,
            destLat: 42.4782, destLon: 44.4961,
            destinationName: "New Gudauri Base",
            maxDifficulty: .EASY
        )
        XCTAssertNotNil(downEasy)
        XCTAssertFalse(downEasy!.steps.isEmpty)
    }
}
