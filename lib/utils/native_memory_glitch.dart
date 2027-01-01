import 'dart:ffi';
import 'dart:io';

const _purge = -101;

void returnFreedNativeMemoryGlitch() {
  if (!Platform.isAndroid) return;
  final process = DynamicLibrary.process();
  if (!process.providesSymbol('mallopt')) return;
  process.lookupFunction<Int Function(Int, Int), int Function(int, int)>(
    'mallopt',
  )(_purge, 0);
}
