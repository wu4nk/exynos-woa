// SPDX-License-Identifier: BSD-2-Clause-Patent
using System.Buffers.Binary;
using System.Security.Cryptography;

namespace S9Woa.Installer.Core.Twrp;

/// <summary>
/// A Samsung-style Android boot image (header v0 with a trailing DTBH device-tree
/// blob, or header v1 with a recovery DTBO), parsed and re-serialised entirely in memory. The kernel, ramdisk,
/// second stage and device-tree are preserved byte-for-byte unless deliberately
/// replaced, which is what lets the builder assert that only the ramdisk (and the
/// four-byte power-off patch) changed. This mirrors the reference Python
/// <c>bootimg.py</c>; the tests check both round-trip the same official image.
/// </summary>
public sealed class AndroidBootImage
{
    private static readonly byte[] Magic = "ANDROID!"u8.ToArray();

    /// <summary>RECOVERY partition on star2lte; the repacked image must fit this.</summary>
    public const long RecoveryPartitionBytes = 68_149_248;

    private readonly byte[] _header;

    private AndroidBootImage(byte[] header, byte[] kernel, byte[] ramdisk, byte[] second, byte[] dt, byte[] tail, int version)
    {
        _header = header;
        Kernel = kernel;
        Ramdisk = ramdisk;
        Second = second;
        Dt = dt;
        Tail = tail;
        HeaderVersion = version;
    }

    /// <summary>0 = Samsung v0 with a trailing DTBH (star2lte); 1 = header v1 whose
    /// <see cref="Dt"/> is the recovery DTBO (beyond1lte TWRP 3.7.0_9-1).</summary>
    public int HeaderVersion { get; }

    /// <summary>Header v1: 0x28 = 1, recovery_dtbo_size u32 @0x660, offset u64 @0x664,
    /// header_size u32 @0x66C = 1648.</summary>
    private const int V1HeaderSize = 1648;

    private static bool IsV1(byte[] blob) =>
        blob.Length >= 0x670
        && BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x28)) == 1
        && BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x66C)) == V1HeaderSize;

    public byte[] Kernel { get; set; }
    public byte[] Ramdisk { get; set; }
    public byte[] Second { get; }
    public byte[] Dt { get; }
    public byte[] Tail { get; }

    public int PageSize => (int)BinaryPrimitives.ReadUInt32LittleEndian(_header.AsSpan(0x24));

    private static int Pad(int n, int page) => (n + page - 1) / page * page;

    public static AndroidBootImage Parse(byte[] blob)
    {
        ArgumentNullException.ThrowIfNull(blob);
        if (blob.Length < 0x30 || !blob.AsSpan(0, 8).SequenceEqual(Magic))
        {
            throw new InvalidDataException("Not an Android boot image (missing the ANDROID! header).");
        }
        var kernelSize = (int)BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x08));
        var ramdiskSize = (int)BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x10));
        var secondSize = (int)BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x18));
        var pageSize = (int)BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x24));
        // Header v0's 0x28 word is repurposed by Samsung as dt_size; the blob that
        // follows starts with 'DTBH'. Treating it as header_version would drop the
        // device trees.
        var dtSize = (int)BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x28));
        if (pageSize <= 0)
        {
            throw new InvalidDataException("Boot image has an invalid page size.");
        }

        var off = pageSize;
        var kernel = Slice(blob, ref off, kernelSize, pageSize);
        var ramdisk = Slice(blob, ref off, ramdiskSize, pageSize);
        var second = Slice(blob, ref off, secondSize, pageSize);
        var version = 0;
        if (IsV1(blob))
        {
            dtSize = (int)BinaryPrimitives.ReadUInt32LittleEndian(blob.AsSpan(0x660));
            var dtOff = (long)BinaryPrimitives.ReadUInt64LittleEndian(blob.AsSpan(0x664));
            if (dtOff != off)
            {
                throw new InvalidDataException($"Boot image v1 recovery DTBO is at {dtOff}, expected {off}.");
            }
            version = 1;
        }
        var dt = Slice(blob, ref off, dtSize, pageSize);
        var tail = blob.AsSpan(Math.Min(off, blob.Length)).ToArray();

        return new AndroidBootImage(blob.AsSpan(0, pageSize).ToArray(), kernel, ramdisk, second, dt, tail, version);
    }

    private static byte[] Slice(byte[] blob, ref int off, int size, int page)
    {
        if (off + size > blob.Length)
        {
            throw new InvalidDataException("Boot image sections exceed the file.");
        }
        var part = blob.AsSpan(off, size).ToArray();
        off += Pad(size, page);
        return part;
    }

    public byte[] ComputeId()
    {
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
        foreach (var part in new[] { Kernel, Ramdisk, Second })
        {
            sha.AppendData(part);
            AppendLength(sha, part.Length);
        }
        if (Dt.Length > 0)
        {
            sha.AppendData(Dt);
            AppendLength(sha, Dt.Length);
        }
        return sha.GetHashAndReset();
    }

    private static void AppendLength(IncrementalHash sha, int length)
    {
        Span<byte> b = stackalloc byte[4];
        BinaryPrimitives.WriteUInt32LittleEndian(b, (uint)length);
        sha.AppendData(b);
    }

    /// <summary>Re-serialise, refreshing the SHA-1 id and dropping the zero tail by default.</summary>
    public byte[] Serialize(bool refreshId = true, bool keepTail = true)
    {
        var page = PageSize;
        var header = (byte[])_header.Clone();
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x08), (uint)Kernel.Length);
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x10), (uint)Ramdisk.Length);
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x18), (uint)Second.Length);
        if (HeaderVersion == 1)
        {
            var dtOff = page + Pad(Kernel.Length, page) + Pad(Ramdisk.Length, page) + Pad(Second.Length, page);
            BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x660), (uint)Dt.Length);
            BinaryPrimitives.WriteUInt64LittleEndian(header.AsSpan(0x664), (ulong)dtOff);
        }
        else
        {
            BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x28), (uint)Dt.Length);
        }
        if (refreshId)
        {
            var id = ComputeId();
            Array.Copy(id, 0, header, 0x240, id.Length);
            Array.Clear(header, 0x240 + id.Length, 0x260 - (0x240 + id.Length));
        }

        using var ms = new MemoryStream();
        ms.Write(header);
        Pad(ms, page - header.Length);
        foreach (var part in new[] { Kernel, Ramdisk, Second, Dt })
        {
            ms.Write(part);
            Pad(ms, Pad(part.Length, page) - part.Length);
        }
        if (keepTail)
        {
            ms.Write(Tail);
        }
        return ms.ToArray();
    }

    private static void Pad(Stream s, int count)
    {
        for (var i = 0; i < count; i++)
        {
            s.WriteByte(0);
        }
    }
}
