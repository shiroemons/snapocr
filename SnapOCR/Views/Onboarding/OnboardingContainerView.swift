//
//  OnboardingContainerView.swift
//  SnapOCR
//

import SwiftUI

@MainActor
@Observable
final class OnboardingFlow {
    enum Step: Int, CaseIterable {
        case welcome = 1, permission, hotkey, completion
    }

    private(set) var step = Step.welcome

    func advance() {
        switch step {
        case .welcome: step = .permission
        case .permission: step = .hotkey
        case .hotkey: step = .completion
        case .completion: break
        }
    }

    func retreat() {
        switch step {
        case .permission: step = .welcome
        case .hotkey: step = .permission
        case .welcome, .completion: break
        }
    }
}

/// オンボーディングウィザードのコンテナ。ステップナビゲーションと各ステップ View を管理する。
@MainActor
struct OnboardingContainerView: View {
    static let size = CGSize(width: 500, height: 500)

    let settingsService: SettingsService
    let permissionService: PermissionService
    let flow: OnboardingFlow
    let onComplete: () -> Void

    private var bundle: Bundle { settingsService.localizationBundle }

    private var totalSteps: Int { OnboardingFlow.Step.allCases.count }

    var body: some View {
        VStack(spacing: 0) {
            stepIndicator
                .padding(.top, 24)
                .padding(.bottom, 20)

            stepContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            navigationButtons
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .padding(.top, 16)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .modifier(WindowBackdrop(settings: settingsService))
        .animation(.easeInOut(duration: 0.25), value: flow.step)
    }

    // MARK: - Step Indicator

    private var stepIndicator: some View {
        HStack(spacing: 8) {
            ForEach(1...totalSteps, id: \.self) { step in
                Circle()
                    .fill(step == flow.step.rawValue ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(
                localized: "Step \(flow.step.rawValue) of \(totalSteps)",
                bundle: bundle,
                comment: "Accessibility label for the step progress indicator"
            )
        )
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch flow.step {
        case .welcome:
            WelcomeStepView(settingsService: settingsService)
        case .permission:
            PermissionStepView(
                permissionService: permissionService,
                settingsService: settingsService
            )
        case .hotkey:
            HotkeyStepView(settingsService: settingsService)
        case .completion:
            CompletionStepView(settingsService: settingsService)
        }
    }

    // MARK: - Navigation Buttons

    private var navigationButtons: some View {
        HStack {
            if flow.step == .permission || flow.step == .hotkey {
                Button(
                    String(localized: "Back", bundle: bundle, comment: "Return to the previous onboarding step"),
                    action: flow.retreat
                )
                .buttonStyle(.bordered)
            }
            Spacer()
            if needsPermission {
                Button(
                    String(localized: "Skip", bundle: bundle, comment: "Button to skip the current onboarding step"),
                    action: flow.advance
                )
                .buttonStyle(.plain)
                .foregroundStyle(Color.supportingText)
            }
            if flow.step == .completion {
                Button(
                    String(
                        localized: "Get Started",
                        bundle: bundle,
                        comment: "Button to finish onboarding and start using the app"
                    ),
                    action: finish
                )
                .modifier(PrimaryActionStyle())
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .accessibilityHint(
                    String(
                        localized: "Finish setup and start using SnapOCR",
                        bundle: bundle,
                        comment: "Accessibility hint for the button that completes onboarding"
                    )
                )
            } else {
                Button(
                    String(localized: "Next", bundle: bundle, comment: "Button to advance to the next onboarding step"),
                    action: flow.advance
                )
                .modifier(PrimaryActionStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(needsPermission)
            }
        }
    }

    var needsPermission: Bool {
        flow.step == .permission && !permissionService.isScreenCapturePermitted
    }

    func finish() {
        // 閉じるボタンでは次回も初期設定を表示するため、最後の「始める」でのみ完了を記録する。
        guard flow.step == .completion else { return }
        settingsService.hasCompletedOnboarding = true
        onComplete()
    }
}

#if DEBUG
#Preview {
    OnboardingContainerView(
        settingsService: SettingsService(),
        permissionService: PermissionService(),
        flow: OnboardingFlow()
    ) {
        print("Onboarding complete")
    }
}
#endif
