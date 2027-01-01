#ifndef IMAGE_DECODER_ANDROID_LEGACY_GLITCH_H
#define IMAGE_DECODER_ANDROID_LEGACY_GLITCH_H

#include <jni.h>
#include <android/bitmap.h>

static JavaVM* android_decoder_vm = NULL;

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void*) {
    android_decoder_vm = vm;
    return JNI_VERSION_1_6;
}

class AndroidDecoderEnv {
    bool attached = false;
    bool framed = false;
public:
    JNIEnv* env = NULL;
    AndroidDecoderEnv() {
        if (!android_decoder_vm) return;
        jint status = android_decoder_vm->GetEnv((void**)&env, JNI_VERSION_1_6);
        if (status == JNI_EDETACHED) {
            if (android_decoder_vm->AttachCurrentThread(&env, NULL) != JNI_OK) {
                env = NULL;
                return;
            }
            attached = true;
        } else if (status != JNI_OK) {
            env = NULL;
            return;
        }
        framed = env->PushLocalFrame(24) == JNI_OK;
    }
    bool ok() const { return env && framed && !env->ExceptionCheck(); }
    ~AndroidDecoderEnv() {
        if (env && env->ExceptionCheck()) env->ExceptionClear();
        if (framed) env->PopLocalFrame(NULL);
        if (attached) android_decoder_vm->DetachCurrentThread();
    }
};

static bool decode_android_legacy_region(ImageDecoderContext* ctx,
    int left, int top, int right, int bottom, int sample, unsigned char* output) {
    if (!ctx || !output || sample < 1 || left < 0 || top < 0 ||
        right > ctx->width || bottom > ctx->height || right <= left || bottom <= top) return false;
    int width = (right - left) / sample, height = (bottom - top) / sample;
    if (width < 1 || height < 1) return false;
    int native_sample = 1;
    while (native_sample <= sample / 2) native_sample *= 2;
    size_t bitmap_width = ((size_t)right - left + native_sample - 1) / native_sample;
    size_t bitmap_height = ((size_t)bottom - top + native_sample - 1) / native_sample;
    if (bitmap_width > (32 * 1024 * 1024) / 4 / bitmap_height) return false;

    AndroidDecoderEnv scope;
    if (!scope.ok()) return false;
    JNIEnv* env = scope.env;
    jobject decoder = (jobject)ctx->android_legacy;
    jclass decoder_class = env->GetObjectClass(decoder);
    jclass rect_class = env->FindClass("android/graphics/Rect");
    jclass options_class = env->FindClass("android/graphics/BitmapFactory$Options");
    jclass config_class = env->FindClass("android/graphics/Bitmap$Config");
    if (!scope.ok() || !decoder_class || !rect_class || !options_class || !config_class) return false;
    jmethodID rect_constructor = env->GetMethodID(rect_class, "<init>", "(IIII)V");
    jmethodID options_constructor = env->GetMethodID(options_class, "<init>", "()V");
    jfieldID sample_field = env->GetFieldID(options_class, "inSampleSize", "I");
    jfieldID config_field = env->GetFieldID(options_class, "inPreferredConfig", "Landroid/graphics/Bitmap$Config;");
    jfieldID rgba_field = env->GetStaticFieldID(config_class, "ARGB_8888", "Landroid/graphics/Bitmap$Config;");
    jmethodID decode = env->GetMethodID(decoder_class, "decodeRegion", "(Landroid/graphics/Rect;Landroid/graphics/BitmapFactory$Options;)Landroid/graphics/Bitmap;");
    if (!scope.ok() || !rect_constructor || !options_constructor || !sample_field || !config_field || !rgba_field || !decode) return false;
    jobject rect = env->NewObject(rect_class, rect_constructor, left, top, right, bottom);
    jobject options = env->NewObject(options_class, options_constructor);
    jobject config = env->GetStaticObjectField(config_class, rgba_field);
    if (!scope.ok() || !rect || !options || !config) return false;
    env->SetIntField(options, sample_field, native_sample);
    env->SetObjectField(options, config_field, config);
    jobject bitmap = env->CallObjectMethod(decoder, decode, rect, options);
    if (!scope.ok() || !bitmap) return false;

    void* library = dlopen("libjnigraphics.so", RTLD_NOW | RTLD_GLOBAL);
    if (!library) return false;
    auto info_fn = (int (*)(JNIEnv*, jobject, AndroidBitmapInfo*))dlsym(library, "AndroidBitmap_getInfo");
    auto lock_fn = (int (*)(JNIEnv*, jobject, void**))dlsym(library, "AndroidBitmap_lockPixels");
    auto unlock_fn = (int (*)(JNIEnv*, jobject))dlsym(library, "AndroidBitmap_unlockPixels");
    AndroidBitmapInfo info = {};
    void* pixels = NULL;
    bool success = info_fn && lock_fn && unlock_fn &&
        info_fn(env, bitmap, &info) == ANDROID_BITMAP_RESULT_SUCCESS &&
        info.format == ANDROID_BITMAP_FORMAT_RGBA_8888 &&
        info.width >= (uint32_t)bitmap_width && info.height >= (uint32_t)bitmap_height &&
        info.stride >= (size_t)info.width * 4 &&
        lock_fn(env, bitmap, &pixels) == ANDROID_BITMAP_RESULT_SUCCESS && pixels;
    if (success) {
        for (int y = 0; y < height; y++) {
            const unsigned char* row = (const unsigned char*)pixels + (size_t)y * sample / native_sample * info.stride;
            unsigned char* target = output + (size_t)y * width * 4;
            if (sample == native_sample) {
                memcpy(target, row, (size_t)width * 4);
            } else {
                for (int x = 0; x < width; x++) {
                    memcpy(target + (size_t)x * 4, row + (size_t)x * sample / native_sample * 4, 4);
                }
            }
        }
        success = unlock_fn(env, bitmap) == ANDROID_BITMAP_RESULT_SUCCESS;
    }
    dlclose(library);
    jclass bitmap_class = env->GetObjectClass(bitmap);
    jmethodID recycle = bitmap_class ? env->GetMethodID(bitmap_class, "recycle", "()V") : NULL;
    if (recycle && scope.ok()) env->CallVoidMethod(bitmap, recycle);
    return success && scope.ok();
}

