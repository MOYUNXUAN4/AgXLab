# Open-Source Attribution & Licensing

## 1. Application Code — GPL-3.0
All Swift, Metal shader, UI, and build script source code in **AgXLab** is licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [LICENSE](LICENSE) for full terms.

## 2. Physical Spectral Film & Print Paper Data — CC BY-SA 4.0
The spectral sensitivity curves, H&D characteristic density curves, spectral dye absorption profiles, enlarger tungsten illuminant, and dichroic filter definitions packed into `App/Resources/FilmPack.json` are derived from the open-source **`spektrafilm`** project (formerly `agx-emulsion`) by **Andrea Volpato** and contributors:

- Upstream repository: https://github.com/andreavolpato/spektrafilm
- Profile data license: **Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)** — https://creativecommons.org/licenses/by-sa/4.0/
- Modifications made in `App/Resources/FilmPack.json` (generated reproducibly via `scripts/pack_profiles.py`):
  - Resampled spectral arrays onto a 41-band 380–780 nm (10 nm step) grid and 128-point H&D curves for real-time 60 FPS Apple Metal GPU execution.
  - Precomputed neutral dichroic CMY enlarger filter packs and exposure calibration offsets for each compatible film × paper pair.
  - Inherited derived stocks (such as `cinestill_800t` derived from `kodak_vision3_500t` with `antihalation: "no"`).

Per CC BY-SA 4.0, `App/Resources/FilmPack.json` and any derivative spectral packs generated from it remain freely licensed under **CC BY-SA 4.0**.
