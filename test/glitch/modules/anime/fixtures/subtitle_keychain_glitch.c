#include <Security/Security.h>
#include <CoreFoundation/CoreFoundation.h>

static SecKeychainRef fixture;

int isolate_keychain(const char *path) {
  OSStatus status = SecKeychainSetUserInteractionAllowed(false);
  if (status) return status;
  return SecKeychainCreate(path, 7, "fixture", false, NULL, &fixture);
}

int close_keychain(void) {
  if (!fixture) return 0;
  OSStatus status = SecKeychainDelete(fixture);
  CFRelease(fixture);
  fixture = NULL;
  return status;
}
