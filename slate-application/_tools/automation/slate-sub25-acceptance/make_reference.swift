import AVFoundation
import CoreVideo
import Foundation

struct ReferenceError: LocalizedError {
    let errorDescription: String?
}

func makeReference(at url: URL) throws {
    let width = 640
    let height = 360
    let duration = CMTime(value: 75_176, timescale: 1_000)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    writer.movieTimeScale = 30_000
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
    ])
    input.mediaTimeScale = writer.movieTimeScale
    let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ])
    guard writer.canAdd(input) else { throw ReferenceError(errorDescription: "Cannot add the video track") }
    writer.add(input)
    guard writer.startWriting() else {
        throw writer.error ?? ReferenceError(errorDescription: "Cannot start the reference movie")
    }
    writer.startSession(atSourceTime: .zero)

    var buffer: CVPixelBuffer?
    guard let pool = pixels.pixelBufferPool,
          CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
          let buffer else { throw ReferenceError(errorDescription: "Cannot allocate a video frame") }
    CVPixelBufferLockBaseAddress(buffer, [])
    if let bytes = CVPixelBufferGetBaseAddress(buffer) {
        memset(bytes, 0, CVPixelBufferGetBytesPerRow(buffer) * height)
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])

    // A blank picture makes the reference independent of media content. Match
    // the public subtitle corpus's 30000/1001 cadence and movie-out time.
    let deadline = ProcessInfo.processInfo.systemUptime + 45
    var time = CMTime.zero
    let interval = CMTime(value: 1_001, timescale: 30_000)
    while CMTimeCompare(time, duration) < 0 {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing, ProcessInfo.processInfo.systemUptime < deadline else {
                throw writer.error ?? ReferenceError(errorDescription: "Timed out writing video frames")
            }
            Thread.sleep(forTimeInterval: 0.005)
        }
        guard pixels.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? ReferenceError(errorDescription: "Cannot append a video frame")
        }
        time = CMTimeAdd(time, interval)
    }
    writer.endSession(atSourceTime: duration)
    input.markAsFinished()
    let finished = DispatchSemaphore(value: 0)
    writer.finishWriting { finished.signal() }
    guard finished.wait(timeout: .now() + 15) == .success, writer.status == .completed else {
        throw writer.error ?? ReferenceError(errorDescription: "Cannot finalize the reference movie")
    }
}

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: make_reference.swift path-to-reference.mov\n", stderr)
    exit(64)
}

do {
    try makeReference(at: URL(fileURLWithPath: CommandLine.arguments[1]))
} catch {
    fputs("Could not generate the SUB25 reference movie: \(error.localizedDescription)\n", stderr)
    exit(1)
}
