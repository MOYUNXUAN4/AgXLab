# 开源许可与上游署名 (Attribution & Licensing)

## 1. 应用与着色器源码 — GPL-3.0
**AgXLab** 的全部 Swift、Metal GPU 计算着色器、UI、单元测试与打包脚本源码遵循 **GNU General Public License v3.0 (GPL-3.0)** 开源协议，详见 [LICENSE](LICENSE)。

## 2. 82 套物理光谱胶片与相纸数据 — CC BY-SA 4.0 / GPL-3.0
`App/Resources/FilmPack.json`（由 `scripts/pack_profiles.py` 可复现生成）收录并重采样了以下开源项目的物理光谱乳剂与相纸测量数据（41 波段 380–780 nm，128 点 H&D 曲线，并预校准中性二向色 CMY 放大机滤镜）：

1. **核心 28 套彩色负片 / 反转片 / 相纸数据**：Andrea Volpato — [andreavolpato/spektrafilm](https://github.com/andreavolpato/spektrafilm)（**CC BY-SA 4.0**）
2. **黑白胶片、伊尔福相纸与 CineStill 800T 衍生定义**：Hanze Qiu — [JamesQiu2005/SpektraLab](https://github.com/JamesQiu2005/SpektraLab)（**GPL-3.0-or-later**）
3. **Fotufilm 胶片光谱曲线（29 套，去重后收录 25 套）**：MUAStudio Inc. — [DhaliwalX/fotufilm-engine](https://github.com/DhaliwalX/fotufilm-engine)（**CC BY-SA 4.0**）
4. **Negs 实验胶片光谱曲线（23 套，含 Fuji Reala Ace / Eterna / Portra NC & VC 等）**：Noah Haasis — [noahhaasis/negs](https://github.com/noahhaasis/negs)（**CC BY-SA 4.0**）
5. **最新上游汇总同步源**：[akinal5765-byte/Silverphase](https://github.com/akinal5765-byte/Silverphase)（**GPL-3.0**）

依据 CC BY-SA 4.0 协议，`App/Resources/FilmPack.json` 及由其衍生的任何光谱包继续以 **CC BY-SA 4.0** 协议自由共享。如需从上述上游仓库的原始 JSON 光谱目录重新生成该文件，可执行：

```bash
python3 scripts/pack_profiles.py --upstream-dir /path/to/profiles
```

## 3. 商标声明
本项目中出现的胶卷、相纸及相机规格名称（如 Kodak、Fujifilm、Ilford、CineStill、Agfa、Konica、Harman、Lomography 等）均归各自商标持有人所有，仅用于标识对应的开源物理光谱特性数据，与相关厂商不存在官方合作或隶属关系。
