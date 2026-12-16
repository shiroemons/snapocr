import AppKit
import Carbon.HIToolbox
@testable import SnapOCR
import SwiftUI
import Testing

@Suite("Hotkey recorder", .serialized)
@MainActor
struct HotkeyRecorderTests {
    private let settings = SettingsService(userDefaults: TestUserDefaults.make())

    private func event(
        _ code: Int,
        flags: NSEvent.ModifierFlags = [],
        type: NSEvent.EventType = .keyDown
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)
        ))
    }

    @Test func localMonitorStopsWhenWindowLosesFocus() throws {
        let recorder = HotkeyRecorder(settingsService: settings)
        let host = NSHostingView(rootView: HotkeyRecorderView(recorder: recorder))
        let window = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            recorder.stopRecording()
            window.close()
        }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        recorder.toggleRecording()
        NSApp.sendEvent(try event(kVK_Control, flags: .control, type: .flagsChanged))
        #expect(recorder.pendingModifiers == UInt32(controlKey))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(!settings.isRecordingHotkey)
        #expect(recorder.pendingModifiers == 0)
        #expect(settings.hotkeyKeyCode == SettingsService.defaultHotkeyKeyCode)
    }

    @Test func invalidInputKeepsRecordingUntilValidShortcutIsEntered() throws {
        let recorder = HotkeyRecorder(settingsService: settings)
        defer { recorder.stopRecording() }
        let view = HotkeyRecorderView(recorder: recorder)
        recorder.toggleRecording()
        #expect(settings.isRecordingHotkey)
        let initialSize = NSHostingView(rootView: view).fittingSize
        recorder.handleEvent(try event(kVK_ANSI_C, flags: .command))
        #expect(recorder.showsInvalidShortcutHint)
        #expect(settings.hotkeyKeyCode == SettingsService.defaultHotkeyKeyCode)
        #expect(NSHostingView(rootView: view).fittingSize.height > initialSize.height)
        recorder.handleEvent(try event(kVK_Control, flags: .control, type: .flagsChanged))
        #expect(recorder.pendingModifiers == UInt32(controlKey))
        #expect(NSHostingView(rootView: view).fittingSize.width > 0)
        recorder.handleEvent(try event(kVK_ANSI_K, flags: .control))
        #expect(!settings.isRecordingHotkey)
        #expect(!recorder.showsInvalidShortcutHint)
        #expect(recorder.pendingModifiers == 0)
        #expect(settings.hotkeyKeyCode == UInt32(kVK_ANSI_K))
        #expect(settings.hotkeyModifiers == UInt32(controlKey))
        recorder.reset()
        #expect(settings.hotkeyKeyCode == SettingsService.defaultHotkeyKeyCode)
        #expect(settings.hotkeyModifiers == SettingsService.defaultHotkeyModifiers)
    }

    @Test func cancellationIgnoresLaterKeysAndDoesNotInterruptAnotherRecorder() throws {
        let first = HotkeyRecorder(settingsService: settings)
        let second = HotkeyRecorder(settingsService: settings)
        defer {
            first.stopRecording()
            second.stopRecording()
        }
        first.toggleRecording()
        second.toggleRecording()
        #expect(!second.isRecording)
        second.stopRecording()
        #expect(settings.isRecordingHotkey)
        first.handleEvent(try event(kVK_F18, type: .keyUp))
        #expect(first.isRecording)
        first.handleEvent(try event(kVK_Escape))
        first.handleEvent(try event(kVK_F18))
        #expect(!settings.isRecordingHotkey)
        #expect(settings.hotkeyKeyCode == SettingsService.defaultHotkeyKeyCode)
        second.toggleRecording()
        #expect(second.isRecording)
        second.toggleRecording()
        #expect(!settings.isRecordingHotkey)
    }

    @Test func closingRecorderReleasesShortcut() {
        do {
            let recorder = HotkeyRecorder(settingsService: settings)
            recorder.toggleRecording()
            #expect(recorder.isRecording)
        }
        #expect(!settings.isRecordingHotkey)
    }
}
