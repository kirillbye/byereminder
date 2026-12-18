import Foundation
import AVFoundation
import AudioToolbox
import UserNotifications

enum SoundManager {
    static let bundled = ["Default","Silent","Chime.wav","Pulse.wav","Ripple.wav"]
    static var directory: URL {
        FileManager.default.urls(for:.libraryDirectory,in:.userDomainMask)[0].appendingPathComponent("Sounds")
    }
    static func safe(_ s: String) -> Bool {
        bundled.contains(s) || (s.hasSuffix(".wav") && !s.contains("/") && !s.contains("\\") && s.count < 150)
    }
    static var options: [String] {
        let local = (try? FileManager.default.contentsOfDirectory(atPath:directory.path)) ?? []
        return bundled + local.filter { safe($0) && !bundled.contains($0) }.sorted()
    }
    static func notification(_ name: String) -> UNNotificationSound? {
        if name == "Silent" { return nil }
        if name == "Default" || !safe(name) { return .default }
        return UNNotificationSound(named:UNNotificationSoundName(rawValue:name))
    }
    @MainActor static var player: AVAudioPlayer?
    @MainActor static func play(_ name: String) throws {
        player?.stop()
        if name == "Silent" { return }
        if name == "Default" { AudioServicesPlaySystemSound(1007); return }
        let url = Bundle.main.url(forResource:name,withExtension:nil) ?? directory.appendingPathComponent(name)
        player = try AVAudioPlayer(contentsOf:url)
        player?.play()
    }
    static func install(_ url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let audio = try AVAudioFile(forReading:url)
        guard url.pathExtension.lowercased() == "wav",
              audio.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatLinearPCM,
              audio.length > 0, Double(audio.length) / audio.fileFormat.sampleRate < 30
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let name = String(url.deletingPathExtension().lastPathComponent.prefix(60)) + "-" + String(UUID().uuidString.prefix(6)) + ".wav"
        guard safe(name) else { throw CocoaError(.fileReadInvalidFileName) }
        try FileManager.default.copyItem(at:url,to:directory.appendingPathComponent(name))
        return name
    }
}
