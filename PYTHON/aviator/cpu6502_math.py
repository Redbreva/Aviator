"""
6502 8-Bit & 16-Bit Fixed-Point Arithmetic and Matrix Engine for Acornsoft Aviator (1983).

Implements the exact 8-bit and 16-bit wrap-around semantics of the MOS 6502 CPU in the
BBC Model B, together with Geoff Crammond's core mathematical and 3D rotation matrix
routines as documented in Mark Moxon's disassembly (https://aviator.bbcelite.com/).
"""

from __future__ import annotations
import math
from typing import List, Tuple


def u8(val: int) -> int:
    """Wrap any integer to an unsigned 8-bit value (0..255)."""
    return int(val) & 0xFF


def s8(val: int) -> int:
    """Interpret an integer's low 8 bits as a signed two's-complement byte (-128..+127)."""
    b = int(val) & 0xFF
    return b - 0x100 if (b & 0x80) else b


def u16(val: int) -> int:
    """Wrap any integer to an unsigned 16-bit value (0..65535)."""
    return int(val) & 0xFFFF


def s16(val: int) -> int:
    """Interpret an integer's low 16 bits as a signed two's-complement word (-32768..+32767)."""
    w = int(val) & 0xFFFF
    return w - 0x10000 if (w & 0x8000) else w


def split_u16(val: int) -> Tuple[int, int]:
    """Split 16-bit int into (hi_u8, lo_u8)."""
    w = int(val) & 0xFFFF
    return (w >> 8) & 0xFF, w & 0xFF


def join_u16(hi: int, lo: int) -> int:
    """Combine (hi_u8, lo_u8) into unsigned 16-bit int."""
    return ((int(hi) & 0xFF) << 8) | (int(lo) & 0xFF)


def join_s16(hi: int, lo: int) -> int:
    """Combine (hi_u8, lo_u8) into signed 16-bit int (-32768..+32767)."""
    return s16(join_u16(hi, lo))


def adc8(a: int, b: int, carry_in: int = 0) -> Tuple[int, int, int]:
    """
    Exact 6502 ADC on 8-bit values.
    Returns: (result_u8, carry_out, overflow_out)
    """
    a8 = a & 0xFF
    b8 = b & 0xFF
    c = 1 if carry_in else 0
    raw = a8 + b8 + c
    res = raw & 0xFF
    carry_out = 1 if raw > 0xFF else 0
    overflow_out = 1 if ((~(a8 ^ b8) & (a8 ^ res) & 0x80) != 0) else 0
    return res, carry_out, overflow_out


def sbc8(a: int, b: int, carry_in: int = 1) -> Tuple[int, int, int]:
    """
    Exact 6502 SBC on 8-bit values.
    Returns: (result_u8, carry_out, overflow_out)
    """
    a8 = a & 0xFF
    b8 = b & 0xFF
    c = 1 if carry_in else 0
    raw = a8 - b8 - (1 - c)
    res = raw & 0xFF
    carry_out = 1 if raw >= 0 else 0
    overflow_out = 1 if (((a8 ^ b8) & (a8 ^ res) & 0x80) != 0) else 0
    return res, carry_out, overflow_out


def add16_carry(hi_a: int, lo_a: int, hi_b: int, lo_b: int) -> Tuple[int, int]:
    """16-bit split (Hi, Lo) addition with 8-bit carry propagation."""
    sum_lo = (lo_a & 0xFF) + (lo_b & 0xFF)
    carry = sum_lo >> 8
    sum_hi = (hi_a & 0xFF) + (hi_b & 0xFF) + carry
    return (sum_hi & 0xFF), (sum_lo & 0xFF)


def sub16_borrow(hi_a: int, lo_a: int, hi_b: int, lo_b: int) -> Tuple[int, int]:
    """16-bit split (Hi, Lo) subtraction with 8-bit borrow propagation."""
    diff_lo = (lo_a & 0xFF) - (lo_b & 0xFF)
    borrow = 1 if diff_lo < 0 else 0
    diff_hi = (hi_a & 0xFF) - (hi_b & 0xFF) - borrow
    return (diff_hi & 0xFF), (diff_lo & 0xFF)


def multiply_8x8(a: int, b: int) -> Tuple[int, int]:
    """
    6502 Multiply8x8: multiplies two unsigned 8-bit integers.
    Returns: (hi_u8, lo_u8) representing (a * b).
    """
    prod = (a & 0xFF) * (b & 0xFF)
    return (prod >> 8) & 0xFF, prod & 0xFF


def multiply_8x16(u8_val: int, s16_val: int) -> int:
    """
    6502 Multiply8x16: multiplies an unsigned 8-bit scale factor by a signed 16-bit integer.
    Returns signed 24-bit product divided by 256.
    """
    scale = u8_val & 0xFF
    val = s16(s16_val)
    return (scale * val) >> 8


# 257-entry 16-bit sine lookup table matching Crammond's sinLo / sinHi in Aviator
_SIN_TABLE_16BIT: List[int] = []
for i in range(257):
    n = math.sin((i / 256.0) * (math.pi / 2.0))
    val = 65535 if n >= 1.0 else int(n * 65536.0)
    _SIN_TABLE_16BIT.append(val)


