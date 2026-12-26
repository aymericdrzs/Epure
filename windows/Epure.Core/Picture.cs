using System.Buffers.Binary;
using System.Text;

namespace Epure;

/// <summary>Dimensions d'une image, lues dans son en-tête sans la décoder.</summary>
public static class Picture
{
    public readonly record struct Head(int Width, int Height, bool Camera);

    public static Head? Read(Stream s)
    {
        var b = new byte[64 * 1024];
        var n = s.ReadAtLeast(b, b.Length, false);
        var h = b.AsSpan(0, n);
        if (n < 30) return null;
        if (h[..8].SequenceEqual((ReadOnlySpan<byte>)[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
            return new(BinaryPrimitives.ReadInt32BigEndian(h[16..]), BinaryPrimitives.ReadInt32BigEndian(h[20..]), false);
        if (h[0] == 0xFF && h[1] == 0xD8) return Jpeg(s);
        if (h[..4].SequenceEqual("RIFF"u8) && h[8..12].SequenceEqual("WEBP"u8)) return WebP(h);
        if (h[4..8].SequenceEqual("ftyp"u8)) return Avif(h);
        return null;
    }

    private static Head? WebP(ReadOnlySpan<byte> h)
    {
        var kind = Encoding.ASCII.GetString(h[12..16]);
        if (kind == "VP8X") return new(1 + (h[24] | h[25] << 8 | h[26] << 16), 1 + (h[27] | h[28] << 8 | h[29] << 16), false);
        if (kind == "VP8L" && h[20] == 0x2F) { var v = BinaryPrimitives.ReadUInt32LittleEndian(h[21..]); return new((int)(v & 0x3FFF) + 1, (int)(v >> 14 & 0x3FFF) + 1, false); }
        if (kind == "VP8 " && h[23] == 0x9D) return new(BinaryPrimitives.ReadUInt16LittleEndian(h[26..]) & 0x3FFF, BinaryPrimitives.ReadUInt16LittleEndian(h[28..]) & 0x3FFF, false);
        return null;
    }

    private static Head? Avif(ReadOnlySpan<byte> h)
    {
        Head? best = null;
        for (var i = 8; i + 16 <= h.Length; i++)
            if (h.Slice(i, 4).SequenceEqual("ispe"u8))
            {
                int w = BinaryPrimitives.ReadInt32BigEndian(h[(i + 8)..]), t = BinaryPrimitives.ReadInt32BigEndian(h[(i + 12)..]);
                if (w > 0 && t > 0 && (best == null || w > best.Value.Width)) best = new(w, t, false);
            }
        return best;
    }

    private static Head? Jpeg(Stream s)
    {
        var camera = false; long at = 2; var m = new byte[9];
        for (var guard = 0; guard < 200; guard++)
        {
            s.Position = at;
            if (s.ReadAtLeast(m, 9, false) < 9 || m[0] != 0xFF) return null;
            int code = m[1], size = m[2] << 8 | m[3];
            if (code == 0xFF) { at++; continue; }
            if (code is >= 0xC0 and <= 0xCF and not (0xC4 or 0xC8 or 0xCC)) return new(m[7] << 8 | m[8], m[5] << 8 | m[6], camera);
            if (code == 0xDA || size < 2) return null;
            if (code == 0xE1) { var e = new byte[size - 2]; s.Position = at + 4; var n = s.ReadAtLeast(e, e.Length, false); camera |= HasModel(e.AsSpan(0, n)); }
            at += 2 + size;
        }
        return null;
    }

    /// <summary>L'appareil photo inscrit son modèle dans la photo (champ 0x0110).</summary>
    private static bool HasModel(ReadOnlySpan<byte> e)
    {
        if (e.Length < 14 || !e[..6].SequenceEqual("Exif\0\0"u8)) return false;
        var t = e[6..]; var little = t[0] == (byte)'I';
        uint U32(ReadOnlySpan<byte> x) => little ? BinaryPrimitives.ReadUInt32LittleEndian(x) : BinaryPrimitives.ReadUInt32BigEndian(x);
        ushort U16(ReadOnlySpan<byte> x) => little ? BinaryPrimitives.ReadUInt16LittleEndian(x) : BinaryPrimitives.ReadUInt16BigEndian(x);
        var at = U32(t[4..]);
        if (at + 2 > t.Length) return false;
        int count = U16(t[(int)at..]);
        for (var i = 0; i < count; i++)
        {
            var p = (int)at + 2 + i * 12;
            if (p + 12 > t.Length) return false;
            if (U16(t[p..]) == 0x0110) return true;
        }
        return false;
    }
}
