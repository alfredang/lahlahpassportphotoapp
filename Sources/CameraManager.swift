import AVFoundation
import UIKit

@MainActor
final class CameraManager: NSObject, ObservableObject {
    enum Status { case unconfigured, configured, denied, failed }

    @Published var status: Status = .unconfigured
    @Published var capturedImage: UIImage?
    @Published var guidance: CaptureGuidance = .initial

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.alfredang.passportphoto.session")
    private var currentPosition: AVCaptureDevice.Position = .front
    private let videoOutput = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "com.alfredang.passportphoto.coach")
    private let coach = LiveFaceCoach()

    /// The on-screen preview. Set by the view; its rotation follows the screen (iPad rotates, iPhone stays upright).
    weak var previewLayer: AVCaptureVideoPreviewLayer? { didSet { followRotation() } }
    private var device: AVCaptureDevice? { didSet { followRotation() } }
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationWatch: NSKeyValueObservation?
    /// How far to turn the sensor image so it is upright on screen. 90 on an upright iPhone.
    private var rotationAngle: CGFloat = 90

    override init() {
        super.init()
        coach.onGuidance = { [weak self] g in
            MainActor.assumeIsolated { self?.guidance = g }
        }
    }

    func requestAccessAndConfigure() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    if granted { self?.configure() } else { self?.status = .denied }
                }
            }
        default:
            status = .denied
        }
    }

    private func configure() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            // iPad: keep the camera running when the app shares the screen with another.
            if self.session.isMultitaskingCameraAccessSupported {
                self.session.isMultitaskingCameraAccessEnabled = true
            }

            self.session.inputs.forEach { self.session.removeInput($0) }

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: self.currentPosition),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                Task { @MainActor in self.status = .failed }
                self.session.commitConfiguration()
                return
            }
            self.session.addInput(input)
            self.coach.position = self.currentPosition

            // Live pose coaching from preview frames (kept small and dropped when busy).
            if !self.session.outputs.contains(self.videoOutput), self.session.canAddOutput(self.videoOutput) {
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self.coach, queue: self.videoQueue)
                self.session.addOutput(self.videoOutput)
            }

            if !self.session.outputs.contains(self.output), self.session.canAddOutput(self.output) {
                self.session.addOutput(self.output)
                self.output.maxPhotoQualityPrioritization = .quality
            }
            self.session.commitConfiguration()
            self.start()
            Task { @MainActor in
                self.device = device
                self.status = .configured
            }
        }
    }

    /// Asks the system for the angle, because the front camera is on a different edge on some iPads.
    private func followRotation() {
        rotationWatch = nil
        rotation = nil
        guard let device, let previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotation = coordinator
        rotationWatch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in self?.turn(to: angle) }
        }
    }

    private func turn(to angle: CGFloat) {
        rotationAngle = angle
        coach.rotationAngle = angle
        if let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    func start() {
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func flip() {
        currentPosition = (currentPosition == .front) ? .back : .front
        configure()
    }

    func capture() {
        let angle = rotationAngle
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if let connection = self.output.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }
}

extension CameraManager: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishProcessingPhoto photo: AVCapturePhoto,
                                 error: Error?) {
        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }
        let upright = image.normalizedUp() ?? image
        Task { @MainActor in self.capturedImage = upright }
    }
}
