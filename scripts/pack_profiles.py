#!/usr/bin/env python3
"""
Packs 82 unique open-source CC BY-SA 4.0 physical spectral film & print paper profiles
(73 film stocks + 9 darkroom print papers) into a compact 41-wavelength (380..780 nm, 10 nm step)
bundle for AgXLab's Apple Metal GPU engine.

Upstream Open-Source Data Attribution (CC BY-SA 4.0 / GPL-3.0):
- Core 28 profiles: Andrea Volpato — https://github.com/andreavolpato/spektrafilm (CC BY-SA 4.0)
- B&W & CineStill 800T profiles: Hanze Qiu — https://github.com/JamesQiu2005/SpektraLab (GPL-3.0)
- Fotufilm 29 profiles: MUAStudio Inc. — https://github.com/DhaliwalX/fotufilm-engine (CC BY-SA 4.0)
- Negs 23 profiles: Noah Haasis — https://github.com/noahhaasis/negs (CC BY-SA 4.0)
- Aggregated upstream release synced from https://github.com/akinal5765-byte/Silverphase (GPL-3.0)
"""
from __future__ import annotations

import argparse
import json
import math
import os
import pathlib
import re
from typing import Any

import numpy as np

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_OUT_PATH = REPO_ROOT / "App" / "Resources" / "FilmPack.json"

# Skip 4 exact duplicate Fotufilm aliases where primary SpektraLab profiles already exist
SKIP_DUPLICATES = {
    "cinestill_800t_fotufilm",
    "fujifilm_acros_100_ii_fotufilm",
    "ilford_hp5_plus_fotufilm",
    "kodak_tmax_100_fotufilm",
}

WL = np.linspace(380.0, 780.0, 41)


def cie1931_xyz(wl: np.ndarray) -> np.ndarray:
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
    name_u = (name or "D55").upper()
    if "3200" in name_u or "TUNG" in name_u or name_u == "A":
        return blackbody(wl, 3200.0)
    if "KG3" in name_u or "ENLARG" in name_u:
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
    def band(center: float, sigma: float) -> np.ndarray:
        return np.exp(-0.5 * ((wl - center) / sigma) ** 2)

    c_dens = 1.35 * band(665.0, 58.0) + 0.25 * band(730.0, 60.0)
    m_dens = 1.35 * band(540.0, 44.0)
    y_dens = 1.45 * band(430.0, 48.0) + 0.35 * band(390.0, 35.0)
    return np.stack([c_dens, m_dens, y_dens], axis=-1)


M_SRGB_TO_XYZ = np.array([
    [0.4124564, 0.3575761, 0.1804375],
    [0.2126729, 0.7151522, 0.0721750],
    [0.0193339, 0.1191920, 0.9503041],
])
M_XYZ_TO_SRGB = np.linalg.inv(M_SRGB_TO_XYZ)


def build_srgb_spectral_basis(wl: np.ndarray, cmf: np.ndarray, d65: np.ndarray) -> np.ndarray:
    g_r = np.exp(-0.5 * ((wl - 620.0) / 55.0) ** 2) + 0.5 * np.exp(-0.5 * ((wl - 700.0) / 60.0) ** 2)
    g_g = np.exp(-0.5 * ((wl - 535.0) / 48.0) ** 2)
    g_b = np.exp(-0.5 * ((wl - 445.0) / 42.0) ** 2)
    raw = np.stack([g_r, g_g, g_b], axis=-1)
    raw = raw / np.sum(raw, axis=-1, keepdims=True)
    y_norm = np.sum(d65 * cmf[:, 1])
    raw_xyz = (cmf.T * d65) @ raw / y_norm
    w_mat = np.linalg.solve(raw_xyz, M_SRGB_TO_XYZ)
    return raw @ w_mat


def load_resolved_profile(file_map: dict[str, pathlib.Path], stem: str) -> dict[str, Any]:
    raw = json.loads(file_map[stem].read_text(encoding="utf-8"))
    if "derived_from" in raw and raw["derived_from"]:
        parent = load_resolved_profile(file_map, raw["derived_from"])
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
    out = np.array(arr, dtype=np.float64)
    if out.ndim == 1:
        good = np.isfinite(out)
        if not np.all(good):
            idx = np.arange(len(out))
            out[~good] = np.interp(idx[~good], idx[good], out[good])
        return out
    for c in range(out.shape[1]):
        col = out[:, c]
        good = np.isfinite(col)
        if not np.all(good):
            idx = np.arange(len(col))
            col[~good] = np.interp(idx[~good], idx[good], col[good])
        out[:, c] = col
    return out


