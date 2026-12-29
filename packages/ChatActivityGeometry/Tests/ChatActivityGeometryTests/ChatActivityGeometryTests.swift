import Foundation
import XCTest
import ChatActivityGeometry

final class ChatActivityGeometryTests: XCTestCase {
    private func assertRect(_ actual: CGRect, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.origin.x, expected.origin.x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.origin.y, expected.origin.y, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.size.width, expected.size.width, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.size.height, expected.size.height, accuracy: 1e-9, file: file, line: line)
    }

    func testRadiusKeyframesAndPhaseWrapping() {
        let keyframes: [(CGFloat, CGFloat)] = [(0, 3.5), (0.2, 5.75), (0.4, 8), (0.6, 5.75), (0.8, 3.5), (1, 3.5)]
        for (phase, radius) in keyframes {
            XCTAssertEqual(radiusFunction(phase, timeOffset: 0), radius, accuracy: 1e-9)
        }
        XCTAssertEqual(radiusFunction(0.8, timeOffset: 0.4), 5.75, accuracy: 1e-9)
        XCTAssertEqual(interpolate(from: 4, to: 12, value: 0.25), 6)
    }

    func testTypingDotsKeepOriginalFramesAndOpacity() {
        let dots = typingDotsFrame(0)
        XCTAssertEqual(dots.count, 3)
        guard dots.count == 3 else { return }

        assertRect(dots[0].rect, CGRect(x: 2.5, y: 4.5, width: 5, height: 5))
        assertRect(dots[1].rect, CGRect(x: 8.875, y: 4.875, width: 4.25, height: 4.25))
        assertRect(dots[2].rect, CGRect(x: 15.25, y: 5.25, width: 3.5, height: 3.5))
        XCTAssertEqual(dots[0].alpha, 1.125, accuracy: 1e-9)
        XCTAssertEqual(dots[1].alpha, 0.9375, accuracy: 1e-9)
        XCTAssertEqual(dots[2].alpha, 0.75, accuracy: 1e-9)

        for (first, last) in zip(dots, typingDotsFrame(1)) {
            assertRect(first.rect, last.rect)
            XCTAssertEqual(first.alpha, last.alpha, accuracy: 1e-9)
        }
    }

    func testRecordingArcsKeepOriginalRadiiAndFade() {
        XCTAssertEqual(recordingActivityArcCenter, CGPoint(x: 4, y: 7))
        XCTAssertEqual(recordingActivityArcAngle, .pi / 10, accuracy: 1e-9)

        let first = recordingArcsFrame(0)
        let last = recordingArcsFrame(1)
        XCTAssertEqual(first.map(\.radius), [0, 5, 10])
        XCTAssertEqual(last.map(\.radius), [5, 10, 15])
        XCTAssertEqual(first.first?.alpha, 0)
        XCTAssertEqual(last.last?.alpha, 0)
        for step in 0...120 {
            for arc in recordingArcsFrame(CGFloat(step) / 120) {
                XCTAssertTrue(arc.alpha.isFinite)
                XCTAssertGreaterThanOrEqual(arc.alpha, 0)
                XCTAssertLessThanOrEqual(arc.alpha, 1)
            }
        }
    }

    func testChoosingStickerKeepsOriginalEyeAndPupilFrames() {
        XCTAssertEqual(choosingStickerActivitySize, CGSize(width: 24, height: 20))
        let first = choosingStickerFrame(0)
        assertRect(first.leftEye, CGRect(x: 1, y: 4.5, width: 6, height: 11))
        assertRect(first.rightEye, CGRect(x: 9, y: 4.5, width: 6, height: 11))
        assertRect(first.leftPupil, CGRect(x: 0.5, y: 8, width: 4, height: 4))
        assertRect(first.rightPupil, CGRect(x: 8.5, y: 8, width: 4, height: 4))

        let quarter = choosingStickerFrame(0.25)
        assertRect(quarter.leftEye, CGRect(x: 2, y: 5.5, width: 6, height: 9))
        assertRect(quarter.rightEye, CGRect(x: 10, y: 5.5, width: 6, height: 9))
        assertRect(quarter.leftPupil, CGRect(x: 4.5, y: 8, width: 4, height: 4))
        assertRect(quarter.rightPupil, CGRect(x: 12.5, y: 8, width: 4, height: 4))

        let last = choosingStickerFrame(1)
        assertRect(last.leftEye, first.leftEye)
        assertRect(last.rightEye, first.rightEye)
        assertRect(last.leftPupil, first.leftPupil)
        assertRect(last.rightPupil, first.rightPupil)
    }

    func testUploadingBarKeepsOriginalTrackAndMotion() {
        assertRect(uploadingActivityTrack, CGRect(x: 7, y: 4, width: 13, height: 5))
        assertRect(uploadingBarFrame(0), CGRect(x: -6, y: 4, width: 13, height: 5))
        assertRect(uploadingBarFrame(0.5), CGRect(x: 7, y: 4, width: 13, height: 5))
        assertRect(uploadingBarFrame(1), CGRect(x: 20, y: 4, width: 13, height: 5))
    }
}
