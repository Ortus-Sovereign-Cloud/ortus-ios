import AVFoundation
import AVKit
import OrtusKit
import SwiftUI
import WebRTC

/// MobileCall: a room's call, natively (Google's WebRTC), on the same media
/// server as the web client. The title with the time in the call and how
/// many are in it; whoever speaks large (from the audio levels; a tap on
/// someone in the strip shows them instead), oneself small, the others
/// in a strip; Mute, Camera, Speaker, Flip and Leave. The screen stays on
/// while the call lasts; leaving ends it on the server at once.
struct CallView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// The room's id.
    let room: String
    let title: String

    var body: some View {
        Group {
            if let client = model.client {
                CallScreen(call: NativeCall(client: client, room: room), title: title, leave: { dismiss() })
            } else {
                VStack(spacing: 12) {
                    Text("error.generic").foregroundStyle(Theme.muted)
                    Button("call.hangUp") { dismiss() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(hex: 0x07080C).ignoresSafeArea())
        // One way out: Leave (in the controls).
    }
}

private struct CallScreen: View {
    @StateObject var call: NativeCall
    let title: String
    let leave: () -> Void
    /// The microphone was refused: nobody would hear them.
    @State private var noMic = AVAudioApplication.shared.recordPermission == .denied
    /// Someone tapped in the strip, shown large instead of whoever speaks.
    @State private var pinned: String?

    var body: some View {
        if noMic {
            VStack(spacing: 14) {
                Text("call.noMic").foregroundStyle(Theme.text).multilineTextAlignment(.center)
                Button("call.openSettings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent)
                Button("call.hangUp", action: leave)
            }
            .padding(24)
            .accessibilityIdentifier("noMic")
        } else {
            screen
        }
    }

    /// Who is shown large: the one tapped, else whoever speaks, else the first.
    private var large: Remote? {
        if let pinned, let r = call.remotes.first(where: { $0.id == pinned }) { return r }
        if let s = call.talking, let r = call.remotes.first(where: { $0.id == s }) { return r }
        return call.remotes.first
    }

    private var screen: some View {
        VStack(spacing: 14) {
            header
            if let error = call.error {
                Text(error).font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("callError")
            }
            ZStack(alignment: .bottomTrailing) {
                if let big = large {
                    SpeakerTile(remote: big, speaking: call.remotes.count > 1 && big.id == call.talking)
                } else {
                    Text("call.alone").foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(hex: 0x151A2A), in: RoundedRectangle(cornerRadius: 24))
                }
                selfView.padding(12)
            }
            .frame(maxHeight: .infinity)
            strip
            controls
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .onAppear { call.start() }
        .onDisappear { call.end() }
    }

    /// "Client review" and "24:18 · 6 people".
    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Theme.text).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("callTitle")
                HStack(spacing: 4) {
                    if let started = call.startedAt {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(verbatim: CallClock.elapsed(Int(context.date.timeIntervalSince(started))))
                                .monospacedDigit()
                                .accessibilityIdentifier("callElapsed")
                        }
                        Text(verbatim: "·")
                    }
                    Text("people.count \(call.people)").accessibilityIdentifier("callPeople")
                }
                .font(.footnote).foregroundStyle(Theme.text2)
                Text(call.connected ? "call.connected" : call.answered ? "call.connecting" : "call.joining")
                    .font(.caption).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier(call.answered ? "answered" : "joining")
            }
            Spacer()
        }
    }

    /// Oneself, small: the camera, or one's initials when it is off.
    @ViewBuilder
    private var selfView: some View {
        Group {
            if let local = call.local, call.camera {
                Tile(name: nil, track: local, mirror: true, pip: false)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "person.fill").font(.title3).foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44).background(Theme.accent.opacity(0.18), in: Circle())
                    Text("call.you").font(.caption).foregroundStyle(Theme.text2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surface2)
            }
        }
        .frame(width: 96, height: 116)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0x333846)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("call.you"))
        .accessibilityIdentifier("selfView")
    }

    /// The others: two by name, then how many more.
    @ViewBuilder
    private var strip: some View {
        let others = call.remotes.filter { $0.id != large?.id }
        if !others.isEmpty {
            let parts = CallClock.strip(others)
            HStack(spacing: 8) {
                ForEach(parts.shown) { r in
                    Button { pinned = r.id } label: {
                        HStack(spacing: 8) {
                            Text(initials(r.name)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.accent)
                                .frame(width: 28, height: 28).background(Theme.accent.opacity(0.18), in: Circle())
                            Text(r.name.split(separator: " ").first.map(String.init) ?? r.name).font(.footnote).foregroundStyle(Theme.text).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color(hex: 0x151821), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("call.showLarge \(r.name)"))
                }
                if parts.more > 0 {
                    Text("call.more \(parts.more)").font(.footnote).foregroundStyle(Theme.text2)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color(hex: 0x151821), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("callStrip")
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            control(call.muted ? "mic.slash.fill" : "mic.fill", call.muted ? "call.unmute" : "call.mute", on: call.muted, id: "mute") { call.toggleMute() }
            control(call.camera ? "video.fill" : "video.slash.fill", call.camera ? "call.cameraOff" : "call.cameraOn", on: !call.camera, id: "camera") { call.toggleCamera() }
            control("speaker.wave.2.fill", call.speaker ? "call.earpiece" : "call.speaker", on: call.speaker, id: "speaker") { call.toggleSpeaker() }
            if call.camera { control("arrow.triangle.2.circlepath.camera", "call.flip", on: false, id: "flip") { call.flipCamera() } }
            Button(role: .destructive, action: leave) {
                Image(systemName: "phone.down.fill").font(.title3).foregroundStyle(Theme.background)
                    .frame(width: 56, height: 56)
                    .background(Theme.red, in: Circle())
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text("call.hangUp"))
            .accessibilityIdentifier("hangUp")
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.glass))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Theme.glassEdge))
        }
    }

    /// A round control (56 pt): its symbol, its name for VoiceOver, and whether it is on.
    private func control(_ symbol: String, _ label: LocalizedStringKey, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3)
                .foregroundStyle(on ? Theme.background : Theme.text)
                .frame(width: 56, height: 56)
                .background(on ? Theme.text : Color(hex: 0x262A36), in: Circle())
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// Whoever is shown large: their video, or their initials and name; an
/// accent edge while they speak.
private struct SpeakerTile: View {
    let remote: Remote
    let speaking: Bool

