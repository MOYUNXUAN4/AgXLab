import argparse
import math
import pathlib
from PIL import Image, ImageDraw, ImageFilter

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_OUT_PATH = REPO_ROOT / "App" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"

parser = argparse.ArgumentParser(description="Generate AgXLab 1024x1024 AppIcon.png.")
parser.add_argument(
    "--output",
    type=pathlib.Path,
    default=DEFAULT_OUT_PATH,
    help=f"Output PNG path (default: {DEFAULT_OUT_PATH})",
)
args = parser.parse_args()

S = 1024
img = Image.new("RGB", (S, S), (12, 12, 15))
px = img.load()
cx, cy = S / 2.0, S / 2.0

# Brushed anodized dark metal background + radial lens barrel vignette
for y in range(S):
    for x in range(S):
        dx = (x - cx) / (S * 0.5)
        dy = (y - cy) / (S * 0.5)
        r = math.hypot(dx, dy)
        base = max(8, int(34 - 22 * (r ** 1.4)))
        px[x, y] = (base, base, int(base * 1.08))

draw = ImageDraw.Draw(img, "RGBA")

# Outer machined brass ring
draw.ellipse((116, 116, S - 116, S - 116), outline=(232, 174, 72, 235), width=16)
draw.ellipse((142, 142, S - 142, S - 142), fill=(18, 18, 22, 255), outline=(90, 90, 100, 160), width=4)

# Knurled radial tick marks around inner lens barrel
for deg in range(0, 360, 5):
    rad = math.radians(deg)
    r0 = 338
    r1 = 366 if deg % 30 == 0 else 354
    col = (235, 175, 74, 210) if deg % 30 == 0 else (180, 180, 190, 95)
    w = 5 if deg % 30 == 0 else 2
    draw.line(
        (cx + r0 * math.cos(rad), cy + r0 * math.sin(rad), cx + r1 * math.cos(rad), cy + r1 * math.sin(rad)),
        fill=col,
        width=w,
    )

# Optical glass element with subtle spectral emulsion coating glow
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.ellipse((230, 230, S - 230, S - 230), fill=(20, 24, 34, 255))
# Cyan, Amber, Crimson spectral reflection arcs (41-band spectral homage)
gd.ellipse((290, 250, 540, 490), fill=(48, 196, 228, 125))
gd.ellipse((460, 420, 740, 710), fill=(238, 140, 52, 130))
gd.ellipse((530, 270, 730, 460), fill=(224, 62, 54, 115))
glow = glow.filter(ImageFilter.GaussianBlur(radius=42))

# Mask glow strictly inside the glass aperture circle
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).ellipse((215, 215, S - 215, S - 215), fill=255)
img.paste(glow.convert("RGB"), (0, 0), mask)

draw = ImageDraw.Draw(img, "RGBA")
# Aperture blades ring + inner pupil
draw.ellipse((215, 215, S - 215, S - 215), outline=(145, 148, 160, 185), width=6)
draw.ellipse((355, 355, S - 355, S - 355), fill=(8, 9, 12, 238), outline=(235, 175, 74, 165), width=5)

# Crisp specular lens highlight
draw.ellipse((392, 390, 456, 454), fill=(255, 248, 232, 210))
draw.ellipse((456, 456, 480, 480), fill=(110, 210, 245, 165))

# Classic Leica-style crimson index dot at top-right corner
draw.ellipse((782, 152, 858, 228), fill=(220, 52, 42, 255), outline=(255, 215, 200, 110), width=4)

args.output.parent.mkdir(parents=True, exist_ok=True)
img.save(args.output, "PNG")
print("Generated AppIcon:", args.output)
