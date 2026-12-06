"""Zero-dependency ISO/IEC 18004 QR Code (Byte mode, ECC Level M, Versions 1-10) SVG generator."""

from __future__ import annotations

from typing import List, Optional, Tuple


# GF(256) with primitive polynomial 0x11D
_GF_EXP = [0] * 512
_GF_LOG = [0] * 256
_x = 1
for _i in range(255):
    _GF_EXP[_i] = _x
    _GF_LOG[_x] = _i
    _x <<= 1
    if _x & 0x100:
        _x ^= 0x11D
for _i in range(255, 512):
    _GF_EXP[_i] = _GF_EXP[_i - 255]


def _gf_mul(a: int, b: int) -> int:
    if a == 0 or b == 0:
        return 0
    return _GF_EXP[_GF_LOG[a] + _GF_LOG[b]]


def _rs_generator(ec_len: int) -> List[int]:
    poly = [1]
    for i in range(ec_len):
        nxt = [0] * (len(poly) + 1)
        factor = _GF_EXP[i]
        for j, coef in enumerate(poly):
            nxt[j] ^= coef
            nxt[j + 1] ^= _gf_mul(coef, factor)
        poly = nxt
    return poly


def _rs_remainder(data: List[int], ec_len: int) -> List[int]:
    gen = _rs_generator(ec_len)
    rem = [0] * ec_len
    for byte in data:
        factor = byte ^ rem[0]
        rem = rem[1:] + [0]
        if factor != 0:
            for j in range(ec_len):
                rem[j] ^= _gf_mul(gen[j + 1], factor)
    return rem


# Version 1..10 tables for ECC Level M:
# (total_data_codewords, ec_codewords_per_block, blocks_group1, data_cw_g1, blocks_group2, data_cw_g2)
_ECC_M_TABLE: List[Tuple[int, int, int, int, int, int]] = [
    (0, 0, 0, 0, 0, 0),  # 0 unused
    (16, 10, 1, 16, 0, 0),  # V1 (cap 14 bytes)
    (28, 16, 1, 28, 0, 0),  # V2 (cap 26 bytes)
    (44, 26, 1, 44, 0, 0),  # V3 (cap 42 bytes)
    (64, 18, 2, 32, 0, 0),  # V4 (cap 62 bytes)
    (86, 24, 2, 43, 0, 0),  # V5 (cap 84 bytes)
    (108, 16, 4, 27, 0, 0),  # V6 (cap 106 bytes)
    (124, 18, 4, 31, 0, 0),  # V7 (cap 122 bytes)
    (154, 22, 2, 38, 2, 39),  # V8 (cap 152 bytes)
    (182, 22, 3, 36, 2, 37),  # V9 (cap 180 bytes)
    (216, 26, 4, 43, 1, 44),  # V10 (cap 213 bytes)
]

_ALIGNMENT_CENTERS: List[List[int]] = [
    [],
    [],
    [6, 18],
    [6, 22],
    [6, 26],
    [6, 30],
    [6, 34],
    [6, 22, 38],
    [6, 24, 42],
    [6, 26, 46],
    [6, 28, 50],
]


def _pick_version(payload_len: int) -> int:
    for v in range(1, len(_ECC_M_TABLE)):
        total_cw = _ECC_M_TABLE[v][0]
        # Byte mode header = 4 bits mode + (8 bits for V1-9 else 16 bits) + 4 bits terminator
        header_bits = 4 + (8 if v <= 9 else 16)
        max_bytes = (total_cw * 8 - header_bits) // 8
        if payload_len <= max_bytes:
            return v
    raise ValueError(f"QR payload too long ({payload_len} bytes; max 213)")


