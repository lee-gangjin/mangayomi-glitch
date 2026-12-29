#include "../webkit_sandbox_glitch.h"
#include <webkit2/webkit2.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>
#include <signal.h>
#include <dirent.h>
#include <cstdlib>
#include <fstream>
#include <string>

static bool isolated(pid_t pid) {
  std::ifstream status("/proc/" + std::to_string(pid) + "/status");
  std::string line;
  bool seccomp = false;
  bool no_new_privileges = false;
  bool web_process = false;
  while (std::getline(status, line)) {
    if (line == "Seccomp:\t2") seccomp = true;
    if (line == "NoNewPrivs:\t1") no_new_privileges = true;
    if (line == "Name:\tWebKitWebProces") web_process = true;
  }
  if (!web_process || !seccomp || !no_new_privileges) return false;
  for (const char* name : {"user", "pid", "mnt", "net"}) {
    struct stat own{}, child{};
    const std::string path = std::string("/ns/") + name;
    if (stat(("/proc/self" + path).c_str(), &own) ||
        stat(("/proc/" + std::to_string(pid) + path).c_str(), &child) ||
        (own.st_dev == child.st_dev && own.st_ino == child.st_ino)) return false;
  }
  return true;
}

static bool isolated_descendant(pid_t parent) {
  const std::string path = "/proc/" + std::to_string(parent) + "/task/";
  DIR* tasks = opendir(path.c_str());
  if (!tasks) return false;
  while (dirent* task = readdir(tasks)) {
    if (std::atoi(task->d_name) <= 0) continue;
    std::ifstream children(path + task->d_name + "/children");
    pid_t child;
    while (children >> child) {
      if (isolated(child) || isolated_descendant(child)) {
        closedir(tasks);
        return true;
      }
    }
  }
  closedir(tasks);
  return false;
}

int main(int argc, char** argv) {
  struct rlimit cores{0, 0};
  setrlimit(RLIMIT_CORE, &cores);
  signal(SIGALRM, +[](int) { _exit(124); });
  alarm(15);
  initializeWebkitSandboxGlitch();
  if (!gtk_init_check(&argc, &argv)) return 1;
  WebKitWebContext* context = webkit_web_context_new_ephemeral();
  GtkWidget* view = webkit_web_view_new_with_context(context);
  g_object_ref_sink(view);
  g_signal_connect(view, "notify::title", G_CALLBACK(+[](GObject* object, GParamSpec*, gpointer) {
    const char* title = webkit_web_view_get_title(WEBKIT_WEB_VIEW(object));
    if (g_strcmp0(title, "glitch-sandbox-ready") != 0) return;
    _exit(isolated_descendant(getpid()) ? 0 : 2);
  }), nullptr);
  webkit_web_view_load_html(WEBKIT_WEB_VIEW(view),
      "<!doctype html><script>document.title='glitch-sandbox-ready'</script>",
      "http://127.0.0.1/");
  gtk_main();
  return 1;
}
