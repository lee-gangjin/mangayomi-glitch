import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

class LiveSyncQrGlitch extends StatelessWidget {
  const LiveSyncQrGlitch({
    super.key,
    required this.uri,
    required this.korean,
    this.reset = false,
  });

  final Uri uri;
  final bool korean;
  final bool reset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          reset
              ? (korean
                    ? '휴대폰으로 스캔해 패스키로 본인 확인을 하세요.'
                    : 'Scan with your phone to verify with a passkey.')
              : korean
              ? '휴대폰 카메라로 스캔하고 등록된 패스키로 인증하세요.\n직접 시작한 TV 로그인인지 확인하세요.'
              : 'Scan with your phone and use your registered passkey.\nOnly approve a TV sign-in you started.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        QrImageView(
          data: uri.toString(),
          size: 240,
          padding: const EdgeInsets.all(16),
          backgroundColor: Colors.white,
          eyeStyle: const QrEyeStyle(color: Colors.black),
          dataModuleStyle: const QrDataModuleStyle(color: Colors.black),
          semanticsLabel: reset
              ? (korean
                    ? 'E2EE 초기화 본인 확인 QR 코드'
                    : 'E2EE reset verification QR code')
              : korean
              ? 'LiveSync 로그인 QR 코드'
              : 'LiveSync sign-in QR code',
        ),
        const SizedBox(height: 12),
        Text(uri.origin, textAlign: TextAlign.center),
        Text(
          reset
              ? (korean
                    ? '5분 안에 확인하고 TV에서 초기화를 선택하세요.'
                    : 'Verify within 5 minutes, then select Reset on the TV.')
              : korean
              ? '인증하면 TV에 자동 로그인됩니다. QR은 10분 뒤 만료됩니다.'
              : 'Your TV signs in after approval. The QR expires in 10 minutes.',
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
