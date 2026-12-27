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
                Text("Splashy Cam v\(version)").padding(.bottom, 12)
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
                    section("Camera and sound", "The rear camera records video and the microphone records sound. The front camera is off by default. On supported phones, Film me too in Scope or Front camera in Handheld records both views. Show me at the end optionally records a separate front-camera reaction with sound after you stop. For rear-only capture, turn off the dual-camera option in your current mode and Show me at the end.")
                    section("Motion and recording", "Motion helps orient the camera. Raise to Record is optional. After you lower your phone, lifting it can start a recording. Lowering it again stops an automatic recording. You can change this in Mods. Motion readings aren’t saved.")
                    section("Recent clips", "Splashy Cam keeps the unedited original, including sound, both views when enabled and any separate selfie ending, on this iPhone for 48 hours after recording. Originals are excluded from iCloud Backup. Saving, trimming, leaving review or closing the app leaves the original in Mods → Recent clips. Choose Delete now there to permanently remove it early. An open recording stays available through review and saving. Expired recordings are removed when you leave review or next open the app. Temporary exports are cleared separately.")
                    section("Clip labels", "The optional target name stays on this iPhone and is excluded from iCloud Backup. Clear it in Mods → Display to stop labeling new recordings. Each recent clip keeps its own name until the clip is removed. Edited videos show that name and, by default, the recording date and time. Hide either label in Edit → Layout before saving or sharing. This leaves the original unchanged. Anyone who receives the video can see these details.")
                    section("Saving and sharing", "Saving adds the chosen video to Photos. Landscape recordings also save a plain rear-camera copy without labels when possible. Splashy Cam asks only to add videos and doesn’t read your library. Your Photos settings may sync saved copies to iCloud. Sharing sends the exported clip to the destination you choose, which handles it under its own privacy policy.")
                    section("Your choices", "Change recording preferences in Mods. They stay on your device until you change them or delete the app. You can revoke permissions in iOS Settings and delete saved videos in Photos. Deleting the app won’t remove saved or shared copies.")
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
