import SwiftUI

@main
struct AgXLabApp: App {
    @StateObject private var store = LightTableStore()
    @State private var activeRecipe: DevelopRecipe = {
        let defaultStock = FilmPack.shared.film(id: "kodak_portra_400")
        return DevelopRecipe.defaults(for: defaultStock)
    }()
    @State private var selectedTab: RootTab = .camera
    @State private var editingFrame: DarkroomFrame?

    private enum RootTab: Int {
        case camera = 0
        case lightTable = 1
        case labInfo = 2
    }

    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                CameraView(
                    store: store,
                    activeRecipe: $activeRecipe,
                    onOpenLightTable: { selectedTab = .lightTable },
                    onOpenFrame: { frame in editingFrame = frame }
                )
                .tabItem {
                    Label("Camera", systemImage: "camera.aperture")
                }
                .tag(RootTab.camera)

                LightTableView(
                    store: store,
                    activeRecipe: $activeRecipe,
                    onSelectFrame: { frame in editingFrame = frame }
                )
                .tabItem {
                    Label("Light Table", systemImage: "film.stack")
                }
                .tag(RootTab.lightTable)

                LabInfoView()
                    .tabItem {
                        Label("Spectral Lab", systemImage: "waveform.path.ecg")
                    }
                    .tag(RootTab.labInfo)
            }
            .tint(brass)
            .preferredColorScheme(.dark)
            .fullScreenCover(item: $editingFrame) { frame in
                DarkroomEditorView(frame: frame, store: store)
            }
        }
    }
}

/// Transparent technical & open-source attribution screen honoring GPL-3.0 and CC BY-SA 4.0.
private struct LabInfoView: View {
    private let brass = Color(red: 0.92, green: 0.68, blue: 0.28)

    var body: some View {
        NavigationStack {
            List {
                Section("Physical Spectral Engine") {
                    LabeledContent("Spectral Grid", value: "41 bands · 380–780 nm")
                    LabeledContent("Emulsion Profiles", value: "\(FilmPack.shared.films.count) Film Stocks")
                    LabeledContent("Darkroom Print Papers", value: "\(FilmPack.shared.papers.count) Optical Papers")
                    LabeledContent("GPU Compute Backend", value: FilmEngine.shared.device?.name ?? "CPU Fallback")
                    LabeledContent("Pipeline Stages", value: "Halation → H&D → DIR → Grain → Enlarger")
                }

                Section("Why Free & Open Source") {
                    Text("AgXLab executes genuine physical silver-halide emulsion curves, spectral dye transmittance, DIR coupler inhibition, pre-H&D optical halation, and dichroic enlarger printing directly on your iPhone's Metal GPU — with zero subscriptions, zero paywalls, and full source transparency.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.vertical, 4)
                }

                Section("Open-Source Licenses & Attribution") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AgXLab Application Code")
                            .font(.system(size: 13, weight: .bold))
                        Text("Licensed under GNU General Public License v3.0 (GPL-3.0). Source code is freely available and redistributable under GPL-3.0.")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Spectral Film & Paper Profiles")
                            .font(.system(size: 13, weight: .bold))
                        Text(FilmPack.shared.attribution)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.vertical, 4)

                    if let url = URL(string: "https://github.com/andreavolpato/spektrafilm") {
                        Link("Upstream Engine: andreavolpato/spektrafilm", destination: url)
                            .foregroundStyle(brass)
                    }
                    if let repo = URL(string: "https://github.com/MOYUNXUAN4/AgXLab") {
                        Link("AgXLab Repository: MOYUNXUAN4/AgXLab", destination: repo)
                            .foregroundStyle(brass)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.05, green: 0.05, blue: 0.06).ignoresSafeArea())
            .navigationTitle("AgXLab · Spectral Lab")
        }
    }
}
