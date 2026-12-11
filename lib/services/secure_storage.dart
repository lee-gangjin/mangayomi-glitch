import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mangayomi/glitch/services/secure_storage_glitch.dart'; // GLITCH

/// The OS secure storage every secret of the app goes through.
///
/// On macOS it uses the login keychain: the data protection keychain, the
/// package's default, needs an app signed with a team and a keychain access
/// group, which the macOS builds are not, and refuses them with -34018.
const secureStorage = SecureStorageGlitch(FlutterSecureStorage( // GLITCH
  mOptions: MacOsOptions(usesDataProtectionKeychain: false),
)); // GLITCH
