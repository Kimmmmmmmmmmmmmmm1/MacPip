import AppKit
import SwiftUI

struct ShortcutRecorderView: View {
    @Binding var binding: ShortcutBinding
    let isEnabled: Bool
    let onRecordingChanged: (Bool) -> Void

    @State private var isRecording = false
    @State private var armedModifiers: CGEventFlags = []
    @State private var liveModifiers: CGEventFlags = []
    @State private var keyMonitor: Any?

    private var recorderLabel: String {
        guard isRecording else { return binding.displayString }
        guard !liveModifiers.isEmpty else { return "단축키를 누르세요..." }
        let preview = ShortcutBinding(keyCode: nil, modifiersRaw: liveModifiers.rawValue).displayString
        return "\(preview) + ..."
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(recorderLabel)
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(isRecording ? Color.accentColor : (isEnabled ? .primary : .secondary))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    isRecording
                        ? Color.accentColor.opacity(0.15)
                        : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isRecording ? Color.accentColor : Color.primary.opacity(0.14),
                            lineWidth: isRecording ? 1.5 : 0.75
                        )
                )

            if isEnabled && !isRecording && binding != .defaultDropShortcut {
                Button {
                    binding = .defaultDropShortcut
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("기본값으로 복원")
            }

            Button(isRecording ? "취소" : "변경") {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            }
            .controlSize(.small)
            .disabled(!isEnabled)
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        armedModifiers = []
        onRecordingChanged(true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handleEvent(event)
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        armedModifiers = []
        liveModifiers = []
        if isRecording {
            isRecording = false
            onRecordingChanged(false)
        }
    }

    private func handleEvent(_ event: NSEvent) {
        let flags = event.cgEvent?.flags.intersection(ShortcutBinding.relevantModifierFlags)
            ?? cgFlags(from: event.modifierFlags)

        if event.type == .flagsChanged {
            liveModifiers = flags
            let count = modifierCount(flags)
            if count >= 2 {
                armedModifiers = flags
            } else if !armedModifiers.isEmpty && count < modifierCount(armedModifiers) {
                binding = ShortcutBinding(keyCode: nil, modifiersRaw: armedModifiers.rawValue)
                stopRecording()
            } else if count == 0 {
                armedModifiers = []
            }
            return
        }

        if event.type == .keyDown {
            let keyCode = Int64(event.keyCode)
            if keyCode == 53 && flags.isEmpty { // Escape cancels recording
                stopRecording()
                return
            }

            guard !flags.isEmpty else {
                // Require at least one modifier key for a global shortcut.
                return
            }

            binding = ShortcutBinding(keyCode: keyCode, modifiersRaw: flags.rawValue)
            stopRecording()
        }
    }

    private func cgFlags(from nsFlags: NSEvent.ModifierFlags) -> CGEventFlags {
        var result: CGEventFlags = []
        if nsFlags.contains(.command) { result.insert(.maskCommand) }
        if nsFlags.contains(.shift) { result.insert(.maskShift) }
        if nsFlags.contains(.control) { result.insert(.maskControl) }
        if nsFlags.contains(.option) { result.insert(.maskAlternate) }
        return result
    }

    private func modifierCount(_ flags: CGEventFlags) -> Int {
        var count = 0
        if flags.contains(.maskCommand) { count += 1 }
        if flags.contains(.maskShift) { count += 1 }
        if flags.contains(.maskControl) { count += 1 }
        if flags.contains(.maskAlternate) { count += 1 }
        return count
    }
}
