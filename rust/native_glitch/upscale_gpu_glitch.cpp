#include <atomic>
#include <cstdlib>
#include <cstdio>
#include <cstring>
#include <command.h>
#include <gpu.h>
#include <memory>
#include <net.h>
#include <vector>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <string>
#endif
struct Model {
  std::vector<unsigned char> weights;
  ncnn::Net net;
};
#ifdef __ANDROID__
#include <omp.h>
#include <sched.h>
#include <thread>
#include <unistd.h>
static void glitch_omp_keep_alive() {
  static std::atomic<bool> ready{false};
  static const bool kept = [] {
    std::thread([] {
      omp_get_max_threads();
      ready = true;
      for (;;) pause();
    }).detach();
    while (!ready) sched_yield();
    return true;
  }();
  (void)kept;
}
__attribute__((constructor)) static void glitch_omp_defaults() {
  setenv("KMP_AFFINITY", "disabled", 0);
  setenv("KMP_TOPOLOGY_METHOD", "flat", 0);
}
#endif
#ifdef _WIN32
static void initialize_vulkan_glitch() {
  char directory[MAX_PATH];
  const UINT length = GetSystemDirectoryA(directory, MAX_PATH);
  if (length > 0 && length < MAX_PATH) {
    const std::string path = std::string(directory, length) + "\\vulkan-1.dll";
    if (GetFileAttributesA(path.c_str()) != INVALID_FILE_ATTRIBUTES) {
      fprintf(stderr, "[GlitchUpscale] Vulkan loader: %s\n", path.c_str());
      ncnn::create_gpu_instance(path.c_str());
      return;
    }
  }
  ncnn::create_gpu_instance();
}
#endif
std::atomic<int> glitch_gpu_upscalers_live{0};

extern "C" void *glitch_gpu_create(const char *param, const unsigned char *bin,
                                   size_t size, int mode) try {
#ifdef _WIN32
  initialize_vulkan_glitch();
#endif
#ifdef __APPLE__
  extern void *glitch_molten_entry();
  if (!glitch_molten_entry())
    return nullptr;
#endif
#ifdef __ANDROID__
  glitch_omp_keep_alive();
#endif
  const bool gpu = ncnn::get_gpu_count() > 0;
  fprintf(stderr, "[GlitchUpscale] model=%d backend=%s device=%s\n", mode,
          gpu ? "Vulkan" : "CPU",
          gpu ? ncnn::get_gpu_info(ncnn::get_default_gpu_index()).device_name() : "none");
  if (!gpu && mode != 3)
    return nullptr;
  auto m = std::make_unique<Model>();
  m->net.opt.num_threads = 2;
  m->net.opt.use_vulkan_compute = gpu;
  m->net.opt.use_fp16_packed = true;
  m->net.opt.use_fp16_storage = gpu;
  m->net.opt.use_fp16_arithmetic = false;
  if (gpu) m->net.set_vulkan_device(ncnn::get_default_gpu_index());
  m->weights.assign(bin, bin + size);
  if (m->net.load_param_mem(param) != 0 ||
      m->net.load_model(m->weights.data()) == 0)
    return nullptr;
  ++glitch_gpu_upscalers_live;
  return m.release();
} catch (...) {
  return nullptr;
}
extern "C" int glitch_gpu_tile(void *handle, const float *data, int side,
                               float *result, int outside, int mode) try {
  auto *m = static_cast<Model *>(handle);
  ncnn::Mat input(side, side, 3);
  if (input.empty())
    return -1;
  for (int c = 0; c < 3; c++)
    memcpy(input.channel(c), data + c * side * side,
           side * side * sizeof(float));
  auto ex = m->net.create_extractor();
  ncnn::Mat output;
  const char *in = (mode == 4 || mode == 8) ? "data" : "Input1";
  const char *out = (mode == 4 || mode == 8) ? "output" : "Eltwise4";
  if (ex.input(in, input) != 0 || ex.extract(out, output) != 0)
    return -1;
  const int full = (mode == 4 || mode == 8) ? side * 2 : outside;
  if (output.w != full || output.h != full || output.c != 3 ||
      output.elemsize != 4 || output.elempack != 1 || full < outside)
    return -1;
  const int offset = (full - outside) / 2;
  for (int c = 0; c < 3; c++)
    for (int y = 0; y < outside; y++)
      memcpy(result + c * outside * outside + y * outside,
             output.channel(c).row(y + offset) + offset,
             outside * sizeof(float));
  return 1;
} catch (...) {
  return -1;
}

