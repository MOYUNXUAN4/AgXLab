# AgXLab — 开源 iOS 物理光谱胶片相机与数字暗房

**AgXLab** 是一款面向 iPhone 的简体中文原生 SwiftUI + Apple Metal 胶片相机与无损数字暗房。应用直接在 Apple Metal GPU 上执行 **41 波段（380–780 nm）真实银盐乳剂物理计算**——覆盖 H&D 特性曲线、光谱染料透射率、DIR 化学耦合剂、物理光学光晕、密度调制银盐颗粒、CMY 二向色放大机印相、感知色域平滑压缩与端侧轻量夜景残差降噪。拒绝 LUT 套壳，零第三方 SDK，永久免费开源。

![AgXLab 35mm 接触印相单实拍冲印示例](docs/samples/contact_sheet.jpg)
*▲ 由 AgXLab 原生 Apple Metal 41 波段物理引擎与 `ContactSheetRenderer` 直接冲印生成的 35mm 齿孔接触印相单（依次为 CineStill 800T · Fuji Velvia 50 · Fuji Reala Ace · Ilford HP5+ 400）*

| 核心维度 | AgXLab 现状 |
|---|---|
| 极简原生安装包 | 实测未签名 IPA 仅 **2.86 MB**（解压 **8.95 MB**，零第三方 SDK） |
| 3D 实体造型胶卷库 | **73 款 3D 胶卷罐**（51 款 135 金属暗盒 + 22 款 120 细长纸卷，全套仅 **897 KB**） |
| 物理光谱档案与配方 | **73 款胶卷 + 9 款相纸**（共 82 套，压缩仅 **121 KB**）+ **20 套内置配方** + **三套成像模式** |
| 光谱计算与 RAW 管线 | **41 波段（380–780 nm）** · 128 点 H&D 曲线 · **16-bit 线性浮点**（`.rgba16Float`）ProRAW + 分块渲染 |
| 实体按键与专业控制 | **Apple Camera Control** 滑动变焦 / 按下锁焦 / 全按拍照 · 手动快门/ISO/对焦 · iOS 27 物理光圈 |
| 隐私与开源许可 | 100% 设备端离线计算，无广告订阅 · 代码 **GPL-3.0** / 光谱数据 **CC BY-SA 4.0** & **GPL-3.0** |