def resample_spectral_2d(arr: np.ndarray) -> np.ndarray:
    """Resamples an (N, 3) spectral table over 380..780 nm onto our 41-point grid."""
    arr = clean_curve(arr)
    n = arr.shape[0]
    if n == 81:
        return arr[::2]
    if n == 41:
        return arr
    src_wl = np.linspace(380.0, 780.0, n)
    return np.stack([np.interp(WL, src_wl, arr[:, c]) for c in range(3)], axis=-1)


def resample_spectral_1d(arr: np.ndarray) -> np.ndarray:
    arr = np.nan_to_num(np.array(arr, dtype=np.float64), nan=0.0)
    n = arr.shape[0]
    if n == 81:
        return arr[::2]
    if n == 41:
        return arr
    src_wl = np.linspace(380.0, 780.0, n)
    return np.interp(WL, src_wl, arr)


def stock_iso(info: dict[str, Any], stem: str) -> int:
    if isinstance(info.get("iso"), (int, float)) and info["iso"] > 0:
        return int(info["iso"])
    if isinstance(info.get("box_speed"), (int, float)) and info["box_speed"] > 0:
        return int(info["box_speed"])
    if "fp4" in stem:
        return 125
    if "reala_ace" in stem:
        return 100
    if "aerochrome" in stem or "infrared" in stem:
        return 400
    if "metropolis" in stem:
        return 400
    if "turquoise" in stem:
        return 200
    for token in ["3200", "1600", "800", "500", "400", "250", "200", "160", "125", "100", "64", "50", "25"]:
        if re.search(rf"(^|_|\D){token}(\D|_|$)", stem):
            return int(token)
    return 200


def stock_category(info: dict[str, Any], stem: str) -> str:
    if info.get("channel_model") == "bw":
        return "bw"
    if any(k in stem for k in ["aerochrome", "infrared", "lomochrome", "phoenix"]):
        return "experimental"
    if info.get("type") == "positive":
        return "slide"
    if any(k in stem for k in ["vision3", "verita", "cinestill", "eterna", "reala_500d", "exr_100t", "f64d"]):
        return "cinema"
    return "color_neg"


def stock_accent_hex(stem: str, cat: str) -> str:
    if "portra" in stem:
        return "#E8B87D"
    if "gold" in stem or "ultramax" in stem or "kodacolor" in stem:
        return "#F5B82E"
    if "ektar" in stem or "phoenix" in stem:
        return "#E63946"
    if "cinestill" in stem:
        return "#FF4D4D"
    if "aerochrome" in stem or "infrared" in stem:
        return "#EC4899"
    if "turquoise" in stem:
        return "#14B8A6"
    if "metropolis" in stem:
        return "#84CC16"
    if "eterna" in stem:
        return "#2DD4BF"
    if "vision3" in stem or "verita" in stem or "exr" in stem:
        return "#38BDF8"
    if "velvia" in stem:
        return "#C084FC"
    if "provia" in stem or "astia" in stem or "sensia" in stem:
        return "#60A5FA"
    if "kodachrome" in stem or "ektachrome" in stem or "aerocolor" in stem:
        return "#F97316"
    if "fuji" in stem:
        return "#34D399"
    if "agfa" in stem or "konica" in stem:
        return "#FB7185"
    if cat == "bw":
        return "#D4D4D8"
    return "#F59E0B"


