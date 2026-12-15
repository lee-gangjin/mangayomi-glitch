abstract interface class UpscaleChoiceGlitch implements Enum {
  String title(bool ko);
}

String upscaleOffTitleGlitch(bool ko) => ko ? '끄기' : 'Off';
