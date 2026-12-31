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
                    Label("相机", systemImage: "camera.aperture")
                }
                .tag(RootTab.camera)

                LightTableView(
                    store: store,
                    activeRecipe: $activeRecipe,
                    onSelectFrame: { frame in editingFrame = frame }
                )
                .tabItem {
                    Label("灯箱", systemImage: "film.stack")
                }
                .tag(RootTab.lightTable)

                LabInfoView()
                    .tabItem {
                        Label("光谱实验室", systemImage: "waveform.path.ecg")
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
                Section("物理光谱模拟引擎") {
                    LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版")
                    LabeledContent("可见光采样网格", value: "41 波段 · 380–780 nm")
                    LabeledContent("输入精度", value: "16-bit 线性浮点 ProRAW (.rgba16Float)")
                    LabeledContent("内置胶卷乳剂", value: "\(FilmPack.shared.films.count) 款真实胶片")
                    LabeledContent("内置暗房相纸", value: "\(FilmPack.shared.papers.count) 款物理相纸")
                    LabeledContent("物理画幅标定", value: "半格 18mm / 135 / 120 / 4×5")
                    LabeledContent("色域保护", value: "感知色域平滑压缩")
                    LabeledContent("GPU 计算后端", value: FilmEngine.shared.device?.name ?? "CPU 回退")
                    LabeledContent("核心物理管线", value: "光晕 → H&D → DIR → 银盐颗粒 → 放大机 → 色域压缩")
                }

                Section("为什么完全免费开源") {
                    Text("AgXLab 直接在 iPhone 的 Apple Metal GPU 上运行真正的 41 波段银盐乳剂物理计算——包括 H&D 特性曲线、光谱染料透射率、DIR 化学耦合剂层间抑制、H&D 前物理光晕与 CMY 二向色放大机印相，拒绝 LUT 套壳，永不订阅收费。")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.vertical, 4)
                }

                Section("开源协议与上游项目署名") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("AgXLab 应用源码 · GPL-3.0")
                            .font(.system(size: 13, weight: .bold))
                        Text("全部 Swift 与 Metal 着色器源码依据 GNU General Public License v3.0 (GPL-3.0) 开源发布。")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("82 套胶片与相纸光谱数据 · CC BY-SA 4.0")
                            .font(.system(size: 13, weight: .bold))
                        Text(FilmPack.shared.attribution)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.vertical, 4)

                    if let url = URL(string: "https://github.com/andreavolpato/spektrafilm") {
                        Link("核心物理引擎：andreavolpato/spektrafilm", destination: url)
                            .foregroundStyle(brass)
                    }
                    if let url = URL(string: "https://github.com/akinal5765-byte/Silverphase") {
                        Link("最新上游资料库：akinal5765-byte/Silverphase", destination: url)
                            .foregroundStyle(brass)
                    }
                    if let url = URL(string: "https://github.com/noahhaasis/negs") {
                        Link("Negs 实验胶卷库：noahhaasis/negs", destination: url)
                            .foregroundStyle(brass)
                    }
                    if let url = URL(string: "https://github.com/DhaliwalX/fotufilm-engine") {
                        Link("Fotufilm 胶卷库：DhaliwalX/fotufilm-engine", destination: url)
                            .foregroundStyle(brass)
                    }
                    if let repo = URL(string: "https://github.com/MOYUNXUAN4/AgXLab") {
                        Link("AgXLab 本项目仓库：MOYUNXUAN4/AgXLab", destination: repo)
                            .foregroundStyle(brass)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.05, green: 0.05, blue: 0.06).ignoresSafeArea())
            .navigationTitle("AgXLab · 光谱实验室")
        }
    }
}
