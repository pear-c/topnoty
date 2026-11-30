import AppKit
import SwiftUI
import TopNotyCore
import UniformTypeIdentifiers
import os

struct TrayChip: View {
    let accent: Color

    var body: some View {
        Image(systemName: "tray")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(accent)
            .frame(width: 20, height: 20)
            .background(NotchColor.surface1, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct TrayPanel: View {
    let module: TrayModule
    private var isDropTargeted: Bool { module.isDropTargeted }

    private nonisolated static let logger = Logger(subsystem: "TopNoty", category: "TrayDrop")

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            library.frame(width: 412, height: 168)
            dropColumn.frame(width: 156, height: 168)
        }
        .frame(width: NotchMetrics.panelSize.width, height: NotchMetrics.panelSize.height)
        .background(NotchColor.background)
        .foregroundStyle(NotchColor.text1)
        .onDrop(
            of: [.fileURL],
            isTargeted: Binding(
                get: { module.isDropTargeted }, set: { module.isDropTargeted = $0 }),
            perform: acceptDrop)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("보관함")
                Text("\(module.store.items.count)개")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(NotchColor.text3)
            .frame(height: 16)

            if module.store.items.isEmpty {
                emptyState
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(module.store.items) { item in
                            tile(item)
                        }
                    }
                }
                .frame(height: 142)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 4) {
            Text("보관한 파일이 없습니다").font(.system(size: 13, weight: .semibold))
            Text("파일을 노치로 끌어다 놓으세요")
                .font(.system(size: 12))
                .foregroundStyle(NotchColor.text2)
        }
        .frame(maxWidth: .infinity, minHeight: 142, maxHeight: 142)
        .background(NotchColor.surface1, in: RoundedRectangle(cornerRadius: 14))
    }

    private func tile(_ item: TrayItem) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: item.isImage ? "photo" : "doc")
                .font(.system(size: 16))
                .foregroundStyle(module.accentColor)
                .frame(width: 36, height: 36)
                .background(NotchColor.surface2, in: RoundedRectangle(cornerRadius: 10))
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(item.meta)
                    .font(.system(size: 11))
                    .foregroundStyle(NotchColor.text3)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(width: 124, height: 142, alignment: .leading)
        .background(NotchColor.surface1, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) { removeButton(item) }
        .onDrag { module.dragProvider(for: item.id) }
        .accessibilityElement(children: .contain)
    }

    private func removeButton(_ item: TrayItem) -> some View {
        Button {
            module.store.remove(item.id)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(NotchColor.text2)
                .frame(width: 22, height: 22)
                .background(NotchColor.surface2, in: Circle())
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityLabel("\(item.name) 빼기")
    }

    private var dropColumn: some View {
        VStack(spacing: 8) {
            dropArea
            airDropButton
        }
    }

    private var dropArea: some View {
        let accent = module.accentColor
        return VStack(spacing: 8) {
            Image(systemName: "tray").font(.system(size: 20))
            Text(isDropTargeted ? "놓아서 보관" : "여기에 놓기")
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(isDropTargeted ? accent : NotchColor.text2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            isDropTargeted ? accent.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(
                    isDropTargeted ? accent : NotchColor.border,
                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                )
        )
    }

    private var airDropButton: some View {
        let isEmpty = module.store.items.isEmpty
        return Button {
            module.sendViaAirDrop()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: TrayModule.airDropSymbol).font(.system(size: 14))
                Text("AirDrop 으로 보내기").font(.system(size: 12, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
            .background(NotchColor.surface1, in: RoundedRectangle(cornerRadius: 12))
            .opacity(isEmpty ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isEmpty)
        .accessibilityLabel("AirDrop 으로 보내기")
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }
        let store = module.store
        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, error in
                if let error {
                    Self.logger.error(
                        "drop load failed: \(error.localizedDescription, privacy: .public)")
                    return
                }
                guard let data = item as? Data,
                    let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL
                else { return }
                Task { @MainActor in store.add([url]) }
            }
        }
        return true
    }
}
