from PIL import Image, ImageDraw
def make(size, path):
    S = size * 4
    im = Image.new("RGB", (S, S), (14, 10, 8))
    d = ImageDraw.Draw(im)
    # sky gradient (deep purple-brown to amber at horizon)
    hz = int(S * 0.62)
    for y in range(hz):
        t = y / hz
        c = (int(20 + 200 * t**2.2), int(12 + 90 * t**2.4), int(24 + 20 * t))
        d.line([(0, y), (S, y)], fill=c)
    # sun, half set below the horizon
    r = int(S * 0.24); cx = S // 2; cy = hz
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 170, 70))
    # ground
    d.rectangle([0, hz, S, S], fill=(14, 10, 8))
    # horizon glow lines
    for i, a in enumerate((0.07, 0.14, 0.22)):
        y = hz + int(S * a)
        w = int(S * (0.42 - i * 0.1))
        d.line([(cx - w, y), (cx + w, y)], fill=(120 - i * 30, 70 - i * 15, 30), width=max(2, S // 60))
    im = im.resize((size, size), Image.LANCZOS)
    im.save(path)
make(80, "app/icon.png"); make(130, "app/largeIcon.png"); make(160, "icon160.png")