def clean_display_name(raw_name: str) -> str:
    return re.sub(r"\s*\((Fotufilm|Negs)\)\s*$", "", raw_name or "").strip()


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
    is_bw: bool,
) -> tuple[list[float], float]:
    d_neg_spec = film_base_d + film_ch_d @ film_d_mid
    t_neg = np.power(10.0, -d_neg_spec)

    def render_mid_srgb(c_f: float, m_f: float, y_f: float, exp_shift: float) -> np.ndarray:
        f_dens = c_f * cmy_dens[:, 0] + m_f * cmy_dens[:, 1] + y_f * cmy_dens[:, 2]
        light = enlarger_spd * np.power(10.0, -f_dens) * t_neg
        e_paper = paper_sens.T @ light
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
        refl_white = np.power(10.0, -paper_base_d)
        xyz_white = view_xyz_mat @ refl_white
        xyz_norm = xyz * (np.array([0.95047, 1.0, 1.08883]) / np.maximum(xyz_white, 1e-6))
        return M_XYZ_TO_SRGB @ xyz_norm

    light0 = enlarger_spd * t_neg
    e0 = paper_sens.T @ light0
    mid_idx = int(np.argmin(np.abs(paper_curves[:, 1] - 0.78)))
    target_log_e = float(paper_log_e[mid_idx])
    exp_shift = target_log_e - math.log10(max(float(e0[1]), 1e-12))

    if is_bw:
        for _ in range(18):
            rgb = render_mid_srgb(0.0, 0.0, 0.0, exp_shift)
            lum = max(float(rgb[1]), 1e-5)
            exp_shift += 0.35 * math.log10(lum / 0.18)
        return [0.0, 0.0, 0.0], round(float(exp_shift), 5)

    c_f, m_f, y_f = 0.0, 0.35, 0.35
    for _ in range(45):
        rgb = np.maximum(render_mid_srgb(c_f, m_f, y_f, exp_shift), 1e-5)
        lum = float(np.mean(rgb))
        exp_shift += 0.35 * math.log10(lum / 0.18)
        c_f -= 0.45 * math.log10(rgb[0] / lum)
        m_f -= 0.45 * math.log10(rgb[1] / lum)
        y_f -= 0.45 * math.log10(rgb[2] / lum)
        mn = min(c_f, m_f, y_f)
        c_f = max(0.0, min(2.5, c_f - mn))
        m_f = max(0.0, min(2.5, m_f - mn))
        y_f = max(0.0, min(2.5, y_f - mn))

    return [round(c_f, 4), round(m_f, 4), round(y_f, 4)], round(float(exp_shift), 5)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Pack open-source spectral film and print paper profiles into FilmPack.json."
    )
    parser.add_argument(
        "--upstream-dir",
        action="append",
        dest="upstream_dirs",
        type=pathlib.Path,
        help="Directory containing upstream profile JSON files (repeatable; falls back to AGXLAB_UPSTREAM_DIRS).",
    )
    parser.add_argument(
        "--output",
        type=pathlib.Path,
        default=DEFAULT_OUT_PATH,
        help=f"Output FilmPack.json path (default: {DEFAULT_OUT_PATH})",
    )
    args = parser.parse_args()
    if not args.upstream_dirs:
        env_dirs = os.environ.get("AGXLAB_UPSTREAM_DIRS", "").strip()
        if env_dirs:
            args.upstream_dirs = [pathlib.Path(p) for p in env_dirs.split(os.pathsep) if p.strip()]
        else:
            parser.error("Provide at least one --upstream-dir or set AGXLAB_UPSTREAM_DIRS.")
    return args


