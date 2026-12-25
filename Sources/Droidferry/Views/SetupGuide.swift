import AppKit
import FerryCore
import SwiftUI

struct SetupGuide: View {
    let model: AppModel
    @AppStorage("phoneBrand") private var brand = "Other"

    private static let brands: [(name: String, build: String, debugging: String)] = [
        ("Pixel", "Settings → About phone → Build number", "Settings → System → Developer options → USB debugging"),
        ("Samsung", "Settings → About phone → Software information → Build number", "Settings → Developer options (at the bottom) → USB debugging"),
        ("Motorola", "Settings → About phone → Device identifiers → Build number", "Settings → System → Developer options → USB debugging"),
        ("Xiaomi / Redmi", "Settings → About phone → OS version (or MIUI version)", "Settings → Additional settings → Developer options → USB debugging"),
        ("OnePlus / Oppo", "Settings → About device → Version → Build number (or Version No.)", "Settings → System & update (or Additional settings) → Developer options → USB debugging"),
        ("Other", "Settings → About phone → Build number", "Settings → System → Developer options → USB debugging"),
    ]
    private var steps: (name: String, build: String, debugging: String) { Self.brands.first { $0.name == brand } ?? Self.brands.last! }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connect your phone").font(.title2.bold())
                    Text("You only need to do this once. Nothing is installed on the phone.").foregroundStyle(.secondary)
                }
                if let phone = model.devices.unlisted, !phone.debuggingOn {
                    Label { Text("**\(Text(verbatim: phone.name)) is plugged in, but USB debugging is off.** Follow step 2 to turn it on.") }
                        icon: { Image(systemName: "cable.connector").foregroundStyle(.orange) }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                step(1, "Get Android’s transfer tool", done: model.devices.adb != nil) {
                    if model.devices.adb == nil {
                        Text("Droidferry uses adb, a free tool from Google. The download is about 17 MB.")
                        HStack {
                            Button(model.devices.isInstallingADB ? "Downloading…" : "Agree and Download") { model.installADB() }
                                .buttonStyle(.borderedProminent).disabled(model.devices.isInstallingADB)
                            if model.devices.isInstallingADB { ProgressView().controlSize(.small) }
                            Button("I already have adb…") { model.chooseADB() }
                        }
                        Link("Read Google’s SDK terms", destination: PlatformTools.termsURL).font(.caption)
                    }
                }
                step(2, "Turn on USB debugging", done: model.devices.unlisted?.debuggingOn ?? !model.devices.phones.isEmpty) {
                    Picker("Phone brand", selection: $brand) { ForEach(Self.brands, id: \.name) { Text($0.name).tag($0.name) } }.frame(maxWidth: 260)
                    Text("Tap this 7 times: **\(steps.build)**")
                    Text("Enter your PIN if asked. Then turn on: **\(steps.debugging)**, and tap **OK**.")
                    Text("Menu names vary between models. If you can’t find one, search Settings for “build number” or “USB debugging”.").font(.caption).foregroundStyle(.secondary)
                    if brand == "Samsung" {
                        Text("If USB debugging is greyed out, Auto Blocker is on. Turn it off in **Settings → Security and privacy → Auto Blocker**, and back on when you finish.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                step(3, "Plug the phone into this Mac", done: isPluggedIn) {
                    if !isPluggedIn { Text("Your Mac hasn’t recognized a phone yet. If one is plugged in, try another cable, because some only charge.") }
                }
                step(4, "Tap Allow on the phone", done: isAllowed) {
                    switch (model.devices.phones.first { $0.state != .ready })?.state {
                    case .unauthorized: Text("Your phone is asking now. Unlock it and tap **Allow**.").foregroundStyle(.orange)
                    case .offline, .other: Text("The phone isn’t responding. Unplug it and plug it back in.").foregroundStyle(.orange)
                    default:
                        Text("The phone will ask whether to trust this Mac.")
                        if model.devices.adb != nil, model.devices.unlisted?.debuggingOn == true {
                            Text("If it doesn’t ask, unplug it and plug it back in.").foregroundStyle(.secondary)
                        }
                    }
                }
                Label("A trusted computer can read files and install apps on the phone, so only allow your own. Some banking apps may not open while USB debugging is on. Turn it off when you finish.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(28).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onChange(of: model.devices.unlisted, initial: true) { _, phone in if let found = phone?.brand { brand = found } }
    }

    private var isPluggedIn: Bool { !model.devices.phones.isEmpty || model.devices.unlisted != nil }
    private var isAllowed: Bool {
        model.devices.unlisted == nil && !model.devices.phones.isEmpty && model.devices.phones.allSatisfy { $0.state == .ready }
    }

    private func step(_ n: Int, _ title: String, done: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle").font(.title2).foregroundStyle(done ? .green : .accentColor)
                .accessibilityLabel(done ? "Step \(n), done" : "Step \(n)")
            VStack(alignment: .leading, spacing: 6) { Text(title).font(.headline); content() }
        }
    }
}

struct FinishGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Turn off USB debugging").font(.title2.bold())
            Text("Do this when you don’t expect to transfer files for a while.")
            Text("1. On the phone, open **Settings → Developer options**.")
            Text("2. Tap **Revoke USB debugging authorizations** to forget this Mac.")
            Text("3. Switch **Developer options** off at the top. This turns off USB debugging too.")
            Text("Next time, switch it back on and tap Allow again.").foregroundStyle(.secondary)
        }.padding([.top, .horizontal], 24).frame(maxWidth: .infinity, alignment: .leading)
    }
}
