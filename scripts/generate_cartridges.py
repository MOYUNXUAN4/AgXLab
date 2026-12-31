#!/usr/bin/env python3
"""
Generates all 73 realistic studio-lit 3D film roll PNGs for AgXLab (51x 135 metal canisters
+ 22x 120 medium-format paper spools), faithfully recreating real-world film roll aesthetics
(authentic colorways, real stock emulsion codes like 5219/5207/400TX/RVP/RDP III, sprocket
bands, DX codes, and 120 backing-paper stripes) wrapped onto AI-rendered 3D studio masters
(scripts/assets/canister_master.jpg & spool120_master.jpg) with true cylindrical projection.

Output: App/Resources/Cartridges/<film_id>.png (transparent RGBA, 220x368 px, bottom-aligned)
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import pathlib
from dataclasses import dataclass
from typing import Any

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_MASTER_135 = REPO_ROOT / "scripts" / "assets" / "canister_master.jpg"
DEFAULT_MASTER_120 = REPO_ROOT / "scripts" / "assets" / "spool120_master.jpg"
DEFAULT_PACK = REPO_ROOT / "App" / "Resources" / "FilmPack.json"
DEFAULT_OUT = REPO_ROOT / "App" / "Resources" / "Cartridges"

# Exact pixel geometry of 135 metal canister master (864x1152)
L135_X0, L135_X1 = 222, 641  # width 420
L135_Y0, L135_Y1 = 297, 922  # height 626 (tucked cleanly inside crimped metal rims)
CROP_135 = (176, 130, 688, 1004)  # 512x874

# Exact pixel geometry of 120 medium-format paper spool master (864x1152)
L120_X0, L120_X1 = 310, 553  # width 244
L120_Y0, L120_Y1 = 168, 983  # height 816 (tucked cleanly inside slim black flanges)
CROP_120 = (164, 132, 700, 1028)  # 536x896 (tall slender 120 proportion, bottom-aligned with 135)

OUT_W, OUT_H = 220, 368

# Iconic medium-format 120 stocks rendered as realistic paper-backed 120 rolls
MEDIUM_FORMAT_120_IDS = {
    "kodak_portra_160",
    "kodak_portra_400nc_negs",
    "kodak_portra_400vc_negs",
    "kodak_portra_800",
    "kodak_portra_800_push1",
    "kodak_portra_800_push2",
    "fujifilm_pro_400h",
    "fujifilm_pro_160ns_fotufilm",
    "fujifilm_pro_160c_negs",
    "fujifilm_pro_160s_negs",
    "fujifilm_pro_800z_negs",
    "fujifilm_reala_100_fotufilm",
    "fujifilm_velvia_50_fotufilm",
    "fujifilm_provia_100f",
    "fujifilm_astia_100f_fotufilm",
    "fujifilm_64t_type_ii_negs",
    "fujifilm_neopan_acros_100_ii",
    "ilford_fp4_plus_fotufilm",
    "ilford_delta_3200_fotufilm",
    "agfa_portrait_xps_160_negs",
    "konica_professional_160_negs",
    "lomography_lomochrome_turquoise_fotufilm",
}


def load_font(candidates: list[str], size: int) -> ImageFont.FreeTypeFont:
    font_dirs = [
        pathlib.Path(r"C:\Windows\Fonts"),
        pathlib.Path("/System/Library/Fonts"),
        pathlib.Path("/Library/Fonts"),
        pathlib.Path("/usr/share/fonts/truetype/dejavu"),
    ]
    for name in candidates:
        for d in font_dirs:
            p = d / name
            if p.exists():
                return ImageFont.truetype(str(p), size=size)
    return ImageFont.load_default()


def F_DISPLAY(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["bahnschrift.ttf", "arialbd.ttf", "impact.ttf", "DejaVuSans-Bold.ttf"], size)


def F_IMPACT(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["impact.ttf", "GILLUBCD.TTF", "arialbd.ttf", "DejaVuSans-Bold.ttf"], size)


def F_SLAB(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["ROCKEB.TTF", "ROCKB.TTF", "georgiab.ttf", "DejaVuSerif-Bold.ttf"], size)


def F_SERIF(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["georgiab.ttf", "cambriab.ttf", "timesbd.ttf", "DejaVuSerif-Bold.ttf"], size)


def F_SERIF_ITALIC(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["georgiaz.ttf", "georgiai.ttf", "timesbi.ttf", "DejaVuSerif-BoldItalic.ttf"], size)


def F_COND(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["ARIALNB.TTF", "bahnschrift.ttf", "arialbd.ttf", "DejaVuSans-Bold.ttf"], size)


def F_LIGHT(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["segoeuil.ttf", "arial.ttf", "DejaVuSans.ttf"], size)


def F_SANS(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["segoeuib.ttf", "arialbd.ttf", "DejaVuSans-Bold.ttf"], size)


def F_MONO(size: int) -> ImageFont.FreeTypeFont:
    return load_font(["consolab.ttf", "ARIALNB.TTF", "DejaVuSansMono-Bold.ttf"], size)


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def draw_centered_text(
    draw: ImageDraw.ImageDraw,
    text: str,
    cx: int,
    y: int,
    font: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int] | tuple[int, int, int, int],
) -> None:
    bb = draw.textbbox((0, 0), text, font=font)
    tw = bb[2] - bb[0]
    draw.text((int(cx - tw / 2 - bb[0]), int(y - bb[1])), text, font=font, fill=fill)


def draw_rotated_text(
    canvas: Image.Image,
    text: str,
    xy: tuple[int, int],
    font: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int, int] | tuple[int, int, int],
    angle: float = 90.0,
) -> None:
    tmp = Image.new("RGBA", (1000, 320), (0, 0, 0, 0))
    td = ImageDraw.Draw(tmp)
    bbox = td.textbbox((0, 0), text, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    pad = 16
    box_img = Image.new("RGBA", (tw + pad * 2, th + pad * 2), (0, 0, 0, 0))
    bd = ImageDraw.Draw(box_img)
    col = fill if len(fill) == 4 else (*fill, 255)
    bd.text((pad - bbox[0], pad - bbox[1]), text, font=font, fill=col)
    rot = box_img.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    rw, rh = rot.size
    cx, cy = xy
    canvas.alpha_composite(rot, dest=(int(cx - rw / 2), int(cy - rh / 2)))


def draw_barcode(
    draw: ImageDraw.ImageDraw,
    x: int,
    y: int,
    w: int,
    h: int,
    seed_str: str,
    color: tuple[int, int, int],
    horizontal: bool = False,
) -> None:
    digest = hashlib.sha256(seed_str.encode()).digest()
    bits = "".join(f"{b:08b}" for b in digest)
    if not horizontal:
        n = 34
        step = h / n
        for i in range(n):
            if bits[i % len(bits)] == "1":
                thick = max(2, int(step * (0.72 if bits[(i + 7) % len(bits)] == "1" else 0.42)))
                yy = int(y + i * step)
                draw.rectangle((x, yy, x + w, min(y + h, yy + thick)), fill=color)
    else:
        n = 30
        step = w / n
        for i in range(n):
            if bits[i % len(bits)] == "1":
                thick = max(2, int(step * 0.62))
                xx = int(x + i * step)
                draw.rectangle((xx, y, min(x + w, xx + thick), y + h), fill=color)


def draw_dx_checker(draw: ImageDraw.ImageDraw, x: int, y: int, w: int, h: int, seed_str: str) -> None:
    digest = hashlib.md5(seed_str.encode()).digest()
    cols, rows = 2, 6
    cw, ch = w // cols, h // rows
    for r in range(rows):
        for c in range(cols):
            idx = r * cols + c
            silver = (idx in (0, 1)) or ((digest[idx % len(digest)] & 1) == 1)
            col = (214, 216, 220) if silver else (22, 22, 24)
            x0, y0 = x + c * cw, y + r * ch
            draw.rectangle((x0, y0, x0 + cw - 2, y0 + ch - 2), fill=col)


@dataclass
class StockDesign:
    layout: str
    brand: str
    title: str
    subtitle: str
    iso_text: str
    process: str
    bg: str
    primary: str
    secondary: str
    ink: str
    accent_ink: str
    badge: str = ""


def design_for(stock: dict[str, Any]) -> StockDesign:
    sid: str = stock["id"]
    iso = str(stock["iso"])
    is_slide = stock["isSlide"]
    is_bw = stock["isBW"]
    cat = stock["category"]
    proc = "E-6" if is_slide else ("B&W" if is_bw else ("ECN-2" if cat == "cinema" else "C-41"))

    # =========================================================================
    # 120 MEDIUM-FORMAT REAL-WORLD BACKING PAPER SPOOLS (22 iconic stocks)
    # =========================================================================
    if sid in MEDIUM_FORMAT_120_IDS:
        m120: dict[str, tuple[str, str, str, str, str, str, str, str]] = {
            # id: (brand, title, line2, body_bg, band_color, band_ink, body_ink, stripe_color)
            "kodak_portra_160": ("Kodak Professional", "PORTRA", "160", "#E8AE20", "#9D6BB5", "#F9F5FC", "#24190C", "#24190C"),
            "kodak_portra_400nc_negs": ("Kodak Professional", "PORTRA", "400 NC", "#E7AC1E", "#8E6BA8", "#FAF6FD", "#24190C", "#24190C"),
            "kodak_portra_400vc_negs": ("Kodak Professional", "PORTRA", "400 VC", "#E5A51C", "#C93B2B", "#FFF8F4", "#24190C", "#24180B"),
            "kodak_portra_800": ("Kodak Professional", "PORTRA", "800", "#E4A41C", "#1F8A9C", "#F4FBFC", "#22170A", "#22170A"),
            "kodak_portra_800_push1": ("Kodak Professional", "PORTRA", "800 +1", "#DC9418", "#1C6E85", "#F4FBFC", "#22160A", "#1E1409"),
            "kodak_portra_800_push2": ("Kodak Professional", "PORTRA", "800 +2", "#D18614", "#7C2420", "#FFF4E8", "#221509", "#1B1109"),
            # Real Fuji Pro 400H / 160NS 120: clean white/pale-mint & signature Fuji emerald green
            "fujifilm_pro_400h": ("FUJIFILM Professional", "PRO", "400H", "#F2F5F2", "#0D8A47", "#FFFFFF", "#13472A", "#0D8A47"),
            "fujifilm_pro_160ns_fotufilm": ("FUJIFILM Professional", "PRO", "160NS", "#F4F5F0", "#178C56", "#FFFFFF", "#124A30", "#178C56"),
            "fujifilm_pro_160c_negs": ("FUJIFILM Professional", "PRO", "160C", "#F3F4F0", "#127D44", "#FFFFFF", "#124429", "#C82824"),
            "fujifilm_pro_160s_negs": ("FUJIFILM Professional", "PRO", "160S", "#F5F5F0", "#229164", "#FFFFFF", "#164A35", "#229164"),
            "fujifilm_pro_800z_negs": ("FUJIFILM Professional", "PRO", "800Z", "#EBF0EC", "#0F6644", "#FFFFFF", "#0F402C", "#0F6644"),
            "fujifilm_reala_100_fotufilm": ("FUJIFILM Superia", "REALA", "100", "#128446", "#F4F6F3", "#0D6A38", "#F4F8F5", "#094726"),
            # Real Fujichrome 120 spools
            "fujifilm_velvia_50_fotufilm": ("FUJICHROME RVP 50", "Velvia", "50", "#138042", "#9E2278", "#FDF7FC", "#F6F9F6", "#0A4624"),
            "fujifilm_provia_100f": ("FUJICHROME RDP III", "Provia", "100F", "#E6EEF6", "#1862C2", "#FFFFFF", "#143D75", "#1862C2"),
            "fujifilm_astia_100f_fotufilm": ("FUJICHROME RAP", "Astia", "100F", "#F5EEF2", "#B54476", "#FFFFFF", "#6E2345", "#B54476"),
            "fujifilm_64t_type_ii_negs": ("FUJICHROME RTP II", "64T", "TYPE II", "#E6EFF7", "#1C5388", "#FFFFFF", "#143554", "#1C5388"),
            # Real B&W 120 spools: Acros II (black + Fuji green), FP4+ (crisp white + black), Delta 3200 (black + burgundy/silver)
            "fujifilm_neopan_acros_100_ii": ("FUJIFILM NEOPAN", "ACROS", "100 II", "#171919", "#1E965A", "#F6FAF7", "#EAECEB", "#2C3030"),
            "ilford_fp4_plus_fotufilm": ("ILFORD PHOTO", "FP4 PLUS", "125", "#ECEBE6", "#18181A", "#F4F3EE", "#18181A", "#1C1C1F"),
            "ilford_delta_3200_fotufilm": ("ILFORD PROFESSIONAL", "DELTA", "3200", "#18181A", "#7A283A", "#FAF4F6", "#EBEAE6", "#3E3E44"),
            "agfa_portrait_xps_160_negs": ("AGFA COLOR", "XPS", "160", "#F6F1EA", "#D63B2F", "#FFFFFF", "#8C221A", "#D63B2F"),
            "konica_professional_160_negs": ("KONICA MINOLTA", "PRO", "160", "#F2F5FA", "#1B52A8", "#FFFFFF", "#143875", "#D63338"),
            "lomography_lomochrome_turquoise_fotufilm": ("LOMOGRAPHY XR", "TURQ", "100-400", "#15A295", "#F0A23A", "#182422", "#0D2623", "#0C4B45"),
        }
        b, t, l2, body_bg, band_col, band_ink, body_ink, stripe = m120[sid]
        return StockDesign("spool_120", b, t, l2, iso, proc, body_bg, band_col, stripe, body_ink, band_ink)

    # =========================================================================
    # 135 REAL-WORLD METAL CANISTERS (51 stocks)
    # =========================================================================
    # 1. Real Kodak Portra 400 135: iconic Kodak yellow-gold shell + huge black vertical panel with gold PORTRA 400 + red Kodak!
    if sid == "kodak_portra_400":
        return StockDesign("kodak_portra_135", "Kodak", "PORTRA", "400", "400", "C-41", "#F2B622", "#171615", "#D6261E", "#F5BE32", "#171615", "PROFESSIONAL")

    # 2. Real Kodak Gold 200 / Ultramax 400 / Kodacolor 100 / Aerocolor
    if sid in ("kodak_gold_200", "kodak_ultramax_400", "kodak_kodacolor_100_fotufilm", "kodak_aerocolor_2460_fotufilm"):
        names = {
            "kodak_gold_200": ("GOLD", "GB 135-36", "#F4B822", "#D4241C", "#171615", "#171615"),
            "kodak_ultramax_400": ("ULTRAMAX", "GC 135-36", "#F3B01A", "#1B46A6", "#D4241C", "#171615"),
            "kodak_kodacolor_100_fotufilm": ("KODACOLOR", "VR 135-36", "#F6C02E", "#C8281E", "#171615", "#171615"),
            "kodak_aerocolor_2460_fotufilm": ("AEROCOLOR", "IV 2460", "#E87A24", "#181716", "#F4C244", "#F8F3E8"),
        }
        t, sub, bg, pri, sec, ink = names[sid]
        return StockDesign("kodak_consumer_135", "Kodak", t, sub, iso, proc, bg, pri, sec, ink, "#FFFFFF")

    # 3. Real Kodak Ektar 100: sleek glossy black + red accent block + bold white Ektar 100 + thin gold rule
    if sid == "kodak_ektar_100":
        return StockDesign("kodak_ektar_135", "Kodak", "Ektar", "ULTRA FINE GRAIN", "100", "C-41", "#141415", "#D82424", "#F2B622", "#F7F5F0", "#FFFFFF", "PROFESSIONAL")

    # 4. Real CineStill 800T & 400D: full vibrant red / orange wrap + top & bottom 35mm black sprockets + clean thin white typography
    if sid.startswith("cinestill"):
        if "800t" in sid:
            return StockDesign("cinestill_sprocket", "CineStill", "800T", "color film for low light", "800", "EI 800/30° Tungsten 3200K", "#D61F1C", "#151414", "#F5ECE8", "#FAF6F4", "#FFFFFF", "PUSH +1 +2 +3")
        return StockDesign("cinestill_sprocket", "CineStill", "400D", "dynamic daylight color", "400", "EI 400/27° Daylight 5500K", "#E3641A", "#151414", "#FFF4E8", "#FFF9F2", "#FFFFFF", "PUSH +1 +2 +3")

    # 5. Real Kodak Vision3 50D (5203) / 200T (5213) / 250D (5207) / 500T (5219) / EXR 100T (5248) / Verita 200D
    if sid.startswith("kodak_vision3") or sid in ("kodak_exr_100t_negs", "kodak_verita_200d"):
        cine_meta = {
            "kodak_vision3_50d": ("VISION3", "50D", "5203 DAYLIGHT", "#E5A31E", "#191B1E"),
            "kodak_vision3_200t": ("VISION3", "200T", "5213 TUNGSTEN", "#1F5E94", "#E69B24"),
            "kodak_vision3_250d": ("VISION3", "250D", "5207 DAYLIGHT", "#D98A1C", "#1D242C"),
            "kodak_vision3_500t": ("VISION3", "500T", "5219 TUNGSTEN", "#1B4675", "#E88B24"),
            "kodak_exr_100t_negs": ("KODAK EXR", "100T", "5248 TUNGSTEN", "#28587B", "#E29E38"),
            "kodak_verita_200d": ("VERITA", "200D", "CINEMA COLOR", "#C97A24", "#1B222A"),
        }
        brand, code, sub, pri, sec = cine_meta[sid]
        badge = "3200K" if "T" in code else "5500K"
        return StockDesign("cinema_split", brand, code, sub, iso, "ECN-2", "#F2F0EB", pri, sec, "#151618", "#FFFFFF", badge)

    # 6. Real Fujifilm Eterna Cinema series (250 / 250D / 400 / 500 / Vivid 160 / 250D / 500 / Reala 500D / F-64D)
    if sid.startswith("fujifilm_eterna") or sid in ("fujifilm_reala_500d_fotufilm", "fujifilm_f64d_fotufilm"):
        vivid = "vivid" in sid
        if "reala_500d" in sid:
            title, pri, badge, sub = "500D", "#167A6E", "REALA", "8592 MOTION PICTURE"
        elif "f64d" in sid:
            title, pri, badge, sub = "F-64D", "#238A62", "FINE", "8522 DAYLIGHT CINE"
        else:
            code = sid.replace("fujifilm_eterna_vivid_", "").replace("fujifilm_eterna_", "").replace("_negs", "").replace("_fotufilm", "").upper()
            title = f"V{code}" if vivid else code
            pri = "#11829E" if vivid else "#15756B"
            badge = "VIVID" if vivid else "ETERNA"
            sub = "FUJI MOTION PICTURE"
        return StockDesign("cinema_split", "FUJIFILM", title, sub, iso, "ECN-2", "#F4F5F3", pri, "#15181A", "#141618", "#FFFFFF", badge)

    # 7. Real Kodak Ektachrome E100: clean white + Kodak yellow header + red Kodak + crisp dark EKTACHROME + bold E100
    if sid == "kodak_ektachrome_100":
        return StockDesign("kodak_ektachrome_135", "Kodak", "EKTACHROME", "COLOR REVERSAL FILM", "E100", "E-6", "#F6F5F0", "#F2B622", "#D6261E", "#16181C", "#161616", "E100")

    # 8. Real Kodak Kodachrome 25 / 64 / 200: iconic vintage yellow + bold crimson red band + KR code
    if sid.startswith("kodak_kodachrome"):
        kcode = {"25": "KM 135-36", "64": "KR 135-36", "200": "KL 135-36"}.get(iso, "KR 135-36")
        return StockDesign("kodak_consumer_135", "Kodak", "KODACHROME", kcode, iso, "K-14", "#F4B418", "#C81E1A", "#151414", "#151414", "#FFF8EA")

    # 9. Real Fujichrome 135 slides (Velvia 100 / 100F, Provia 400F / 400X, Sensia 100 / 200 / 400)
    if sid.startswith("fujifilm_velvia") or sid.startswith("fujifilm_provia") or sid.startswith("fujifilm_sensia"):
        if "velvia" in sid:
            code = "100F" if "100f" in sid else "100"
            return StockDesign("fuji_slide_135", "FUJICHROME", f"Velvia {code}", "RVP COLOR REVERSAL", iso, "E-6", "#F4F5F2", "#138444", "#A4227C", "#151716", "#FFFFFF", "RVP")
        if "provia" in sid:
            code = "400X" if "400x" in sid else "400F"
            return StockDesign("fuji_slide_135", "FUJICHROME", f"Provia {code}", "RXP DAYLIGHT SLIDE", iso, "E-6", "#F3F6FA", "#1B64C4", "#14844A", "#14181F", "#FFFFFF", "RXP")
        return StockDesign("fuji_slide_135", "FUJICHROME", f"Sensia {iso}", "RA DAYLIGHT SLIDE", iso, "E-6", "#F3F5F7", "#2470B8", "#E39B2B", "#15171A", "#FFFFFF", "RA")

    # 10. Real Fujifilm C200 / Superia X-TRA 400 / Superia 200 / 1600 / Reala Ace / True Def
    if sid.startswith("fujifilm_") and not is_bw:
        short_map = {
            "fujifilm_reala_ace_negs": ("REALA ACE", "SUPERIA 4-LAYER", "#0D7B4A", "#F4F6F3"),
            "fujifilm_c200": ("FUJICOLOR", "C200 EVERYDAY", "#0E8B3E", "#F5F6F2"),
            "fujifilm_xtra_400": ("X-TRA 400", "SUPERIA 4TH LAYER", "#0D843E", "#F4F5F2"),
            "fujifilm_superia_200_fotufilm": ("SUPERIA 200", "DAYLIGHT COLOR", "#169246", "#F5F6F1"),
            "fujifilm_superia_1600_negs": ("SUPERIA 1600", "HIGH SPEED NIGHT", "#0E6B42", "#171A19"),
            "fujifilm_true_definition_400_negs": ("TRUE DEF", "400 NATURAL COLOR", "#1A8854", "#F4F5F1"),
        }
        t, sub, green, bg = short_map.get(sid, (stock["name"].replace("Fujifilm ", "").upper(), "COLOR NEGATIVE", "#108A42", "#F4F6F4"))
        ink = "#F2F5F2" if bg.startswith("#1") else "#151716"
        return StockDesign("fuji_classic_135", "FUJIFILM", t, sub, iso, proc, bg, green, "#D92626", ink, "#FFFFFF")

    # 11. Real Agfachrome 50 / 100 / 200: iconic Agfa red-orange + crisp white + black typography
    if sid.startswith("agfa_"):
        return StockDesign("fuji_slide_135", "AGFACHROME", f"RSX {iso}", "CT EUROPEAN SLIDE", iso, "E-6", "#F5F2EC", "#D93626", "#F08C2E", "#191716", "#FFFFFF", "AGFA")

    # 12. Real B&W 135 canisters: Ilford HP5+ (crisp black & white industrial), Kodak Tri-X 400 (black + iconic yellow 400TX), T-Max 100 (black + yellow/silver 100TMX)
    if is_bw:
        if sid == "ilford_hp5_plus_400":
            return StockDesign("ilford_bw_135", "ILFORD", "HP5 PLUS", "PANCHROMATIC B&W", "400", "B&W", "#F0EFEA", "#151517", "#1F8A54", "#151517", "#F4F4F0", "HP5+")
        if sid == "kodak_tri_x_400":
            return StockDesign("kodak_bw_135", "Kodak", "TRI-X", "400TX CLASSIC B&W", "400", "B&W", "#141415", "#F2B622", "#D6261E", "#F5F3EE", "#141415", "400TX")
        if sid == "kodak_tmax_100":
            return StockDesign("kodak_bw_135", "Kodak", "T-MAX", "100TMX T-GRAIN B&W", "100", "B&W", "#18191B", "#E6B43C", "#C8CCD2", "#F4F4F2", "#151517", "100TMX")
        return StockDesign("ilford_bw_135", "MONO", stock["name"][:10].upper(), "SILVER B&W", iso, "B&W", "#EFEFE9", "#151517", "#888B90", "#151517", "#F4F4F0", iso)

    # 13. Real Experimental canisters: Harman Phoenix 200 (fiery orange-red + black), Aerochrome 1443 (infrared magenta), LomoChrome Metropolis (olive-black + yellow), Lomo Color 100
    exp_map = {
        "harman_phoenix_200_fotufilm": ("HARMAN", "PHOENIX", "EXPERIMENTAL C-41", "#161315", "#E84524", "#F4A236", "#FFF6EE", "200"),
        "kodak_aerochrome_1443_fotufilm": ("Kodak", "AEROCHROME", "III 1443 INFRARED", "#191118", "#DF2086", "#F4A236", "#FCEFF6", "IR"),
        "fotufilm_infrared_color_fotufilm": ("SPEKTRA", "INFRARED", "FALSE COLOR IR", "#1B111C", "#C71585", "#38BDF8", "#FAF0F8", "IR"),
        "lomography_lomochrome_metropolis_fotufilm": ("LOMOGRAPHY", "METROPOLIS", "XR 100-400 URBAN", "#1F221A", "#A8B832", "#E6DEC8", "#F4F2EA", "XR"),
        "lomography_color_100_fotufilm": ("LOMOGRAPHY", "COLOR 100", "SUNNY NEGATIVE", "#F5EFE2", "#E68224", "#C8282E", "#181615", "100"),
    }
    if sid in exp_map:
        b, t, sub, bg, pri, sec, ink, badge = exp_map[sid]
        return StockDesign("experimental_135", b, t, sub, iso, "C-41", bg, pri, sec, ink, "#FFFFFF", badge)

    return StockDesign("kodak_ektar_135", "AGXLAB", stock["name"][:10].upper(), "SPECTRAL FILM", iso, proc, "#161618", stock["accentHex"], "#F2B622", "#F4F3EE", "#FFFFFF")


def render_flat_120_spool(stock: dict[str, Any], design: StockDesign) -> Image.Image:
    """Renders realistic 120 medium-format paper backing roll artwork (760 x 1460)."""
    W, H = 760, 1460
    bg = hex_rgb(design.bg)
    band = hex_rgb(design.primary)
    stripe = hex_rgb(design.secondary)
    ink = hex_rgb(design.ink)
    band_ink = hex_rgb(design.accent_ink)

    img = Image.new("RGBA", (W, H), (*bg, 255))
    draw = ImageDraw.Draw(img, "RGBA")
    cx = W // 2

    # Fine vertical micro-paper weave lines
    for x in range(0, W, 6):
        draw.line([(x, 0), (x, H)], fill=(255, 255, 255, 8 if (x // 6) % 2 == 0 else 0), width=1)

    draw.rectangle((0, 32, W, 38), fill=(*stripe, 160))

    # Signature wide upper-middle colored band (Portra lavender/red/cyan, Fuji green, Velvia magenta, Ilford black)
    band_y0, band_y1 = 232, 596
    draw.rectangle((0, band_y0, W, band_y1), fill=(*band, 255))
    draw.rectangle((0, band_y0 - 5, W, band_y0), fill=(255, 255, 255, 160))
    draw.rectangle((0, band_y1, W, band_y1 + 5), fill=(0, 0, 0, 90))

    t_size = 76 if len(design.title) <= 6 else 62
    draw_centered_text(draw, design.title, cx, band_y0 + 78, F_SERIF(t_size), band_ink)
    l2_size = 96 if len(design.subtitle) <= 4 else 74
    draw_centered_text(draw, design.subtitle, cx, band_y0 + 188, F_SERIF(l2_size), band_ink)

    # Middle section: crisp real brand line + iconic bold "120"
    if "Kodak" in design.brand:
        # Authentic red "Kodak" + dark "Professional"
        draw_centered_text(draw, "Kodak Professional", cx, 695, F_COND(42), (186, 28, 24, 255))
    else:
        draw_centered_text(draw, design.brand, cx, 695, F_COND(40), (*ink, 240))
    draw_centered_text(draw, "120", cx, 780, F_IMPACT(144), ink)
    draw_centered_text(draw, f"ISO {design.iso_text} · {design.process}", cx, 965, F_MONO(28), (*ink, 210))

    # Bottom iconic multi-bar horizontal backing-paper stripes
    stripe_bars = [
        (1088, 12),
        (1116, 22),
        (1154, 8),
        (1174, 14),
        (1202, 28),
        (1246, 10),
        (1270, 18),
        (1304, 36),
    ]
    for sy, sh in stripe_bars:
        draw.rectangle((0, sy, W, sy + sh), fill=(*stripe, 235))

    rng = np.random.default_rng(abs(hash(stock["id"] + "_120")) % (2**32))
    noise = rng.normal(0, 2.8, (H // 4, W // 4, 1)).astype(np.int16)
    arr = np.array(img, dtype=np.int16)
    noise_full = np.repeat(np.repeat(noise, 4, axis=0), 4, axis=1)[:H, :W]
    arr[:, :, :3] = np.clip(arr[:, :, :3] + noise_full, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), mode="RGBA")


def render_flat_135_label(stock: dict[str, Any], design: StockDesign) -> Image.Image:
    """Renders crisp 2x resolution flat 135 label artwork (1100 x 1260) honoring real-world canister designs."""
    W, H = 1100, 1260
    bg = hex_rgb(design.bg)
    pri = hex_rgb(design.primary)
    sec = hex_rgb(design.secondary)
    ink = hex_rgb(design.ink)
    aink = hex_rgb(design.accent_ink)

    img = Image.new("RGBA", (W, H), (*bg, 255))
    draw = ImageDraw.Draw(img, "RGBA")

    rng = np.random.default_rng(abs(hash(stock["id"])) % (2**32))
    noise = rng.normal(0, 2.2, (H // 4, W // 4, 1)).astype(np.int16)
    cx = W // 2

    if design.layout == "kodak_portra_135":
        # Authentic Kodak Portra 400 135: Kodak yellow-gold cylinder with huge sleek black central vertical block,
        # gold vertical "PORTRA 400", red "Kodak", clean 36 EXP & DX code!
        draw.rectangle((455, 0, 818, H), fill=pri)
        draw.rectangle((440, 0, 455, H), fill=sec)
        # Left golden yellow panel: iconic red Kodak + vertical 36 EXP
        draw_rotated_text(img, "Kodak", (345, 315), F_SLAB(74), sec, angle=-90)
        draw_rotated_text(img, "PROFESSIONAL", (305, 810), F_COND(34), (24, 22, 20), angle=-90)
        draw_rotated_text(img, "135-36 · C-41", (385, 835), F_MONO(32), (24, 22, 20), angle=-90)
        # Right sleek black panel: iconic warm gold PORTRA + huge 400
        draw_rotated_text(img, "PORTRA", (575, 505), F_DISPLAY(114), ink, angle=-90)
        draw_rotated_text(img, "400", (575, 970), F_IMPACT(142), ink, angle=-90)
        draw_rotated_text(img, "COLOR NEGATIVE FILM", (728, 630), F_COND(34), (236, 228, 210), angle=-90)

    elif design.layout == "kodak_consumer_135":
        # Real Kodak Gold 200 / Ultramax 400 / Kodachrome: warm Kodak gold body + bold black & red vertical stripe + giant ISO
        draw.rectangle((0, 0, 358, H), fill=(22, 20, 19, 255))
        draw.rectangle((358, 0, 392, H), fill=pri)
        draw_rotated_text(img, "Kodak", (305, 340), F_SLAB(68), bg, angle=-90)
        draw_rotated_text(img, design.subtitle, (305, 845), F_MONO(30), (242, 238, 228), angle=-90)
        # Main golden field
        draw.text((430, 86), "36 EXP · 135", font=F_COND(38), fill=ink)
        draw.rectangle((430, 142, 815, 156), fill=pri)
        t_size = 96 if len(design.title) <= 8 else 72
        draw_rotated_text(img, design.title, (515, 650), F_SLAB(t_size), ink, angle=-90)
        draw_rotated_text(img, design.iso_text, (710, 610), F_IMPACT(176), pri, angle=-90)
        draw.rounded_rectangle((430, 1048, 815, 1138), radius=6, fill=ink)
        draw_centered_text(draw, f"{design.process} COLOR FILM", 622, 1076, F_COND(36), bg)

    elif design.layout == "kodak_ektar_135":
        # Real Kodak Ektar 100: glossy black canister with iconic bright red left band, thin gold rule & bold white Ektar 100
        draw.rectangle((0, 0, 445, H), fill=pri)
        draw.rectangle((445, 0, 464, H), fill=sec)
        draw_rotated_text(img, "Kodak", (315, 320), F_SLAB(68), sec, angle=-90)
        draw_rotated_text(img, "PROFESSIONAL", (385, 810), F_COND(30), (255, 240, 235), angle=-90)
        draw_rotated_text(img, design.title, (580, 490), F_SANS(132), ink, angle=-90)
        draw_rotated_text(img, design.iso_text, (580, 920), F_IMPACT(146), sec, angle=-90)
        draw_rotated_text(img, f"36 EXP · {design.subtitle}", (735, 635), F_COND(32), (218, 214, 206), angle=-90)

    elif design.layout == "kodak_ektachrome_135":
        # Real Kodak Ektachrome E100: crisp white body + iconic Kodak yellow left stripe + red Kodak + dark bold EKTACHROME E100
        draw.rectangle((0, 0, 385, H), fill=pri)
        draw.rectangle((385, 0, 408, H), fill=sec)
        draw_rotated_text(img, "Kodak", (326, 330), F_SLAB(68), sec, angle=-90)
        draw_rotated_text(img, "E-6 SLIDE · 36 EXP", (326, 835), F_COND(30), (22, 20, 18), angle=-90)
        draw_rotated_text(img, "EKTACHROME", (540, 620), F_COND(96), ink, angle=-90)
        draw_rotated_text(img, "E100", (718, 560), F_IMPACT(158), sec, angle=-90)
        draw.rounded_rectangle((658, 920, 785, 1110), radius=8, fill=(24, 58, 122, 255))
        draw_rotated_text(img, "ISO 100", (722, 1015), F_COND(38), (255, 255, 255), angle=-90)

    elif design.layout == "kodak_bw_135":
        # Real Kodak Tri-X 400 (400TX) & T-Max 100 (100TMX): authentic matte black + iconic Kodak yellow left strip + crisp high-contrast B&W lettering
        draw.rectangle((0, 0, 365, H), fill=pri)
        draw.rectangle((365, 0, 388, H), fill=sec)
        draw_rotated_text(img, "Kodak", (312, 325), F_SLAB(66), (20, 18, 16), angle=-90)
        draw_rotated_text(img, "PROFESSIONAL B&W", (312, 835), F_COND(28), (20, 18, 16), angle=-90)
        draw_rotated_text(img, design.title, (535, 515), F_SLAB(118), ink, angle=-90)
        draw_rotated_text(img, design.iso_text, (535, 955), F_IMPACT(144), pri, angle=-90)
        draw.rounded_rectangle((656, 205, 795, 515), radius=8, fill=pri)
        draw_rotated_text(img, design.badge, (726, 360), F_DISPLAY(56), (18, 18, 18), angle=-90)
        draw_rotated_text(img, "36 EXP · 135 B&W", (726, 860), F_MONO(32), (210, 210, 206), angle=-90)

    elif design.layout == "ilford_bw_135":
        # Real Ilford HP5 Plus 400: iconic pure black & white monochrome minimalism + bold ILFORD HP5 PLUS 400
        draw.rectangle((0, 0, 445, H), fill=pri)
        draw.rectangle((445, 0, 464, H), fill=sec)
        # Left solid black panel: crisp white ILFORD + 36 EXP
        draw_rotated_text(img, design.brand, (345, 360), F_DISPLAY(78), (255, 255, 255), angle=-90)
        draw_rotated_text(img, "BLACK & WHITE FILM", (345, 865), F_COND(30), (210, 212, 210), angle=-90)
        # Right pure white panel: giant crisp black HP5 PLUS + 400
        draw_rotated_text(img, design.title, (590, 500), F_DISPLAY(106), ink, angle=-90)
        draw_rotated_text(img, design.iso_text, (590, 960), F_IMPACT(148), ink, angle=-90)
        draw.rectangle((708, 130, 800, 390), fill=pri)
        draw_rotated_text(img, "135-36", (754, 260), F_MONO(36), (255, 255, 255), angle=-90)
        draw_barcode(draw, 718, 455, 68, 460, stock["id"], ink)

    elif design.layout == "cinestill_sprocket":
        # Exact tribute to real CineStill 800T / 400D: full saturated red/orange wrap + top/bottom black sprockets + clean modern white lettering
        for row_y in (46, H - 122):
            for sx in range(180, 920, 74):
                draw.rounded_rectangle((sx, row_y, sx + 44, row_y + 72), radius=10, fill=(18, 17, 17, 255))
        draw_rotated_text(img, design.badge, (280, 625), F_COND(46), (255, 232, 224, 240), angle=90)
        draw_rotated_text(img, "24x36mm · 36 exposures · 135", (328, 625), F_COND(26), (255, 215, 205, 200), angle=90)
        draw_centered_text(draw, design.process, cx + 32, 168, F_COND(34), (255, 238, 232, 235))
        draw_centered_text(draw, design.brand, cx + 32, 295, F_LIGHT(138), (255, 248, 244, 255))
        draw_centered_text(draw, design.title, cx + 32, 515, F_LIGHT(220), (255, 248, 244, 255))
        draw_centered_text(draw, design.subtitle, cx + 32, 955, F_COND(42), (255, 236, 228, 235))

    elif design.layout == "fuji_classic_135":
        # Real Fujifilm C200 / Superia X-TRA 400 / Reala Ace: crisp white left + iconic Fuji green right + red FUJIFILM accent
        split_x = 560
        draw.rectangle((split_x, 0, W, H), fill=pri)
        draw.rectangle((split_x - 20, 0, split_x, H), fill=(18, 19, 20, 255))
        draw.rectangle((split_x, 0, W, 36), fill=sec)
        draw.text((280, 92), "36", font=F_IMPACT(98), fill=ink)
        draw.text((394, 116), "EXP.", font=F_COND(32), fill=ink)
        draw.text((282, 208), f"ISO {design.iso_text} · 135", font=F_COND(32), fill=(95, 98, 96) if bg[0] > 120 else (190, 195, 192))
        title_size = 94 if len(design.title) <= 8 else 74
        draw_rotated_text(img, design.title, (430, 740), F_SLAB(title_size), ink, angle=-90)
        draw_rotated_text(img, design.subtitle, (325, 750), F_COND(28), (110, 112, 110) if bg[0] > 120 else (190, 195, 192), angle=-90)
        draw_rotated_text(img, design.brand, (split_x - 10, 640), F_COND(22), (242, 244, 242), angle=-90)
        pill_col = (max(0, pri[0] - 28), max(0, pri[1] - 42), max(0, pri[2] - 24), 255)
        draw.rounded_rectangle((split_x + 36, 128, 816, 214), radius=10, fill=pill_col)
        draw_centered_text(draw, f"ISO {design.iso_text}", (split_x + 36 + 816) // 2, 144, F_DISPLAY(52), (255, 255, 255, 255))
        draw_rotated_text(img, f"{design.brand}  {design.process} COLOR", (split_x + 135, 710), F_COND(34), (255, 255, 255, 235), angle=-90)
        draw.text((split_x + 48, 1085), "135-36", font=F_MONO(40), fill=(255, 255, 255, 235))

    elif design.layout == "cinema_split":
        # Real Vision3 & Eterna cinema canisters: bold colored left reel band + crisp white right with massive film code
        split_x = 485
        draw.rectangle((0, 0, split_x, H), fill=pri)
        draw.rectangle((split_x, 0, split_x + 14, H), fill=sec)
        draw.text((284, 105), "36", font=F_IMPACT(88), fill=(255, 255, 255))
        draw.text((388, 126), "EXP", font=F_COND(30), fill=(255, 255, 255, 225))
        if design.badge:
            badge_bg = (max(0, pri[0] - 28), max(0, pri[1] - 38), max(0, pri[2] - 38), 255)
            draw.rounded_rectangle((284, 218, 456, 274), radius=6, fill=badge_bg)
            draw.text((302, 228), design.badge, font=F_COND(34), fill=(255, 255, 255, 255))
        draw_rotated_text(img, f"{design.brand} · MOTION PICTURE", (345, 780), F_COND(34), (255, 255, 255, 240), angle=90)
        draw_rotated_text(img, f"ECN-2 / ISO {design.iso_text}", (420, 795), F_MONO(28), (255, 255, 255, 215), angle=90)
        num_size = 188 if len(design.title) <= 4 else 148
        draw_rotated_text(img, design.title, (690, 640), F_IMPACT(num_size), ink, angle=90)
        draw_rotated_text(img, design.subtitle, (555, 640), F_COND(30), pri, angle=90)

    elif design.layout == "fuji_slide_135":
        draw.rectangle((0, 0, 435, H), fill=(244, 244, 240, 255))
        draw.rectangle((435, 0, W, H), fill=pri)
        draw.rectangle((435, 440, W, 625), fill=sec)
        l_ink = (22, 23, 24)
        draw.text((282, 92), "36", font=F_IMPACT(102), fill=l_ink)
        draw.text((286, 208), "135", font=F_COND(42), fill=(95, 98, 102))
        draw_rotated_text(img, f"{design.brand} · {design.process}", (350, 745), F_COND(30), (70, 74, 78), angle=90)
        draw_barcode(draw, 280, 860, 50, 240, stock["id"], l_ink)
        draw_rotated_text(img, design.title, (645, 725), F_SERIF_ITALIC(94 if len(design.title) <= 10 else 78), (255, 255, 255), angle=-90)
        pill_bg = (max(0, pri[0] - 26), max(0, pri[1] - 34), max(0, pri[2] - 34), 255)
        draw.rounded_rectangle((468, 110, 812, 208), radius=8, fill=pill_bg)
        draw_centered_text(draw, f"ISO {design.iso_text}", 640, 130, F_DISPLAY(62), (255, 255, 255, 255))
        draw.text((472, 1068), design.subtitle[:16], font=F_COND(32), fill=(255, 255, 255, 235))
        if design.badge:
            rib = Image.new("RGBA", (240, 86), (0, 0, 0, 0))
            rd = ImageDraw.Draw(rib)
            rd.rounded_rectangle((0, 0, 240, 76), radius=8, fill=(242, 206, 46, 255))
            draw_centered_text(rd, design.badge, 120, 14, F_DISPLAY(44), (20, 20, 20, 255))
            rib = rib.rotate(30, resample=Image.Resampling.BICUBIC, expand=True)
            img.alpha_composite(rib, dest=(635, 212))

    else:
        # experimental_135 (Harman Phoenix 200, Aerochrome 1443, LomoChrome Metropolis, Lomo 100)
        draw.rectangle((0, 0, 385, H), fill=pri)
        draw.rectangle((385, 0, 405, H), fill=sec)
        draw_rotated_text(img, design.brand, (322, 345), F_DISPLAY(56), (255, 255, 255), angle=-90)
        draw_rotated_text(img, f"ISO {design.iso_text} · 36 EXP", (322, 865), F_MONO(30), (255, 245, 235), angle=-90)
        # Geometric diagonal graphic stripe on right field
        draw.polygon([(405, 890), (W, 740), (W, 855), (405, 1005)], fill=(*pri, 235))
        draw.polygon([(405, 1015), (W, 865), (W, 915), (405, 1065)], fill=(*sec, 235))
        draw_rotated_text(img, design.title, (565, 505), F_IMPACT(108 if len(design.title) <= 9 else 84), ink, angle=-90)
        draw_rotated_text(img, design.subtitle, (715, 520), F_COND(30), sec, angle=-90)
        if design.badge:
            draw.rounded_rectangle((658, 920, 795, 1075), radius=10, fill=sec)
            b_ink = (18, 18, 20) if (sec[0] * 0.3 + sec[1] * 0.6 + sec[2] * 0.1) > 130 else (255, 255, 255)
            draw_centered_text(draw, design.badge, 726, 972, F_DISPLAY(52), b_ink)

    arr = np.array(img, dtype=np.int16)
    noise_full = np.repeat(np.repeat(noise, 4, axis=0), 4, axis=1)[:H, :W]
    arr[:, :, :3] = np.clip(arr[:, :, :3] + noise_full, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), mode="RGBA")


def build_135_master(master_path: pathlib.Path) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    im = Image.open(master_path).convert("RGB")
    arr = np.array(im, dtype=np.float32) / 255.0
    H, W, _ = arr.shape

    S = 4
    m_hi = Image.new("L", (W * S, H * S), 0)
    md = ImageDraw.Draw(m_hi)
    md.rounded_rectangle((344 * S, 184 * S, 519 * S, 258 * S), radius=10 * S, fill=255)
    md.rounded_rectangle((212 * S, 251 * S, 646 * S, 299 * S), radius=14 * S, fill=255)
    md.rectangle((210 * S, 293 * S, 641 * S, 926 * S), fill=255)
    md.rounded_rectangle((212 * S, 919 * S, 647 * S, 967 * S), radius=14 * S, fill=255)
    alpha = np.array(m_hi.resize((W, H), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0

    lm = np.zeros((H, W), dtype=np.float32)
    lm[L135_Y0:L135_Y1 + 1, L135_X0:L135_X1 + 1] = 1.0
    for dy in range(3):
        w = (dy + 1) / 3.0
        lm[L135_Y0 + dy, L135_X0:L135_X1 + 1] *= w
        lm[L135_Y1 - dy, L135_X0:L135_X1 + 1] *= w
    lm[L135_Y0:L135_Y1 + 1, L135_X0] *= 0.55
    lm[L135_Y0:L135_Y1 + 1, L135_X1] *= 0.65

    lum = arr.mean(axis=2)
    label_lum = lum[L135_Y0:L135_Y1 + 1, L135_X0:L135_X1 + 1]
    ref_mid = float(np.percentile(label_lum[20:-20, 40:-40], 62))
    diffuse = np.clip(label_lum / max(ref_mid, 1e-4), 0.14, 1.12)
    spec_excess = np.clip((label_lum - ref_mid * 0.94) / 0.24, 0.0, 1.0)
    spec_excess[:8, :] = 0.0
    spec_excess[-8:, :] = 0.0
    spec_map = (spec_excess ** 1.65) * 0.25
    return arr, alpha, lm, diffuse, spec_map


def build_120_master(master_path: pathlib.Path) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    im = Image.open(master_path).convert("RGB")
    arr = np.array(im, dtype=np.float32) / 255.0
    H, W, _ = arr.shape

    S = 4
    m_hi = Image.new("L", (W * S, H * S), 0)
    md = ImageDraw.Draw(m_hi)
    md.rounded_rectangle((278 * S, 149 * S, 585 * S, 166 * S), radius=8 * S, fill=255)
    md.rounded_rectangle((278 * S, 985 * S, 585 * S, 1002 * S), radius=8 * S, fill=255)
    md.rectangle((310 * S, 164 * S, 553 * S, 987 * S), fill=255)
    alpha = np.array(m_hi.resize((W, H), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0

    lm = np.zeros((H, W), dtype=np.float32)
    lm[L120_Y0:L120_Y1 + 1, L120_X0:L120_X1 + 1] = 1.0
    for dy in range(3):
        w = (dy + 1) / 3.0
        lm[L120_Y0 + dy, L120_X0:L120_X1 + 1] *= w
        lm[L120_Y1 - dy, L120_X0:L120_X1 + 1] *= w
    lm[L120_Y0:L120_Y1 + 1, L120_X0] *= 0.65
    lm[L120_Y0:L120_Y1 + 1, L120_X1] *= 0.65

    lum = arr.mean(axis=2)
    label_lum = lum[L120_Y0:L120_Y1 + 1, L120_X0:L120_X1 + 1]
    ref_mid = float(np.percentile(label_lum[30:-30, 30:-30], 64))
    diffuse = np.clip(label_lum / max(ref_mid, 1e-4), 0.18, 1.12)
    spec_excess = np.clip((label_lum - ref_mid * 0.96) / 0.24, 0.0, 1.0)
    spec_excess[:8, :] = 0.0
    spec_excess[-8:, :] = 0.0
    spec_map = (spec_excess ** 1.75) * 0.16
    return arr, alpha, lm, diffuse, spec_map


def wrap_label_cylindrical(flat_rgba: Image.Image, out_w: int, out_h: int, arc_span: float) -> np.ndarray:
    src = np.array(flat_rgba.convert("RGB"), dtype=np.float32) / 255.0
    sh, sw, _ = src.shape
    xs = np.linspace(-0.985, 0.985, out_w, dtype=np.float32)
    theta = np.arcsin(xs)
    u = 0.5 + (theta / math.pi) * arc_span
    src_x = np.clip(u * (sw - 1), 0, sw - 1.001)
    ys = np.linspace(0, sh - 1.001, out_h, dtype=np.float32)

    x0 = np.floor(src_x).astype(np.int32)
    x1 = np.minimum(x0 + 1, sw - 1)
    fx = (src_x - x0)[None, :, None]
    y0 = np.floor(ys).astype(np.int32)
    y1 = np.minimum(y0 + 1, sh - 1)
    fy = (ys - y0)[:, None, None]

    c00 = src[y0[:, None], x0[None, :]]
    c10 = src[y0[:, None], x1[None, :]]
    c01 = src[y1[:, None], x0[None, :]]
    c11 = src[y1[:, None], x1[None, :]]
    return (c00 * (1.0 - fx) + c10 * fx) * (1.0 - fy) + (c01 * (1.0 - fx) + c11 * fx) * fy


def composite_roll(
    stock: dict[str, Any],
    m135: tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray],
    m120: tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray],
) -> Image.Image:
    design = design_for(stock)
    is_120 = design.layout == "spool_120"

    if is_120:
        master_rgb, alpha_mask, label_mask, diffuse_map, spec_map = m120
        x0, x1, y0, y1, crop_box, arc_span = L120_X0, L120_X1, L120_Y0, L120_Y1, CROP_120, 0.92
        flat = render_flat_120_spool(stock, design)
    else:
        master_rgb, alpha_mask, label_mask, diffuse_map, spec_map = m135
        x0, x1, y0, y1, crop_box, arc_span = L135_X0, L135_X1, L135_Y0, L135_Y1, CROP_135, 0.62
        flat = render_flat_135_label(stock, design)

    lw, lh = x1 - x0 + 1, y1 - y0 + 1
    wrapped = wrap_label_cylindrical(flat, lw, lh, arc_span)

    lit = wrapped * diffuse_map[:, :, None]
    spec = spec_map[:, :, None]
    lit = 1.0 - (1.0 - np.clip(lit, 0.0, 1.0)) * (1.0 - spec)

    xs = np.linspace(-1.0, 1.0, lw, dtype=np.float32)
    edge_falloff = np.clip(1.0 - (0.20 if is_120 else 0.14) * (xs ** 6), 0.74, 1.0)[None, :, None]
    lit = np.clip(lit * edge_falloff, 0.0, 1.0)

    comp = master_rgb.copy()
    sub_mask = label_mask[y0:y1 + 1, x0:x1 + 1, None]
    comp[y0:y1 + 1, x0:x1 + 1] = comp[y0:y1 + 1, x0:x1 + 1] * (1.0 - sub_mask) + lit * sub_mask

    rgba = np.zeros((comp.shape[0], comp.shape[1], 4), dtype=np.uint8)
    rgba[:, :, :3] = np.clip(comp * 255.0, 0, 255).astype(np.uint8)
    rgba[:, :, 3] = np.clip(alpha_mask * 255.0, 0, 255).astype(np.uint8)

    full = Image.fromarray(rgba, mode="RGBA").crop(crop_box)
    shadow = Image.new("RGBA", full.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sw, sh = full.size
    if is_120:
        sd.ellipse((int(sw * 0.20), int(sh * 0.945), int(sw * 0.80), int(sh * 0.985)), fill=(0, 0, 0, 140))
    else:
        sd.ellipse((int(sw * 0.09), int(sh * 0.942), int(sw * 0.91), int(sh * 0.985)), fill=(0, 0, 0, 145))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=9))
    out = Image.alpha_composite(shadow, full)
    return out.resize((OUT_W, OUT_H), Image.Resampling.LANCZOS)


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate all 73 realistic 3D 135 & 120 film roll PNGs for AgXLab.")
    parser.add_argument("--master-135", type=pathlib.Path, default=DEFAULT_MASTER_135)
    parser.add_argument("--master-120", type=pathlib.Path, default=DEFAULT_MASTER_120)
    parser.add_argument("--pack", type=pathlib.Path, default=DEFAULT_PACK)
    parser.add_argument("--output", type=pathlib.Path, default=DEFAULT_OUT)
    parser.add_argument("--preview-sheet", type=pathlib.Path, default=None)
    args = parser.parse_args()

    pack = json.loads(args.pack.read_text(encoding="utf-8"))
    films = pack["films"]

    m135 = build_135_master(args.master_135)
    m120 = build_120_master(args.master_120)
    args.output.mkdir(parents=True, exist_ok=True)

    rendered: dict[str, Image.Image] = {}
    total_bytes = 0
    n120 = 0
    for stock in films:
        if stock["id"] in MEDIUM_FORMAT_120_IDS:
            n120 += 1
        img = composite_roll(stock, m135, m120)
        out_file = args.output / f"{stock['id']}.png"
        quant = img.quantize(colors=256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.FLOYDSTEINBERG)
        quant.save(out_file, "PNG", optimize=True)
        total_bytes += out_file.stat().st_size
        rendered[stock["id"]] = img

    print(
        f"Generated {len(films)} realistic 3D film rolls ({len(films) - n120}x 135 + {n120}x 120) "
        f"in {args.output} ({total_bytes / 1024 / 1024:.2f} MB total, avg {total_bytes / len(films) / 1024:.1f} KB)"
    )

    if args.preview_sheet:
        showcase_ids = [
            "cinestill_800t", "kodak_portra_160", "kodak_portra_400", "fujifilm_pro_400h", "fujifilm_reala_ace_negs",
            "kodak_gold_200", "fujifilm_velvia_50_fotufilm", "ilford_hp5_plus_400", "ilford_fp4_plus_fotufilm", "kodak_tri_x_400",
            "kodak_ektar_100", "kodak_ektachrome_100", "kodak_vision3_500t", "fujifilm_neopan_acros_100_ii", "harman_phoenix_200_fotufilm",
        ]
        cols, rows = 5, 3
        cell_w, cell_h = 260, 425
        sheet = Image.new("RGB", (cols * cell_w + 80, rows * cell_h + 90), (14, 14, 15))
        sd = ImageDraw.Draw(sheet)
        label_font = F_SERIF(23)
        for idx, sid in enumerate(showcase_ids):
            r, c = divmod(idx, cols)
            x = 40 + c * cell_w + (cell_w - OUT_W) // 2
            y = 40 + r * cell_h
            sheet.paste(rendered[sid], (x, y), rendered[sid])
            st = next(f for f in films if f["id"] == sid)
            short = st["name"].replace("Fujifilm ", "Fuji ").replace("Kodak ", "").replace("Ilford ", "").replace("LomoChrome ", "Lomo ")[:16]
            bb = sd.textbbox((0, 0), short, font=label_font)
            tw = bb[2] - bb[0]
            sd.text((40 + c * cell_w + (cell_w - tw) // 2, y + OUT_H + 8), short, font=label_font, fill=(185, 178, 168))
        args.preview_sheet.parent.mkdir(parents=True, exist_ok=True)
        sheet.save(args.preview_sheet, "PNG")
        print("Saved preview sheet:", args.preview_sheet)


if __name__ == "__main__":
    main()
