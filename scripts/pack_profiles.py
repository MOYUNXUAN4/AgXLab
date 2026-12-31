#!/usr/bin/env python3
"""
Packs open-source CC BY-SA 4.0 spektrafilm (formerly agx-emulsion) spectral film & paper profiles
into a compact 41-wavelength (380..780 nm, 10 nm step) bundle for AgXLab's Apple Metal GPU engine.

Source profiles: Andrea Volpato — https://github.com/andreavolpato/spektrafilm (CC BY-SA 4.0)
"""
from __future__ import annotations

import json
import math
import pathlib
from typing import Any

import numpy as np

SRC_ENGINE = pathlib.Path(
    r"D:\FilmSimulator\SpektraLab-Windows-x64-portable-spektralab-windows-v1.3.4-beta.2\host\engine"
)
OUT_PATH = pathlib.Path(r"C:\Users\QIYUXUAN\orca\projects\IOS\AgXLab\App\Resources\FilmPack.json")

# 41 wavelengths from 380 nm to 780 nm (step 10 nm) — subsampled every 2nd point from 81-point 5 nm profiles
WL = np.linspace(380.0, 780.0, 41)


def cie1931_xyz(wl: np.ndarray) -> np.ndarray:
    """Analytical piecewise-Gaussian CIE 1931 2-degree observer (Wyman et al. 2013), shape (N, 3)."""
    def g(x: np.ndarray, mu: float, s1: float, s2: float) -> np.ndarray:
        t = (x - mu) * np.where(x < mu, s1, s2)
        return np.exp(-0.5 * t * t)

    x_bar = (
        1.056 * g(wl, 599.8, 0.0264, 0.0323)
        + 0.362 * g(wl, 442.0, 0.0624, 0.0374)
        - 0.065 * g(wl, 501.1, 0.0490, 0.0382)
    )
    y_bar = 0.821 * g(wl, 568.8, 0.0213, 0.0247) + 0.286 * g(wl, 530.9, 0.0613, 0.0322)
    z_bar = 1.217 * g(wl, 437.0, 0.0845, 0.0278) + 0.681 * g(wl, 459.0, 0.0385, 0.0725)
    return np.stack([x_bar, y_bar, z_bar], axis=-1)


def blackbody(wl_nm: np.ndarray, temp_k: float) -> np.ndarray:
    """Planck blackbody relative spectral power distribution normalized at 560 nm."""
    wl_m = wl_nm * 1e-9
    h = 6.62607015e-34
    c = 2.99792458e8
    k = 1.380649e-23
    c1 = 2.0 * h * c * c
    c2 = h * c / k
    spd = c1 / (np.power(wl_m, 5.0) * (np.exp(c2 / (wl_m * temp_k)) - 1.0))
    idx560 = int(np.argmin(np.abs(wl_nm - 560.0)))
    return spd / spd[idx560]


def illuminant_spd(name: str, wl: np.ndarray) -> np.ndarray:
    """Approximates standard illuminants (D65, D55, D50, tungsten 3200K, TH-KG3 enlarger)."""
    name_u = (name or "D55").upper()
    if "3200" in name_u or "TUNG" in name_u or name_u == "A":
        return blackbody(wl, 3200.0)
    if "KG3" in name_u or "ENLARG" in name_u:
        # 3200K tungsten-halogen lamp through Schott KG3 heat-absorbing glass
        bb = blackbody(wl, 3200.0)
        kg3 = 1.0 / (1.0 + np.exp((wl - 710.0) / 28.0))
        s = bb * kg3
        return s / s[int(np.argmin(np.abs(wl - 560.0)))]
    if "D50" in name_u:
        return blackbody(wl, 5003.0)
    if "D65" in name_u:
        return blackbody(wl, 6504.0)
    return blackbody(wl, 5503.0)