def main() -> None:
    args = parse_args()
    out_path: pathlib.Path = args.output
    file_map: dict[str, pathlib.Path] = {}
    for d in args.upstream_dirs:
        if not d.is_dir():
            raise SystemExit(f"Upstream profile directory not found: {d}")
        for p in sorted(d.glob("*.json")):
            file_map[p.stem] = p
    if not file_map:
        raise SystemExit("No upstream profile JSON files found.")

    cmf = cie1931_xyz(WL)
    d65 = illuminant_spd("D65", WL)
    d50 = illuminant_spd("D50", WL)
    enlarger = illuminant_spd("TH-KG3", WL)
    cmy_dens = dichroic_cmy_filters(WL)
    srgb_basis = build_srgb_spectral_basis(WL, cmf, d65)

    y_d50 = np.sum(d50 * cmf[:, 1])
    view_xyz_mat = (cmf.T * d50) / y_d50

    all_stems = sorted(k for k in file_map.keys() if k not in SKIP_DUPLICATES)
    films: list[dict[str, Any]] = []
    papers: dict[str, dict[str, Any]] = {}
    paper_raw: dict[str, dict[str, Any]] = {}

    # 1. Load all print papers
    for stem in all_stems:
        prof = load_resolved_profile(file_map, stem)
        info = prof["info"]
        if info.get("stage") != "printing":
            continue
        data = prof["data"]
        log_sens = resample_spectral_2d(np.array(data["log_sensitivity"], dtype=np.float64))
        sens = np.power(10.0, np.clip(log_sens, -8.0, 4.0))
        for c in range(3):
            norm = float(np.sum(sens[:, c] * enlarger))
            if norm > 0:
                sens[:, c] /= norm
        ch_d = resample_spectral_2d(np.array(data["channel_density"], dtype=np.float64))
        base_d = resample_spectral_1d(np.array(data["base_density"], dtype=np.float64))
        log_e = np.array(data["log_exposure"], dtype=np.float64)
        curves = clean_curve(np.array(data["density_curves"], dtype=np.float64))
        log_e_u = np.linspace(float(log_e[0]), float(log_e[-1]), 128)
        curves_u = np.stack([np.interp(log_e_u, log_e, curves[:, c]) for c in range(3)], axis=-1)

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
            "name": clean_display_name(info.get("name", stem)),
            "isBW": info.get("channel_model") == "bw",
            "logEMin": round(float(log_e_u[0]), 4),
            "logEMax": round(float(log_e_u[-1]), 4),
            "sensitivity": np.round(sens, 6).flatten().tolist(),
            "channelDensity": np.round(ch_d, 5).flatten().tolist(),
            "baseDensity": np.round(base_d, 5).tolist(),
            "densityCurves": np.round(curves_u, 5).flatten().tolist(),
            "whiteXYZ": [round(float(v), 6) for v in white_xyz],
        }

    # 2. Load all film stocks
    for stem in all_stems:
        prof = load_resolved_profile(file_map, stem)
        info = prof["info"]
        if info.get("stage") != "filming":
            continue
        data = prof["data"]
        is_bw = info.get("channel_model") == "bw"
        is_slide = info.get("type") == "positive"
        ref_ill = illuminant_spd(info.get("reference_illuminant", "D55"), WL)

        log_sens = resample_spectral_2d(np.array(data["log_sensitivity"], dtype=np.float64))
        sens = np.power(10.0, np.clip(log_sens, -8.0, 4.0))

        m_film = np.zeros((3, 3), dtype=np.float64)
        for ch in range(3):
            w_ch = sens[:, ch] * ref_ill
            raw_row = w_ch @ srgb_basis
            row_sum = float(np.sum(raw_row))
            if row_sum > 1e-12:
                m_film[ch, :] = raw_row / row_sum
            else:
                m_film[ch, ch] = 1.0
        if is_bw:
            m_film[0, :] = m_film[1, :]
            m_film[2, :] = m_film[1, :]

        ch_d = resample_spectral_2d(np.array(data["channel_density"], dtype=np.float64))
        base_d = resample_spectral_1d(np.array(data["base_density"], dtype=np.float64))
        log_e = np.array(data["log_exposure"], dtype=np.float64)
        curves = clean_curve(np.array(data["density_curves"], dtype=np.float64))
        log_e_u = np.linspace(float(log_e[0]), float(log_e[-1]), 128)
        curves_u = np.stack([np.interp(log_e_u, log_e, curves[:, c]) for c in range(3)], axis=-1)

        d_mid = np.array([np.interp(0.0, log_e_u, curves_u[:, c]) for c in range(3)])

        slide_exp_offset = 0.0
        slide_white_xyz = [0.95047, 1.0, 1.08883]
        if is_slide:
            d_min = curves_u[-1]
            t_white = np.power(10.0, -(base_d + ch_d @ d_min))
            slide_white_xyz = [float(v) for v in (view_xyz_mat @ t_white)]
            for _ in range(25):
                dm = np.array([np.interp(slide_exp_offset, log_e_u, curves_u[:, c]) for c in range(3)])
                tm = np.power(10.0, -(base_d + ch_d @ dm))
                xyz = view_xyz_mat @ tm
                y_rel = float(xyz[1]) / max(slide_white_xyz[1], 1e-6)
                slide_exp_offset -= 0.35 * math.log10(max(y_rel, 1e-5) / 0.18)

        paper_calibrations: dict[str, dict[str, Any]] = {}
        if not is_slide:
            for p_id, pr in paper_raw.items():
                if pr["is_bw"] != is_bw:
                    continue
                cmy_cal, exp_shift = calibrate_neutral_enlarger(
                    d_mid, ch_d, base_d,
                    pr["sens"], pr["log_e"], pr["curves"], pr["ch_d"], pr["base_d"],
                    enlarger, cmy_dens, view_xyz_mat, is_bw
                )
                paper_calibrations[p_id] = {
                    "cmy": cmy_cal,
                    "printExpOffset": exp_shift,
                }

        ah = info.get("antihalation", "strong")
        default_halation = 0.85 if ah == "no" else (0.35 if ah == "weak" else 0.14)
        iso = stock_iso(info, stem)
        default_grain = round(min(1.15, max(0.18, 0.22 + 0.16 * math.log2(max(iso, 50) / 50.0))), 2)
        cat = stock_category(info, stem)

        default_paper = info.get("target_print") or ("ilford_multigrade_iv_rc" if is_bw else "kodak_portra_endura")
        if default_paper not in paper_raw:
            default_paper = "ilford_multigrade_iv_rc" if is_bw else "kodak_portra_endura"

        films.append({
            "id": stem,
            "name": clean_display_name(info.get("name", stem)),
            "category": cat,
            "iso": iso,
            "isSlide": is_slide,
            "isBW": is_bw,
            "antihalation": ah,
            "defaultPaper": default_paper,
            "defaultHalation": default_halation,
            "defaultGrain": default_grain,
            "accentHex": stock_accent_hex(stem, cat),
            "exposureMatrix": np.round(m_film, 6).flatten().tolist(),
            "logEMin": round(float(log_e_u[0]), 4),
            "logEMax": round(float(log_e_u[-1]), 4),
            "channelDensity": np.round(ch_d, 5).flatten().tolist(),
            "baseDensity": np.round(base_d, 5).tolist(),
            "densityCurves": np.round(curves_u, 5).flatten().tolist(),
            "slideExpOffset": round(float(slide_exp_offset), 5),
            "slideWhiteXYZ": [round(float(v), 6) for v in slide_white_xyz],
            "paperCalibrations": paper_calibrations,
        })

    # Curated order: iconic classics first, then alphabetical within family
    order_priority = [
        "kodak_portra_400", "kodak_gold_200", "fujifilm_pro_400h", "fujifilm_reala_ace_negs",
        "kodak_ektar_100", "kodak_portra_160", "kodak_portra_800", "kodak_portra_400nc_negs",
        "kodak_portra_400vc_negs", "kodak_ultramax_400", "fujifilm_c200", "fujifilm_xtra_400",
        "fujifilm_superia_1600_negs", "fujifilm_pro_160ns_fotufilm", "fujifilm_pro_800z_negs",
        "cinestill_800t", "cinestill_400d_fotufilm", "kodak_vision3_250d", "kodak_vision3_500t",
        "kodak_vision3_50d", "kodak_vision3_200t", "fujifilm_eterna_250d_negs", "fujifilm_eterna_500_fotufilm",
        "fujifilm_eterna_vivid_250d_negs", "fujifilm_reala_500d_fotufilm",
        "fujifilm_velvia_50_fotufilm", "fujifilm_velvia_100", "fujifilm_provia_100f",
        "fujifilm_astia_100f_fotufilm", "kodak_ektachrome_100", "kodak_kodachrome_64",
        "kodak_kodachrome_25_fotufilm",
        "ilford_hp5_plus_400", "kodak_tri_x_400", "kodak_tmax_100", "fujifilm_neopan_acros_100_ii",
        "ilford_fp4_plus_fotufilm", "ilford_delta_3200_fotufilm",
        "harman_phoenix_200_fotufilm", "kodak_aerochrome_1443_fotufilm",
        "lomography_lomochrome_metropolis_fotufilm", "lomography_lomochrome_turquoise_fotufilm",
    ]
    rank = {k: i for i, k in enumerate(order_priority)}
    films.sort(key=lambda x: (rank.get(x["id"], 999), x["name"]))

    pack = {
        "version": 2,
        "attribution": (
            "核心光谱数据源自 Andrea Volpato 的 spektrafilm（CC BY-SA 4.0）、"
            "Hanze Qiu 的 SpektraLab（GPL-3.0）、MUAStudio Fotufilm（CC BY-SA 4.0）与 "
            "Noah Haasis 的 Negs（CC BY-SA 4.0），上游汇总同步自 akinal5765-byte/Silverphase。"
        ),
        "wavelengths": [round(float(w), 1) for w in WL],
        "enlargerSPD": [round(float(v), 6) for v in enlarger],
        "dichroicCMY": np.round(cmy_dens, 5).flatten().tolist(),
        "viewXYZMatrix": np.round(view_xyz_mat, 6).flatten().tolist(),
        "xyzToSRGB": np.round(M_XYZ_TO_SRGB, 6).flatten().tolist(),
        "films": films,
        "papers": list(papers.values()),
    }

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    size_kb = out_path.stat().st_size / 1024.0
    print(f"Wrote {out_path} ({size_kb:.1f} KB): {len(films)} films, {len(papers)} print papers")

    # Physics self-check across classic + newly added upstream stocks
    paper_map = {p["id"]: p for p in pack["papers"]}
    test_patches = {
        "black": np.array([0.01, 0.01, 0.01]),
        "mid18": np.array([0.18, 0.18, 0.18]),
        "white": np.array([0.90, 0.90, 0.90]),
        "skin": np.array([0.45, 0.25, 0.16]),
    }
    print("\n--- Physics Self-Check (sRGB) ---")
    for fid in [
        "kodak_portra_400", "cinestill_400d_fotufilm", "fujifilm_reala_ace_negs",
        "fujifilm_eterna_250d_negs", "fujifilm_velvia_50_fotufilm",
        "harman_phoenix_200_fotufilm", "ilford_delta_3200_fotufilm",
    ]:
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
        print(f"  {fid:28s}: " + "  ".join(outs))


if __name__ == "__main__":
    main()
