# AgXLab — Open-Source Physical Spectral Film Camera & Darkroom for iOS

**AgXLab** is a 100% free, open-source native iOS film camera and non-destructive darkroom enlarger running genuine **41-wavelength (380–780 nm) physical silver-halide emulsion simulation** directly on Apple's Metal GPU — zero LUT shortcuts, zero subscriptions, zero paywalls.

Built on the open-source spectral emulsion profiles of [andreavolpato/spektrafilm](https://github.com/andreavolpato/spektrafilm) (formerly `agx-emulsion`).

## Features

- **Real-Time 60 FPS Metal Spectral Pipeline (`FilmPipeline.metal`)**
  - Linear scene exposure & chromatic white balance
  - Pre-H&D **physical optical halation scatter** (red-channel emulsion-base reflection, strong on remjet-free stocks like CineStill 800T)
  - 128-point **H&D characteristic density curves** & **DIR chemical coupler** inter-layer color inhibition
  - Density-modulated **physical silver-halide grain**
  - True **41-wavelength Beer-Lambert spectral transmittance** through negative dyes, tungsten enlarger illuminant, adjustable **CMY dichroic filters**, and physical **print paper** curves (or D50 lightbox viewing for E-6/K-14 slide stocks)
- **All 34 Open-Source Spectral Profiles Included**
  - **25 Film Stocks**: Kodak Portra 160 / 400 / 800 (+1/+2 push), Gold 200, Ultramax 400, Ektar 100, CineStill 800T, Fuji Pro 400H, C200, Superia X-TRA 400, Provia 100F, Velvia 100, Ektachrome E100, Kodachrome 64, Vision3 50D/200T/250D/500T, Verita 200D, Ilford HP5+ 400, Tri-X 400, T-Max 100, Acros 100 II.
  - **9 Print Papers**: Kodak Portra Endura, Endura Premier, Supra Endura, Ultra Endura, Ektacolor Edge, Kodak 2383 / 2393, Fuji Crystal Archive Type II, Ilford Multigrade IV RC.
- **Dual-in-One Mechanical Camera & Darkroom**
  - Live Metal viewfinder with Leica/LUMI-inspired knurled mechanical dials & Taptic Engine haptic detents
  - **Apple ProRAW DNG** + HEIF shooting, optical lens stops (`0.5× / 1× / 2× / 3×`), `3:2`, `4:3`, `6×6`, and `65:24` XPan formats
  - **Light Table** to import existing photos & ProRAW DNGs, compare Original vs Developed (press & hold), pinch-to-zoom loupe, export full-resolution prints, **16-bit archival TIFF**, retro quartz LED date imprint, and **35mm darkroom Contact Sheets**

## Install on iPhone (SideStore / AltStore)

1. Go to the **Actions** tab of this repository and open the latest green **Build iOS IPA** run.
2. Download the `AgXLab-ipa` artifact and unzip to obtain `AgXLab.ipa`.
3. Install `AgXLab.ipa` directly on your iPhone using **SideStore** or **AltStore**.

## Building Locally (macOS + Xcode 16)

```bash
brew install xcodegen
xcodegen generate
open AgXLab.xcodeproj
```

## Licenses

- Code: **GPL-3.0** ([LICENSE](LICENSE))
- Spectral film & paper profile data: **CC BY-SA 4.0** — Attribution to Andrea Volpato / `spektrafilm` ([ATTRIBUTION.md](ATTRIBUTION.md))
