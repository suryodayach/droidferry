import FerryCore
import SwiftUI

struct MenuPanel: View {
    let model: AppModel
    let openBrowser: () -> Void
    let openGuide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle().fill(model.devices.connection != nil ? .green : .orange).frame(width: 8, height: 8)
                Text(status).font(.headline).lineLimit(1)
                Spacer()
                if model.devices.all.count > 1 {
                    Menu("Switch") { ForEach(model.devices.all) { d in Button("\(d.name) (\(d.serial.suffix(4)))") { model.devices.select(d.serial) } } }.fixedSize().controlSize(.small)
                }
            }
            if let notice = model.devices.notice, model.devices.adb != nil {
                Text(notice).font(.caption).foregroundStyle(.orange)
            }
            if let m = model.message {
                Label(m, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red).onTapGesture { model.message = nil }
            }
            if model.devices.connection != nil {
                Text("Drop files on the menu bar icon to send them to Downloads.").font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("Recent on phone").font(.caption.bold()).foregroundStyle(.secondary)
                if model.recents.isEmpty { Text("Nothing from the last 30 days").foregroundStyle(.secondary).font(.callout) }
                ScrollView {
                    VStack(spacing: 2) { ForEach(model.recents) { recentRow($0) } }
                }.frame(maxHeight: 250).fixedSize(horizontal: false, vertical: model.recents.count < 6)
                Text("Drag a file out, or click to save it to your Mac.").font(.caption).foregroundStyle(.secondary)
            }
            if !model.transfers.all.isEmpty { Divider(); TransferList(model: model).frame(height: 120).padding(.horizontal, -12) }
            Divider()
            HStack {
                Button(model.devices.connection == nil ? "Connect a Phone…" : "Browse Files", action: openBrowser).buttonStyle(.borderedProminent)
                Spacer()
                Menu("More") {
                    Button("Turn Off USB Debugging…", action: openGuide)
                    Divider()
                    Button("Quit Droidferry") { NSApp.terminate(nil) }
                }.fixedSize()
            }
        }.padding(14).frame(width: 320)
    }

    private var status: String {
        if model.devices.adb == nil { return "Setup needed" }
        guard let d = model.devices.current else { return model.devices.unlisted == nil ? "No phone connected" : "Phone needs setup" }
        return switch d.state {
        case .ready: d.name
        case .unauthorized: "Tap Allow on the phone"
        default: "Phone not responding"
        }
    }

    private func recentRow(_ f: RemoteFile) -> some View {
        HStack(spacing: 8) {
            Group {
                if let item = model.browser.item(f) { ThumbnailView(item: item, loader: model.thumbnails) }
            }.frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 0) {
                Text(f.name).lineLimit(1).truncationMode(.middle)
                Text("\(f.modified.formatted(.relative(presentation: .named))) · \(f.size.formatted(.byteCount(style: .file)))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(4).contentShape(Rectangle())
        .overlay(PromiseDragArea(item: model.browser.item(f), model: model) {
            model.saveToDownloads([f])
        })
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction { model.saveToDownloads([f]) }
    }
}
