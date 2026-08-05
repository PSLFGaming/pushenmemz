import sys, os
from PIL import Image

def rle_compress(pixels):
    out = bytearray()
    n = len(pixels)
    i = 0
    while i < n:
        run = 1
        while i + run < n and run < 127 and pixels[i + run] == pixels[i]:
            run += 1
        if run >= 2:
            out.append(0x80 | (run - 1))
            out.append(pixels[i])
            i += run
        else:
            lit = 0
            lit_buf = bytearray()
            while i + lit < n and lit < 128:
                if lit >= 2 and i + lit < n and pixels[i + lit] == pixels[i + lit - 1] == pixels[i + lit - 2]:
                    break
                lit_buf.append(pixels[i + lit])
                lit += 1
            out.append(lit - 1)
            out.extend(lit_buf)
            i += lit
    return bytes(out)


def main():
    if len(sys.argv) != 3:
        print("Usage: gif2bin.py input.gif output.bin")
        sys.exit(1)

    in_path = sys.argv[1]
    out_path = sys.argv[2]

    gif = Image.open(in_path)

    target_w, target_h = 320, 200

    frames = []
    delays = []
    all_rgb_pixels = []

    canvas = None
    try:
        while True:
            frame = gif.convert('RGBA')
            delay = gif.info.get('duration', 100)
            if delay <= 0:
                delay = 100

            disp = gif.disposal_method if hasattr(gif, 'disposal_method') else 0

            if canvas is None:
                canvas = Image.new('RGBA', gif.size, (0, 0, 0, 255))

            work = canvas.copy()

            if frame.size != gif.size:
                ox, oy = 0, 0
                try:
                    ox, oy = gif.tile[0][1][:2]
                except Exception:
                    pass
                work.paste(frame, (ox, oy), frame)
            else:
                work.paste(frame, (0, 0), frame)

            full_rgb = work.convert('RGB').resize((target_w, target_h), Image.LANCZOS)
            pixels = list(full_rgb.getdata())
            frames.append(pixels)
            delays.append(delay)
            all_rgb_pixels.extend(pixels)

            if disp == 2:
                canvas = Image.new('RGBA', gif.size, (0, 0, 0, 255))
            else:
                canvas = work.copy()

            gif.seek(gif.tell() + 1)
    except EOFError:
        pass

    if not frames:
        raise Exception("No frames in GIF")

    num_frames = len(frames)
    if num_frames > 255:
        num_frames = 255
        frames = frames[:255]
        delays = delays[:255]

    print("Frames:", num_frames)

    color_count = {}
    for c in all_rgb_pixels:
        color_count[c] = color_count.get(c, 0) + 1

    sorted_colors = sorted(color_count.items(), key=lambda x: x[1], reverse=True)
    palette = [c[0] for c in sorted_colors[:255]]
    palette_count = len(palette)
    palette_index = {c: i for i, c in enumerate(palette)}

    print("Palette colors:", palette_count)

    def nearest(color):
        best_i = 0
        best_d = None
        for i, pc in enumerate(palette):
            d = (color[0]-pc[0])**2 + (color[1]-pc[1])**2 + (color[2]-pc[2])**2
            if best_d is None or d < best_d:
                best_d = d
                best_i = i
        return best_i

    indexed_frames = []
    for fr in frames:
        idxs = bytearray()
        for c in fr:
            if c in palette_index:
                idxs.append(palette_index[c])
            else:
                idxs.append(nearest(c))
        indexed_frames.append(bytes(idxs))

    rle_frames = [rle_compress(fr) for fr in indexed_frames]

    header_size = 2 + palette_count * 3 + num_frames * 6

    buf = bytearray()
    buf.append(num_frames & 0xFF)
    buf.append(palette_count & 0xFF)

    for c in palette:
        buf.append(c[0] // 4 & 0x3F)
        buf.append(c[1] // 4 & 0x3F)
        buf.append(c[2] // 4 & 0x3F)

    data_offset = header_size
    for i in range(num_frames):
        rle = rle_frames[i]
        rle_len = len(rle)
        delay_ticks = max(1, min(0xFFFF, delays[i] // 10))
        buf.append(data_offset & 0xFF)
        buf.append((data_offset >> 8) & 0xFF)
        buf.append(rle_len & 0xFF)
        buf.append((rle_len >> 8) & 0xFF)
        buf.append(delay_ticks & 0xFF)
        buf.append((delay_ticks >> 8) & 0xFF)
        data_offset += rle_len

    for rle in rle_frames:
        buf.extend(rle)

    with open(out_path, 'wb') as f:
        f.write(buf)

    print("Total size: {} bytes".format(len(buf)))
    for i in range(num_frames):
        print("  Frame {}: {} raw -> {} RLE, delay={}ms".format(
            i, target_w*target_h, len(rle_frames[i]), delays[i]))


if __name__ == '__main__':
    main()