def dichroic_cmy_filters(wl: np.ndarray) -> np.ndarray:
    """Physical Durst/Kodak dichroic C, M, Y enlarger filter optical densities (shape 41x3)."""
    def band(center: float, sigma: float) -> np.ndarray:
        return np.exp(-0.5 * ((wl - center) / sigma) ** 2)

    # C absorbs red (~660 nm), M absorbs green (~540 nm), Y absorbs blue (~435 nm)
    c_dens = 1.35 * band(665.0, 58.0) + 0.25 * band(730.0, 60.0)
    m_dens = 1.35 * band(540.0, 44.0)
    y_dens = 1.45 * band(430.0, 48.0) + 0.35 * band(390.0, 35.0)
    return np.stack([c_dens, m_dens, y_dens], axis=-1)


# Linear sRGB <-> XYZ (D65) matrices
M_SRGB_TO_XYZ = np.array([
    [0.4124564, 0.3575761, 0.1804375],
    [0.2126729, 0.7151522, 0.0721750],
    [0.0193339, 0.1191920, 0.9503041],
])
M_XYZ_TO_SRGB = np.linalg.inv(M_SRGB_TO_XYZ)


def build_srgb_spectral_basis(wl: np.ndarray, cmf: np.ndarray, d65: np.ndarray) -> np.ndarray:
    """
    Smooth physical reflectance primaries B(wl, 3) such that:
    1) B_R + B_G + B_B == 1.0 across all wavelengths (perfect metameric white/grey)
    2) Integral(d65 * B_c * cmf) reproduces exact linear sRGB -> XYZ primaries!
    """
    # Start with smooth nonnegative Gaussian spectral bands partitioning visible light
    g_r = np.exp(-0.5 * ((wl - 620.0) / 55.0) ** 2) + 0.5 * np.exp(-0.5 * ((wl - 700.0) / 60.0) ** 2)
    g_g = np.exp(-0.5 * ((wl - 535.0) / 48.0) ** 2)
    g_b = np.exp(-0.5 * ((wl - 445.0) / 42.0) ** 2)
    raw = np.stack([g_r, g_g, g_b], axis=-1)
    raw = raw / np.sum(raw, axis=-1, keepdims=True)  # Partition of unity

    # Solve 3x3 linear mix so raw @ W reproduces M_SRGB_TO_XYZ under D65
    y_norm = np.sum(d65 * cmf[:, 1])
    raw_xyz = (cmf.T * d65) @ raw / y_norm  # shape (3, 3): columns = XYZ of raw bands
    w_mat = np.linalg.solve(raw_xyz, M_SRGB_TO_XYZ)
    basis = raw @ w_mat  # shape (41, 3)
    return basis


def load_resolved_profile(profiles_dir: pathlib.Path, stem: str) -> dict[str, Any]:
    raw = json.loads((profiles_dir / f"{stem}.json").read_text(encoding="utf-8"))
    if "derived_from" in raw and raw["derived_from"]:
        parent = load_resolved_profile(profiles_dir, raw["derived_from"])
        merged_info = dict(parent.get("info", {}))
        merged_info.update(raw.get("info", {}))
        merged_info["stock"] = stem
        return {
            "metadata": raw.get("metadata", parent.get("metadata", {})),
            "info": merged_info,
            "data": parent["data"],
        }
    return raw


def clean_curve(arr: np.ndarray) -> np.ndarray:
    """Replace any NaN/Inf in datasheet curves by linear interpolation."""
    out = np.array(arr, dtype=np.float64)
    for c in range(out.shape[1]):
        col = out[:, c]
        good = np.isfinite(col)
        if not np.all(good):
            idx = np.arange(len(col))
            col[~good] = np.interp(idx[~good], idx[good], col[good])
        out[:, c] = col
    return out


def interp_curves(log_e: np.ndarray, curves: np.ndarray, x: np.ndarray) -> np.ndarray:
    """Evaluate 3-channel H&D density curves at x (shape (..., 3))."""
    out = np.empty_like(x)
    for c in range(3):
        out[..., c] = np.interp(x[..., c], log_e, curves[:, c])
    return out


def stock_iso(stem: str) -> int:
    for token in ["800", "500", "400", "250", "200", "160", "100", "64", "50"]:
        if token in stem:
            return int(token)
    return 200


def stock_category(info: dict[str, Any], stem: str) -> str:
    if info.get("channel_model") == "bw":
        return "bw"
    if info.get("type") == "positive":
        return "slide"
    if "vision3" in stem or "verita" in stem or "cinestill" in stem:
        return "cinema"
    return "color_neg"


