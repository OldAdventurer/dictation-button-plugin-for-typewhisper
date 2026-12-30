import AppKit
import SwiftUI
import TypeWhisperPluginSDK

@objc(TouchBarDictationButtonPlugin)
final class TouchBarDictationButtonPlugin: NSObject, TypeWhisperPlugin {
    static let pluginId = "com.jakubadamus.touchbardictationbutton"
    static let pluginName = "Dictation Button Plug-in"

    @MainActor private var strip: ControlStrip?

    override init() { super.init() }

    func activate(host: any HostServices) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.strip == nil else { return }
            self.strip = ControlStrip()
            self.strip?.install()
        }
    }

    func deactivate() {
        DispatchQueue.main.async { [self] in
            strip?.uninstall()
            strip = nil
        }
    }

    @MainActor var settingsView: AnyView? {
        guard let strip else { return nil }
        return AnyView(TouchBarDictationButtonSettings(strip: strip, dictation: strip.dictation))
    }
}

@MainActor
enum TouchBarDictationButtonArtwork {
    // Load the installed host's full-color icon locally. Keep a distinct waveform
    // fallback for hosts which package the icon only in their asset catalog.
    static func idleImage(host: Bundle = .main) -> NSImage {
        if host.bundleIdentifier == "com.typewhisper.mac",
           let url = host.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url), image.isValid {
            image.isTemplate = false
            image.size = NSSize(width: 22, height: 22)
            return image
        }
        let fallback = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { _ in
            NSColor(srgbRed: 0.02, green: 0.55, blue: 1, alpha: 1).setFill()
            for (index, height) in [8, 14, 20, 14, 8].enumerated() {
                let rect = NSRect(x: 1.5 + CGFloat(index) * 4, y: 11 - CGFloat(height) / 2,
                                  width: 3, height: CGFloat(height))
                NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
            }
            return true
        }
        fallback.isTemplate = false
        return fallback
    }

    static let idle = idleImage()

    static func image(for indicator: Dictation.Indicator) -> NSImage {
        guard let symbol = indicator.symbol else { return idle }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .medium)) ?? idle
    }
}

@MainActor
private struct TouchBarDictationButtonSettings: View {
    @ObservedObject var strip: ControlStrip
    @ObservedObject var dictation: Dictation

