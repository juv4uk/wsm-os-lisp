/* SPDX-License-Identifier: LicenseRef-VOLNOSTI */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <zlib.h>

#define BUILD_REVISION 0
#define INPUT_SIZE 4096u
#define BUFFER_SIZE 8192u

_Static_assert(sizeof(uLong) == 8u, "this probe requires LP64 uLong");
_Static_assert(sizeof(uInt) == 4u, "this probe requires 32-bit uInt");
_Static_assert(sizeof(void *) == 8u, "this probe requires 64-bit pointers");

static int fail(const char *message) {
    fprintf(stderr, "PASCAL-C-ZLIB-FAIL: %s\n", message);
    return 1;
}

int main(void) {
    uint8_t source[INPUT_SIZE];
    uint8_t compressed[BUFFER_SIZE];
    uint8_t roundtrip[INPUT_SIZE];
    uint8_t corrupted[BUFFER_SIZE];
    uLong compressed_len = (uLong)sizeof(compressed);
    uLong output_len;
    uLong bound;
    uLong checksum;
    int result;

    if (zlibVersion() == NULL || zlibVersion()[0] == '\0') {
        return fail("zlibVersion returned an empty version");
    }
    for (uInt i = 0; i < (uInt)sizeof(source); ++i) {
        source[i] = (uint8_t)((i * 29u + 17u) & 0xffu);
    }

    bound = compressBound((uLong)sizeof(source));
    if (bound > (uLong)sizeof(compressed)) {
        return fail("compressBound exceeds caller buffer");
    }
    result = compress2(compressed, &compressed_len, source,
                       (uLong)sizeof(source), Z_BEST_SPEED);
    if (result != Z_OK || compressed_len == 0u ||
        compressed_len > (uLong)sizeof(compressed)) {
        return fail("compress2 did not produce a bounded output");
    }

    output_len = (uLong)sizeof(roundtrip);
    result = uncompress(roundtrip, &output_len, compressed, compressed_len);
    if (result != Z_OK || output_len != (uLong)sizeof(source) ||
        memcmp(source, roundtrip, sizeof(source)) != 0) {
        return fail("uncompress round-trip mismatch");
    }

    memcpy(corrupted, compressed, (size_t)compressed_len);
    corrupted[compressed_len - 1u] ^= 0xffu;
    output_len = (uLong)sizeof(roundtrip);
    result = uncompress(roundtrip, &output_len, corrupted, compressed_len);
    if (result != Z_DATA_ERROR) {
        return fail("corrupted checksum was not rejected as Z_DATA_ERROR");
    }

    output_len = 1u;
    result = uncompress(roundtrip, &output_len, compressed, compressed_len);
    if (result != Z_BUF_ERROR) {
        return fail("undersized output buffer was not rejected as Z_BUF_ERROR");
    }

    output_len = (uLong)sizeof(compressed);
    result = compress2(compressed, &output_len, source,
                       (uLong)sizeof(source), 99);
    if (result != Z_STREAM_ERROR) {
        return fail("invalid compression level was not rejected as Z_STREAM_ERROR");
    }

    checksum = crc32(0L, source, (uInt)sizeof(source));
    printf("abi=LP64 sizeof_ulong=%zu sizeof_uint=%zu sizeof_pointer=%zu\n",
           sizeof(uLong), sizeof(uInt), sizeof(void *));
    printf("zlib_version=%s\n", zlibVersion());
    printf("revision=%u\n", (unsigned)BUILD_REVISION);
    printf("roundtrip=PASS bytes=%u\n", (unsigned)sizeof(source));
    printf("crc32=%lu\n", checksum);
    printf("negative checksum_corruption=Z_DATA_ERROR\n");
    printf("negative output_too_small=Z_BUF_ERROR\n");
    printf("negative invalid_compression_level=Z_STREAM_ERROR\n");
    return 0;
}
