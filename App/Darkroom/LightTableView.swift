import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Backlit analog darkroom Light Table for inspecting negatives, importing ProRAW/HEIF photos, and generating 35mm contact sheets.
struct LightTableView: View {
    @ObservedObject var store: LightTableStore
    @Binding var activeRecipe: DevelopRecipe
    var onSelectFrame: (DarkroomFrame) -> Void

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var isSelectionMode = false
    @State private var selectedIds: Set<UUID> = []
    @State private var isGeneratingSheet = false
    @State private var shareItems: [Any]?
    @AppStorage("lighttable.neutral") private var neutralImport = false
    @State private var syncConfirmation = false

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)
    private let columns = [GridItem(.adaptive(minimum: 155), spacing: 12)]

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.05, blue: 0.06),
                        Color(red: 0.08, green: 0.075, blue: 0.07)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                if store.frames.isEmpty {
                    emptyLightTable
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(store.frames) { frame in
                                frameCard(frame)
                            }
                        }
                        .padding(14)
                        .padding(.bottom, isSelectionMode ? 70 : 14)
                    }
                }

                if isSelectionMode && !selectedIds.isEmpty {
                    VStack {
                        Spacer()
                        selectionActionBar
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                }

                if isImporting || isGeneratingSheet {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView().tint(brass)
                        Text(isGeneratingSheet ? "正在印制接触印样…" : "正在导入底片…")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(20)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.12)))
                }
            }
            .navigationTitle("暗房灯箱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.frames.isEmpty {
                        Button(isSelectionMode ? "取消" : "选择") {
                            isSelectionMode.toggle()
                            selectedIds.removeAll()
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(brass)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("中性导入 · 原比例无胶片",isOn:$neutralImport)
                    } label: {
                        Image(systemName:neutralImport ? "circle.lefthalf.filled" : "film")
                    }.accessibilityLabel("导入设置")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: 24,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.square.on.square")
                            Text("导入")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(brass)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if store.canUndoRecipeSync {
                        Button("撤销同步") { store.undoLastRecipeSync() }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(brass)
                    }
                }
            }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                importSelectedPhotos(newItems)
            }
            .sheet(isPresented: Binding(
                get: { shareItems != nil },
                set: { if !$0 { shareItems = nil } }
            )) {
                if let items = shareItems {
                    ShareSheet(items: items)
                }
            }
            .confirmationDialog("覆盖所选 \(selectedIds.count) 张照片的冲洗设置？", isPresented: $syncConfirmation, titleVisibility: .visible) {
                Button("覆盖并同步", role: .destructive) {
                    store.pasteDevelopSettings(to: selectedIds)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将粘贴全部配方、画幅和局部蒙版。可撤销最近一次同步。")
            }
        }
    }

    private var emptyLightTable: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 46))
                .foregroundStyle(brass.opacity(0.85))
            Text("暗房灯箱还是空的")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            Text("可以用实时光谱相机直接拍摄，或从 iPhone 相册导入普通照片与 Apple ProRAW (DNG) 进行无损二次暗房冲洗。")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: 24,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Label("导入相册照片 / ProRAW", systemImage: "photo.badge.plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(Capsule().fill(brass))
            }
        }
    }

    private func frameCard(_ frame: DarkroomFrame) -> some View {
        let stock = FilmPack.shared.film(id: frame.recipe.filmId)
        let selected = selectedIds.contains(frame.id)

        return Button {
            if isSelectionMode {
                if selected {
                    selectedIds.remove(frame.id)
                } else {
                    selectedIds.insert(frame.id)
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else {
                onSelectFrame(frame)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.black)
                        .aspectRatio(3.0 / 2.0, contentMode: .fit)
                        .overlay {
                            if let thumb = store.thumbnail(for: frame) {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(4)
                            } else {
                                ProgressView().tint(brass)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    if isSelectionMode {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(selected ? brass : .white.opacity(0.75))
                            .padding(6)
                    } else if frame.isProRAW {
                        Text("RAW")
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 3).fill(brass))
                            .padding(6)
                    }
                }

                HStack(spacing: 5) {
                    Text(frame.frameCode)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(brass)
                    Circle()
                        .fill(stock.accentColor)
                        .frame(width: 6, height: 6)
                    Text(stock.shortCode)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(red: 0.11, green: 0.105, blue: 0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(selected ? brass : Color.white.opacity(0.10), lineWidth: selected ? 2 : 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var selectionActionBar: some View {
        HStack(spacing: 12) {
            Button {
                if let source = store.frames.first(where: { selectedIds.contains($0.id) }) {
                    store.copyDevelopSettings(from: source.id)
                    selectedIds.removeAll()
                }
            } label: {
                Label("复制", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(store.hasCopiedDevelopSettings ? brass : .white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .disabled(selectedIds.count != 1)
            Button {
                syncConfirmation = true
            } label: {
                Label("粘贴", systemImage: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(store.hasCopiedDevelopSettings ? brass : .white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .disabled(!store.hasCopiedDevelopSettings)
            Button {
                generateContactSheet()
            } label: {
                Label("印样 (\(selectedIds.count))", systemImage: "film")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(brass))
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                store.deleteFrames(ids: selectedIds)
                selectedIds.removeAll()
                isSelectionMode = false
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 42)
                    .background(Circle().fill(Color.red.opacity(0.85)))
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(white: 0.10).opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }

    private func importSelectedPhotos(_ items: [PhotosPickerItem]) {
        isImporting = true
        var recipe = neutralImport ? DevelopRecipe() : activeRecipe
        if neutralImport {
            recipe.post.neutralBase = true
            recipe.post.originalAspect = true
        }
        Task {
            for item in items {
                let isRAW = item.supportedContentTypes.contains { $0.conforms(to: .rawImage) }
                if let data = try? await item.loadTransferable(type: Data.self) {
                    store.addFrame(data: data, isProRAW: isRAW, recipe: recipe)
                }
            }
            pickerItems = []
            isImporting = false
        }
    }

    private func generateContactSheet() {
        let chosen = store.frames.filter { selectedIds.contains($0.id) }.reversed()
        guard !chosen.isEmpty else { return }
        isGeneratingSheet = true
        Task {
            var pairs: [(frame: DarkroomFrame, image: UIImage)] = []
            for frame in chosen {
                let url = store.originalURL(for: frame)
                let rec = frame.recipe
                if let img = await Task.detached(priority: .userInitiated, operation: {
                    FilmEngine.shared.developFile(url: url, recipe: rec, maxDimension: 900, applyCrop: true)
                }).value {
                    pairs.append((frame, img))
                }
            }
            let sheet = ContactSheetRenderer.renderContactSheet(items: pairs)
            isGeneratingSheet = false
            shareItems = [sheet]
        }
    }
}

/// UIKit share sheet wrapper for exporting developed prints, 16-bit TIFFs, and 35mm contact sheets.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