static void free_android_legacy_decoder(ImageDecoderContext* ctx) {
    AndroidDecoderEnv scope;
    if (!scope.ok()) return;
    jobject decoder = (jobject)ctx->android_legacy;
    jclass type = scope.env->GetObjectClass(decoder);
    jmethodID recycle = type ? scope.env->GetMethodID(type, "recycle", "()V") : NULL;
    if (recycle && scope.ok()) scope.env->CallVoidMethod(decoder, recycle);
    scope.env->DeleteGlobalRef(decoder);
}

static ImageDecoderContext* init_android_legacy_decoder(const char* path,
    bool crop_borders, int* out_width, int* out_height) {
    AndroidDecoderEnv scope;
    if (!scope.ok()) return NULL;
    JNIEnv* env = scope.env;
    jclass type = env->FindClass("android/graphics/BitmapRegionDecoder");
    if (!scope.ok() || !type) return NULL;
    jmethodID create = env->GetStaticMethodID(type, "newInstance", "(Ljava/lang/String;Z)Landroid/graphics/BitmapRegionDecoder;");
    jmethodID get_width = env->GetMethodID(type, "getWidth", "()I");
    jmethodID get_height = env->GetMethodID(type, "getHeight", "()I");
    if (!scope.ok() || !create || !get_width || !get_height) return NULL;
    size_t path_size = strlen(path);
    if (path_size > INT32_MAX) return NULL;
    jbyteArray bytes = env->NewByteArray((jsize)path_size);
    jclass string_class = env->FindClass("java/lang/String");
    if (!scope.ok() || !bytes || !string_class) return NULL;
    env->SetByteArrayRegion(bytes, 0, (jsize)path_size, (const jbyte*)path);
    jmethodID string_constructor = env->GetMethodID(string_class, "<init>", "([BLjava/lang/String;)V");
    jstring encoding = env->NewStringUTF("UTF-8");
    if (!scope.ok() || !string_constructor || !encoding) return NULL;
    jobject file = env->NewObject(string_class, string_constructor, bytes, encoding);
    if (!scope.ok() || !file) return NULL;
    jobject decoder = env->CallStaticObjectMethod(type, create, file, JNI_FALSE);
    if (!scope.ok() || !decoder) return NULL;
    int width = env->CallIntMethod(decoder, get_width);
    int height = env->CallIntMethod(decoder, get_height);
    if (!scope.ok() || width <= 0 || height <= 0) return NULL;
    ImageDecoderContext* ctx = (ImageDecoderContext*)calloc(1, sizeof(ImageDecoderContext));
    if (!ctx) return NULL;
    ctx->android_legacy = env->NewGlobalRef(decoder);
    if (!scope.ok() || !ctx->android_legacy) {
        free(ctx);
        return NULL;
    }
    ctx->type = TYPE_ANDROID_LEGACY;
    ctx->width = ctx->crop_width = width;
    ctx->height = ctx->crop_height = height;
    if (crop_borders) {
        int sample = 1;
        while (width / sample > 1 && height / sample > 1 &&
            (uint64_t)(width / sample) * (height / sample) > 256 * 256) sample *= 2;
        int w = width / sample, h = height / sample;
        if (w > 0 && h > 0 && (size_t)w <= (32 * 1024 * 1024) / 4 / h) {
            unsigned char* pixels = (unsigned char*)malloc((size_t)w * h * 4);
            if (pixels && decode_android_legacy_region(ctx, 0, 0, width, height, sample, pixels)) {
                int left, top, right, bottom;
                find_margins_rgba(pixels, w, h, &left, &top, &right, &bottom);
                ctx->crop_left = (int)((int64_t)left * width / w);
                ctx->crop_top = (int)((int64_t)top * height / h);
                ctx->crop_width = (int)((int64_t)(right - left) * width / w);
                ctx->crop_height = (int)((int64_t)(bottom - top) * height / h);
            }
            free(pixels);
        }
    }
    *out_width = ctx->crop_width;
    *out_height = ctx->crop_height;
    return ctx;
}

#endif
