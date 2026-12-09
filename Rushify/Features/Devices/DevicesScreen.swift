import SwiftUI

/// More > Signed-in devices: every mobile device with an active sign-in, with a button to end one of them.
struct DevicesScreen: View {
    let repo: Repository
    var onSignedOut: () -> Void
    @StateObject private var vm: DevicesViewModel
    @State private var confirming: SignedInDevice?

    init(repo: Repository, onSignedOut: @escaping () -> Void) {
        self.repo = repo; self.onSignedOut = onSignedOut
        _vm = StateObject(wrappedValue: DevicesViewModel(repo: repo, onSignedOut: onSignedOut))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch vm.phase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity).padding(40).accessibilityIdentifier("devices_loading")
                case .failed(let m):
                    ErrorState(message: m) { Task { await vm.load() } }.accessibilityElement(children: .contain).accessibilityIdentifier("devices_error")
                case .ready:
                    Muted("Phones and tablets signed in to your Rushify account. Sign out any you no longer use or recognise.")
                    if let m = vm.message { Banner(text: m).accessibilityIdentifier("devices_message") }
                    if vm.devices.isEmpty {
                        REmptyState(icon: "iphone", title: "No other devices", message: "Nothing is signed in with a refresh session.")
                            .accessibilityElement(children: .contain).accessibilityIdentifier("devices_empty")
                    }
                    VStack(spacing: 12) { ForEach(Array(vm.devices.enumerated()), id: \.element.id) { _, d in row(d) } }
                        .accessibilityElement(children: .contain).accessibilityIdentifier("devices_list")
                }
            }
            .padding(16)
        }
        .scrollIndicators(.hidden).background(RColors.bg)
        .navigationTitle("Signed-in devices").navigationBarTitleDisplayMode(.inline)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .alert(confirming.map(DevicesText.confirmTitle) ?? "", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), presenting: confirming) { d in
            Button("Sign out", role: .destructive) { confirming = nil; Task { await vm.revoke(d) } }
            Button("Cancel", role: .cancel) { confirming = nil }
        } message: { d in Text(DevicesText.confirmMessage(d)) }
    }

    private func row(_ d: SignedInDevice) -> some View {
        RCard {
            HStack(alignment: .firstTextBaseline) {
                Text(DevicesText.title(d)).font(.r(16, .semibold)).foregroundStyle(RColors.text).accessibilityIdentifier("device_name_\(d.id)")
                if d.current {
                    Text("This device").font(.r(11, .semibold)).foregroundStyle(RColors.gain)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(RColors.gain.opacity(0.16), in: Capsule())
                        .accessibilityIdentifier("device_this_\(d.id)")
                }
                Spacer()
            }
            Muted(DevicesText.platformLabel(d.platform))
            Muted("Signed in \(Fmt.stamp(d.signedInAt)) · last used \(Fmt.stamp(d.lastUsedAt))")
            if let end = DevicesText.endDate(d.sessionExpiresAt) { Muted("Sign-in ends \(end) at the latest").accessibilityIdentifier("device_ends_\(d.id)") }
            Button { confirming = d } label: { Text(vm.busyId == d.id ? "Signing out…" : (d.current ? "Sign out of this device" : "Sign out this device")) }
                .buttonStyle(RSecondaryButtonStyle()).disabled(vm.busyId != nil).padding(.top, 6)
                .accessibilityIdentifier("device_revoke_\(d.id)")
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("device_row_\(d.id)")
    }
}
