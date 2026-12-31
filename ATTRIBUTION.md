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

## Film cabinet product photographs

Bundled Wikimedia Commons thumbnails retain their individual licenses. The app scales and frames them and sometimes shows a detail. These displays retain the original photo license. Trademarks belong to their owners. Portra 800 push recipes use the same stock.

- **Kodak Portra 400** [Kodak analog film reel Portra 400 (27940330389).jpg](https://commons.wikimedia.org/wiki/File:Kodak_analog_film_reel_Portra_400_(27940330389).jpg) by Markus Spiske from Forchheim, Bavaria Upper Franconia · [CC0](https://creativecommons.org/publicdomain/zero/1.0/deed.en)
- **Kodak Portra 160** [Kodak Portra 160 135 film cartridge (01).jpg](https://commons.wikimedia.org/wiki/File:Kodak_Portra_160_135_film_cartridge_(01).jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Portra 800** [Kodak Portra 800 135 film cartridge 01.jpg](https://commons.wikimedia.org/wiki/File:Kodak_Portra_800_135_film_cartridge_01.jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Gold 200** [Kodak Gold 200.jpg](https://commons.wikimedia.org/wiki/File:Kodak_Gold_200.jpg) by DYVER · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Ektar 100** [Kodak Ektar 100 135 film cartridge (02).jpg](https://commons.wikimedia.org/wiki/File:Kodak_Ektar_100_135_film_cartridge_(02).jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Ultramax 400** [Kodak Ultramax 400 135 film cartridge.jpg](https://commons.wikimedia.org/wiki/File:Kodak_Ultramax_400_135_film_cartridge.jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Kodachrome 25** [Kodachrome25 verpakking.JPG](https://commons.wikimedia.org/wiki/File:Kodachrome25_verpakking.JPG) by Alf van Beem · [CC0](https://creativecommons.org/publicdomain/zero/1.0/deed.en)
- **Kodak Kodachrome 64** [Kodachrome 64 (7856691668).jpg](https://commons.wikimedia.org/wiki/File:Kodachrome_64_(7856691668).jpg) by Christian Allinger from Oberau, Deutschland · [CC BY 2.0](https://creativecommons.org/licenses/by/2.0)
- **Kodak Kodachrome 200** [Kodachrome 200 - Film for colour slides.jpg](https://commons.wikimedia.org/wiki/File:Kodachrome_200_-_Film_for_colour_slides.jpg) by Dnalor 01 · [CC BY-SA 3.0 at](https://creativecommons.org/licenses/by-sa/3.0/at/deed.en)
- **Kodak Tri-X 400** [Kodak Professional Film 400TX.jpg](https://commons.wikimedia.org/wiki/File:Kodak_Professional_Film_400TX.jpg) by The original uploader was Nkensei at Japanese Wikipedia. · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)
- **Kodak T-Max 100** [Kodak TMX100 box.jpg](https://commons.wikimedia.org/wiki/File:Kodak_TMX100_box.jpg) by Arcadia4 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Ektachrome 100** [Analog film reel Kodak Ektarchrome E100 (48994769013).jpg](https://commons.wikimedia.org/wiki/File:Analog_film_reel_Kodak_Ektarchrome_E100_(48994769013).jpg) by Markus Spiske from Forchheim, Bavaria Upper Franconia · [CC0](https://creativecommons.org/publicdomain/zero/1.0/deed.en)
- **Fujifilm Reala Ace** [FujifilmRealaAce.JPG](https://commons.wikimedia.org/wiki/File:FujifilmRealaAce.JPG) by Ippukucho · [CC BY 3.0](https://creativecommons.org/licenses/by/3.0)
- **Fujifilm C200** [Fujifilm Fujicolor C200 36.jpg](https://commons.wikimedia.org/wiki/File:Fujifilm_Fujicolor_C200_36.jpg) by Túllio F · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Fujifilm X-Tra 400** [Fuji-XTRA-400-film-01.jpg](https://commons.wikimedia.org/wiki/File:Fuji-XTRA-400-film-01.jpg) by CEphoto, Uwe Aranas · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0)
- **Fujifilm Superia 1600** [Fujifilm Superia 1600 36 4th color layer DXF Iso 1600-33 expired 2011 made in Japan (51879464220).jpg](https://commons.wikimedia.org/wiki/File:Fujifilm_Superia_1600_36_4th_color_layer_DXF_Iso_1600-33_expired_2011_made_in_Japan_(51879464220).jpg) by Joost J. Bakker IJmuiden · [CC BY 2.0](https://creativecommons.org/licenses/by/2.0)
- **Fujifilm F-64D** [Fuji16mm64d.jpg](https://commons.wikimedia.org/wiki/File:Fuji16mm64d.jpg) by Kylehamilton (English Wikipedia) · [CC BY 2.5](https://creativecommons.org/licenses/by/2.5)
- **Fujifilm Velvia 50** [Fujichrome RVP50.jpg](https://commons.wikimedia.org/wiki/File:Fujichrome_RVP50.jpg) by [Tycho] (shansov.net) · [CC0](https://creativecommons.org/publicdomain/zero/1.0/deed.en)
- **Fujifilm Velvia 100** [Fuji film Velvia.jpg](https://commons.wikimedia.org/wiki/File:Fuji_film_Velvia.jpg) by Kevin Dooley · [CC BY 2.0](https://creativecommons.org/licenses/by/2.0)
- **Fujifilm Provia 100F** [Fujichrome Provia 100F - 02.jpg](https://commons.wikimedia.org/wiki/File:Fujichrome_Provia_100F_-_02.jpg) by DYVER · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Fujifilm Astia 100F** [Rollfilm Ilford FP4 HP5 und Fuji Velvia Astia Provia.jpg](https://commons.wikimedia.org/wiki/File:Rollfilm_Ilford_FP4_HP5_und_Fuji_Velvia_Astia_Provia.jpg) by Johann H. Addicks (German Wikipedia) · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)
- **Fujifilm Sensia 100** [Слайдова фотоплівка Sensia 100.jpg](https://commons.wikimedia.org/wiki/File:%D0%A1%D0%BB%D0%B0%D0%B9%D0%B4%D0%BE%D0%B2%D0%B0_%D1%84%D0%BE%D1%82%D0%BE%D0%BF%D0%BB%D1%96%D0%B2%D0%BA%D0%B0_Sensia_100.jpg) by NetAnton · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Fujifilm Superia 200** [Fujifilm SUPERIA 200 (ISO 200-24°).jpg](https://commons.wikimedia.org/wiki/File:Fujifilm_SUPERIA_200_(ISO_200-24%C2%B0).jpg) by Petar Milošević · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Fujifilm Superia Reala 100** [Fujifilm Superia Reala 100 35mm.jpg](https://commons.wikimedia.org/wiki/File:Fujifilm_Superia_Reala_100_35mm.jpg) by Markus Winkler (markuswinkler.de) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0)
- **Fujifilm Provia 400X** [Box of Fuji Provia 400X 35mm film.jpg](https://commons.wikimedia.org/wiki/File:Box_of_Fuji_Provia_400X_35mm_film.jpg) by Sgroey · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **CineStill 800T** [Cinestill 800Tungsten Xpro C-41 135 film cartridge (01).jpg](https://commons.wikimedia.org/wiki/File:Cinestill_800Tungsten_Xpro_C-41_135_film_cartridge_(01).jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Ilford HP5 Plus 400** [Ilford HP5 Plus - Black & white film.jpg](https://commons.wikimedia.org/wiki/File:Ilford_HP5_Plus_-_Black_%26_white_film.jpg) by Dnalor 01 · [CC BY-SA 3.0 at](https://creativecommons.org/licenses/by-sa/3.0/at/deed.en)
- **Ilford FP4 Plus** [Ilford FP4 Plus - Black & white film.jpg](https://commons.wikimedia.org/wiki/File:Ilford_FP4_Plus_-_Black_%26_white_film.jpg) by Dnalor 01 · [CC BY-SA 3.0 at](https://creativecommons.org/licenses/by-sa/3.0/at/deed.en)
- **Ilford Delta 3200 Professional** [Ilford Delta 3200 Professional 135 film cartridge 02.jpg](https://commons.wikimedia.org/wiki/File:Ilford_Delta_3200_Professional_135_film_cartridge_02.jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Agfa Agfachrome 100** [Agfa Agfachrome CTX 100, 36-1134.jpg](https://commons.wikimedia.org/wiki/File:Agfa_Agfachrome_CTX_100,_36-1134.jpg) by Raimond Spekking · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Agfa Agfachrome 50** [AGFAChrome 50L Rollfilm.jpg](https://commons.wikimedia.org/wiki/File:AGFAChrome_50L_Rollfilm.jpg) by Banffy · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0)
- **Kodak Portra 800 (Push 1)** [Kodak Portra 800 135 film cartridge 01.jpg](https://commons.wikimedia.org/wiki/File:Kodak_Portra_800_135_film_cartridge_01.jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
- **Kodak Portra 800 (Push 2)** [Kodak Portra 800 135 film cartridge 01.jpg](https://commons.wikimedia.org/wiki/File:Kodak_Portra_800_135_film_cartridge_01.jpg) by El Grafo · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)
