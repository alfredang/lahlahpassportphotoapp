import XCTest
@testable import PassportPhoto

@MainActor
final class PhotoLibraryTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func picture(_ color: UIColor, _ size: CGSize = CGSize(width: 413, height: 531)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image {
            color.setFill(); $0.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testPhotosSurviveARestartNewestFirst() throws {
        let library = PhotoLibrary(root: root)
        let first = try XCTUnwrap(library.add(source: picture(.red), result: picture(.red), spec: .singapore,
                                              replaceBackground: false, edits: PhotoEdits()))
        let second = try XCTUnwrap(library.add(source: picture(.blue), result: picture(.blue), spec: .india,
                                               replaceBackground: true, edits: PhotoEdits(zoom: 1.2, filter: .warm)))
        let reopened = PhotoLibrary(root: root)
        XCTAssertEqual(reopened.photos.map(\.id), [second, first])
        XCTAssertEqual(reopened.photos[0].spec, .india)
        XCTAssertEqual(reopened.photos[0].edits, PhotoEdits(zoom: 1.2, filter: .warm))
        XCTAssertTrue(reopened.photos[0].replaceBackground)
        XCTAssertNotNil(reopened.source(first))
        XCTAssertNotNil(reopened.image(reopened.photos[0]))
    }

    func testUpdateAndDelete() throws {
        let library = PhotoLibrary(root: root)
        let id = try XCTUnwrap(library.add(source: picture(.red), result: picture(.red), spec: .singapore,
                                           replaceBackground: false, edits: PhotoEdits()))
        XCTAssertTrue(library.update(id, result: picture(.green), spec: .japan, replaceBackground: true,
                                     edits: PhotoEdits(filter: .mono)))
        XCTAssertEqual(PhotoLibrary(root: root).photos.first?.spec, .japan)
        library.deleteAll()
        XCTAssertTrue(library.photos.isEmpty)
        XCTAssertTrue(PhotoLibrary(root: root).photos.isEmpty)
        XCTAssertFalse(library.update(id, result: picture(.red), spec: .japan, replaceBackground: false, edits: PhotoEdits()))
    }

    func testKeptPhotosStayOutOfBackups() throws {
        _ = PhotoLibrary(root: root)
        let fresh = URL(fileURLWithPath: root.path)
        XCTAssertEqual(try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testSessionKeepsEachNewPhotoOnceAndUpdatesIt() async throws {
        let library = PhotoLibrary(root: root)
        let session = PhotoSession(library: library)
        session.start(picture(.gray, CGSize(width: 900, height: 1200)))
        try await settle(session)
        XCTAssertEqual(library.photos.count, 1)
        XCTAssertEqual(session.result?.image.size, PhotoSpec.singapore.pixelSize)

        session.apply(PhotoEdits(zoom: 1.5, filter: .mono), replaceBackground: false)
        try await settle(session)
        session.choose(.unitedStates)
        try await settle(session)
        XCTAssertEqual(library.photos.count, 1)
        XCTAssertEqual(library.photos[0].spec, .unitedStates)
        XCTAssertEqual(library.photos[0].edits, PhotoEdits(filter: .mono), "a new country starts the crop again")
        XCTAssertEqual(session.result?.image.size, PhotoSpec.unitedStates.pixelSize)
    }

    private func settle(_ session: PhotoSession) async throws {
        for _ in 0..<300 where session.isProcessing { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(session.isProcessing)
        XCTAssertNil(session.errorMessage)
    }
}

final class PhotoEditsTests: XCTestCase {
    func testNoEditsKeepTheAutomaticCrop() {
        let base = CGRect(x: 10, y: 20, width: 350, height: 450)
        XCTAssertEqual(PhotoEdits().cropRect(from: base), base)
    }

    func testZoomAndMove() {
        let base = CGRect(x: 0, y: 0, width: 400, height: 500)
        let crop = PhotoEdits(zoom: 2, offsetX: 0.1, offsetY: -0.1).cropRect(from: base)
        XCTAssertEqual(crop.width, 200, accuracy: 0.001)
        // Moving the photo right shows more of its left side.
        XCTAssertEqual(crop.midX, 160, accuracy: 0.001)
        XCTAssertEqual(crop.midY, 300, accuracy: 0.001)
    }

    /// The crop used by the checks is the area that is really drawn.
    func testRenderMatchesCropRect() throws {
        let source = try XCTUnwrap(quarters().cgImage)
        let prepared = PreparedPhoto(source: source, image: source, face: FaceInfo(), replacedBackground: false)
        let edits = PhotoEdits(zoom: 2, offsetX: 0.25, offsetY: 0.25)
        let crop = edits.cropRect(from: PassportPhotoProcessor.automaticCrop(prepared, spec: .singapore).placed)
        XCTAssertLessThan(crop.maxX, 351)
        XCTAssertLessThan(crop.maxY, 451)
        let photo = try XCTUnwrap(PassportPhotoProcessor.render(prepared, spec: .singapore, edits: edits).cgImage)
        let middle = pixel(photo, x: photo.width / 2, y: photo.height / 2)
        XCTAssertGreaterThan(middle[0], 200, "only the red top left quarter is in view")
        XCTAssertLessThan(middle[2], 60)
    }

    /// With a face found, the eyes land on the country's eye line and the head fills its share of the photo.
    func testFaceIsPlacedByTheCountrysRules() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // A photo with one red dot where the eyes are.
        let source = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 4000), format: format).image {
            UIColor.white.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 3000, height: 4000))
            UIColor.red.setFill(); $0.fill(CGRect(x: 1580, y: 1780, width: 40, height: 40))
        }.cgImage)
        let face = FaceInfo(faceCount: 1, faceRect: CGRect(x: 1300, y: 1560, width: 600, height: 600))
        for spec in PhotoSpec.all {
            let prepared = PreparedPhoto(source: source, image: source, face: face, replacedBackground: false)
            let photo = try XCTUnwrap(PassportPhotoProcessor.render(prepared, spec: spec, edits: PhotoEdits()).cgImage)
            let eyes = pixel(photo, x: photo.width / 2, y: Int(Double(photo.height) * (1 - spec.eyeLineFromBottom)))
            XCTAssertLessThan(eyes[1], 80, "\(spec.country): eye line")
            let crop = PassportPhotoProcessor.automaticCrop(prepared, spec: spec)
            XCTAssertEqual(900 / crop.placed.height, spec.headHeightFraction, accuracy: 0.001)

            func frame(_ edits: PhotoEdits) -> String? {
                PhotoChecker.checks(face: face, source: source, output: photo, spec: spec, replacedBackground: false,
                                    edits: edits, cropRect: crop.ideal, placedRect: edits.cropRect(from: crop.placed))
                    .first { $0.id == "frame" }?.title
            }
            XCTAssertEqual(frame(PhotoEdits()), "Head size and position")
            XCTAssertEqual(frame(PhotoEdits(zoom: 1.05)), "Head size and position")
            XCTAssertEqual(frame(PhotoEdits(zoom: 1.5)), "Head size or position changed")
        }
    }

    func testFilterLeavesTheWhiteBackgroundWhite() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let cutOut = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 700, height: 900), format: format).image {
            UIColor(red: 0.6, green: 0.4, blue: 0.3, alpha: 1).setFill()
            $0.fill(CGRect(x: 250, y: 350, width: 200, height: 200))
        }.cgImage)
        let prepared = PreparedPhoto(source: cutOut, image: cutOut, face: FaceInfo(), replacedBackground: true)
        for filter in PhotoFilter.allCases {
            let photo = try XCTUnwrap(PassportPhotoProcessor.render(prepared, spec: .singapore,
                                                                   edits: PhotoEdits(filter: filter)).cgImage)
            XCTAssertEqual(pixel(photo, x: 5, y: 5), [255, 255, 255], "\(filter)")
            let person = pixel(photo, x: photo.width / 2, y: photo.height / 2)
            switch filter {
            case .original: XCTAssertEqual(Int(person[0]), 153, accuracy: 3)
            case .mono: XCTAssertEqual(Int(person[0]), Int(person[2]), accuracy: 3)
            default: XCTAssertNotEqual(person, [153, 102, 77], "\(filter)")
            }
        }
    }

    func testFilterIsFlaggedByTheCheck() throws {
        let image = try XCTUnwrap(quarters().cgImage)
        func status(_ spec: PhotoSpec) -> PhotoCheck.Status? {
            PhotoChecker.checks(face: FaceInfo(), source: image, output: image, spec: spec, replacedBackground: false,
                                edits: PhotoEdits(filter: .warm), cropRect: .zero, placedRect: .zero)
                .first { $0.id == "filter" }?.status
        }
        XCTAssertEqual(status(.singapore), .fail)
        XCTAssertEqual(status(.india), .warn)
    }

    private func quarters() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 700, height: 900), format: format).image { ctx in
            UIColor.blue.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 700, height: 900))
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 350, height: 450))
        }
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return Array(data[0..<3])
    }

    /// The live coach must see an upright face however the iPad is held; an upright iPhone is 90 degrees.
    func testCoachTurnsFramesWithTheScreen() {
        XCTAssertEqual(LiveFaceCoach.orientation(angle: 90, mirrored: true), .leftMirrored)
        XCTAssertEqual(LiveFaceCoach.orientation(angle: 90, mirrored: false), .right)
        XCTAssertEqual(LiveFaceCoach.orientation(angle: 0, mirrored: true), .upMirrored)
        XCTAssertEqual(LiveFaceCoach.orientation(angle: 180, mirrored: false), .down)
        XCTAssertEqual(LiveFaceCoach.orientation(angle: 270, mirrored: false), .left)
    }
}
