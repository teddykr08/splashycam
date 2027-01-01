import SwiftUI

enum Support {
    static let email = "splashycam.shop@gmail.com"
    static let mailURL = URL(string: "mailto:\(email)")!
}

struct HelpFooter: View {
    @State private var showingPolicy = false

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    privacyButton
                    Text("·").accessibilityHidden(true)
                    SupportButton()
                }
                VStack(spacing: 0) {
                    privacyButton
                    SupportButton()
                }
            }
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
                Text("Splashy Cam v\(version) · Build \(build)")
                    .multilineTextAlignment(.center).padding(.bottom, 12)
            }
        }
        .font(.brandDetail)
        .foregroundStyle(Color.navy.opacity(0.78))
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPolicy) { PrivacyPolicy() }
    }

    private var privacyButton: some View {
        Button { showingPolicy = true } label: {
            Text("Privacy Policy").underline().frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityHint("Opens the policy in Splashy Cam.")
    }
}

private struct SupportButton: View {
    @Environment(\.openURL) private var openURL
    @State private var showAddress = false

    var body: some View {
        Button {
            openURL(Support.mailURL) { accepted in
                if !accepted { showAddress = true }
            }
        } label: {
            Text("Contact Support").underline().frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityHint("Opens an email to \(Support.email).")
        .alert("Contact Support", isPresented: $showAddress) {
            Button("Copy Email Address") { UIPasteboard.general.string = Support.email }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Email \(Support.email) from your preferred mail service.")
        }
    }
}

struct PrivacyPolicy: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Splashy Cam processes your recordings on your device. We don’t receive your clips, track you, or use advertising or analytics services.")
                        .font(.brandLabel)
                    section("Camera and sound", "The rear camera records video with microphone audio. Front recording starts off on a new install. On supported phones, Record yourself films your face alongside the rear view. Accepting this request in a host code enables it in both Scope and Handheld. End on me is a separate choice. If you enable it yourself or accept a code requesting it, the front camera and microphone can record up to three more seconds after a manual stop. Tap Skip while it prepares or Stop during the countdown to finish early.")
                    section("Motion and recording", "Motion helps orient the camera. Raise to Record starts off and applies to both modes. A host code cannot turn it on. When enabled, lowering and then lifting your phone can start recording video and sound without a tap. Lowering it again stops an automatic recording and skips the selfie ending. Motion readings aren’t saved.")
                    section("Recent clips", "Splashy Cam keeps the unedited original, including sound, both views when enabled and any separate selfie ending, on this iPhone for 48 hours after recording. Originals are excluded from iCloud Backup. Saving, trimming, leaving review or closing the app leaves the original in Mods → Recent clips. Choose Delete now there to permanently remove it early. An open recording stays available through review and saving. Expired recordings are removed when you leave review or next open the app. Temporary exports are cleared separately.")
                    section("Clip labels", "The optional target name stays on this iPhone and is excluded from iCloud Backup. Clear it in Mods → Clip options to stop labeling new recordings. Each recent clip keeps its own name until the clip is removed. Edited videos show that name and, by default, the recording date and time. Turn off Date and time or clear the target name in Edit → Clip options before saving or sharing. This leaves the original unchanged. Anyone who receives the video can see these details.")
                    section("Saving and sharing", "Interrupted recordings are automatically saved to Photos with your recording settings and no selfie ending. If saving is delayed, Splashy Cam retries when you return. Other recordings are added when you tap Save. Turn on Also save a clean copy to save a second rear-camera video without labels, filters or a selfie ending. Splashy Cam asks only to add videos and doesn’t read your library. Your Photos settings may sync saved copies to iCloud. Sharing sends the exported clip to the destination you choose, which handles it under its own privacy policy.")
                    section("Your choices", "Camera codes work offline. Review each request before tapping Use these rules. The app keeps the request on this iPhone until you remove or replace it in Mods → Host rules. Changing a setting overrides the request. Resetting to host settings can re-enable both cameras or the selfie ending. The app sends no clips or settings to your host. Revoke permissions in iOS Settings and delete saved copies in Photos. Deleting the app leaves saved and shared copies in place.")
                    section("Support and privacy requests", "If you email us, we use your address, message and any attachments to handle your request. Our email provider, Google, processes that correspondence. We keep it only as long as needed to resolve the request or meet legal obligations. To ask a question or request deletion of correspondence, contact us below.")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: Support.email).textSelection(.enabled)
                        SupportButton().font(.brandLabel)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
            }
            .background(Color.cream.ignoresSafeArea())
            .foregroundStyle(Color.navy)
            .navigationTitle("Privacy Policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headlineBrand(20)).accessibilityAddTraits(.isHeader)
            Text(body).font(.body).fixedSize(horizontal: false, vertical: true)
        }
    }
}
