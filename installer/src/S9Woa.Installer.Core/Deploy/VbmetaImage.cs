// SPDX-License-Identifier: BSD-2-Clause-Patent
using System.Buffers.Binary;
using System.Text;

namespace S9Woa.Installer.Core.Deploy;

/// <summary>
/// An empty AVB vbmeta image with verification and verity disabled (flags 3), the same bytes
/// <c>avbtool make_vbmeta_image --flags 3 --padding_size 4096</c> writes: a 256-byte big-endian
/// header (magic "AVB0", libavb 1.0, algorithm NONE, no authentication or auxiliary block, no
/// descriptors) padded to 4096 bytes. Team Win's install instructions for the Galaxy S10 family
/// flash such an image with TWRP: a stock VBMETA would refuse the custom recovery on an unlocked
/// phone (field layout: AVB's AvbVBMetaImageHeader, libavb/avb_vbmeta_image.h).
/// </summary>
public static class VbmetaImage
{
    public const int HeaderBytes = 256;
    public const int PaddedBytes = 4096;
    public const uint FlagHashtreeDisabled = 1;
    public const uint FlagVerificationDisabled = 2;

    public static byte[] Disabled()
    {
        var img = new byte[PaddedBytes];
        var h = img.AsSpan(0, HeaderBytes);
        "AVB0"u8.CopyTo(h);
        BinaryPrimitives.WriteUInt32BigEndian(h[4..], 1);   // required_libavb_version_major
        BinaryPrimitives.WriteUInt32BigEndian(h[8..], 0);   // required_libavb_version_minor
        // 12: authentication_data_block_size (u64) = 0, 20: auxiliary_data_block_size (u64) = 0,
        // 28: algorithm_type (u32) = NONE, 32..112: ten u64 offsets/sizes = 0,
        // 112: rollback_index (u64) = 0
        BinaryPrimitives.WriteUInt32BigEndian(h[120..], FlagHashtreeDisabled | FlagVerificationDisabled);
        // 124: rollback_index_location (u32) = 0
        Encoding.ASCII.GetBytes("avbtool 1.1.0").CopyTo(h[128..]);   // release_string[48]
        // 176..256: reserved
        return img;
    }
}
