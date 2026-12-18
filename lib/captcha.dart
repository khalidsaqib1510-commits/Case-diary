import 'package:cloudflare_turnstile/cloudflare_turnstile.dart';
import 'package:material_ui/material_ui.dart';

import 'store.dart';

/// Cloudflare Turnstile site key (public). Empty until the app team makes one: then no captcha is shown and
/// nothing is sent. The secret key goes only into Supabase (Authentication > Attack Protection).
const turnstileSiteKey = String.fromEnvironment('TURNSTILE_SITE_KEY');
bool get captchaOn => turnstileSiteKey.isNotEmpty;

/// The "I am human" check shown on sign-in and sign-up. Its token goes with the next sign-in / sign-up request.
class CaptchaBox extends StatefulWidget {
  const CaptchaBox({super.key});
  @override
  State<CaptchaBox> createState() => _CaptchaBoxState();
}

class _CaptchaBoxState extends State<CaptchaBox> {
  final controller = TurnstileController();

  @override
  void initState() {
    super.initState();
    Captcha.refresh = () async {
      Captcha.token = null;
      try {
        await controller.refreshToken();
      } catch (_) {}
    };
  }

  @override
  void dispose() {
    Captcha.refresh = null;
    Captcha.token = null;
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!captchaOn) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: CloudflareTurnstile(
          siteKey: turnstileSiteKey,
          baseUrl: 'https://khalidsaqib1510-commits.github.io/',
          controller: controller,
          options: TurnstileOptions(language: Store.I.en ? 'en' : 'ur', theme: TurnstileTheme.light),
          onTokenReceived: (tk) => Captcha.token = tk,
          onTokenExpired: () => Captcha.token = null,
        ),
      ),
    );
  }
}

class Captcha {
  static String? token;
  static Future<void> Function()? refresh;

  /// The token for one request; a token works only once, so the box gets a new one afterwards.
  static String? take() {
    if (!captchaOn) return null;
    final t = token;
    token = null;
    refresh?.call();
    return t;
  }
}