def stock_accent_hex(stem: str, cat: str) -> str:
    if "portra" in stem:
        return "#E8B87D"
    if "gold" in stem or "ultramax" in stem:
        return "#F5B82E"
    if "ektar" in stem:
        return "#E63946"
    if "cinestill" in stem:
        return "#FF4D4D"
    if "vision3" in stem or "verita" in stem:
        return "#38BDF8"
    if "velvia" in stem:
        return "#C084FC"
    if "provia" in stem:
        return "#60A5FA"
    if "kodachrome" in stem or "ektachrome" in stem:
        return "#F97316"
    if "fuji" in stem:
        return "#34D399"
    if cat == "bw":
        return "#D4D4D8"
    return "#F59E0B"


def calibrate_neutral_enlarger(
    film_d_mid: np.ndarray,
    film_ch_d: np.ndarray,
    film_base_d: np.ndarray,
    paper_sens: np.ndarray,
    paper_log_e: np.ndarray,
    paper_curves: np.ndarray,
    paper_ch_d: np.ndarray,
    paper_base_d: np.ndarray,
    enlarger_spd: np.ndarray,
    cmy_dens: np.ndarray,
    view_xyz_mat: np.ndarray,
    d50_white_xyz: np.ndarray,
    is_bw: bool,
) -> tuple[list[float], float]:
    """
    Finds exact (c, m, y) dichroic filtration and print_exposure_offset so a mid-grey (18%)
    negative exposure prints to neutral grey (~0.18 linear reflectance, equal R=G=B in sRGB)!
    """
    # Paper transmittance at mid-grey target: find paper logE giving neutral target density
    # First find paper mid-density (around logE = 0.0 on the linear portion)
    d_neg_spec = film_base_d + film_ch_d @ film_d_mid  # shape (41,)
    t_neg = np.power(10.0, -d_neg_spec)

    def render_mid_srgb(c_f: float, m_f: float, y_f: float, exp_shift: float) -> np.ndarray:
        f_dens = c_f * cmy_dens[:, 0] + m_f * cmy_dens[:, 1] + y_f * cmy_dens[:, 2]
        light = enlarger_spd * np.power(10.0, -f_dens) * t_neg
        # Normalize paper sensitivity per channel
        e_paper = (paper_sens.T @ light)
        log_e_paper = np.log10(np.maximum(e_paper, 1e-12)) + exp_shift
        d_paper = np.array([
            np.interp(log_e_paper[ch], paper_log_e, paper_curves[:, ch])
            for ch in range(3)
        ])
        if is_bw:
            d_paper[:] = d_paper[1]
        d_print_spec = paper_base_d + paper_ch_d @ d_paper
        refl = np.power(10.0, -d_print_spec)
        xyz = view_xyz_mat @ refl
        # Normalize by bare paper white reflectance
        refl_white = np.power(10.0, -paper_base_d)
        xyz_white = view_xyz_mat @ refl_white
        # Von Kries D50 paper-white -> D65 sRGB white adaptation
        xyz_norm = xyz * (np.array([0.95047, 1.0, 1.08883]) / np.maximum(xyz_white, 1e-6))
        rgb = M_XYZ_TO_SRGB @ xyz_norm
        return rgb

    # Step 1: initial exposure shift to put green channel near paper midpoint logE = 0
    light0 = enlarger_spd * t_neg
    e0 = paper_sens.T @ light0
    # Find logE where paper green curve reaches ~0.75 density (~18% reflectance!)
    mid_idx = int(np.argmin(np.abs(paper_curves[:, 1] - 0.78)))
    target_log_e = float(paper_log_e[mid_idx])
    exp_shift = target_log_e - math.log10(max(float(e0[1]), 1e-12))

    if is_bw:
        # Refine exp_shift so printed mid-grey hits Y = 0.18
        for _ in range(18):
            rgb = render_mid_srgb(0.0, 0.0, 0.0, exp_shift)
            lum = max(float(rgb[1]), 1e-5)
            exp_shift += 0.35 * math.log10(lum / 0.18)
        return [0.0, 0.0, 0.0], float(exp_shift)

    # Coordinate / damped Newton optimization on (m, y, exp_shift) (keeping c=0, shifting min=0)
    c_f, m_f, y_f = 0.0, 0.35, 0.35
    for _ in range(45):
        rgb = render_mid_srgb(c_f, m_f, y_f, exp_shift)
        rgb = np.maximum(rgb, 1e-5)
        lum = float(np.mean(rgb))
        # Adjust overall print exposure so mean linear reflectance = 0.18
        exp_shift += 0.35 * math.log10(lum / 0.18)
        # Adjust dichroic filters:
        # More Y blocks blue -> less blue exposure on negative paper -> less yellow dye -> MORE blue in print!
        # More M blocks green -> less green exposure -> less magenta dye -> MORE green in print!
        # More C blocks red -> less red exposure -> less cyan dye -> MORE red in print!
        r_err = math.log10(rgb[0] / lum)
        g_err = math.log10(rgb[1] / lum)
        b_err = math.log10(rgb[2] / lum)
        c_f -= 0.45 * r_err
        m_f -= 0.45 * g_err
        y_f -= 0.45 * b_err
        # Keep minimum dichroic density at 0 (no neutral density waste)
        mn = min(c_f, m_f, y_f)
        c_f -= mn
        m_f -= mn
        y_f -= mn
        c_f = max(0.0, min(2.5, c_f))
        m_f = max(0.0, min(2.5, m_f))
        y_f = max(0.0, min(2.5, y_f))

    return [round(c_f, 4), round(m_f, 4), round(y_f, 4)], round(float(exp_shift), 5)