    private func guideRow(_ state: Dictation.Indicator, _ title: LocalizedStringKey,
                          _ detail: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: TouchBarDictationButtonArtwork.image(for: state))
                .foregroundStyle(.white)
                .frame(width: 44, height: 30)
                .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: TouchBarDictationButtonArtwork.idle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: TouchBarDictationButtonPlugin.pluginName).font(.headline)
                    Text("For TypeWhisper on MacBook Pro models with a Touch Bar").font(.subheadline)
                    Text("By [Jakub Adamus](https://adamus.sk/)").foregroundStyle(.secondary)
                        .help("adamus.sk")
                }
            }
            if !strip.installed {
                Text("The Control Strip is unavailable on this Mac.")
            } else {
                Picker("Touch Bar", selection: Binding(get: { dictation.mode }, set: { dictation.setMode($0) })) {
                    Text("Tap to toggle").tag(Dictation.Mode.toggle)
                    Text("Hold to talk").tag(Dictation.Mode.hold)
                }
                .pickerStyle(.segmented)
                .disabled(dictation.phase.isActive)
                Text(dictation.phase.message(for: dictation.mode))
                    .foregroundStyle(.secondary)
                if dictation.phase == .recording || dictation.phase == .stopFailed {
                    Button("Stop recording") { dictation.stop() }
                } else if dictation.phase == .queued {
                    Button("Cancel restart") { dictation.stop() }
                } else {
                    Button("Restore Touch Bar button") { strip.restoreButton() }
                        .disabled(dictation.phase == .starting || dictation.phase == .stopping)
                }
            }
            DisclosureGroup("What the four icons mean") {
                VStack(alignment: .leading, spacing: 12) {
                    guideRow(.ready, "Ready", dictation.mode == .toggle
                             ? "Tap the waveform to start." : "Hold the waveform to start.")
                    guideRow(.recording, "Recording", dictation.mode == .toggle
                             ? "Speak now. Tap the square to stop." : "Speak now. Release to stop.")
                    guideRow(.processing, "Processing", "Wait for the square before speaking. A quick restart keeps the dots on screen.")
                    guideRow(.error, "Error", "Read the status above. If TypeWhisper is busy, try again when it finishes.")
                }
                .font(.callout)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("Missing the blue waveform? In **System Settings → Keyboard → Touch Bar Settings**, set **Touch Bar shows** to **App Controls** and turn on **Show Control Strip**.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private final class ControlStrip: NSObject, ObservableObject {
    // This private registration interface is only for the direct-download edition.
    private typealias Presence = @convention(c) (NSString, Bool) -> Void
    private static let presence: Presence? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LOCAL | RTLD_LAZY),
              let symbol = dlsym(library, "DFRElementSetControlStripPresenceForIdentifier") else { return nil }
        return unsafeBitCast(symbol, to: Presence.self)
    }()
    private static let add = NSSelectorFromString("addSystemTrayItem:")
    private static let remove = NSSelectorFromString("removeSystemTrayItem:")
    private let item = NSCustomTouchBarItem(identifier: .init(TouchBarDictationButtonPlugin.pluginId + ".mic"))
    private let icon = NSImageView()
    private var displayedIndicator: Dictation.Indicator?
    private var serviceObservation: NSKeyValueObservation?
    private var pendingRestore: Task<Void, Never>?
    private var servicePID: pid_t?
    private lazy var gesture = NSPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
    let dictation = Dictation()
    @Published private(set) var installed = false

    override init() {
        super.init()
        icon.allowedTouchTypes = [.direct]
        icon.imageScaling = .scaleNone
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true
        gesture.allowedTouchTypes = [.direct]
        icon.addGestureRecognizer(gesture)
        item.view = icon
        dictation.onChange = { [weak self] phase in self?.render(phase) }
        render(.idle)
    }

    func install() {
        guard !installed, Self.presence != nil,
              NSTouchBarItem.responds(to: Self.add),
              NSTouchBarItem.responds(to: Self.remove) else { return }
        installed = true
        servicePID = Self.currentServicePID
        // The Control Strip is a background agent. NSWorkspace launch notifications
        // alone can miss its restart. Only track the identifier of that one process.
        serviceObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.checkService() }
        }
        registerButton()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appChanged),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
    }

    private static var currentServicePID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlstrip")
            .first(where: { !$0.isTerminated })?.processIdentifier
    }

    private func registerButton() {
        _ = NSTouchBarItem.perform(Self.add, with: item)
        Self.presence?(item.identifier.rawValue as NSString, true)
    }

    private func checkService() {
        guard installed else { return }
        let next = Self.currentServicePID
        guard next != servicePID else { return }
        servicePID = next
        pendingRestore?.cancel()
        guard let next else { return }
        pendingRestore = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            guard let self, self.installed, self.servicePID == next else { return }
            self.restoreButton()
        }
    }

    func restoreButton() {
        guard installed else { return }
        // Reattach the same view and gesture without stopping a live dictation.
        pendingRestore?.cancel()
        pendingRestore = nil
        _ = NSTouchBarItem.perform(Self.remove, with: item)
        registerButton()
    }

    func uninstall() {
        guard installed else { return }
        installed = false
        serviceObservation?.invalidate()
        serviceObservation = nil
        pendingRestore?.cancel()
        pendingRestore = nil
        servicePID = nil
        dictation.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        Self.presence?(item.identifier.rawValue as NSString, false)
        _ = NSTouchBarItem.perform(Self.remove, with: item)
    }

    @objc private func appChanged(_ notification: Notification) {
        dictation.cancelPendingRestart()
    }

    @objc private func suspend(_ notification: Notification) {
        dictation.stop()
    }

    @objc private func handlePress(_ gesture: NSPressGestureRecognizer) {
        guard installed else { return }
        switch gesture.state {
        case .began: dictation.press()
        case .ended, .cancelled, .failed: dictation.releaseButton()
        default: break
        }
    }

    private func render(_ phase: Dictation.Phase) {
        // Use the same direct-touch recognizer for both modes. A quick tap must
        // register even when the finger lifts before the hold threshold.
        let threshold = dictation.mode == .toggle ? 0.01 : 0.06
        if gesture.minimumPressDuration != threshold { gesture.minimumPressDuration = threshold }
        icon.setAccessibilityLabel(phase.message(for: dictation.mode))
        let indicator = phase.indicator
        guard displayedIndicator != indicator else { return }
        displayedIndicator = indicator
        switch indicator {
        case .ready: icon.contentTintColor = nil
        case .recording: icon.contentTintColor = .systemRed
        case .processing, .error: icon.contentTintColor = .systemOrange
        }
        icon.image = TouchBarDictationButtonArtwork.image(for: indicator)
    }
}
