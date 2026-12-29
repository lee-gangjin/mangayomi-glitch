#pragma once
#include <glib.h>

inline void initializeWebkitSandboxGlitch() {
  g_unsetenv("WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS");
  g_setenv("WEBKIT_FORCE_SANDBOX", "1", TRUE);
}
