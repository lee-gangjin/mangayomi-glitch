#include <jni.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string>
#include <vector>
#include <thread>
#include <stdbool.h>

extern "C" JNIEXPORT jstring JNICALL
Java_AndroidImageDecoderTest_check(JNIEnv* env, jclass, jstring library, jstring directory) {
    const char* l = env->GetStringUTFChars(library, NULL);
    void* handle = dlopen(l, RTLD_NOW);
    env->ReleaseStringUTFChars(library, l);
    if (!handle) return env->NewStringUTF(dlerror());
    auto init = (void* (*)(const char*, bool, int*, int*))dlsym(handle, "init_decoder");
    auto decode = (bool (*)(void*, int, int, int, int, int, unsigned char*))dlsym(handle, "decode_region");
    auto release = (void (*)(void*))dlsym(handle, "free_decoder");
    if (!init || !decode || !release) return env->NewStringUTF("Missing decoder exports");
    const char* d = env->GetStringUTFChars(directory, NULL);
    std::string root(d);
    env->ReleaseStringUTFChars(directory, d);
    std::string failure;
    std::thread worker([&]() {
        for (const char* name : {"page.png", "page.jpg", "한글😀.png", "long.png", "long.jpg"}) {
            int expected_height = std::string(name).find("long") == 0 ? 60000 : 512;
            for (int cycle = 0; cycle < 3; cycle++) {
                int width = 0, height = 0;
                void* context = init((root + "/" + name).c_str(), false, &width, &height);
                if (!context || width != 256 || height != expected_height) {
                    failure = std::string("Dimensions: ") + name;
                    if (context) release(context);
                    return;
                }
                for (int sample : {1, 2, 4, 8}) {
                    for (int top : {0, expected_height - 256}) {
                        std::vector<unsigned char> pixels((256 / sample) * (256 / sample) * 4, 0);
                        if (!decode(context, 0, top, 256, top + 256, sample, pixels.data())) {
                            failure = std::string("Region: ") + name;
                            release(context);
                            return;
                        }
                        size_t middle = ((128 / sample) * (256 / sample) + 128 / sample) * 4;
                        int selected = top == 0 ? 0 : 1;
                        if (pixels[middle + selected] < 240 || pixels[middle + (1 - selected)] > 16 || pixels[middle + 2] > 16 || pixels[middle + 3] != 255) {
                            failure = std::string("Pixels: ") + name;
                            release(context);
                            return;
                        }
                    }
                }
                release(context);
            }
        }
        int w = 0, h = 0;
        void* crop = init((root + "/border.png").c_str(), true, &w, &h);
        if (!crop || w < 120 || w > 136 || h < 120 || h > 136) failure = "Border crop";
        if (crop) release(crop);
        void* bad = init((root + "/missing.png").c_str(), false, &w, &h);
        if (bad) { release(bad); failure = "Missing image accepted"; }
        void* after = init((root + "/page.png").c_str(), false, &w, &h);
        if (!after || w != 256 || h != 512) failure = "Recovery after missing image";
        if (after) release(after);
    });
    worker.join();
    dlclose(handle);
    return env->NewStringUTF(failure.empty() ? "ANDROID_DECODER_PASSED" : failure.c_str());
}
