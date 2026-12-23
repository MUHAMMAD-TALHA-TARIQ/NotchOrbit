import XCTest
import AVFoundation
@testable import NotchOrbit

final class MediaLibraryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("NotchOrbitMediaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Inner"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func touch(_ name: String) throws {
        try Data([0]).write(to: folder.appendingPathComponent(name))
    }

    /// Half a second of a 440 Hz tone at `rate`, as a real audio file.
    private func writeTone(_ name: String, rate: Double = 44100) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate / 2))!
        buffer.frameLength = buffer.frameCapacity
        for i in 0 ..< Int(buffer.frameLength) { buffer.floatChannelData![0][i] = 0.3 * sin(2 * .pi * 440 * Float(i) / Float(rate)) }
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                                                                   AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
        try file.write(from: buffer)
        return url
    }

    func testListsAudioAndVideoByNameIncludingFoldersInside() throws {
        try touch("zebra.mp3")
        try touch("Applause.WAV")
        try touch("clip.mov")
        try touch("Inner/horn 2.m4a")
        try touch("Inner/horn 10.m4a")
        try touch("notes.txt")
        try touch("cover.png")
        try touch(".hidden.mp3")
        let items = MediaLibrary.items(in: folder)
        XCTAssertEqual(items.map(\.name), ["Applause", "clip", "horn 2", "horn 10", "zebra"])
        XCTAssertEqual(items.filter(\.isVideo).map(\.name), ["clip"])
    }

    func testAMissingOrEmptyFolderListsNothing() {
        XCTAssertEqual(MediaLibrary.items(in: folder), [])
        XCTAssertEqual(MediaLibrary.items(in: folder.appendingPathComponent("gone")), [])
    }

    func testAHugeFolderIsCutOffAtTheLimit() throws {
        for i in 0 ..< MediaLibrary.limit + 20 { try touch("s\(i).mp3") }
        XCTAssertEqual(MediaLibrary.items(in: folder).count, MediaLibrary.limit)
    }

    func testAnAudioFileOpensWhereItIs() throws {
        let source = try MediaSource.open(try writeTone("tone.wav"))
        XCTAssertEqual(source.file.processingFormat.sampleRate, 44100)
        XCTAssertEqual(source.file.length, 22050)
    }

    func testAFileThatIsNotAudioIsRefusedWithItsName() throws {
        try touch("broken.mp4")
        XCTAssertThrowsError(try MediaSource.open(folder.appendingPathComponent("broken.mp4"))) { error in
            XCTAssertTrue(error.localizedDescription.contains("broken.mp4"), error.localizedDescription)
        }
    }

    /// The whole path a file takes into the voice, without any audio hardware: a player
    /// feeding the post-effects mixer in the file's own format, rendered offline.
    func testAFileAtAnotherSampleRatePlaysThroughTheMixerAtFullLength() throws {
        let source = try MediaSource.open(try writeTone("tone.wav", rate: 22050))
        let engine = AVAudioEngine()
        let chain = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        try engine.enableManualRenderingMode(.offline, format: chain, maximumFrameCount: 4096)
        let player = AVAudioPlayerNode()
        let wet = AVAudioMixerNode()
        engine.attach(player)
        engine.attach(wet)
        engine.connect(wet, to: engine.mainMixerNode, format: chain)
        engine.connect(player, to: wet, format: source.file.processingFormat)
        try engine.start()
        player.volume = VoiceChanger.mediaGain(MicSettings())
        player.scheduleFile(source.file, at: nil)
        player.play()
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
        var peak: Float = 0
        var soundingFrames = 0
        for _ in 0 ..< 12 {   // one second
            guard try engine.renderOffline(4096, to: buffer) == .success else { break }
            for i in 0 ..< Int(buffer.frameLength) {
                let value = abs(buffer.floatChannelData![0][i])
                peak = max(peak, value)
                if value > 0.01 { soundingFrames += 1 }
            }
        }
        engine.stop()
        // The tone at the default 80 % volume; a mono file sits in the middle of the stereo mix, 3 dB down per side.
        XCTAssertEqual(peak, 0.3 * 0.8 * 0.707, accuracy: 0.02)
        XCTAssertEqual(Double(soundingFrames) / 48000, 0.5, accuracy: 0.1) // half a second: not sped up or slowed down
    }
}

final class MediaControlTests: XCTestCase {
    /// Mute used to silence sounds as well as the voice.
    func testVolumeFollowsTheSettingAndMuteLeavesSoundsPlaying() {
        var mic = MicSettings()
        XCTAssertEqual(VoiceChanger.mediaGain(mic), 0.8)
        mic.mediaVolume = 25
        XCTAssertEqual(VoiceChanger.mediaGain(mic), 0.25)
        mic.muted = true
        XCTAssertEqual(VoiceChanger.mediaGain(mic), 0.25)
    }

    func testTheListSaysWhatIsMissing() {
        XCTAssertEqual(MicPanelView.mediaMessage(folder: nil, count: 0), "Choose a folder of sounds, music or videos in Settings › Microphone")
        XCTAssertEqual(MicPanelView.mediaMessage(folder: "/Users/me/Sound Effects", count: 0), "No audio or video files in “Sound Effects”")
        XCTAssertNil(MicPanelView.mediaMessage(folder: "/Users/me/Sound Effects", count: 3))
    }

    func testTheListIsTwoColumnsWideAndFourWhenMaximized() {
        XCTAssertEqual(MediaGrid.columns(width: 472), 2)
        XCTAssertEqual(MediaGrid.columns(width: 772), 3)
        XCTAssertEqual(MediaGrid.columns(width: 932), 4)
        XCTAssertEqual(MediaGrid.cell(3, width: 472).minY, MediaGrid.rowHeight + MediaGrid.gap)
        XCTAssertEqual(MediaGrid.cell(3, width: 772).minY, MediaGrid.rowHeight + MediaGrid.gap)
        XCTAssertEqual(MediaGrid.cell(2, width: 772).minY, 0)
    }

    func testAClickFindsItsCellAndTheGapsBelongToNoCell() {
        let cell = MediaGrid.cell(5, width: 472)
        XCTAssertEqual(MediaGrid.index(at: CGPoint(x: cell.midX, y: cell.midY), count: 9, width: 472), 5)
        XCTAssertNil(MediaGrid.index(at: CGPoint(x: cell.midX, y: cell.maxY + 2), count: 9, width: 472))
        XCTAssertNil(MediaGrid.index(at: CGPoint(x: cell.midX, y: cell.midY), count: 5, width: 472))
    }

    func testTheListGrowsWithItsRowsSoItCanScroll() {
        XCTAssertEqual(MediaGrid.height(count: 0, width: 472), 0)
        XCTAssertEqual(MediaGrid.height(count: 2, width: 472), MediaGrid.rowHeight)
        XCTAssertGreaterThan(MediaGrid.height(count: 40, width: 472), MicLayout.mediaHeight)
    }
}
