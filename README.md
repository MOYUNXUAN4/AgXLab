# AgXLab — 开源 iOS 物理光谱胶片相机与数字暗房（v1.6.0）

**AgXLab** 是一款面向 iPhone 的简体中文原生 SwiftUI + Apple Metal 胶片相机与无损数字暗房。应用直接在 Apple Metal GPU 上执行 **41 波段（380–780 nm）真实银盐乳剂物理计算**——覆盖 H&D 特性曲线、光谱染料透射率、DIR 化学耦合剂、物理光学光晕、密度调制银盐颗粒、CMY 二向色放大机印相与 感知色域压缩，拒绝 LUT 套壳，永久免费开源。

## v1.6.0 使用指南

- **胶卷**　左右滑动换卷，说明留在上方。向上滑动或轻点胶片柜可浏览全部 73 款。卷筒由 SwiftUI 绘制，试片来自当前照片的本地渲染。
- **细节 → 夜景 AI 降噪**　默认关闭。建议从 40% 开始，放大检查暗部纹理。若画面仍有颗粒，可到光学面板调低胶片颗粒。风格化为零时保留原图效果。
- **灯箱**　选择多张照片后确认删除。灯箱中的原始文件和调色记录会一起移除，系统相册不受影响。应用内拍摄的底片可能只有这一份，请先备份。
- **性能**　取景在正常条件下以 60 帧为目标，低电量、升温或开启神经网络时降至 30 帧，极端热状态降至 15 帧。实际帧率与内存峰值取决于设备和画幅。

### 夜景模型

模型用 5×5 邻域的对称差值和方向特征估计暗部噪声，使用 24 个隐藏单元，Metal 在胶片曝光前推理。图像留在设备上。训练集由程序生成，包含边缘、点光源、纹理、渐变及不同强度的噪声。安装 CPU 版 PyTorch 后可在仓库根目录运行 `python scripts/train_night.py` 重新生成权重。模型针对单张照片，尚未通过真实相机噪声标定，强度过高可能抹去细节。

### 验证范围