    var body: some View {
        ZStack(alignment: remote.video == nil ? .center : .bottomLeading) {
            Color(hex: 0x151A2A)
            if let track = remote.video {
                // A new track (the camera after the screen's) needs a new renderer.
                Video(track: track, mirror: false, pip: true).id(ObjectIdentifier(track))
                Text(remote.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .padding(12)
            } else {
                VStack(spacing: 14) {
                    Text(initials(remote.name)).font(.system(size: 38, weight: .semibold)).foregroundStyle(Color(hex: 0xDFE5FF))
                        .frame(width: 112, height: 112).background(Theme.ownBubble, in: Circle())
                    Text(remote.name).font(.headline).foregroundStyle(Theme.text)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(speaking ? Theme.accent : Color.clear, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(speaking ? Text("call.speaking \(remote.name)") : Text(remote.name))
        .accessibilityIdentifier("speakerTile")
    }
}

/// One person's video, or their name when they show none.
private struct Tile: View {
    let name: String?
    let track: RTCVideoTrack?
    let mirror: Bool
    let pip: Bool

    var body: some View {
        ZStack(alignment: track == nil ? .center : .bottomLeading) {
            Theme.surface2
            // A new track (the camera after the screen's) needs a new renderer.
            if let track { Video(track: track, mirror: mirror, pip: pip).id(ObjectIdentifier(track)) }
            if let name { Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).padding(8) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct Video: UIViewRepresentable {
    let track: RTCVideoTrack
    let mirror: Bool
    /// This tile's video goes on in a small window when the app is left.
    let pip: Bool

    final class Coordinator {
        var pip: AVPictureInPictureController?
        var track: RTCVideoTrack?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> RTCMTLVideoView {
        let v = RTCMTLVideoView()
        v.videoContentMode = .scaleAspectFill
        if mirror { v.transform = CGAffineTransform(scaleX: -1, y: 1) }
        track.add(v)
        context.coordinator.track = track
        if pip, AVPictureInPictureController.isPictureInPictureSupported() {
            let small = AVPictureInPictureVideoCallViewController()
            small.preferredContentSize = CGSize(width: 360, height: 480)
            let video = RTCMTLVideoView(frame: small.view.bounds)
            video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            video.videoContentMode = .scaleAspectFill
            small.view.addSubview(video)
            track.add(video)
            let source = AVPictureInPictureController.ContentSource(activeVideoCallSourceView: v, contentViewController: small)
            let controller = AVPictureInPictureController(contentSource: source)
            controller.canStartPictureInPictureAutomaticallyFromInline = true
            context.coordinator.pip = controller
        }
        return v
    }

    func updateUIView(_ view: RTCMTLVideoView, context: Context) {}

    static func dismantleUIView(_ view: RTCMTLVideoView, coordinator: Coordinator) {
        coordinator.pip?.stopPictureInPicture()
        coordinator.pip = nil
        coordinator.track?.remove(view)
    }
}
