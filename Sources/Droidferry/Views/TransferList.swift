import AppKit
import FerryCore
import SwiftUI

struct TransferList: View {
    let model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.transfers.activeCount > 0 ? "\(model.transfers.activeCount) in progress" : "Transfers").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if model.transfers.all.contains(where: { !$0.isActive }) { Button("Clear Finished") { model.transfers.clearFinished() }.controlSize(.small) }
            }.padding(.horizontal, 12).padding(.top, 8)
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(model.transfers.all.reversed()) { TransferRow(model: model, transfer: $0) }
                }.padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
    }
}

private struct TransferRow: View {
    let model: AppModel
    let transfer: Transfer
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(transfer.name).lineLimit(1).truncationMode(.middle)
                switch transfer.state {
                case .running:
                    if let p = transfer.progress {
                        ProgressView(value: p)
                        if let d = transfer.detail() { Text(d).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                    } else { ProgressView().progressViewStyle(.linear) }
                case .failed(let why): Text(why).font(.caption).foregroundStyle(.red).lineLimit(2).help(why)
                case .waiting: Text("Waiting").font(.caption).foregroundStyle(.secondary)
                case .cancelled: Text("Cancelled").font(.caption).foregroundStyle(.secondary)
                case .done: Text(transfer.kind == .install ? "Installed" : transfer.kind == .upload ? "Sent to phone" : "Saved to Mac").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if transfer.isActive {
                Button("Cancel", systemImage: "xmark.circle.fill") { model.transfers.cancel(transfer) }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            } else if case .failed = transfer.state {
                Button("Retry") { model.transfers.retry(transfer) }.controlSize(.small)
            } else if transfer.state == .done, let url = transfer.result {
                Button("Show in Finder", systemImage: "magnifyingglass") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.labelStyle(.iconOnly).buttonStyle(.plain)
            }
        }
    }
    private var icon: String {
        switch transfer.state {
        case .failed: "exclamationmark.triangle.fill"
        case .done: "checkmark.circle.fill"
        default: transfer.kind == .download || transfer.kind == .open ? "arrow.down" : transfer.kind == .upload ? "arrow.up" : "shippingbox"
        }
    }
    private var color: Color {
        switch transfer.state { case .failed: .red; case .done: .green; default: .secondary }
    }
}
