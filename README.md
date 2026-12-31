# AgXLab — 开源 iOS 物理光谱胶片相机与数字暗房（中文版 v1.1.0）

**AgXLab** 是一款完全免费、开源的原生 iOS 胶片相机与无损暗房冲洗工具，直接在 Apple Metal GPU 上执行 **41 波段（380–780 nm）真实银盐乳剂物理模拟**——拒绝 LUT 套壳，永不订阅收费。

## 核心亮点（v1.1.0）

- **全中文界面 & 机械暗房手感**：全套简体中文界面、滚花机械拨轮 + Taptic Engine 震动刻度、实时 60 FPS Metal 取景器、支持胶卷名称/ISO 搜索与分类筛选。
- **同步最新上游 GitHub 胶卷库 — 82 套真实物理光谱档案**：
  - **73 款胶卷**（同步自 `andreavolpato/spektrafilm`、`JamesQiu2005/SpektraLab`、`DhaliwalX/fotufilm-engine`、`noahhaasis/negs` 与 `akinal5765-byte/Silverphase` 最新版）：
    - **彩色负片**：Kodak Portra 160 / 400 / 800（含 +1/+2 迫冲 & 经典 400NC / 400VC）、Gold 200、Ultramax 400、Ektar 100、Kodacolor 100、Aerocolor 2460、Fuji Pro 400H、**Reala Ace**、Reala 100、Pro 160NS / 160C / 160S / 800Z、C200、X-TRA 400、Superia 200 / 1600、Agfa Portrait XPS 160、Konica Pro 160、Lomo 100 等。
    - **电影胶卷**：**CineStill 800T / 400D**、Kodak Vision3 50D / 200T / 250D / 500T、EXR 100T、Verita 200D、**Fuji Eterna 250 / 250D / 400 / 500 / Vivid 160 / 250D / 500**、Reala 500D、F64D。
    - **正片 / 反转片**：**Fuji Velvia 50 / 100 / 100F**、Provia 100F / 400F / 400X、Astia 100F、Sensia 100 / 200 / 400、Kodak Ektachrome E100、Kodachrome 25 / 64 / 200、Agfachrome 50 / 100 / 200。
    - **黑白胶卷**：Ilford HP5+ 400、**FP4+ 125**、**Delta 3200**、Kodak Tri-X 400、T-Max 100、Fuji Neopan Acros II。
    - **实验 / 特效卷**：**Harman Phoenix 200**、**Kodak Aerochrome 1443 红外彩卷**、LomoChrome Metropolis、LomoChrome Turquoise。
  - **9 款暗房相纸**：柯达 Portra Endura / Endura Premier / Supra Endura / Ultra Endura / Ektacolor Edge / 2383 & 2393 电影拷贝、富士 Crystal Archive II、伊尔福 Multigrade IV RC。
- **相机 + 灯箱 + 暗房全流程**：支持 iPhone Pro **Apple ProRAW (DNG)** / HEIF 拍摄与导入、长按对比原图、双指放大镜、独立 CMY 二向色放大机滤镜、16-bit 无损 TIFF 归档导出、复古橙红石英日期后背印记、多选印制 **35mm 齿孔接触印相单**。

## 下载与安装

前往 [Releases](https://github.com/MOYUNXUAN4/AgXLab/releases) 下载最新版 `AgXLab.ipa`，通过 **iloader / SideStore / LiveContainer** 签装至 iPhone（iOS 17.0+）。

## 开源许可

- 应用代码：**GPL-3.0**（[LICENSE](LICENSE)）
- 光谱胶片与相纸数据：**CC BY-SA 4.0** / **GPL-3.0**（完整上游署名见 [ATTRIBUTION.md](ATTRIBUTION.md)）
