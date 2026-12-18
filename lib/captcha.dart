import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'store.dart';

/// Cloudflare Turnstile site key (public). Empty until the app team makes one: then no captcha is shown and
/// nothing is sent. The secret key goes only into Supabase (Authentication > Attack Protection).
const turnstileSiteKey = String.fromEnvironment('TURNSTILE_SITE_KEY');

/// Shown only in the Android app for now (the web version gets it later).
bool get captchaOn => turnstileSiteKey.isNotEmpty && !kIsWeb;

/// The "I am human" check shown on sign-in and sign-up. Its token goes with the next sign-in / sign-up request.
/// The check page is loaded as if from the app's own site address, which is listed for the key at Cloudflare.
class CaptchaBox extends StatefulWidget {
  const CaptchaBox({super.key});
  @override
  State<CaptchaBox> createState() => _CaptchaBoxState();
}

class _CaptchaBoxState extends State<CaptchaBox> {
  WebViewController? web;
  bool done = false;

  String get _html => '''<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=go&render=explicit" async defer></script>
<style>body{margin:0;display:flex;justify-content:center;align-items:center;height:100vh;background:transparent}</style></head>
<body><div id="box"></div><script>
var id;
function go(){ id = turnstile.render('#box', {sitekey: '$turnstileSiteKey', language: '${Store.I.en ? 'en' : 'ur'}',
  callback: function(t){ Captcha.postMessage('ok:' + t); },
  'expired-callback': function(){ Captcha.postMessage('expired'); },
  'error-callback': function(){ Captcha.postMessage('error'); } }); }
function again(){ if (id !== undefined) turnstile.reset(id); }
</script></body></html>''';

  @override
  void initState() {
    super.initState();
    if (!captchaOn) return;
    web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel('Captcha', onMessageReceived: (m) {
        final msg = m.message;
        if (msg.startsWith('ok:')) {
          Captcha.token = msg.substring(3);
          if (mounted) setState(() => done = true);
        } else {
          Captcha.token = null;
          if (mounted) setState(() => done = false);
        }
      })
      ..loadHtmlString(_html, baseUrl: 'https://khalidsaqib1510-commits.github.io/');
    Captcha.refresh = () async {
      Captcha.token = null;
      if (mounted) setState(() => done = false);
      try {
        await web?.runJavaScript('again()');
      } catch (_) {}
    };
  }

  @override
  void dispose() {
    Captcha.refresh = null;
    Captcha.token = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!captchaOn || web == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox(height: 75, child: WebViewWidget(controller: web!)),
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