def sine_16bit(angle_u16: int) -> int:
    """
    Authentic 16-bit sine lookup from Crammond's Sine16Bit routine.
    Takes angle in range 0..65535 and returns signed 16-bit amplitude (-65535..+65535).
    """
    angle = angle_u16 & 0xFFFF
    quad = (angle >> 14) & 3
    sub = angle & 0x3FFF  # 14-bit quarter-circle angle (0..16383)
    idx = sub >> 6        # 0..256
    frac = sub & 0x3F     # interpolation fraction

    if quad in (0, 2):
        s0 = _SIN_TABLE_16BIT[idx]
        s1 = _SIN_TABLE_16BIT[min(256, idx + 1)]
    else:
        # Descending in quadrants 1 and 3
        rev_idx = 256 - idx
        s0 = _SIN_TABLE_16BIT[rev_idx]
        s1 = _SIN_TABLE_16BIT[max(0, rev_idx - 1)]

    val = s0 + ((s1 - s0) * frac >> 6)
    return -val if quad in (2, 3) else val


class RotationMatrices:
    """
    Manages the 4 rotation matrices in Acornsoft Aviator:
    - Matrix 1: Rotates outside world coordinates into the plane's frame of reference
                (Roll -> Pitch -> Yaw).
    - Matrix 2: Transpose / inverse of Matrix 1 (plane -> outside world).
    - Matrix 3: Rotates plane coordinates into outside world by roll angle only.
    - Matrix 4: Rotates outside world into plane by roll and pitch only (used for gravity).
    """

    def __init__(self) -> None:
        # 3x3 matrices represented as flat 9-element arrays of floats [-1.0 .. +1.0]
        self.m1 = [0.0] * 9
        self.m2 = [0.0] * 9
        self.m3 = [0.0] * 9
        self.m4 = [0.0] * 9

    def update(self, pitch_rad: float, yaw_rad: float, roll_rad: float) -> None:
        """
        Recompute matrices 1 to 4 using the exact Aviator orientation geometry:
        - pitch_rad: xRotation (nose up / down)
        - yaw_rad:   yRotation (heading / compass)
        - roll_rad:  zRotation (bank left / right)
        """
        cx = math.cos(pitch_rad)
        sx = math.sin(pitch_rad)
        cy = math.cos(yaw_rad)
        sy = math.sin(yaw_rad)
        cz = math.cos(roll_rad)
        sz = math.sin(roll_rad)

        # Matrix 1 (world -> plane body: roll -> pitch -> yaw):
        self.m1 = [
            cy * cz - sy * sx * sz,  -cx * sz,  sy * cz + cy * sx * sz,
            cy * sz + sy * sx * cz,   cx * cz,  sy * sz - cy * sx * cz,
           -sy * cx,                  sx,       cy * cx,
        ]

        # Matrix 2 (plane body -> world): Transpose of Matrix 1
        self.m2 = [
            self.m1[0], self.m1[3], self.m1[6],
            self.m1[1], self.m1[4], self.m1[7],
            self.m1[2], self.m1[5], self.m1[8],
        ]

        # Matrix 3 (roll angle only):
        self.m3 = [
            cz, -sz, 0.0,
            sz,  cz, 0.0,
            0.0, 0.0, 1.0,
        ]

        # Matrix 4 (roll and pitch only, used for gravity):
        self.m4 = [
            cz,     -sz,      0.0,
            cx * sz, cx * cz, -sx,
            sx * sz, sx * cz,  cx,
        ]

    def transform_vector(self, vec: Tuple[float, float, float], matrix_num: int = 1) -> Tuple[float, float, float]:
        """
        Multiply 3D vector by matrix 1, 2, 3, or 4:
        v_out = Matrix * v_in
        """
        if matrix_num == 1:
            m = self.m1
        elif matrix_num == 2:
            m = self.m2
        elif matrix_num == 3:
            m = self.m3
        elif matrix_num == 4:
            m = self.m4
        else:
            m = self.m1

        x, y, z = vec
        rx = m[0] * x + m[1] * y + m[2] * z
        ry = m[3] * x + m[4] * y + m[5] * z
        rz = m[6] * x + m[7] * y + m[8] * z
        return rx, ry, rz

    def compute(self, pitch: int, yaw: int, roll: int) -> None:
        """Compute matrices from 16-bit integer angles (0..65535)."""
        pitch_rad = (pitch * 2.0 * math.pi) / 65536.0
        yaw_rad = (yaw * 2.0 * math.pi) / 65536.0
        roll_rad = (roll * 2.0 * math.pi) / 65536.0
        self.update(pitch_rad, yaw_rad, roll_rad)

    def world_to_body(self, x: float, y: float, z: float) -> Tuple[int, int, int]:
        rx, ry, rz = self.transform_vector((x, y, z), matrix_num=1)
        return int(round(rx)), int(round(ry)), int(round(rz))

    def body_to_world(self, x: float, y: float, z: float) -> Tuple[int, int, int]:
        rx, ry, rz = self.transform_vector((x, y, z), matrix_num=2)
        return int(round(rx)), int(round(ry)), int(round(rz))

    def roll_rotate(self, x: float, y: float, z: float) -> Tuple[int, int, int]:
        rx, ry, rz = self.transform_vector((x, y, z), matrix_num=3)
        return int(round(rx)), int(round(ry)), int(round(rz))

    def pitch_roll_rotate(self, x: float, y: float, z: float) -> Tuple[int, int, int]:
        rx, ry, rz = self.transform_vector((x, y, z), matrix_num=4)
        return int(round(rx)), int(round(ry)), int(round(rz))