> [!NOTE]
> **验证范围说明**：全部 21 项单元测试、Release IPA 打包与以下界面截屏均已在 [GitHub Actions](https://github.com/MOYUNXUAN4/AgXLab/actions)（`xcode-27` / iPhone 18 Pro Max 模拟器）通过验证。**真实 iPhone 硬件上的前后摄方向、iOS 27 物理光圈收放、Camera Control 电容滑动行程、夜景实拍细节、热状态降帧与 4800 万像素导出内存峰值仍需结合真机持续实测。**

---

## 界面实景与 3D 135 / 120 实体胶卷展台

| 自动取景与独立闪光灯 | 手动曝光与七段石英日期 | 暗房无框 3D 胶卷展台 | 全屏胶片柜与实时试片 |
|---|---|---|---|
| ![自动相机界面](docs/samples/ui_camera.jpg) | ![手动模式界面](docs/samples/ui_manual.jpg) | ![暗房底部 3D 胶卷架](docs/samples/ui_editor.jpg) | ![全屏胶片柜](docs/samples/ui_cabinet.jpg) |

- **单手友好相机布局**：取景器正下方紧接曝光补偿拨轮（或手动快门/ISO/光圈/对焦条），快门正上方紧邻 `A 自动 / 焦距栏 / RAW / 切镜头`；顶部独立闪光灯一键直切「关 / 自动 / 开」与「配方」入口，右下角快门旁直接摆放当前胶卷的迷你 3D 胶卷罐一键换卷。
- **73 款真实还原现实造型的 3D 胶卷罐**：结合 AI 影棚级 3D 金属暗盒与 120 纸卷轴母版、真柱面投影与真实影棚漫反射/高光合成，完整区分 135 金属暗盒与 120 细长中画幅纸卷，同时保留个人相册自定义封面入口。

<details>
<summary>点击展开：135 金属暗盒 &amp; 120 中画幅纸卷 3D 实体造型精选图鉴（15 款示例）</summary>

![AgXLab 135 与 120 实体造型 3D 胶卷罐精选](docs/samples/rolls_showcase.jpg)

</details>

---

## 真实软件直出样片（AgXLab Metal 引擎冲印）

以下全部例图均将开源 **CC0 公有领域**实拍原图输入 AgXLab 原生 Swift + Apple Metal 41 波段引擎直接渲染输出，**零外部调色或第三方后期**，直观呈现物理光晕、H&D 高光滚落、胶卷染料色彩、银盐颗粒、七段石英日期与 35mm / 120 胶片黑边效果：

### 四大典型场景：原图 vs AgXLab 冲印成片

| 原图（匹配 3:2 裁切） | AgXLab 物理光谱冲印成片 |
|---|---|
| ![东京涩谷夜景原图](docs/samples/shibuya_original.jpg)<br>东京涩谷中心街夜景（CC0 原图） | ![CineStill 800T 冲印成片](docs/samples/shibuya_cinestill_800t.jpg)<br>**CineStill 800T** · 4650K · 物理红色光晕 + 35mm 齿孔黑边 + 七段石英日期 |
| ![海岸日落原图](docs/samples/sunset_original.jpg)<br>海岸金色日落（CC0 原图） | ![Fuji Velvia 50 冲印成片](docs/samples/sunset_velvia_50.jpg)<br>**Fuji Velvia 50** · E-6 反转片 41 波段直出 · 高光肩部柔和滚落 + 石英日期 |
| ![窗边咖啡馆原图](docs/samples/cafe_original.jpg)<br>窗边暖木咖啡馆（CC0 原图） | ![Fuji Reala Ace 冲印成片](docs/samples/cafe_reala_ace.jpg)<br>**Fuji Reala Ace** · 青绿负片过渡 + 120 中画幅细黑边 + 七段石英日期 |
| ![阿姆斯特丹街景原图](docs/samples/street_original.jpg)<br>阿姆斯特丹阳光街景（CC0 原图） | ![Ilford HP5+ 400 冲印成片](docs/samples/street_hp5_400.jpg)<br>**Ilford HP5+ 400** · 黑白银盐颗粒与硬调反差 + 35mm 齿孔黑边 + 石英日期 |

### 同一场景切换不同物理胶卷（阿姆斯特丹街景四卷横评）

| Kodak Portra 400（柔和自然） | Kodak Gold 200（午后暖黄） | Fuji Eterna 250D（低反差电影青调） | Ilford HP5+ 400（经典黑白颗粒） |
|---|---|---|---|
| ![Kodak Portra 400](docs/samples/street_portra_400.jpg) | ![Kodak Gold 200](docs/samples/street_gold_200.jpg) | ![Fuji Eterna 250D](docs/samples/street_eterna_250d.jpg) | ![Ilford HP5+ 400](docs/samples/street_hp5_clean.jpg) |

<details>
<summary>样片渲染说明与 CC0 原图来源（点击展开）</summary>

全部样片均通过 AgXLab 仓库源码在 macOS Xcode 27 / iOS 模拟器中调用 `FilmEngine.shared.develop` 与 `ContactSheetRenderer` 原生 Metal 管线直接输出。原始底图均采用 **Wikimedia Commons CC0 1.0 公有领域**摄影作品：
- 东京涩谷夜景：[File:Shibuya night unsplash.jpg](https://commons.wikimedia.org/wiki/File%3AShibuya%20night%20unsplash.jpg)（Andre Benz，CC0）
- 海岸金色日落：[File:Gunnamatta Sunset (Unsplash).jpg](https://commons.wikimedia.org/wiki/File%3AGunnamatta%20Sunset%20%28Unsplash%29.jpg)（Arnaud Mesureur，CC0）
- 窗边暖木咖啡馆：[File:Coffee shop (Unsplash).jpg](https://commons.wikimedia.org/wiki/File%3ACoffee%20shop%20%28Unsplash%29.jpg)（Cater Yang，CC0）
- 阿姆斯特丹阳光街景：[File:Streetview Amsterdam in sunlight and shadows - free photo, Fons Heijnsbroek.jpg](https://commons.wikimedia.org/wiki/File%3AStreetview%20Amsterdam%20in%20sunlight%20and%20shadows%20-%20free%20photo%2C%20Fons%20Heijnsbroek.jpg)（Fons Heijnsbroek，CC0）

</details>

---

## 系统整体架构

AgXLab 采用全原生 Apple 框架的四层架构，直接复用 iOS 系统能力，避免携带跨平台运行时、庞大第三方 AI 模型或静态颗粒贴图库：

```mermaid
flowchart TB
    classDef ui fill:#2B2318,stroke:#EBC484,color:#F8F0E3,stroke-width:1.5px
    classDef cap fill:#182430,stroke:#58A6FF,color:#E6F1FF,stroke-width:1.5px
    classDef gpu fill:#1C2B22,stroke:#3FB950,color:#E6F9EC,stroke-width:1.5px
    classDef store fill:#271D2E,stroke:#BC8CFF,color:#F2E8FF,stroke-width:1.5px

    subgraph L1["交互层 · SwiftUI"]
        CAM_UI["统一机械取景台 (CameraView · 自适应 60/30/15 FPS)"]:::ui
        DR_UI["无损暗房编辑器 (DarkroomEditorView · 16 项工具)"]:::ui
        CAB_UI["3D 胶卷展台与全屏胶片柜 (73 款 135/120 PNG + 实时试片)"]:::ui
        LT_UI["灯箱、批量删除与空间统计 (LightTableView)"]:::ui
    end

    subgraph L2["采集、硬件按键与解码层 · AVFoundation / AVKit / Core Image"]
        AV["CameraController (传感器方向换算 · 手动快门/ISO/对焦 · iOS 27 物理光圈)"]:::cap
        CC["Apple Camera Control (AVCaptureSystemZoomSlider · ExposureSlider · EventInteraction)"]:::cap
        CI["CIRAWFilter (16-bit 线性浮点 .rgba16Float) & HEIF/JPEG 边界降采样"]:::cap
    end

    subgraph L3["物理光谱与端侧计算引擎 · Apple Metal GPU"]
        PACK["FilmPack.json (82 套 41 波段光谱数据 · 放大机光谱缓存 · GPU Buffer)"]:::gpu
        NIGHT["NightModel.h / NightWeights.h (5x5 邻域 24 隐单元残差 MLP · 默认关闭)"]:::gpu
        METAL["FilmEngine + FilmPipeline.metal (3-Pass Compute · 高分辨率分块渲染)"]:::gpu
    end

    subgraph L4["印记、导出与非破坏性存储 · Core Graphics / Photos"]
        CG["QuartzDate (矢量七段石英日期) & ContactSheetRenderer (黑边 / 分页 35mm 接触印相单)"]:::store
        STORE["非破坏性沙盒存储 (Originals / Thumbs 限额回收 / frames.json / presets.json)"]:::store
        EXP["无损导出: 系统相册 / 全分辨率 JPEG / 16-bit 归档 TIFF"]:::store
    end

    CC <--> AV
    CAM_UI <--> AV
    CAM_UI <--> CC
    AV --> METAL
    DR_UI <--> CAB_UI
    DR_UI --> CI
    LT_UI --> CI
    CI --> METAL
    PACK --> METAL
    NIGHT --> METAL
    METAL --> CAM_UI
    METAL --> DR_UI
    METAL --> CAB_UI
    METAL --> CG --> EXP
    CAM_UI --> STORE
    DR_UI --> STORE
    LT_UI --> STORE
```

| 层级 | 系统框架 | 核心职责 |
|---|---|---|
| 用户界面层 | SwiftUI | 统一取景台、滚花机械拨轮、无框 3D 135/120 胶卷展台与全屏胶片柜、暗房 16 项工具、灯箱与配方库 |
| 相机与实体按键层 | AVFoundation / AVKit | 实时视频流、传感器方向与镜像换算、手动曝光/对焦、iOS 27 物理光圈、Apple Camera Control 滑动变焦与快门事件 |
| 图像与印记层 | Core Image / Core Graphics / Photos | 16-bit 线性浮点 RAW 解码、HEIF/JPEG 预览降采样、矢量七段石英日期与胶片齿孔边框、相册与 16-bit TIFF 导出 |
| 光谱计算层 | Metal / MetalKit | 3-Pass GPU Compute 着色器、可选端侧夜景残差 MLP、41 波段光谱积分、H&D 曲线、DIR 耦合、分块渲染 |

---

## 核心原理与 Metal 3-Pass 渲染管线

传统胶片摄影会依次经历「镜头曝光 → 银盐乳剂潜影 → 化学显影（形成负片或反转片）→ 放大机穿射负片 → 相纸感光与显影」。AgXLab 将这一物理化学链路建模为可在 iPhone GPU 上运行的 **3-Pass Metal Compute 管线**：

```mermaid
flowchart TD
    classDef io fill:#2B2318,stroke:#EBC484,color:#F8F0E3,stroke-width:1.5px
    classDef p1 fill:#182430,stroke:#58A6FF,color:#E6F1FF,stroke-width:1.5px
    classDef p2 fill:#311D1D,stroke:#F85149,color:#FFEAEA,stroke-width:1.5px
    classDef p3 fill:#1C2B22,stroke:#3FB950,color:#E6F9EC,stroke-width:1.5px
    classDef dec fill:#2D2436,stroke:#D2A8FF,color:#F5ECFF,stroke-width:1.5px

    IN["输入纹理: 实时帧 (.bgra8Unorm) / HEIF / 16-bit 线性浮点 ProRAW (.rgba16Float)"]:::io

    subgraph P1["Pass 1 · agxExpose (输出 .rgba16Float 乳剂曝光场)"]
        GEO["几何校正 · 采样仿制修复 · 局部细节"]:::p1
        NN["可选端侧夜景 AI 降噪 (NightModel 5x5 残差 MLP · 仅作用于暗部 · 默认关闭)"]:::p1
        WB["线性化 · 色温白平衡 · 曝光补偿 EV"]:::p1
        MAT["3x3 胶片感光响应矩阵 (线性 RGB -> 三层乳剂曝光量)"]:::p1
        GEO --> NN --> WB --> MAT
    end

    subgraph P2["Pass 2 · 物理光晕散射 (1/4 降采样 · 像素量减少 93.75%)"]
        HE["agxHalationExtract (提取高亮溢出并软压缩 HDR 尖峰)"]:::p2
        HB["agxHalationBlurH + BlurV (可分离 17-tap 高斯扩散 · 随物理画幅缩放半径)"]:::p2
        HE --> HB
    end

    subgraph P3["Pass 3 · agxDevelopAndPrint (41 波段物理冲印与后期)"]
        HAL_ADD["H&D 曲线前叠加红层/全色反射光晕"]:::p3
        HD["128 点 H&D 感光特性曲线 (高光肩部柔和滚落 / 暗部趾部托底)"]:::p3
        DIR["DIR 化学耦合剂 (红绿蓝乳剂层间显影抑制)"]:::p3
        GRAIN["密度调制程序化银盐颗粒 (按半格 18mm / 135 / 120 / 4x5 画幅标定)"]:::p3
        BRANCH{"胶卷类型"}:::dec
        NEG["彩色/黑白负片: 41 波段透射 -> 钨丝放大机 + CMY 二向色滤镜 -> 相纸 H&D 曲线 -> 41 波段反射积分"]:::p3
        SLIDE["正片 / 反转片: 41 波段 D50 灯箱直接透射积分 -> CIE XYZ"]:::p3
        GAMUT["Von Kries 白点适应 -> 线性 sRGB -> 感知色域平滑压缩"]:::p3
        POST["后期调色 (曲线 / 8 色混色 / 三轮分级 / 多层蒙版) + 0-100% 风格强度混合"]:::p3

        HAL_ADD --> HD --> DIR --> GRAIN --> BRANCH
        BRANCH -->|"负片"| NEG --> GAMUT
        BRANCH -->|"反转片"| SLIDE --> GAMUT
        GAMUT --> POST
    end

    OUT["输出: 实时取景 / 暗房预览 / 分块全分辨率 JPEG / 16-bit 无损 TIFF (.rgba16Unorm)"]:::io

    IN --> GEO
    MAT --> HE
    MAT --> HAL_ADD
    HB --> HAL_ADD
    POST --> OUT
```

### 1. 41 波段光谱与“近似物理模拟”的科学边界

| 波长区间 | 对应可见光 | 在物理管线中的作用 |
|---|---|---|
| 380–450 nm | 紫 / 蓝光 | 决定黄染料层吸收、冷调暗部与天空深浅 |
| 460–560 nm | 青 / 绿光 | 决定品红染料层吸收、植物翠绿与人像肤色过渡 |
| 570–780 nm | 橙 / 红 / 深红光 | 决定青染料层吸收、暖阳质感与无防光晕片基的红色光晕 |

> **客观技术边界**：iPhone 摄像头本身并非 41 波段高光谱传感器。AgXLab 在 Pass 1 通过预计算的 3×3 感光响应矩阵将线性 RGB 估算为三层乳剂曝光量，再在 Pass 3 的染料透射、放大机 CMY 滤光与相纸印相阶段执行真正的 41 波段光谱积分，因此属于**基于实测光谱数据的近似物理模拟**。

### 2. H&D 特性曲线与胶片高光质感

每款胶卷保存了 **128 个采样点 × 3 通道**的 Hurter-Driffield（H&D）感光特性曲线，用非线性密度响应塑造胶片特有的高光滚落与暗部氛围：

```text
胶片染料密度 (D)
  ↑
  │                         ─────────  高光肩部 (柔和压缩，不易死白)
  │                     ────
  │                  ───
  │               ───    中间调线性区 (决定反差与肤色阶调)
  │            ───
  │         ───
  │   ──────   暗部趾部 (柔和托底，保留暗部层次)
  └───────────────────────────────────→ 对数曝光量 (log10 E)
```

### 3. 端侧夜景 AI 降噪与物理光晕 / 银盐颗粒

- **银盐颗粒（Grain）**：零静态颗粒贴图，由 GPU 结合像素密度、胶卷默认颗粒度、物理底片画幅（18mm / 135 / 120 / 4×5）与多频高斯噪声实时调制。
- **光学光晕（Halation）**：在 **H&D 曲线之前** 提取高光溢出并经 1/4 降采样 17-tap 高斯扩散回注曝光场，还原 CineStill 800T 等无防光晕胶卷的标志性红晕。
- **端侧夜景 AI 降噪（默认关闭）**：采用在平方根方差稳定域中运行的单通道残差 MLP（`App/Engine/NightModel.h` + `NightWeights.h`），提取 5×5 邻域 24 维对称差值与方向纹理特征，经 24 个隐藏单元在 **胶片曝光与颗粒之前** 由 Metal 本地推理。权重由 `scripts/train_night.py` 基于程序合成的边缘、点光源、纹理与渐变噪声训练生成（4 万合成样本测试集 sqrt 域 RMS 从 0.039 降至 0.024）；模型针对单张静态画面且尚未经真实相机噪声标定，建议从 40% 起用并放大核对暗部纹理。

---

## Apple Camera Control 实体按键交互设计

针对 iPhone 16 / 17 / 18 系列实体相机控制按键（并向下兼容 iOS 17.2+ 音量键快门），AgXLab 接入了原生 `AVCaptureSession.controls` 与 `AVCaptureEventInteraction` 状态流：

```mermaid
stateDiagram-v2
    state "取景待机 (连续自动对焦 / 实时光谱预览)" as Idle
    state "原生实体滑条激活 (ZoomSlider / ExposureSlider)" as Controls
    state "全屏控制外观 (自动淡隐冗余 HUD · KVO 实时同步焦距)" as Fullscreen
    state "按下锁焦 (.began · 中心对焦测光 · 轻震 · AE/AF 锁定)" as HalfPress
    state "快门拍摄 (.ended · 采集 ProRAW/HEIF · 恢复连续对焦)" as Capture

    [*] --> Idle
    Idle --> Controls : 轻按 / 滑动相机控制键
    Controls --> Fullscreen : 展开系统全屏控制条
    Fullscreen --> Controls : 收起控制条 (恢复 HUD)
    Controls --> Idle : 操作结束
    Idle --> HalfPress : 按下实体快门 / 音量键 (.began)
    HalfPress --> Capture : 完整按下释放 (.ended)
    HalfPress --> Idle : 取消按压 (.cancelled · 解锁不拍照)
    Capture --> Idle : 保存底片至灯箱
```

> **系统 API 边界说明**：在 iOS 公开框架中，轻按滑动变焦/切曝光由 `AVCaptureSession.controls` 原生接管，按下锁焦与全按拍摄由 `AVCaptureEventInteraction` 的 `.began` / `.ended` / `.cancelled` 阶段驱动；苹果暂未向第三方 App 公开底层独立压感数值 API。

---

## 为什么完整安装包仅 2.86 MB？

直接拆包实测最新未签名 `AgXLab.ipa`（**2.86 MB**，解压总计 **8.95 MB**）的真实体积构成：

```mermaid
pie showData
    title 最新 AgXLab.ipa 压缩体积分布（KB，总计 2.86 MB）
    "Swift 主程序二进制" : 1332.9
    "73 款 3D 135/120 胶卷罐 PNG" : 896.8
    "图标与 Asset Catalog" : 519.2
    "82 套 41 波段光谱档案" : 121.1
    "Metal GPU 着色器 (含夜景模型)" : 42.1
    "配置与元数据" : 1.1
```

| 组成部分（最新实测） | 未压缩体积 | IPA 压缩体积 | 设计说明 |
|---|---:|---:|---|
| Swift 主程序二进制 | 7,196.3 KB | 1,332.9 KB | 全套相机、暗房、胶片柜与灯箱，零第三方库 |
| 73 款 3D 胶卷罐（`Cartridges/*.png`） | 919.3 KB | 896.8 KB | 51 款 135 金属暗盒 + 22 款 120 纸卷，平均每款仅 **12.3 KB** |
| 图标与 Asset Catalog | 554.4 KB | 519.2 KB | AppIcon 等系统图标资产 |
| 82 套光谱档案（`FilmPack.json`） | 409.5 KB | 121.1 KB | 平均每套压缩仅 **1.5 KB**，全参数化表达 |
| Metal 着色器（`default.metallib`） | 83.4 KB | 42.1 KB | 含 3-Pass 物理光谱管线 + 端侧夜景残差 MLP |
| 其他配置与元数据 | 1.7 KB | 1.1 KB | `Info.plist` 等 |
| **总计** | **8.95 MB** | **2.86 MB** | 比此前 33 张旧实拍版（4.48 MB）**反降 1.62 MB** 且实现 73 款全覆盖 |

---

## 内存治理、分块渲染与存储结构

**安装包仅 2.86 MB，不代表运行时只需 2.86 MB 内存。** `.rgba16Float` 每像素占 8 Bytes，单张 4800 万像素未压缩浮点纹理理论体积达 **384 MB**。AgXLab 通过四级管线治理控制移动端内存与发热：

```mermaid
flowchart LR
    classDef raw fill:#311D1D,stroke:#F85149,color:#FFEAEA,stroke-width:1.5px
    classDef fast fill:#182430,stroke:#58A6FF,color:#E6F1FF,stroke-width:1.5px
    classDef tile fill:#1C2B22,stroke:#3FB950,color:#E6F9EC,stroke-width:1.5px
    classDef out fill:#2B2318,stroke:#EBC484,color:#F8F0E3,stroke-width:1.5px

    RAW["原始底片: 如 48MP ProRAW (单张浮点纹理 384 MB)"]:::raw
    PREV["暗房预览 / 胶片柜试片: 解码阶段边界降采样 (1400px 长边 · 计算量降低约 97%)"]:::fast
    HAL["实时调节参数: 仅更新轻量 JSON 配方 + 光晕 1/4 降采样 (减少 93.75% 像素)"]:::fast
    TILE["全分辨率导出: 大图自动分块渲染 (Tiled Rendering) 压低峰值内存"]:::tile
    OUT_FILE["输出: 系统相册 / 全分辨率 JPEG / 16-bit 无损 TIFF"]:::out

    RAW --> PREV --> HAL --> TILE --> OUT_FILE
    RAW -.->|"导出时回读原图"| TILE
```

### 纹理缓冲区与算力参考

| 项目 | 理论估算 / 工程机制 |
|---|---|
| 1080P 实时取景缓冲区 | 约 35 MB（复用 `liveExpTex` / `liveHalA` / `liveHalB` GPU 纹理池） |
| 1400px 长边 RAW 暗房预览 | 约 30–40 MB（HEIF/JPEG 解码阶段同步实施边界降采样） |
| 4800 万像素全尺寸导出 | 采用 **高分辨率分块渲染** 降低峰值占用（无接缝单测已覆盖，真机峰值待 Instruments 实测） |
| 实时取景算力与温控 | 1080P@60FPS 负片印相每秒约涉及 **102 亿次**波段采样迭代；已接入自适应帧率：常规 **60 FPS**，低电量/升温/开启夜景模型降至 **30 FPS**，极端热状态降至 **15 FPS** |

### 非破坏性沙盒存储结构

```text
App Sandbox / Documents / AgXLab
├── Originals/       拍摄或导入的原始底片 (HEIF / ProRAW DNG)
├── Thumbs/          灯箱缩略图缓存 (带内存上限与自动回收)
├── frames.json      每张底片的元数据与非破坏性 DevelopRecipe
└── presets.json     内置与用户收藏的暗房配方库
```

- 按单张 HEIF 约 5 MB、ProRAW 约 75 MB 估算，100 张底片分别约占 **500 MB** 与 **7.5 GB**。
- 灯箱内置空间占用统计、全选与按数量确认批量删除；删除范围仅限应用沙盒内副本与调色记录，**不影响系统相册**（应用内直接拍摄的底片可能仅此一份，删除前请先导出或备份）。

---

## 核心功能与光谱档案清单

### 相机与暗房核心能力
- **统一相机界面**：左上角切换画幅比例（`3:2` / `4:3` / `6×6` / `6:7` / `7:6` / `65:24`）与底片规格（半格 18mm / 135 / 120 / 4×5）；右上角独立闪光灯与「配方」入口；取景器下紧接曝光补偿拨轮 / 手动控制条（快门、ISO、对焦与 iOS 27 按镜头能力开放的物理光圈），快门上方为焦距栏与切镜头，右下角快门旁为 3D 迷你胶卷罐换卷入口。
- **传感器方向与日期印记**：前置取景、拍照与点按对焦坐标按镜头方向与镜像状态统一换算；支持琥珀色七段石英日期取景预览与成片印记（导入照片优先读取 EXIF 原始拍摄日期）。
- **无损暗房与全屏胶片柜**：底栏工具前三项为 **胶卷、风格化、光线**，其后依次为 **配方、相纸、放大机、曲线、混色、分级、效果、细节（含夜景 AI 降噪）、蒙版、仿制、几何、光学、画幅**；支持固定胶卷中文说明、无框 3D 胶卷展台左右滑选、上滑进入全屏胶片柜查看当前照片实时试片。
- **导出与灯箱**：支持长按对比原图、双指放大镜、RGB 直方图、多步撤销/重做、灯箱批量复制/粘贴/撤销配方、分页 35mm 齿孔接触印相单；支持保存到相册、全分辨率 JPEG（含日期与可选胶片黑边）以及 **16-bit 无损归档 TIFF**（不叠印日期与边框）。

### 82 套物理光谱档案、三套成像模式与 20 套内置配方
- **73 款胶卷**（支持按名称、色调、拍摄场景与 ISO 搜索）：
  - **彩色负片**：Kodak Portra 160 / 400 / 800（含 +1/+2 迫冲与经典 400NC / 400VC）、Gold 200、Ultramax 400、Ektar 100、Kodacolor 100、Aerocolor 2460、Fuji Pro 400H、Reala Ace、Reala 100、Pro 160NS / 160C / 160S / 800Z、C200、X-TRA 400、Superia 200 / 1600、Agfa Portrait XPS 160、Konica Pro 160、Lomo 100 等。
  - **电影胶卷**：CineStill 800T / 400D、Kodak Vision3 50D / 200T / 250D / 500T、EXR 100T、Verita 200D、Fuji Eterna 250 / 250D / 400 / 500 / Vivid 160 / 250D / 500、Reala 500D、F64D。
  - **正片 / 反转片**：Fuji Velvia 50 / 100 / 100F、Provia 100F / 400F / 400X、Astia 100F、Sensia 100 / 200 / 400、Kodak Ektachrome E100、Kodachrome 25 / 64 / 200、Agfachrome 50 / 100 / 200。
  - **黑白胶卷**：Ilford HP5+ 400、FP4+ 125、Delta 3200、Kodak Tri-X 400、T-Max 100、Fuji Neopan Acros II。
  - **实验 / 特效卷**：Harman Phoenix 200、Kodak Aerochrome 1443 红外彩卷、LomoChrome Metropolis、LomoChrome Turquoise。
- **9 款物理相纸**：柯达 Portra Endura / Endura Premier / Supra Endura / Ultra Endura / Ektacolor Edge / 2383 & 2393 电影拷贝、富士 Crystal Archive II、伊尔福 Multigrade IV RC。
- **三套独立成像模式**（适配全部 73 款胶卷，暗房「光线」与「相纸」一键切换）：
  - **暗房印相（Darkroom Print）**：传统钨丝放大机 + 二向色 CMY 滤镜 + 9 款真实 RA-4 / 黑白相纸物理印相。
  - **现代扫描（Negative Scan）**：模拟 Frontier / Noritsu 41 波段光学底片扫描转正，跳过高反差相纸双 S 曲线，专为手机 HEIC/JPEG 压缩照片保留完整负片宽容度、自然草木绿与不发灰的天空晚霞。
  - **现代晴光（Modern Film）**：41 波段光学底片扫描结合边缘保护暗房局域宽容度（Dodge & Burn），兼顾晴天轻盈通透、日落蓝粉晚霞色分离与暗部树林/建筑细节。
- **20 套内置配方**：Lumi 400 · 轻盈柔光、现代晴光 · 扫描 400、现代扫描 · Portra 400、自然晴光 · 宽容度 400、澄空落日 · 晴蓝高动态、晴日空气 · 高动态 400、奶油晴空 · 明亮人像、夏木晴朗 · 通透风光、窗边柔光、午后金黄、雨后青绿、蓝调时刻、雪山晴空、老相册、银灰建筑、影院宽银幕、暖灯餐桌、霓虹夜拍 800T、日系空气感 400H、街头硬调 HP5+（全套默认无强制裁切，升级保留既有收藏）。

---

## 工程演进状态

| 优先级 | 优化方向 | 当前状态 |
|---|---|---|
| **S** | 4800 万像素高分辨率分块渲染 | 已实现（含接缝单元测试；真机峰值待实测） |
| **S** | 灯箱缩略图缓存上限与自动回收 | 已实现 |
| **S** | HEIF/JPEG 解码阶段边界降采样 | 已实现 |
| **A** | 自适应 60/30/15 FPS 与热状态监控 | 已实现（真机温控表现待实测） |
| **A** | Apple Camera Control 实体按键滑动变焦与锁焦拍照 | 已实现（真机电容行程待实测） |
| **A** | 73 款统一 3D 135/120 胶卷罐资产瘦身 | 已实现（仅 897 KB，IPA 从 4.48 MB 降至 2.86 MB） |
| **A** | 放大机光谱缓存与预计算映射加速 | 放大机滤光光谱已缓存；更深层预计算映射持续优化中 |
| **A** | 系统相册引用与防重复存储 | 计划中（进一步减少导入原图重复占用磁盘） |
| **B** | 内置性能诊断面板 | 计划中（真机实时观测 FPS、内存与渲染耗时） |

---

## 下载与安装

前往 [Releases](https://github.com/MOYUNXUAN4/AgXLab/releases)（或 [Actions 最新构建产物](https://github.com/MOYUNXUAN4/AgXLab/actions)）下载未签名 `AgXLab.ipa`，通过 **iloader / SideStore / AltStore / LiveContainer** 自签安装至 iPhone（最低部署目标 iOS 17.0；Camera Control 滑动控制需 iOS 18+ 及对应机型；物理光圈调节需 iOS 27 及支持可调光圈的镜头硬件）。

## 从源码构建、测试与资产复现

本项目无第三方 Swift 包依赖，使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 由 `project.yml` 生成工程：

```bash
brew install xcodegen
xcodegen generate

# 在 iOS 模拟器上运行全部单元测试
xcodebuild test \
  -project AgXLab.xcodeproj \
  -scheme AgXLab \
  -destination "platform=iOS Simulator,name=iPhone 18 Pro Max" \
  CODE_SIGNING_ALLOWED=NO
```

仓库内全部数据、3D 胶卷罐、图标与夜景模型均可独立复现：

```bash
# 1. 从本地上游光谱档案目录重新打包 App/Resources/FilmPack.json（需要 numpy）
python3 scripts/pack_profiles.py --upstream-dir /path/to/profiles --upstream-dir /path/to/extra_profiles

# 2. 重新生成全部 73 款 3D 135/120 胶卷罐 PNG（需要 Pillow、numpy）
python3 scripts/generate_cartridges.py

# 3. 重新生成 1024x1024 AppIcon.png（需要 Pillow）
python3 scripts/make_icon.py

# 4. 使用 CPU 版 PyTorch 重新训练并导出 App/Engine/NightWeights.h
python3 scripts/train_night.py
```

## 仓库结构

- `App/Camera/`：统一取景台、传感器方向修正、独立闪光灯、手动曝光/对焦/iOS 27 光圈、Apple Camera Control 与自适应帧率 Metal 取景器
- `App/Darkroom/`：灯箱、暗房编辑器、无框 3D 胶卷展台与全屏胶片柜、风格强度、曲线/混色/分级、蒙版、仿制与机械拨轮
- `App/Engine/`：41 波段 Metal 计算管线与分块渲染（`FilmPipeline.metal` / `FilmEngine.swift`）、端侧夜景模型（`NightModel.h` / `NightWeights.h`）、七段石英日期与分页接触印相单
- `App/Models/`：配方模型、三套成像模式、73+9 光谱数据加载、中文指南、20 套内置配方与灯箱存储管理
- `App/Resources/`：光谱数据包 `FilmPack.json`、73 款 3D 胶卷罐 `Cartridges/*.png` 与 `Assets.xcassets`
- `docs/samples/`：AgXLab Metal 直出对比样片、35mm 接触印相单、新版界面实景图与 3D 胶卷图鉴
- `Tests/`：`AgXLabTests.swift` 与 `WorkflowTests.swift`（21 项单元测试）
- `scripts/`：光谱打包 `pack_profiles.py`、3D 胶卷罐生成 `generate_cartridges.py`（含 `assets/` 3D 母版）、图标生成 `make_icon.py` 与夜景模型训练 `train_night.py`

## 开源许可与数据来源

- **应用与着色器源码**：[GNU General Public License v3.0 (GPL-3.0)](LICENSE)
- **82 套物理光谱胶卷与相纸数据**：**CC BY-SA 4.0** / **GPL-3.0**，完整上游来源、复现说明与商标声明详见 [ATTRIBUTION.md](ATTRIBUTION.md)