def _encode_codewords(payload: bytes, version: int) -> List[int]:
    total_cw, ec_len, g1_cnt, g1_cw, g2_cnt, g2_cw = _ECC_M_TABLE[version]
    bits: List[int] = []

    def append_bits(val: int, length: int) -> None:
        for shift in range(length - 1, -1, -1):
            bits.append((val >> shift) & 1)

    append_bits(0b0100, 4)  # Byte mode
    append_bits(len(payload), 8 if version <= 9 else 16)
    for b in payload:
        append_bits(b, 8)

    cap_bits = total_cw * 8
    term_len = min(4, cap_bits - len(bits))
    append_bits(0, term_len)
    while len(bits) % 8 != 0:
        bits.append(0)

    data_cw = []
    for i in range(0, len(bits), 8):
        val = 0
        for b in bits[i : i + 8]:
            val = (val << 1) | b
        data_cw.append(val)

    pad_bytes = (0xEC, 0x11)
    pi = 0
    while len(data_cw) < total_cw:
        data_cw.append(pad_bytes[pi & 1])
        pi += 1

    # Split into blocks and compute Reed-Solomon EC codewords
    data_blocks: List[List[int]] = []
    ec_blocks: List[List[int]] = []
    offset = 0
    for _ in range(g1_cnt):
        blk = data_cw[offset : offset + g1_cw]
        offset += g1_cw
        data_blocks.append(blk)
        ec_blocks.append(_rs_remainder(blk, ec_len))
    for _ in range(g2_cnt):
        blk = data_cw[offset : offset + g2_cw]
        offset += g2_cw
        data_blocks.append(blk)
        ec_blocks.append(_rs_remainder(blk, ec_len))

    # Interleave data then EC blocks
    out: List[int] = []
    max_data_len = max(len(b) for b in data_blocks)
    for i in range(max_data_len):
        for blk in data_blocks:
            if i < len(blk):
                out.append(blk[i])
    for i in range(ec_len):
        for blk in ec_blocks:
            out.append(blk[i])
    return out


def _format_bits_m(mask: int) -> int:
    # ECC Level M indicator is 0b00 (2 bits)
    data = (0b00 << 3) | mask
    rem = data
    for _ in range(10):
        rem = (rem << 1) ^ (0x537 if (rem >> 9) & 1 else 0)
    return ((data << 10) | rem) ^ 0x5412


def _version_bits(version: int) -> int:
    rem = version
    for _ in range(12):
        rem = (rem << 1) ^ (0x1F25 if (rem >> 11) & 1 else 0)
    return (version << 12) | rem


def _build_base_matrix(version: int) -> Tuple[List[List[Optional[bool]]], List[List[bool]]]:
    size = 17 + 4 * version
    mat: List[List[Optional[bool]]] = [[None] * size for _ in range(size)]
    is_func: List[List[bool]] = [[False] * size for _ in range(size)]

    def set_func(r: int, c: int, dark: bool) -> None:
        if 0 <= r < size and 0 <= c < size:
            mat[r][c] = dark
            is_func[r][c] = True

    # Finder patterns + separators
    for fr, fc in ((0, 0), (0, size - 7), (size - 7, 0)):
        for dr in range(-1, 8):
            for dc in range(-1, 8):
                r, c = fr + dr, fc + dc
                if 0 <= r < size and 0 <= c < size:
                    in_outer = 0 <= dr <= 6 and 0 <= dc <= 6
                    on_border = dr in (0, 6) or dc in (0, 6)
                    in_center = 2 <= dr <= 4 and 2 <= dc <= 4
                    set_func(r, c, in_outer and (on_border or in_center))

    # Timing patterns
    for i in range(8, size - 8):
        dark = (i % 2) == 0
        if not is_func[6][i]:
            set_func(6, i, dark)
        if not is_func[i][6]:
            set_func(i, 6, dark)

    # Alignment patterns
    centers = _ALIGNMENT_CENTERS[version]
    for r0 in centers:
        for c0 in centers:
            if is_func[r0][c0]:
                continue
            for dr in range(-2, 3):
                for dc in range(-2, 3):
                    dark = max(abs(dr), abs(dc)) != 1
                    set_func(r0 + dr, c0 + dc, dark)

    # Reserve format info strips + dark module
    for i in range(9):
        if not is_func[8][i]:
            set_func(8, i, False)
        if not is_func[i][8]:
            set_func(i, 8, False)
    for i in range(8):
        set_func(8, size - 1 - i, False)
        set_func(size - 1 - i, 8, False)
    set_func(size - 8, 8, True)

    # Version info for V >= 7
    if version >= 7:
        vbits = _version_bits(version)
        for i in range(18):
            bit = bool((vbits >> i) & 1)
            a = size - 11 + (i % 3)
            b = i // 3
            set_func(a, b, bit)
            set_func(b, a, bit)

    return mat, is_func