extern "C" void glitch_gpu_destroy(void *handle) {
  if (!handle) return;
  delete static_cast<Model *>(handle);
  --glitch_gpu_upscalers_live;
}

extern "C" void glitch_gpu_shutdown() {
  ncnn::destroy_gpu_instance();
}

#ifdef __APPLE__
extern "C" void (*vkGetInstanceProcAddr(void *, const char *))();
void *glitch_molten_entry() {
  return reinterpret_cast<void *>(
      vkGetInstanceProcAddr(nullptr, "vkCreateInstance"));
}
#endif

extern "C" int glitch_gpu_cugan_tile(void *handle, const float *data, int width,
                                    int height, int stage, const float *gaps,
                                    float *result) try {
  if (stage != 0 && stage != 4) return -1;
  auto *m = static_cast<Model *>(handle);
  ncnn::Mat input(width, height, 3);
  if (input.empty()) return -1;
  for (int c = 0; c < 3; c++)
    memcpy(input.channel(c), data + c * width * height,
           width * height * sizeof(float));
  auto ex = m->net.create_extractor();
  if (ex.input("in0", input) != 0) return -1;
  const char *names[] = {"gap0", "gap1", "gap2", "gap3", "out0"};
  const int sizes[] = {64, 128, 128, 64};
  int offset = 0;
  for (int i = 0; i < stage; i++) {
    ncnn::Mat gap(sizes[i]);
    if (gap.empty()) return -1;
    memcpy(gap.data, gaps + offset, sizes[i] * sizeof(float));
    if (ex.input(names[i], gap) != 0) return -1;
    offset += sizes[i];
  }
  if (stage == 0) {
    ex.set_light_mode(false);
    ncnn::Mat stats[4];
    if (m->net.opt.use_vulkan_compute) {
      const auto *device = m->net.vulkan_device();
      auto release_blob = [device](ncnn::VkAllocator *a) { device->reclaim_blob_allocator(a); };
      auto release_staging = [device](ncnn::VkAllocator *a) { device->reclaim_staging_allocator(a); };
      std::unique_ptr<ncnn::VkAllocator, decltype(release_blob)> blob(device->acquire_blob_allocator(), release_blob);
      std::unique_ptr<ncnn::VkAllocator, decltype(release_staging)> staging(device->acquire_staging_allocator(), release_staging);
      auto opt = m->net.opt;
      opt.blob_vkallocator = opt.workspace_vkallocator = blob.get();
      opt.staging_vkallocator = staging.get();
      auto batched = m->net.create_extractor();
      batched.set_light_mode(false);
      batched.set_blob_vkallocator(blob.get());
      batched.set_workspace_vkallocator(blob.get());
      batched.set_staging_vkallocator(staging.get());
      if (batched.input("in0", input) != 0) return -1;
      ncnn::VkCompute cmd(device);
      ncnn::VkMat features[4];
      for (int i = 0; i < 4; i++) {
        if (batched.extract(names[i], features[i], cmd) != 0) return -1;
        cmd.record_download(features[i], stats[i], opt);
      }
      if (cmd.submit_and_wait() != 0) return -1;
    } else {
      for (int i = 0; i < 4; i++)
        if (ex.extract(names[i], stats[i]) != 0) return -1;
    }
    for (int i = 0; i < 4; i++) {
      ncnn::Mat gap;
      ncnn::convert_packing(stats[i], gap, 1, m->net.opt);
      if (gap.elemsize != 4 ||
          gap.elempack != 1 || gap.total() != static_cast<size_t>(sizes[i]))
        return -1;
      memcpy(result + offset, gap.data, sizes[i] * sizeof(float));
      offset += sizes[i];
    }
    return 1;
  }
  ncnn::Mat output;
  if (ex.extract(names[stage], output) != 0 || output.elemsize != 4 ||
      output.elempack != 1) return -1;
  if (output.w != (width - 36) * 2 || output.h != (height - 36) * 2 ||
      output.c != 3) return -1;
  for (int c = 0; c < 3; c++)
    memcpy(result + c * output.w * output.h, output.channel(c),
           output.w * output.h * sizeof(float));
  return 1;
} catch (...) { return -1; }
