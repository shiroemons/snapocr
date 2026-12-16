//
//  AppViewModelOCRLanguageTests.swift
//  SnapOCRTests
//

@testable import SnapOCR
import Testing

@Suite("AppViewModel OCR Language Tests")
@MainActor
struct AppViewModelOCRLanguageTests {
    private let env = AppViewModelTestEnvironment()

    @Test func capturePassesOCRLanguagesToService() async {
        env.settings.ocrLanguages = ["ja", "en", "zh-Hans"]

        await env.makeViewModel().captureAndWait()

        #expect(env.ocr.lastRecognizeLanguages == ["ja", "en", "zh-Hans"])
    }

    @Test func changingLanguagesDuringRecognitionPreservesOriginalLanguagesInHistory() async throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        env.settings.ocrLanguages = ["ja"]
        env.ocr.onRecognize = { [settings = env.settings] in settings.ocrLanguages = ["en"] }

        await env.makeViewModel(historyService: history).captureAndWait()

        #expect(env.settings.ocrLanguages == ["en"])
        #expect(history.recentRecords.first?.recognizedLanguages == ["ja"])
    }
}
