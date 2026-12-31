# AgXLab — 开源 iOS 物理光谱胶片相机与数字暗房（v1.6.0）

**AgXLab** 是一款面向 iPhone 的简体中文原生 SwiftUI + Apple Metal 胶片相机与无损数字暗房。应用直接在 Apple Metal GPU 上执行 **41 波段（380–780 nm）真实银盐乳剂物理计算**——覆盖 H&D 特性曲线、光谱染料透射率、DIR 化学耦合剂、物理光学光晕、密度调制银盐颗粒、CMY 二向色放大机印相、感知色域平滑压缩与端侧轻量夜景残差降噪。拒绝 LUT 套壳，零第三方 SDK，永久免费开源。

![AgXLab 35mm 接触印相单实拍冲印示例](docs/samples/contact_sheet.jpg)
*▲ 由 AgXLab 原生 Apple Metal 41 波段物理引擎与 `ContactSheetRenderer` 直接冲印生成的 35mm 齿孔接触印相单（依次为 CineStill 800T · Fuji Velvia 50 · Fuji Reala Ace · Ilford HP5+ 400）*

---

## 胶片柜实物照片

内置 31 张实物照片，覆盖 33 个档案（Portra 800 迫冲共用同一卷）。用「只看实拍」筛选，点「看实物」查看大图、作者与许可。其余档案仍有当前照片的试片，点「补实拍」可选自己的封面，保存在本机。照片来源与许可见 [署名清单](ATTRIBUTION.md#film-cabinet-product-photographs)。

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

| 维度 | AgXLab 现状 |
|---|---|
| 极简原生体积 | v1.5.0 未签名 IPA 实测 **1.77 MB**（解压 **6.85 MB**）；v1.6.0 新增 31 张胶卷实物照及轻量夜景模型 |
| 物理光谱档案 | **73 款胶卷 + 9 款相纸**（共 82 套，压缩后仅 124 KB，均附中文指南） |
| 配方与胶片柜 | **12 套内置配方** + SwiftUI 胶卷实物照 + 上滑全屏胶片柜（基于当前照片实时生成试片） |
| 光谱采样网格 | **41 波段**（380–780 nm，10 nm 间隔）与 **128 点 × 3 通道** H&D 曲线 |
| RAW 与高分辨率管线 | 原生 **16-bit 线性浮点**（`.rgba16Float`）ProRAW DNG + 大图分块渲染 + 解码内存边界控制 |
| 运行与隐私 | 100% 设备端本地 GPU 离线计算，无广告、无订阅、无第三方追踪 SDK |
| 开源许可 | 应用与着色器源码 **GPL-3.0** / 光谱数据 **CC BY-SA 4.0** & **GPL-3.0** |

> [!NOTE]
> **验证范围说明**：构建及 iPhone 18 Pro Max 模拟器测试记录见 [GitHub Actions](https://github.com/MOYUNXUAN4/AgXLab/actions)（当前包含 21 项单元测试）。**真实 iPhone 硬件上的前后摄方向、iOS 27 物理光圈收放、热状态降帧、夜景实拍细节与 4800 万像素导出内存峰值仍需在实机上验证。**

---

## 系统整体架构

AgXLab 采用全原生 Apple 框架的四层架构，直接复用 iOS 系统能力，避免携带跨平台运行时、庞大 AI 模型或静态纹理贴图库：

```mermaid
flowchart TB
    subgraph UI["交互层 · SwiftUI"]
        CAM_UI["统一机械取景台 (CameraView · 自适应 60/30/15 FPS)"]
        DR_UI["无损暗房编辑器 (DarkroomEditorView · 16 项工具)"]
        CAB_UI["胶卷实物照与全屏胶片柜 (FilmCabinetView / FilmCartridge)"]
        LT_UI["灯箱、批量删除与空间统计 (LightTableView)"]
    end

    subgraph CAPTURE["采集与解码层 · AVFoundation / Core Image"]
        AV["CameraController (传感器方向换算 · 手动快门/ISO/对焦 · iOS 27 物理光圈)"]
        CI["CIRAWFilter (16-bit 线性浮点 .rgba16Float) & 边界降采样解码"]
    end

    subgraph ENGINE["物理光谱计算引擎 · Apple Metal GPU"]
        PACK["FilmPack.json (82 套 41 波段光谱参数 · GPU Buffer 缓存)"]
        NIGHT["NightModel.h / NightWeights.h (5x5 邻域 24 隐单元残差 MLP · 默认关闭)"]
        METAL["FilmEngine + FilmPipeline.metal (3-Pass Compute · 大图分块渲染)"]
    end

    subgraph OUTPUT["印记、导出与持久化 · Core Graphics / Photos"]
        CG["QuartzDate (矢量七段石英日期) & ContactSheetRenderer (黑边 / 分页 35mm 接触印相单)"]
        STORE["非破坏性沙盒存储 (Originals / Thumbs 限额回收 / frames.json / presets.json)"]
        EXP["导出: 系统相册 / 全分辨率 JPEG / 16-bit 无损归档 TIFF"]
    end

    CAM_UI --> AV
    AV --> METAL
    DR_UI --> CAB_UI
    DR_UI --> CI
    LT_UI --> CI
    CI --> METAL
    PACK --> METAL
    NIGHT --> METAL
    METAL --> CAM_UI
    METAL --> DR_UI
    METAL --> CAB_UI
    METAL --> CG
    CG --> EXP
    CAM_UI --> STORE
    DR_UI --> STORE
    LT_UI --> STORE
```

| 层级 | 系统框架 | 核心职责 |
|---|---|---|
| 用户界面层 | SwiftUI | 统一取景台、滚花机械拨轮、胶卷实物照与全屏胶片柜、暗房 16 项工具、灯箱与配方库 |
| 相机控制层 | AVFoundation | 实时视频流、前后摄传感器旋转与镜像换算、手动曝光/对焦、iOS 27 物理光圈、ProRAW/HEIF 拍摄 |
| 图像与印记层 | Core Image / Core Graphics / Photos | 16-bit 浮点 RAW 解码、HEIF/JPEG 预览降采样、数学坐标绘制七段石英日期与胶片齿孔边框、相册/TIFF 导出 |
| 光谱计算层 | Metal / MetalKit | 3-Pass GPU Compute 着色器、可选端侧夜景残差 MLP、41 波段光谱积分、H&D 曲线、DIR 耦合、分块渲染 |

---

## 核心原理与 Metal 3-Pass 渲染管线

传统胶片摄影经历「镜头曝光 → 银盐乳剂潜影 → 化学显影（形成负片/反转片）→ 放大机穿射负片 → 相纸感光与显影」。AgXLab 将这一物理化学过程建模为可在 iPhone GPU 上运行的 **3-Pass Metal Compute 管线**：

```mermaid
flowchart TD
    IN["输入: 实时相机帧 / HEIF / 16-bit 线性浮点 ProRAW (.rgba16Float)"]

    subgraph P1["Pass 1 · agxExpose (曝光前处理与乳剂感光)"]
        GEO["几何校正 · 采样仿制修复 · 细节处理"]
        NN["可选端侧夜景 AI 降噪 (NightModel 5x5 残差 MLP · 仅作用于暗部 · 默认关闭)"]
        WB["线性化 · 色温白平衡 · 曝光补偿 EV"]
        MAT["3x3 胶片感光响应矩阵 (线性 RGB -> 三层乳剂曝光量)"]
        GEO --> NN --> WB --> MAT
    end

    subgraph P2["Pass 2 · 物理光晕散射 (1/4 降采样 · 像素量减少 93.75%)"]
        HE["agxHalationExtract (提取高亮溢出并软压缩 HDR)"]
        HB["agxHalationBlurH + agxHalationBlurV (17-tap 高斯扩散 · 随物理画幅缩放半径)"]
        HE --> HB
    end

    subgraph P3["Pass 3 · agxDevelopAndPrint (41 波段物理冲印与后期)"]
        HAL_ADD["H&D 前叠加反射光晕"]
        HD["128 点 H&D 感光特性曲线 (高光肩部 / 暗部趾部)"]
        DIR["DIR 化学耦合剂 (红绿蓝乳剂层间显影抑制)"]
        GRAIN["密度调制程序化银盐颗粒 (随 18mm/135/120/4x5 画幅缩放)"]
        BRANCH{"胶卷类型"}
        NEG["彩色/黑白负片: 41 波段透射 -> 钨丝放大机 + CMY 二向色滤镜 -> 相纸 H&D 曲线 -> 41 波段反射积分"]
        SLIDE["正片 / 反转片: 41 波段 D50 灯箱直接透射积分 -> CIE XYZ"]
        GAMUT["Von Kries 白点适应 -> 线性 sRGB -> 感知色域平滑压缩"]
        POST["后期调色 (曲线 / 8 色混色 / 三轮分级 / 多层局部蒙版) + 0-100% 风格强度混合"]

        HAL_ADD --> HD --> DIR --> GRAIN --> BRANCH
        BRANCH -->|负片| NEG --> GAMUT
        BRANCH -->|反转片| SLIDE --> GAMUT
        GAMUT --> POST
    end

    OUT["输出: 实时取景 / 试片预览 / 大图分块导出 (JPEG / 16-bit 无损 TIFF)"]

    IN --> GEO
    MAT --> HE
    MAT --> HAL_ADD
    HB --> HAL_ADD
    POST --> OUT
```

### 1. 41 波段光谱与“近似物理模拟”的科学边界

普通数字图像仅记录 R / G / B 三个通道，而 AgXLab 为每套胶卷与相纸保存了 **380 nm 到 780 nm、每 10 nm 一个采样点、共 41 个波段**的染料吸收密度与光谱灵敏度数据：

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

### 3. 程序化银盐颗粒、物理光晕与端侧夜景降噪

- **银盐颗粒（Grain）**：零静态贴图，由 GPU 结合像素密度、胶卷特性、物理底片画幅（半格 18mm / 135 / 120 / 4×5）与多频高斯噪声实时调制。
- **光学光晕（Halation）**：在 **H&D 曲线之前** 提取高光溢出并经 1/4 降采样可分离 17-tap 高斯扩散，再按红层强散射权重回注曝光场，还原 CineStill 800T 等无防光晕胶卷的标志性红晕。
- **端侧夜景 AI 降噪（v1.6.0 新增，默认关闭）**：采用在平方根方差稳定域中运行的单通道残差 MLP（`App/Engine/NightModel.h` + `NightWeights.h`），提取 5×5 邻域的 24 维对称差值与方向纹理特征、经 24 个隐藏单元在 **胶片曝光与颗粒之前** 由 Metal 本地推理。权重由 `scripts/train_night.py` 基于程序合成的边缘、点光源、纹理与渐变噪声训练生成（4 万合成样本测试集 sqrt 域 RMS 从 0.039 降至 0.024）；模型面向单张静态画面且尚未经真实相机噪声标定，建议从 40% 强度起用并放大检查暗部细节，强度过高可能抹去纹理。

---

## 为什么安装包可以控制在极简体积？

直接拆包实测 `v1.5.0` 未签名 `AgXLab.ipa`，体积构成如下（`v1.6.0` 在此基础上新增实物照片、胶片柜代码与夜景模型，依然保持极简原生体量）：

| 组成部分（v1.5.0 实测基准） | 未压缩体积 | IPA 内压缩体积 | 说明 |
|---|---:|---:|---|
| Swift 主程序二进制 | 5.79 MB | 1.08 MB | 全部相机、暗房、灯箱逻辑，零第三方依赖 |
| 图标及 Asset Catalog | 521.7 KB | 485.8 KB | 甚至比全部 82 套光谱档案压缩后还大 |
| 82 套胶卷与相纸数据（`FilmPack.json`） | 419.3 KB | 124.0 KB | 平均每套未压缩约 5.1 KB，**压缩后仅约 1.5 KB** |
| Metal GPU 着色器（`default.metallib`） | 71.2 KB | 31.3 KB | 全部 3-Pass 物理光谱计算与后期调色核 |
| 配置与附属资源 | 约 48 KB | 约 47 KB | `Info.plist` 等元数据 |
| **总计** | **6.85 MB** | **1.77 MB** | 无第三方 SDK、AI 大模型、静态颗粒贴图或字体文件 |

核心原因：
1. **胶卷本质是一组紧凑的物理参数**：仅存储感光矩阵、41 波段染料光谱、128 点 H&D 曲线与相纸校准系数，而非动辄数十 MB 的 LUT 与贴图。
2. **全面复用 iOS 原生框架**：UI、相机、GPU 计算、RAW 解码与相册均由苹果系统框架提供。
3. **矢量数学绘制**：七段石英日期（`QuartzDate.swift`）、胶卷实物照（`FilmCartridge.swift`）与胶片黑边齿孔均由代码直接绘制，无需嵌入字体或大量位图资源。

---

## 内存治理、分块渲染与存储结构

**安装包极小不代表运行时内存占用同样微小。** `.rgba16Float` 浮点纹理每像素占 8 Bytes，单张 4800 万像素未压缩浮点纹理理论体积达 384 MB。为兼顾手机端流畅交互与高分辨率无损导出，AgXLab 构建了分层内存与算力控制机制：

```mermaid
flowchart LR
    RAW["原始底片 (如 48MP ProRAW · 单张纹理 384 MB)"]
    PREV["暗房预览 / 胶片柜试片: 解码边界降采样 (如 1400px 长边 · 计算量降低约 97%)"]
    EDIT["实时调节参数 (仅更新轻量 JSON 配方 · 光晕 1/4 降采样省 93.75% 像素)"]
    TILE["全分辨率导出: 大图自动分块渲染 (Tiled Rendering) 压低内存峰值"]
    OUT_FILE["输出相册 / 全分辨率 JPEG / 16-bit 无损归档 TIFF"]

    RAW --> PREV --> EDIT --> TILE --> OUT_FILE
    RAW -.-> TILE
```

### 主要纹理与算力参考

| 项目 | 理论估算 / 设计机制 |
|---|---|
| 1080P 实时取景缓冲区 | 约 35 MB（复用 `liveExpTex` / `liveHalA` / `liveHalB` 纹理池） |
| 1400px 长边 RAW 暗房预览 | 约 30–40 MB（HEIF/JPEG 解码阶段亦已实施边界降采样） |
| 4800 万像素单张未压缩 `.rgba16Float` | 理论 384 MB；全尺寸导出已采用 **分块渲染** 以降低单次峰值占用（真机峰值待 Instruments 实测） |
| 实时取景算力与自适应帧率 | 1080P@60FPS 负片印相每秒约涉及 **102 亿次**波段采样迭代；v1.6.0 已接入自适应帧率：常规目标 **60 FPS**，低电量、升温或开启夜景神经网络时降至 **30 FPS**，极端热状态降至 **15 FPS** |

### 非破坏性沙盒存储与清理

```text
App Sandbox / Documents / AgXLab
├── Originals/       拍摄或导入的原始底片 (HEIF / ProRAW DNG)
├── Thumbs/          灯箱缩略图缓存 (带内存缓存上限与自动回收)
├── frames.json      每张底片的元数据与非破坏性 DevelopRecipe
└── presets.json     内置与用户收藏的暗房配方库
```

- 按单张 HEIF 约 5 MB、ProRAW 约 75 MB 估算，100 张底片分别约占 **500 MB** 与 **7.5 GB**。
- **灯箱存储管理（v1.6.0）**：支持查看灯箱空间占用、全选与按数量确认批量删除；删除范围仅限 AgXLab 应用沙盒内的底片、缩略图和调色记录，**不影响系统相册**（应用内拍摄的底片可能仅此一份，删除前请先导出或备份）。

---

## v1.6.0 使用指南与核心功能

### v1.6.0 新增亮点
- **胶卷与全屏胶片柜**：暗房中左右滑动胶卷实物照换卷，胶卷中文说明固定在上方不被遮挡；向上滑动或轻点胶片柜可进入全屏胶片柜浏览全部 73 款，卷筒由 SwiftUI 绘制，每张试片均来自当前照片的本地实时渲染。
- **细节 → 夜景 AI 降噪**：默认关闭；建议从 40% 开始并放大核对暗部纹理。若画面仍有颗粒，可在「光学」面板调低胶片颗粒；风格化强度为 0% 时保持原图。
- **灯箱批量管理与分页印相单**：支持全选、空间占用显示、按数量确认批量删除，以及分页 35mm 接触印相单。
- **性能与石英日期**：新增自适应 60/30/15 FPS 热状态与电量帧率调节、大图分块渲染、缩略图内存回收；七段石英日期微调为更紧凑的数字比例与横向散开的琥珀橙光晕。

### 相机与统一取景
- **统一取景台**：取消多机身切换，左上角统一选择画幅比例（`3:2` / `4:3` / `6×6` / `6:7` / `7:6` / `65:24`）与物理底片规格（半格 18mm / 135 / 120 / 4×5）。
- **传感器方向修正**：前置取景、拍照与点按对焦坐标均按当前镜头方向与镜像状态统一换算。
- **手动专业控制**：点击 `A 自动` 切换 `M 手动`（后置切至物理主摄），支持手动 **快门、ISO、对焦** 与光圈读数；在 **iOS 27 及以上系统**，仅当当前镜头与格式支持时开放物理光圈调节。手动曝光关闭闪光灯并优先使用锁定参数。
- **ProRAW 与石英日期**：支持 Apple ProRAW（DNG）与 HEIF；支持琥珀色七段石英日期实时预览，导入照片优先读取 EXIF 原始拍摄日期。

### 82 套物理光谱档案与 12 套内置配方
- **73 款胶卷**（支持按名称、色调、拍摄场景与 ISO 搜索）：
  - **彩色负片**：Kodak Portra 160 / 400 / 800（含 +1/+2 迫冲与经典 400NC / 400VC）、Gold 200、Ultramax 400、Ektar 100、Kodacolor 100、Aerocolor 2460、Fuji Pro 400H、Reala Ace、Reala 100、Pro 160NS / 160C / 160S / 800Z、C200、X-TRA 400、Superia 200 / 1600、Agfa Portrait XPS 160、Konica Pro 160、Lomo 100 等。
  - **电影胶卷**：CineStill 800T / 400D、Kodak Vision3 50D / 200T / 250D / 500T、EXR 100T、Verita 200D、Fuji Eterna 250 / 250D / 400 / 500 / Vivid 160 / 250D / 500、Reala 500D、F64D。
  - **正片 / 反转片**：Fuji Velvia 50 / 100 / 100F、Provia 100F / 400F / 400X、Astia 100F、Sensia 100 / 200 / 400、Kodak Ektachrome E100、Kodachrome 25 / 64 / 200、Agfachrome 50 / 100 / 200。
  - **黑白胶卷**：Ilford HP5+ 400、FP4+ 125、Delta 3200、Kodak Tri-X 400、T-Max 100、Fuji Neopan Acros II。
  - **实验 / 特效卷**：Harman Phoenix 200、Kodak Aerochrome 1443 红外彩卷、LomoChrome Metropolis、LomoChrome Turquoise。
- **9 款物理相纸**：柯达 Portra Endura / Endura Premier / Supra Endura / Ultra Endura / Ektacolor Edge / 2383 & 2393 电影拷贝、富士 Crystal Archive II、伊尔福 Multigrade IV RC。
- **12 套内置配方**：窗边柔光、午后金黄、雨后青绿、蓝调时刻、雪山晴空、老相册、银灰建筑、影院宽银幕、暖灯餐桌、霓虹夜拍 800T、日系空气感 400H、街头硬调 HP5+（升级保留既有收藏）。

### 暗房工具排序与后期能力
- 暗房底栏前三项为 **胶卷、风格化、光线**，其后依次为 **配方、相纸、放大机、曲线、混色、分级、效果、细节、蒙版、仿制、几何、光学、画幅**。
- 支持 `0–100%` 风格强度混合、中性底色、RGB/单通道曲线、8 色混色、三轮分级、多层径向/线性蒙版、采样仿制修复、水平与透视几何校正、长按对比原图、双指放大镜、RGB 直方图、批量复制/粘贴/撤销配方，以及相册 / JPEG / 16-bit 无损 TIFF 导出（16-bit TIFF 不叠印日期与边框）。

---

## 工程演进状态

| 优先级 | 优化方向 | 当前状态 |
|---|---|---|
| **S** | 4800 万像素高分辨率分块渲染 | 已在 v1.6.0 实现（真机内存峰值待 Instruments 实测） |
| **S** | 灯箱缩略图缓存上限与自动回收 | 已在 v1.6.0 实现 |
| **S** | HEIF/JPEG 解码阶段降采样 | 已在 v1.6.0 实现 |
| **A** | 自适应 60/30/15 FPS 与热状态监控 | 已在 v1.6.0 实现（真机温控表现待实测） |
| **A** | 放大机光谱缓存与预计算映射加速 | 放大机滤光光谱已缓存；更深层预计算映射持续优化中 |
| **A** | 系统相册引用与防重复存储 | 计划中（减少相册导入后的沙盒原图重复占用） |
| **B** | 内置性能诊断面板 | 计划中（真机实时查看 FPS、内存与渲染耗时） |

---

## 下载与安装

前往 [Releases](https://github.com/MOYUNXUAN4/AgXLab/releases) 下载最新未签名 `AgXLab.ipa`，通过 **SideStore / AltStore / LiveContainer / iloader** 等工具自签安装至 iPhone（最低部署目标 iOS 17.0；物理光圈调节需 iOS 27 及支持可调光圈的镜头硬件）。

## 从源码构建、测试与模型复现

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

仓库内脚本均可独立复现对应资产：

```bash
# 1. 从本地上游光谱档案目录重新打包 App/Resources/FilmPack.json（需要 numpy）
python3 scripts/pack_profiles.py --upstream-dir /path/to/profiles --upstream-dir /path/to/extra_profiles

# 2. 重新生成 1024x1024 AppIcon.png（需要 Pillow）
python3 scripts/make_icon.py

# 3. 使用 CPU 版 PyTorch 重新训练并导出 App/Engine/NightWeights.h
python3 scripts/train_night.py
```

## 仓库结构

- `App/Camera/`：统一取景台、传感器方向修正、手动曝光/对焦/iOS 27 光圈与自适应帧率 Metal 取景器
- `App/Darkroom/`：灯箱、暗房编辑器、胶卷实物照与全屏胶片柜、风格强度、曲线/混色/分级、蒙版、仿制与机械拨轮
- `App/Engine/`：41 波段 Metal 计算管线与分块渲染（`FilmPipeline.metal` / `FilmEngine.swift`）、端侧夜景模型（`NightModel.h` / `NightWeights.h`）、七段石英日期与分页接触印相单
- `App/Models/`：配方模型、73+9 光谱数据加载、中文指南、12 套内置配方与灯箱存储管理
- `App/Resources/`：预编译光谱数据包 `FilmPack.json` 与 `Assets.xcassets`
- `docs/samples/`：由 AgXLab Metal 引擎直出的 README 胶片对比样片与 35mm 接触印相单（原图均为 CC0）
- `Tests/`：`AgXLabTests.swift` 与 `WorkflowTests.swift`（共 21 项单元测试）
- `scripts/`：光谱打包 `pack_profiles.py`、图标生成 `make_icon.py` 与夜景模型训练 `train_night.py`

## 开源许可与数据来源

- **应用与着色器源码**：[GNU General Public License v3.0 (GPL-3.0)](LICENSE)
- **82 套物理光谱胶卷与相纸数据**：**CC BY-SA 4.0** / **GPL-3.0**，完整上游来源、复现说明与商标声明详见 [ATTRIBUTION.md](ATTRIBUTION.md)