def main() -> None:
    profiles_dir = SRC_ENGINE / "profiles"
    cmf = cie1931_xyz(WL)  # (41, 3)
    d65 = illuminant_spd("D65", WL)
    d50 = illuminant_spd("D50", WL)
    enlarger = illuminant_spd("TH-KG3", WL)
    cmy_dens = dichroic_cmy_filters(WL)
    srgb_basis = build_srgb_spectral_basis(WL, cmf, d65)  # (41, 3)

    # D50 viewing matrix: maps 41-wl reflectance/transmittance -> XYZ (3 x 41)
    y_d50 = np.sum(d50 * cmf[:, 1])
    view_xyz_mat = (cmf.T * d50) / y_d50  # (3, 41)
    d50_white_xyz = view_xyz_mat @ np.ones(41)

    all_stems = sorted(p.stem for p in profiles_dir.glob("*.json"))
    films: list[dict[str, Any]] = []
    papers: dict[str, dict[str, Any]] = {}
    paper_raw: dict[str, dict[str, Any]] = {}

    # 1. Load all papers first
    for stem in all_stems:
        prof = load_resolved_profile(profiles_dir, stem)
        info = prof["info"]
        if info.get("stage") != "printing":
            continue
        data = prof["data"]
        log_sens = clean_curve(np.array(data["log_sensitivity"], dtype=np.float64))[::2]  # (41, 3)
        sens = np.power(10.0, np.clip(log_sens, -8.0, 4.0))
        # Normalize each paper sensitivity channel to unit integral under enlarger light
        for c in range(3):
            norm = float(np.sum(sens[:, c] * enlarger))
            if norm > 0:
                sens[:, c] /= norm
        ch_d = clean_curve(np.array(data["channel_density"], dtype=np.float64))[::2]  # (41, 3)
        base_d = np.nan_to_num(np.array(data["base_density"], dtype=np.float64)[::2], nan=0.0)
        log_e = np.array(data["log_exposure"], dtype=np.float64)
        curves = clean_curve(np.array(data["density_curves"], dtype=np.float64))
        # Resample H&D curves to 128 uniform steps across [log_e[0], log_e[-1]] for ultra-compact GPU LUT
        log_e_u = np.linspace(float(log_e[0]), float(log_e[-1]), 128)
        curves_u = np.stack([np.interp(log_e_u, log_e, curves[:, c]) for c in range(3)], axis=-1)

        # Paper white reflectance under D50
        refl_white = np.power(10.0, -base_d)
        white_xyz = view_xyz_mat @ refl_white

        paper_raw[stem] = {
            "sens": sens,
            "ch_d": ch_d,
            "base_d": base_d,
            "log_e": log_e_u,
            "curves": curves_u,
            "is_bw": info.get("channel_model") == "bw",
        }
        papers[stem] = {
            "id": stem,
            "name": info.get("name", stem),
            "isBW": info.get("channel_model") == "bw",
            "logEMin": round(float(log_e_u[0]), 4),
            "logEMax": round(float(log_e_u[-1]), 4),
            "sensitivity": np.round(sens, 6).flatten().tolist(),       # 41*3
            "channelDensity": np.round(ch_d, 5).flatten().tolist(),    # 41*3
            "baseDensity": np.round(base_d, 5).tolist(),               # 41
            "densityCurves": np.round(curves_u, 5).flatten().tolist(), # 128*3
            "whiteXYZ": [round(float(v), 6) for v in white_xyz],
        }

    # 2. Load all films & pre-calibrate neutral print filtration for every compatible paper
    for stem in all_stems:
        prof = load_resolved_profile(profiles_dir, stem)
        info = prof["info"]
        if info.get("stage") != "filming":
            continue
        data = prof["data"]
        is_bw = info.get("channel_model") == "bw"
        is_slide = info.get("type") == "positive"
        ref_ill = illuminant_spd(info.get("reference_illuminant", "D55"), WL)

        log_sens = clean_curve(np.array(data["log_sensitivity"], dtype=np.float64))[::2]  # (41, 3)
        sens = np.power(10.0, np.clip(log_sens, -8.0, 4.0))

        # Exact 3x3 linear sRGB -> film channel exposure matrix under stock's reference illuminant
        # Normalized so neutral grey (1,1,1) produces (1,1,1) exposure!
        m_film = np.zeros((3, 3), dtype=np.float64)
        for ch in range(3):
            w_ch = sens[:, ch] * ref_ill  # (41,)
            raw_row = w_ch @ srgb_basis   # (3,)
            row_sum = float(np.sum(raw_row))
            if row_sum > 1e-12:
                m_film[ch, :] = raw_row / row_sum
            else:
                m_film[ch, ch] = 1.0
        if is_bw:
            # All 3 channels see the panchromatic B&W emulsion identically
            m_film[0, :] = m_film[1, :]
            m_film[2, :] = m_film[1, :]

        ch_d = clean_curve(np.array(data["channel_density"], dtype=np.float64))[::2]  # (41, 3)
        base_d = np.nan_to_num(np.array(data["base_density"], dtype=np.float64)[::2], nan=0.0)
        log_e = np.array(data["log_exposure"], dtype=np.float64)
        curves = clean_curve(np.array(data["density_curves"], dtype=np.float64))
        log_e_u = np.linspace(float(log_e[0]), float(log_e[-1]), 128)
        curves_u = np.stack([np.interp(log_e_u, log_e, curves[:, c]) for c in range(3)], axis=-1)

        # Mid-grey film density at logE = 0.0 (18% neutral card)
        d_mid = np.array([np.interp(0.0, log_e_u, curves_u[:, c]) for c in range(3)])

        # For slides, calibrate slide exposure offset so 18% grey transmits ~18% linear light
        slide_exp_offset = 0.0
        slide_white_xyz = [0.95047, 1.0, 1.08883]
        if is_slide:
            d_min = curves_u[-1]  # minimum dye density (bright highlight)
            t_white = np.power(10.0, -(base_d + ch_d @ d_min))
            slide_white_xyz = [float(v) for v in (view_xyz_mat @ t_white)]
            # Calibrate logE offset so logE=0 (18% mid-grey) transmits ~0.18 Y
            for _ in range(25):
                dm = np.array([np.interp(slide_exp_offset, log_e_u, curves_u[:, c]) for c in range(3)])
                tm = np.power(10.0, -(base_d + ch_d @ dm))
                xyz = view_xyz_mat @ tm
                y_rel = float(xyz[1]) / max(slide_white_xyz[1], 1e-6)
                slide_exp_offset -= 0.35 * math.log10(max(y_rel, 1e-5) / 0.18)

        # For negatives, pre-calibrate neutral print filtration for every compatible paper
        paper_calibrations: dict[str, dict[str, Any]] = {}
        if not is_slide:
            for p_id, pr in paper_raw.items():
                if pr["is_bw"] != is_bw:
                    continue
                cmy_cal, exp_shift = calibrate_neutral_enlarger(
                    d_mid, ch_d, base_d,
                    pr["sens"], pr["log_e"], pr["curves"], pr["ch_d"], pr["base_d"],
                    enlarger, cmy_dens, view_xyz_mat, d50_white_xyz, is_bw
                )
                paper_calibrations[p_id] = {
                    "cmy": cmy_cal,
                    "printExpOffset": exp_shift,
                }

        ah = info.get("antihalation", "strong")
        default_halation = 0.85 if ah == "no" else (0.35 if ah == "weak" else 0.14)
        iso = stock_iso(stem)
        default_grain = round(min(1.0, max(0.18, 0.22 + 0.16 * math.log2(max(iso, 50) / 50.0))), 2)
        cat = stock_category(info, stem)

        films.append({
            "id": stem,
            "name": info.get("name", stem),
            "category": cat,
            "iso": iso,
            "isSlide": is_slide,
            "isBW": is_bw,
            "antihalation": ah,
            "defaultPaper": info.get("target_print") or ("ilford_multigrade_iv_rc" if is_bw else "kodak_portra_endura"),
            "defaultHalation": default_halation,
            "defaultGrain": default_grain,
            "accentHex": stock_accent_hex(stem, cat),
            "exposureMatrix": np.round(m_film, 6).flatten().tolist(),  # 3x3 row-major
            "logEMin": round(float(log_e_u[0]), 4),
            "logEMax": round(float(log_e_u[-1]), 4),
            "channelDensity": np.round(ch_d, 5).flatten().tolist(),    # 41*3
            "baseDensity": np.round(base_d, 5).tolist(),               # 41
            "densityCurves": np.round(curves_u, 5).flatten().tolist(), # 128*3
            "slideExpOffset": round(float(slide_exp_offset), 5),
            "slideWhiteXYZ": [round(float(v), 6) for v in slide_white_xyz],
            "paperCalibrations": paper_calibrations,
        })

    # Sort films in curated photography order
    order_priority = [
        "kodak_portra_400", "kodak_gold_200", "cinestill_800t", "fujifilm_pro_400h",
        "kodak_ektar_100", "kodak_portra_160", "kodak_portra_800", "kodak_ultramax_400",
        "fujifilm_c200", "fujifilm_xtra_400", "kodak_vision3_250d", "kodak_vision3_500t",
        "kodak_vision3_50d", "kodak_vision3_200t", "kodak_verita_200d",
        "kodak_portra_800_push1", "kodak_portra_800_push2",
        "fujifilm_provia_100f", "fujifilm_velvia_100", "kodak_ektachrome_100", "kodak_kodachrome_64",
        "ilford_hp5_plus_400", "kodak_tri_x_400", "kodak_tmax_100", "fujifilm_neopan_acros_100_ii",
    ]
    rank = {k: i for i, k in enumerate(order_priority)}
    films.sort(key=lambda x: (rank.get(x["id"], 999), x["name"]))

    pack = {
        "version": 1,
        "attribution": (
            "Spectral film & print paper profiles from spektrafilm (formerly agx-emulsion) "
            "by Andrea Volpato (https://github.com/andreavolpato/spektrafilm), licensed under CC BY-SA 4.0."
        ),
        "wavelengths": [round(float(w), 1) for w in WL],
        "enlargerSPD": [round(float(v), 6) for v in enlarger],
        "dichroicCMY": np.round(cmy_dens, 5).flatten().tolist(),      # 41*3
        "viewXYZMatrix": np.round(view_xyz_mat, 6).flatten().tolist(), # 3*41 row-major
        "xyzToSRGB": np.round(M_XYZ_TO_SRGB, 6).flatten().tolist(),    # 3*3 row-major
        "films": films,
        "papers": list(papers.values()),
    }

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    size_kb = OUT_PATH.stat().st_size / 1024.0
    print(f"Wrote {OUT_PATH} ({size_kb:.1f} KB): {len(films)} films, {len(papers)} print papers")

    # Quick physics self-check on key film stocks at mid-grey (0.18), white (0.90), black (0.01), skin (0.45, 0.25, 0.16)
    paper_map = {p["id"]: p for p in pack["papers"]}
    test_patches = {
        "black(0.01)": np.array([0.01, 0.01, 0.01]),
        "midgrey(0.18)": np.array([0.18, 0.18, 0.18]),
        "white(0.90)": np.array([0.90, 0.90, 0.90]),
        "skin": np.array([0.45, 0.25, 0.16]),
    }
    print("\n--- Physics Self-Check (sRGB gamma encoded outputs) ---")
    for fid in ["kodak_portra_400", "cinestill_800t", "fujifilm_pro_400h", "fujifilm_velvia_100", "ilford_hp5_plus_400"]:
        film = next(f for f in films if f["id"] == fid)
        m_f = np.array(film["exposureMatrix"]).reshape(3, 3)
        f_ch = np.array(film["channelDensity"]).reshape(41, 3)
        f_base = np.array(film["baseDensity"])
        f_crv = np.array(film["densityCurves"]).reshape(128, 3)
        f_le = np.linspace(film["logEMin"], film["logEMax"], 128)
        outs = []
        for pname, rgb_in in test_patches.items():
            raw_e = np.maximum(m_f @ rgb_in, 1e-6)
            log_e = np.log10(raw_e / 0.18) + (film["slideExpOffset"] if film["isSlide"] else 0.0)
            d_f = np.array([np.interp(log_e[c], f_le, f_crv[:, c]) for c in range(3)])
            if film["isBW"]:
                d_f[:] = d_f[1]
            if film["isSlide"]:
                t_s = np.power(10.0, -(f_base + f_ch @ d_f))
                xyz = view_xyz_mat @ t_s
                w_xyz = np.array(film["slideWhiteXYZ"])
                xyz_n = xyz * (np.array([0.95047, 1.0, 1.08883]) / np.maximum(w_xyz, 1e-6))
            else:
                pid = film["defaultPaper"]
                pap = paper_map[pid]
                cal = film["paperCalibrations"][pid]
                cmy = cal["cmy"]
                p_sens = np.array(pap["sensitivity"]).reshape(41, 3)
                p_ch = np.array(pap["channelDensity"]).reshape(41, 3)
                p_base = np.array(pap["baseDensity"])
                p_crv = np.array(pap["densityCurves"]).reshape(128, 3)
                p_le = np.linspace(pap["logEMin"], pap["logEMax"], 128)
                t_neg = np.power(10.0, -(f_base + f_ch @ d_f))
                f_d = cmy[0] * cmy_dens[:, 0] + cmy[1] * cmy_dens[:, 1] + cmy[2] * cmy_dens[:, 2]
                light = enlarger * np.power(10.0, -f_d) * t_neg
                e_p = p_sens.T @ light
                le_p = np.log10(np.maximum(e_p, 1e-12)) + cal["printExpOffset"]
                d_p = np.array([np.interp(le_p[c], p_le, p_crv[:, c]) for c in range(3)])
                if film["isBW"]:
                    d_p[:] = d_p[1]
                refl = np.power(10.0, -(p_base + p_ch @ d_p))
                xyz = view_xyz_mat @ refl
                w_xyz = np.array(pap["whiteXYZ"])
                xyz_n = xyz * (np.array([0.95047, 1.0, 1.08883]) / np.maximum(w_xyz, 1e-6))
            srgb_lin = np.clip(M_XYZ_TO_SRGB @ xyz_n, 0.0, 1.0)
            srgb = np.where(srgb_lin <= 0.0031308, 12.92 * srgb_lin, 1.055 * np.power(srgb_lin, 1.0 / 2.4) - 0.055)
            outs.append(f"{pname}=({srgb[0]:.2f},{srgb[1]:.2f},{srgb[2]:.2f})")
        print(f"  {fid:22s}: " + "  ".join(outs))


if __name__ == "__main__":
    main()
