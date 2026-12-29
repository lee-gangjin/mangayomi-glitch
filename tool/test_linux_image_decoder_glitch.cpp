#include <dlfcn.h>
#include <sys/wait.h>
#include <unistd.h>

#include <atomic>
#include <cstdio>
#include <thread>

static void* slow_dlsym(void* handle, const char* name) {
    usleep(500);
    return dlsym(handle, name);
}
#define dlsym slow_dlsym
#include "../lib/ffi/image_decoder.cpp"

int main(int argc, char** argv) {
    if (argc != 2) return 2;
    int failed = 0;
    for (int run = 0; run < 40; run++) {
        const pid_t child = fork();
        if (child == 0) {
            std::atomic<int> decoded{0};
            auto open = [&](int late) {
                usleep(late);
                int width = 0, height = 0;
                if (init_decoder(argv[1], false, &width, &height) && width > 0) decoded++;
            };
            std::thread first(open, 0), second(open, run * 250);
            first.join();
            second.join();
            _exit(decoded == 2 ? 0 : 1);
        }
        int status = 0;
        if (child < 0 || waitpid(child, &status, 0) != child || status != 0) failed++;
    }
    printf("two threads opening their first image: %d of 40 failed\n", failed);
    return failed ? 1 : 0;
}
