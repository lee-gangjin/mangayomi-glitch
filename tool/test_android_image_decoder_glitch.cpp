#include <cassert>
#include <cstdio>
#include <cstdlib>
#include "../lib/ffi/image_decoder_glitch.h"

struct AImageDecoder {};
struct ImageDecoderContext {
    int width, height;
    struct {
        unsigned char* file_bytes;
        size_t file_size;
        unsigned char* full_rgba;
        int pre_sample, pre_w, pre_h;
    } android_mem;
};

static size_t decoded;
static int pAImageDecoder_createFromBuffer(void*, size_t, AImageDecoder** out) {
    static AImageDecoder decoder;
    *out = &decoder;
    return 0;
}
static int pAImageDecoder_setAndroidBitmapFormat(AImageDecoder*, int) { return 0; }
static int pAImageDecoder_setTargetSize(AImageDecoder*, int, int) { return 0; }
static void pAImageDecoder_delete(AImageDecoder*) {}
static int pAImageDecoder_decodeImage(AImageDecoder*, void* out, size_t, size_t size) {
    decoded = size;
    memset(out, 42, size);
    return 0;
}

#include "../lib/ffi/image_decoder_android_glitch.h"

int main() {
    unsigned char png[] = {137, 80, 78, 71};
    unsigned char tile[64 * 64 * 4];
    ImageDecoderContext page = {1440, 32768, {png, sizeof png}};
    bool cached = glitch_android_cached_region(&page, 4, 0, 0, 64, 64, tile);
    printf("decode %zu retained %zu\n", decoded, size_t(page.android_mem.pre_w) * page.android_mem.pre_h * 4);
    fflush(stdout);
    assert(!cached && decoded == 0);

    unsigned char jpeg[] = {255, 216, 255};
    ImageDecoderContext scaled = {1440, 32768, {jpeg, sizeof jpeg}};
    assert(glitch_android_cached_region(&scaled, 4, 0, 0, 64, 64, tile));
    assert(decoded == 11796480 && tile[0] == 42);
    ImageDecoderContext limit = {2048, 4096, {png, sizeof png}};
    assert(!glitch_android_predecode(&limit, 1));
    glitch_android_free_pixels(&scaled);
    assert(!glitch_android_predecode(&limit, 4));
    assert(glitch_android_predecode(&limit, 1));
    glitch_android_free_pixels(&limit);
    assert(glitch_android_bytes == 0);
}
