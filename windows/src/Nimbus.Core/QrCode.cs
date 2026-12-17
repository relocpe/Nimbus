using System;
using System.Collections.Generic;
using System.Text;

namespace Nimbus.Core;

/// <summary>A small QR encoder for short links: byte mode, ECC level L, versions 1-5, mask 0.</summary>
public static class QrCode
{
    private static readonly int[] DataCodewords = { 0, 19, 34, 55, 80, 108 };
    private static readonly int[] EccCodewords = { 0, 7, 10, 15, 20, 26 };

    /// <summary>The modules, [y, x], true for dark; null when the text is too long.</summary>
    public static bool[,]? Encode(string text)
    {
        var data = Encoding.UTF8.GetBytes(text);
        var version = 1;
        while (version <= 5 && 4 + 8 + data.Length * 8 > DataCodewords[version] * 8) version++;
        if (version > 5) return null;
        var codewords = AddEcc(Pack(data, DataCodewords[version]), EccCodewords[version]);
        var size = 17 + 4 * version;
        var modules = new bool[size, size];
        var function = new bool[size, size];
        DrawFunctionPatterns(modules, function, version);
        DrawCodewords(modules, function, codewords);
        for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
                if (!function[y, x] && (x + y) % 2 == 0) modules[y, x] = !modules[y, x];
        DrawFormatBits(modules, function);
        return modules;
    }

    internal static byte[] Pack(byte[] data, int capacity)
    {
        var bits = new List<bool>();
        void Append(int value, int length) { for (var i = length - 1; i >= 0; i--) bits.Add(((value >> i) & 1) != 0); }
        Append(0b0100, 4);
        Append(data.Length, 8);
        foreach (var b in data) Append(b, 8);
        Append(0, Math.Min(4, capacity * 8 - bits.Count));
        Append(0, (8 - bits.Count % 8) % 8);
        for (var pad = 0xEC; bits.Count < capacity * 8; pad ^= 0xEC ^ 0x11) Append(pad, 8);
        var result = new byte[capacity];
        for (var i = 0; i < bits.Count; i++) if (bits[i]) result[i >> 3] |= (byte)(1 << (7 - (i & 7)));
        return result;
    }

    private static byte Multiply(int x, int y)
    {
        var z = 0;
        for (var i = 7; i >= 0; i--)
        {
            z = (z << 1) ^ ((z >> 7) * 0x11D);
            z ^= ((y >> i) & 1) * x;
        }
        return (byte)z;
    }

    internal static byte[] AddEcc(byte[] data, int degree)
    {
        var divisor = new byte[degree];
        divisor[degree - 1] = 1;
        var root = 1;
        for (var i = 0; i < degree; i++)
        {
            for (var j = 0; j < degree; j++)
            {
                divisor[j] = Multiply(divisor[j], root);
                if (j + 1 < degree) divisor[j] ^= divisor[j + 1];
            }
            root = Multiply(root, 2);
        }
        var remainder = new byte[degree];
        foreach (var b in data)
        {
            var factor = b ^ remainder[0];
            Array.Copy(remainder, 1, remainder, 0, degree - 1);
            remainder[degree - 1] = 0;
            for (var i = 0; i < degree; i++) remainder[i] ^= Multiply(divisor[i], factor);
        }
        var result = new byte[data.Length + degree];
        data.CopyTo(result, 0);
        remainder.CopyTo(result, data.Length);
        return result;
    }

    private static void Set(bool[,] m, bool[,] f, int x, int y, bool dark)
    {
        m[y, x] = dark;
        f[y, x] = true;
    }

    private static void DrawFunctionPatterns(bool[,] m, bool[,] f, int version)
    {
        var size = m.GetLength(0);
        for (var i = 0; i < size; i++)
        {
            Set(m, f, 6, i, i % 2 == 0);
            Set(m, f, i, 6, i % 2 == 0);
        }
        foreach (var (cx, cy) in new[] { (3, 3), (size - 4, 3), (3, size - 4) })
            for (var dy = -4; dy <= 4; dy++)
                for (var dx = -4; dx <= 4; dx++)
                {
                    var d = Math.Max(Math.Abs(dx), Math.Abs(dy));
                    int x = cx + dx, y = cy + dy;
                    if (x >= 0 && x < size && y >= 0 && y < size) Set(m, f, x, y, d != 2 && d != 4);
                }
        if (version >= 2)
        {
            var c = size - 7;
            for (var dy = -2; dy <= 2; dy++)
                for (var dx = -2; dx <= 2; dx++)
                    Set(m, f, c + dx, c + dy, Math.Max(Math.Abs(dx), Math.Abs(dy)) != 1);
        }
        // reserve the format areas; real bits come after masking
        for (var i = 0; i < 9; i++) { f[8, i] = true; f[i, 8] = true; }
        for (var i = 0; i < 8; i++) { f[8, size - 1 - i] = true; f[size - 1 - i, 8] = true; }
    }

    private static void DrawCodewords(bool[,] m, bool[,] f, byte[] codewords)
    {
        var size = m.GetLength(0);
        var i = 0;
        for (var right = size - 1; right >= 1; right -= 2)
        {
            if (right == 6) right = 5;
            for (var vert = 0; vert < size; vert++)
                for (var j = 0; j < 2; j++)
                {
                    var x = right - j;
                    var upward = ((right + 1) & 2) == 0;
                    var y = upward ? size - 1 - vert : vert;
                    if (f[y, x]) continue;
                    if (i < codewords.Length * 8) m[y, x] = ((codewords[i >> 3] >> (7 - (i & 7))) & 1) != 0;
                    i++;
                }
        }
    }

    /// <summary>Format bits for ECC L and mask 0.</summary>
    public static int FormatBits()
    {
        const int data = 1 << 3 | 0;
        var rem = data;
        for (var i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537);
        return (data << 10 | rem) ^ 0x5412;
    }

    private static void DrawFormatBits(bool[,] m, bool[,] f)
    {
        var size = m.GetLength(0);
        var bits = FormatBits();
        bool Bit(int i) => ((bits >> i) & 1) != 0;
        for (var i = 0; i <= 5; i++) Set(m, f, 8, i, Bit(i));
        Set(m, f, 8, 7, Bit(6));
        Set(m, f, 8, 8, Bit(7));
        Set(m, f, 7, 8, Bit(8));
        for (var i = 9; i < 15; i++) Set(m, f, 14 - i, 8, Bit(i));
        for (var i = 0; i < 8; i++) Set(m, f, size - 1 - i, 8, Bit(i));
        for (var i = 8; i < 15; i++) Set(m, f, 8, size - 15 + i, Bit(i));
        Set(m, f, 8, size - 8, true);
    }
}