构建及模拟器测试记录见 [GitHub Actions](https://github.com/MOYUNXUAN4/AgXLab/actions)。前后摄方向、物理光圈、温控与大图内存峰值还需在真机上验证。

### 相机与统一取景
- **统一取景界面**：取消多机身切换，收敛为单一机械取景台；左上角可直接选择画幅比例（`3:2` / `4:3` / `6×6` / `6:7` / `7:6` / `65:24`）与物理底片规格（半格 18mm / 135 全画幅 / 120 中画幅 / 4×5 大画幅，物理缩放颗粒尺寸与光晕半径）。
- **传感器方向修正**：前置取景、拍照与点按对焦坐标均按当前镜头方向与镜像状态统一换算，避免自拍方向与对焦偏移。
- **手动专业控制**：点击 `A 自动` 切换 `M 手动`（后置切至物理主摄），提供手动 **快门、ISO、对焦** 与镜头光圈读数；在 **iOS 27 及以上系统**，仅当当前镜头与激活格式支持时开放物理光圈调节。手动曝光下自动关闭闪光灯并优先使用锁定参数。
- **ProRAW 与石英日期**：支持 Apple ProRAW（16-bit 线性浮点 `.rgba16Float` DNG 管线）与 HEIF 拍摄；支持琥珀色 **七段石英日期** 取景实时预览与成片印记，导入照片时优先读取 EXIF 原始拍摄日期，缺失时回退为导入日期。

### 82 套物理光谱档案与 12 套内置配方
- **73 款真实物理光谱胶卷**（全部附带简体中文说明，支持按名称、色调、拍摄场景与 ISO 搜索筛选）：
  - **彩色负片**：Kodak Portra 160 / 400 / 800（含 +1/+2 迫冲与经典 400NC / 400VC）、Gold 200、Ultramax 400、Ektar 100、Kodacolor 100、Aerocolor 2460、Fuji Pro 400H、Reala Ace、Reala 100、Pro 160NS / 160C / 160S / 800Z、C200、X-TRA 400、Superia 200 / 1600、Agfa Portrait XPS 160、Konica Pro 160、Lomo 100 等。
  - **电影胶卷**：CineStill 800T / 400D、Kodak Vision3 50D / 200T / 250D / 500T、EXR 100T、Verita 200D、Fuji Eterna 250 / 250D / 400 / 500 / Vivid 160 / 250D / 500、Reala 500D、F64D。
  - **正片 / 反转片**：Fuji Velvia 50 / 100 / 100F、Provia 100F / 400F / 400X、Astia 100F、Sensia 100 / 200 / 400、Kodak Ektachrome E100、Kodachrome 25 / 64 / 200、Agfachrome 50 / 100 / 200。
  - **黑白胶卷**：Ilford HP5+ 400、FP4+ 125、Delta 3200、Kodak Tri-X 400、T-Max 100、Fuji Neopan Acros II。
  - **实验 / 特效卷**：Harman Phoenix 200、Kodak Aerochrome 1443 红外彩卷、LomoChrome Metropolis、LomoChrome Turquoise。
- **9 款物理暗房相纸**：柯达 Portra Endura / Endura Premier / Supra Endura / Ultra Endura / Ektacolor Edge / 2383 & 2393 电影拷贝、富士 Crystal Archive II、伊尔福 Multigrade IV RC（全部附带中文说明）。
- **12 套内置暗房配方**：涵盖窗边柔光、午后金黄、雨后青绿、蓝调时刻、雪山晴空、老相册、银灰建筑、影院宽银幕、暖灯餐桌、霓虹夜拍 800T、日系空气感 400H、街头硬调 HP5+，支持自定义收藏，升级时保留既有配方库。

### 无损暗房与灯箱工作流
- **引导式工具顺序**：暗房底栏前三项为 **胶卷、风格化、光线**，其后依次为 **配方、相纸、放大机、曲线、混色、分级、效果、细节、蒙版、仿制、几何、光学、画幅**。
- **风格强度与精细调色**：提供 `0–100%` 风格强度混合（保留几何裁切与仿制修复端点一致）、中性底色开关、RGB 与单通道曲线、8 色混色器、阴影/中间调/高光三轮色彩分级、多层径向/线性局部蒙版、采样仿制修复、水平校正与透视几何调整。
- **灯箱管理与导出**：支持长按对比原图、双指放大镜、RGB 直方图、多步撤销/重做、灯箱批量复制/粘贴/撤销配方、35mm 齿孔接触印相单；支持保存到相册、全分辨率 JPEG 分享（保留日期印记与可选胶片黑边）以及 **16-bit 无损归档 TIFF**（不叠印日期与边框）。

## 下载与安装

前往 [Releases](https://github.com/MOYUNXUAN4/AgXLab/releases) 下载最新未签名 `AgXLab.ipa`，通过 **SideStore / AltStore / LiveContainer / iloader** 等工具自签安装至 iPhone（最低部署目标 iOS 17.0；物理光圈控制需 iOS 27 及支持可调光圈的镜头硬件）。

## 从源码构建与测试

本项目无第三方 Swift 包依赖，使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 由 `project.yml` 生成工程：

```bash
brew install xcodegen
xcodegen generate

# 在 iOS 模拟器上运行全部 单元测试
xcodebuild test \
  -project AgXLab.xcodeproj \
  -scheme AgXLab \
  -destination "platform=iOS Simulator,name=iPhone 18 Pro Max" \
  CODE_SIGNING_ALLOWED=NO
```

如需复现打包 `App/Resources/FilmPack.json` 或重新生成应用图标，可运行 `scripts/` 下的可复现脚本：

```bash
# 从本地上游光谱档案目录重新打包 FilmPack.json（需要 numpy）
python3 scripts/pack_profiles.py --upstream-dir /path/to/profiles --upstream-dir /path/to/extra_profiles

# 重新生成 1024x1024 AppIcon.png（需要 Pillow）
python3 scripts/make_icon.py
```

## 仓库结构

- `App/Camera/`：统一取景界面、手动曝光/对焦/光圈控制与 60 FPS Metal 实时取景器
- `App/Darkroom/`：灯箱、暗房编辑器、风格强度、曲线/混色/分级、蒙版、仿制与机械拨轮
- `App/Engine/`：41 波段 Metal 计算管线（`FilmPipeline.metal` / `FilmEngine.swift`）、七段石英日期与接触印相单渲染
- `App/Models/`：配方模型、73+9 光谱数据加载、中文指南与 12 套内置配方
- `App/Resources/`：预编译光谱数据包 `FilmPack.json` 与 `Assets.xcassets`
- `Tests/`：`AgXLabTests.swift` 和 `WorkflowTests.swift`
- `scripts/`：光谱打包脚本 `pack_profiles.py` 与图标生成脚本 `make_icon.py`

## 开源许可与数据来源

- **应用与着色器源码**：[GNU General Public License v3.0 (GPL-3.0)](LICENSE)
- **82 套物理光谱胶卷与相纸数据**：**CC BY-SA 4.0** / **GPL-3.0**，完整上游来源与署名详见 [ATTRIBUTION.md](ATTRIBUTION.md)
