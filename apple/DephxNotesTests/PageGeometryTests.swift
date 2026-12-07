import XCTest
@testable import DephxNotes

final class PageGeometryTests: XCTestCase {
    func testFitScaleFillsTheViewWidth() {
        XCTAssertEqual(PageGeometry.fitScale(viewWidth: 834, pageWidth: 820), 834.0 / 820.0, accuracy: 1e-9)
        XCTAssertEqual(PageGeometry.fitScale(viewWidth: 0, pageWidth: 820), 1)
    }

    func testEmptyPageIsTwoScreensTall() {
        XCTAssertEqual(PageGeometry.grownPageHeight(current: 0, inkMaxY: nil, viewportHeight: 1000), 2000)
    }

    func testPageKeepsOneScreenBelowTheLowestInk() {
        XCTAssertEqual(PageGeometry.grownPageHeight(current: 2000, inkMaxY: 1800, viewportHeight: 1000), 2800)
    }

    func testPageNeverShrinksWhileOpen() {
        XCTAssertEqual(PageGeometry.grownPageHeight(current: 5000, inkMaxY: 100, viewportHeight: 1000), 5000)
    }

    func testRotationAtFitStaysAtFitAndKeepsTheSamePagePoint() {
        let portraitFit: CGFloat = 834.0 / 820.0
        let landscapeFit: CGFloat = 1194.0 / 820.0
        let offsetAtPagePoint300 = CGPoint(x: 0, y: 300 * portraitFit)
        let result = PageGeometry.refit(zoomScale: portraitFit, contentOffset: offsetAtPagePoint300,
                                        oldFit: portraitFit, newFit: landscapeFit)
        XCTAssertEqual(result.zoomScale, landscapeFit, accuracy: 1e-9)
        XCTAssertEqual(result.contentOffset.y / result.zoomScale, 300, accuracy: 1e-9)
        XCTAssertEqual(result.contentOffset.x, 0, accuracy: 1e-9)
    }

    func testRotationKeepsTheRelativeZoom() {
        let result = PageGeometry.refit(zoomScale: 2, contentOffset: CGPoint(x: 100, y: 400),
                                        oldFit: 1, newFit: 1.5)
        XCTAssertEqual(result.zoomScale, 3, accuracy: 1e-9)
        XCTAssertEqual(result.contentOffset.x / result.zoomScale, 50, accuracy: 1e-9)
        XCTAssertEqual(result.contentOffset.y / result.zoomScale, 200, accuracy: 1e-9)
    }

    func testRefitClampsTheRelativeZoomToTheAllowedRange() {
        let tooFar = PageGeometry.refit(zoomScale: 10, contentOffset: .zero, oldFit: 1, newFit: 1)
        XCTAssertEqual(tooFar.zoomScale, PageGeometry.maxZoomFactor, accuracy: 1e-9)
        let tooClose = PageGeometry.refit(zoomScale: 0.5, contentOffset: .zero, oldFit: 1, newFit: 1)
        XCTAssertEqual(tooClose.zoomScale, 1, accuracy: 1e-9)
    }

    func testClampedOffsetStaysInsideTheContent() {
        let size = CGSize(width: 1000, height: 3000)
        let view = CGSize(width: 800, height: 1000)
        XCTAssertEqual(PageGeometry.clampedOffset(CGPoint(x: 500, y: 2500), contentSize: size, viewSize: view),
                       CGPoint(x: 200, y: 2000))
        XCTAssertEqual(PageGeometry.clampedOffset(CGPoint(x: -5, y: -5), contentSize: size, viewSize: view), .zero)
        XCTAssertEqual(PageGeometry.clampedOffset(CGPoint(x: 10, y: 10), contentSize: CGSize(width: 500, height: 500),
                                                  viewSize: view), .zero)
    }

    func testPaperBandCoversTheVisibleRectAndStartsOnThePattern() {
        let period: CGFloat = 32.5
        for y in stride(from: CGFloat(-40), through: 4000, by: 7.3) {
            let visible = CGRect(x: 13, y: y, width: 834, height: 1100)
            let band = PageGeometry.paperBand(covering: visible, period: period)
            XCTAssertTrue(band.contains(visible), "band \(band) misses \(visible)")
            let rows = band.minY / period
            XCTAssertEqual(rows, rows.rounded(), accuracy: 1e-6)
            let columns = band.minX / period
            XCTAssertEqual(columns, columns.rounded(), accuracy: 1e-6)
        }
    }

    func testPaperBandSizeDoesNotChangeWhileScrolling() {
        let period: CGFloat = 28
        let sizes = Set(stride(from: CGFloat(0), through: 3000, by: 11).map { y in
            PageGeometry.paperBand(covering: CGRect(x: 0, y: y, width: 834, height: 1100), period: period).size
        }.map { "\($0.width)x\($0.height)" })
        XCTAssertEqual(sizes.count, 1)
    }

    func testBlankPaperBandIsTheVisibleRect() {
        let visible = CGRect(x: 0, y: 77, width: 834, height: 1100)
        XCTAssertEqual(PageGeometry.paperBand(covering: visible, period: 0), visible)
    }
}
