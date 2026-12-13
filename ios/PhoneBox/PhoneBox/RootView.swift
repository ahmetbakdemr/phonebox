import SwiftUI
import PhoneBoxKit

struct RootView: View {
    @EnvironmentObject private var pairing: PairingStore

    var body: some View {
        Group {
            if let computer = pairing.computer {
                PanelScreen(computer: computer)
            } else {
                UnpairedView()
            }
        }
        .sheet(item: $pairing.incomingPairLink) { link in
            PairConfirmationView(
                link: link,
                busy: pairing.isPairing,
                errorMessage: pairing.errorMessage,
                onCancel: { pairing.clearIncomingPairLink(link) },
                onConfirm: {
                    Task { @MainActor in
                        await pairing.pair(with: link)
                        if pairing.errorMessage == nil {
                            pairing.clearIncomingPairLink(link)
                        }
                    }
                }
            )
            .presentationDetentsCompat()
        }
    }
}

private struct PanelIdentity: Hashable {
    let shown: PairedComputer
    let pick: String
    let paired: [PairedComputer]
}

private final class USBStatus: ObservableObject {
    @Published var isConnected = false
}

private struct PanelScreen: View {
    let computer: PairedComputer
    @EnvironmentObject private var pairing: PairingStore
    @State private var showingOptions = false
    @StateObject private var usbStatus = USBStatus()

    var body: some View {
        ZStack {
            PanelBody(computer: computer, others: pairing.others, preferred: pairing.preferredID ?? "", status: usbStatus)
                .id(PanelIdentity(shown: computer, pick: pairing.preferredID ?? "", paired: pairing.computers))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.all)
        }
        .ignoresSafeArea(.all)
        .statusBar(hidden: true)
        .onLongPressGesture(minimumDuration: 1.0) {
            showingOptions = true
        }
        .sheet(isPresented: $showingOptions) {
            ComputerOptionsView(computer: computer, usb: usbStatus)
                .environmentObject(pairing)
        }
    }
}

private struct PanelBody: View {
    let computer: PairedComputer
    let others: [PairedComputer]
    let preferred: String
    let status: USBStatus
    @EnvironmentObject private var pairing: PairingStore
    @StateObject private var usb: USBLink

    init(computer: PairedComputer, others: [PairedComputer], preferred: String, status: USBStatus) {
        self.computer = computer
        self.others = others
        self.preferred = preferred
        self.status = status
        _usb = StateObject(wrappedValue: USBLink(computer: computer))
    }

    var body: some View {
        PanelView(
            computer: computer,
            others: others,
            preferred: preferred,
            usb: usb,
            onSwitch: { from, found in pairing.follow(from: from, to: found.id) },
            onSelect: { id in pairing.choose(id, from: computer.id) }
        )
        .ignoresSafeArea(.all)
        .onReceive(usb.$isConnected) { status.isConnected = $0 }
    }
}

private struct ComputerOptionsView: View {
    let computer: PairedComputer
    @ObservedObject var usb: USBStatus
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss
    @State private var addingComputer = false

    var body: some View {
        CompatNavigation {
            Form {
                if pairing.errorMessage != nil || pairing.linkErrorMessage != nil {
                    Section {
                        if let message = pairing.errorMessage {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        if let message = pairing.linkErrorMessage {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }
                Section {
                    ForEach(pairing.computers) { item in
                        Button {
                            pairing.choose(item.id)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).foregroundStyle(.primary)
                                    Text(item.hosts.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if item.id == pairing.preferredID, item.id != computer.id {
                                        Text("Your pick: shown again once it answers")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer()
                                if item.id == computer.id {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        pairing.forget(Set(offsets.map { pairing.computers[$0].id }))
                    }
                    Button {
                        addingComputer = true
                    } label: {
                        Label("Pair another computer", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Computers")
                } footer: {
                    Text("Tap a computer to show it. When it hasn't answered for 30 seconds, PhoneBox shows another paired computer that answers, and goes back to your pick once it answers.")
                }
                Section("This computer") {
                    InfoRow("Name", value: computer.name)
                    InfoRow("Addresses", value: computer.hosts.joined(separator: ", "))
                    InfoRow("Port", value: String(computer.port))
                }
                Section("Certificate") {
                    Text(computer.fingerprint)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    InfoRow("Check code", value: computer.checkCode)
                        .font(.system(.body, design: .monospaced))
                }
                Section {
                    InfoRow("USB cable", value: usb.isConnected ? "Connected" : "Not connected")
                } footer: {
                    Text("The desktop agent carries the cable link automatically; keep it running. USB reuses this pairing's certificate and token, so no Wi-Fi pairing is needed.")
                }
                Section {
                    Button("Forget this computer", role: .destructive) {
                        pairing.forget(computer.id)
                        if pairing.errorMessage == nil { dismiss() }
                    }
                } footer: {
                    Text("Pairings live in the iOS Keychain. Forgetting one removes that computer's agent token from this iPhone.")
                }
            }
            .navigationTitle("Paired computers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .compatMediumLargeDetents()
        .sheet(isPresented: $addingComputer) {
            UnpairedView(addingAnother: true) { addingComputer = false }
                .environmentObject(pairing)
        }
    }
}