def _apply_format_info(mat: List[List[bool]], mask: int) -> None:
    size = len(mat)
    bits = _format_bits_m(mask)

    for i in range(6):
        mat[8][i] = bool((bits >> (14 - i)) & 1)
    mat[8][7] = bool((bits >> 8) & 1)
    mat[8][8] = bool((bits >> 7) & 1)
    mat[7][8] = bool((bits >> 6) & 1)
    for i in range(6):
        mat[5 - i][8] = bool((bits >> (5 - i)) & 1)

    for i in range(8):
        mat[8][size - 1 - i] = bool((bits >> i) & 1)
    for i in range(7):
        mat[size - 7 + i][8] = bool((bits >> (14 - i)) & 1)
    mat[size - 8][8] = True


def _mask_cond(mask: int, r: int, c: int) -> bool:
    if mask == 0:
        return (r + c) % 2 == 0
    if mask == 1:
        return r % 2 == 0
    if mask == 2:
        return c % 3 == 0
    if mask == 3:
        return (r + c) % 3 == 0
    if mask == 4:
        return ((r // 2) + (c // 3)) % 2 == 0
    if mask == 5:
        return ((r * c) % 2) + ((r * c) % 3) == 0
    if mask == 6:
        return (((r * c) % 2) + ((r * c) % 3)) % 2 == 0
    return (((r + c) % 2) + ((r * c) % 3)) % 2 == 0


def _penalty(mat: List[List[bool]]) -> int:
    size = len(mat)
    score = 0
    # Rule 1: adjacent modules in row/col
    for line in mat:
        run = 1
        for i in range(1, size):
            if line[i] == line[i - 1]:
                run += 1
                if run == 5:
                    score += 3
                elif run > 5:
                    score += 1
            else:
                run = 1
    for c in range(size):
        run = 1
        for r in range(1, size):
            if mat[r][c] == mat[r - 1][c]:
                run += 1
                if run == 5:
                    score += 3
                elif run > 5:
                    score += 1
            else:
                run = 1
    # Rule 2: 2x2 blocks
    for r in range(size - 1):
        for c in range(size - 1):
            v = mat[r][c]
            if v == mat[r][c + 1] == mat[r + 1][c] == mat[r + 1][c + 1]:
                score += 3
    # Rule 4: dark/light balance
    dark = sum(1 for row in mat for cell in row if cell)
    pct = (dark * 100) / (size * size)
    score += int(abs(pct - 50) // 5) * 10
    return score


def make_qr_matrix(text: str) -> List[List[bool]]:
    payload = text.encode("utf-8")
    version = _pick_version(len(payload))
    codewords = _encode_codewords(payload, version)
    bitstream: List[bool] = []
    for cw in codewords:
        for shift in range(7, -1, -1):
            bitstream.append(bool((cw >> shift) & 1))

    base, is_func = _build_base_matrix(version)
    size = len(base)

    # Zig-zag placement of data + EC bits
    bit_idx = 0
    upward = True
    col = size - 1
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if upward else range(size)
        for r in rows:
            for dc in (0, -1):
                c = col + dc
                if not is_func[r][c]:
                    base[r][c] = bitstream[bit_idx] if bit_idx < len(bitstream) else False
                    bit_idx += 1
        upward = not upward
        col -= 2

    best_mat: Optional[List[List[bool]]] = None
    best_score = 10**9
    for mask in range(8):
        cand: List[List[bool]] = [
            [
                (bool(base[r][c]) ^ _mask_cond(mask, r, c)) if not is_func[r][c] else bool(base[r][c])
                for c in range(size)
            ]
            for r in range(size)
        ]
        _apply_format_info(cand, mask)
        sc = _penalty(cand)
        if sc < best_score:
            best_score = sc
            best_mat = cand

    assert best_mat is not None
    return best_mat


def make_qr_svg(text: str, *, scale: int = 6, border: int = 4, fg: str = "#0F172A", bg: str = "#FFFFFF") -> str:
    """Render text as a crisp, self-contained inline SVG QR code."""
    mat = make_qr_matrix(text)
    n = len(mat)
    total = n + 2 * border
    px = total * scale
    paths: List[str] = []
    for r, row in enumerate(mat):
        for c, dark in enumerate(row):
            if dark:
                paths.append(f"M{c + border} {r + border}h1v1h-1z")
    d_attr = "".join(paths)
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total} {total}" '
        f'width="{px}" height="{px}" shape-rendering="crispEdges">'
        f'<rect width="100%" height="100%" fill="{bg}"/>'
        f'<path d="{d_attr}" fill="{fg}"/>'
        f"</svg>"
    )
