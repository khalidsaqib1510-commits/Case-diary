import 'package:material_ui/material_ui.dart';

import 'bar.dart';
import 'captcha.dart';
import 'common.dart';
import 'community.dart';
import 'countries.dart';
import 'identity.dart';
import 'models.dart';
import 'status.dart';
import 'store.dart';
import 'team_call.dart';
import 'team_help.dart';

/// First screen: choose language, then sign in or create one of the account types.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget roleButton(Role r, IconData icon, String title, String sub) => Card(
          child: ListTile(
            leading: Icon(icon, color: brand, size: 32),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(sub),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SignupScreen(role: r))),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(t('کیس ڈائری', 'Case Diary')), actions: const [LangButton()]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const SizedBox(height: 8),
        Icon(Icons.gavel, size: 64, color: brand),
        const SizedBox(height: 8),
        Text(t('مقدمات کی ڈائری اور پیشی کی یاد دہانی', 'Case diary and hearing reminders'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
        Text('build-${appBuild.isEmpty ? '?' : appBuild}', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
        const SizedBox(height: 20),
        FilledButton.icon(
          icon: const Icon(Icons.login),
          label: Text(t('لاگ ان کریں', 'Sign in')),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
        ),
        if (serverMode) ...[const SizedBox(height: 8), const GoogleButton()],
        const SizedBox(height: 20),
        Text(t('نیا اکاؤنٹ بنائیں', 'Create a new account'), style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        roleButton(Role.lawyer, Icons.work_outline, t('وکیل', 'Lawyer'),
            t('اپنے مقدمات، کلائنٹس اور پیشیوں کا ریکارڈ', 'Your cases, clients and hearings')),
        roleButton(Role.client, Icons.person_outline, t('عوام / کلائنٹ', 'Public / Client'),
            t('اپنے مقدمے کی پیشی دیکھیں', 'Follow your own case hearings')),
        if (serverMode)
          roleButton(Role.court, Icons.account_balance, t('جج / عدالتی عملہ', 'Judge / court staff'),
              t('عدالت کی cause list، ریمارکس اور دفتر', 'Court cause list, remarks and office')),
        const SizedBox(height: 24),
        if (!serverMode) Center(
          child: TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupScreen(role: Role.admin))),
            child: Text(t('ایپ ٹیم', 'App team'), style: TextStyle(color: Colors.grey.shade600)),
          ),
        ),
      ]),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController();
  final otp = TextEditingController();
  bool sent = false;
  bool byId = false;

  Future<void> _byId() async {
    try {
      await Store.I.loginWithId(phone.text, otp.text);
      _afterLogin();
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    }
  }

  void _send() {
    if (byId) {
      _byId();
      return;
    }
    try {
      Store.I.requestLogin(phone.text);
      if (serverMode) {
        _verify();
        return;
      }
      setState(() => sent = true);
    } on AuthError catch (e) {
      toast(context, t(e.ur, e.en));
    }
  }

  Future<void> _verify() async {
    try {
      await Store.I.verifyLogin(phone.text, otp.text);
      _afterLogin();
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    }
  }

  /// Old accounts still on a 6 digit PIN are asked once to set a strong password.
  void _afterLogin() {
    if (!mounted) return;
    Navigator.popUntil(context, (r) => r.isFirst);
    if (Store.I.usesOldPin) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordPage(fromPin: true)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('لاگ ان', 'Sign in'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (serverMode) ...[
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, icon: const Icon(Icons.phone_android), label: Text(t('موبائل نمبر', 'Mobile number'))),
              ButtonSegment(value: true, icon: const Icon(Icons.badge_outlined), label: Text(t('شناختی کارڈ', 'ID card'))),
            ],
            selected: {byId},
            onSelectionChanged: (v) => setState(() => byId = v.first),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: phone,
          enabled: !sent,
          keyboardType: byId ? TextInputType.number : TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: byId
              ? InputDecoration(labelText: t('${activeCountry.idUr} نمبر', '${activeCountry.idEn} number'), hintText: idHint())
              : InputDecoration(labelText: t('موبائل نمبر', 'Mobile number'), hintText: phoneHint()),
        ),
        const SizedBox(height: 12),
        if (serverMode) ...[
          PasswordField(controller: otp, label: t('پاس ورڈ (پرانے اکاؤنٹ میں 6 ہندسوں کا PIN)', 'Password (old accounts: the 6 digit PIN)')),
          const CaptchaBox(),
          FilledButton(onPressed: _send, child: Text(t('لاگ ان کریں', 'Sign in'))),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ForgotPasswordPage())),
            child: Text(t('پاس ورڈ بھول گئے؟', 'Forgot password?')),
          ),
          const SizedBox(height: 8),
          const GoogleButton(),
          const SizedBox(height: 16),
          Text(t('ابھی اکاؤنٹ نہیں بنایا؟', 'No account yet?'), textAlign: TextAlign.center),
          OutlinedButton(
            onPressed: () => Navigator.pushReplacement(
                context, MaterialPageRoute(builder: (_) => const SignupScreen(role: Role.client))),
            child: Text(t('نیا اکاؤنٹ بنائیں (عوام / کلائنٹ)', 'Create a new account (Public / Client)')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pushReplacement(
                context, MaterialPageRoute(builder: (_) => const SignupScreen(role: Role.lawyer))),
            child: Text(t('نیا اکاؤنٹ بنائیں (وکیل)', 'Create a new account (Lawyer)')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pushReplacement(
                context, MaterialPageRoute(builder: (_) => const SignupScreen(role: Role.court))),
            child: Text(t('نیا اکاؤنٹ بنائیں (جج / عدالتی عملہ)', 'Create a new account (Judge / court staff)')),
          ),
        ] else if (sent) ...[
          OtpHint(),
          TextField(
            controller: otp,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('OTP کوڈ', 'OTP code')),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _verify, child: Text(t('تصدیق کریں', 'Verify'))),
        ] else
          FilledButton(onPressed: _send, child: Text(t('OTP بھیجیں', 'Send OTP'))),
      ]),
    );
  }
}

/// Until a real SMS provider is connected, the test OTP is shown on screen.
class OtpHint extends StatelessWidget {
  const OtpHint({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(t('آزمائشی ورژن میں OTP ہمیشہ $demoOtp ہے', 'In this test version the OTP is always $demoOtp'),
            style: TextStyle(color: Colors.orange.shade800)),
      );
}

class SignupScreen extends StatefulWidget {
  final Role role;
  const SignupScreen({super.key, required this.role});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final name = TextEditingController();
  final phone = TextEditingController();
  final cnic = TextEditingController();
  final license = TextEditingController();
  final reviewNote = TextEditingController();
  final reviewContact = TextEditingController();
  bool noLicence = false;
  final council = TextEditingController();
  final city = TextEditingController();
  final profession = TextEditingController();
  final code = TextEditingController();
  final otp = TextEditingController();
  final otp2 = TextEditingController();
  bool sent = false;
  bool busy = false;
  bool terms = false;
  bool callConsent = false;
  Map<String, dynamic>? bar;

  String get title => switch (widget.role) {
        Role.lawyer => t('وکیل کا اکاؤنٹ', 'Lawyer account'),
        Role.client => t('عوام / کلائنٹ کا اکاؤنٹ', 'Public / client account'),
        Role.admin => t('ایپ ٹیم کا اکاؤنٹ', 'App team account'),
        Role.court => t('جج / عدالتی عملے کا اکاؤنٹ', 'Judge / court staff account'),
        Role.clerk => t('کلرک کا اکاؤنٹ', 'Clerk account'),
      };

  Future<void> _send() async {
    if (bar != null && (bar!['country'] ?? 'PK') != Store.I.country) setState(() => bar = null);
    if (serverMode && widget.role == Role.lawyer && bar == null) {
      return toast(context, t('اپنی بار ایسوسی ایشن چنیں', 'Choose your bar association'));
    }
    if (!terms) return toast(context, t('آگے بڑھنے کے لیے شرائط منظور کریں', 'Please accept the terms to continue'));
    if (!callConsent) return toast(context, t('یاد دہانی کی کال اور SMS کی اجازت دیں', 'Please allow reminder calls and SMS'));
    setState(() => busy = true);
    try {
      if (widget.role == Role.lawyer && noLicence && (reviewNote.text.trim().length < 10 || reviewContact.text.trim().length < 5)) {
        throw AuthError('ٹیم کے لیے اپنی صورت حال اور رابطے کا نمبر یا ای میل لکھیں', 'Explain your situation and give a phone number or email for the team');
      }
      await Store.I.checkSignup(
          role: widget.role, name: name.text, phone: phone.text, cnic: cnic.text, license: license.text, code: code.text, noLicence: noLicence);
      if (serverMode && Store.I.isGoogleUser) {
        if (mounted) setState(() => busy = false);
        await _verify();
        return;
      }
      if (mounted) setState(() => sent = true);
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _verify() async {
    if (serverMode && !Store.I.isGoogleUser && otp.text.trim() != otp2.text.trim()) {
      return toast(context, t('دونوں پاس ورڈ ایک جیسے نہیں', 'The two passwords do not match'));
    }
    setState(() => busy = true);
    try {
      await Store.I.signup(
          role: widget.role, name: name.text, phone: phone.text, cnic: cnic.text,
          license: license.text, barCouncil: bar == null ? council.text : '${bar!['name_en']}', barId: bar?['id'] ?? '',
          city: city.text,
          profession: widget.role == Role.lawyer ? t('وکیل', 'Lawyer') : widget.role == Role.court ? t('عدالت', 'Court') : profession.text, code: otp.text,
          reviewNote: noLicence ? reviewNote.text : '', reviewContact: noLicence ? reviewContact.text : '');
      if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, {String? hint, bool ltr = false, TextInputType? kb}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: c,
            enabled: !sent,
            keyboardType: kb,
            textDirection: ltr ? TextDirection.ltr : null,
            decoration: InputDecoration(labelText: label, hintText: hint),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: const [LangButton()]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (serverMode) CountryTile(onChanged: () => setState(() => bar = null)),
        field(name, t('پورا نام', 'Full name')),
        field(phone, serverMode ? t('موبائل نمبر', 'Mobile number') : t('موبائل نمبر (اسی پر OTP آئے گا)', 'Mobile number (OTP is sent here)'),
            hint: phoneHint(), ltr: true, kb: TextInputType.phone),
        field(cnic, t('${activeCountry.idUr} نمبر', '${activeCountry.idEn} number'), hint: idHint(), ltr: true,
            kb: activeCountry.code == 'PK' ? TextInputType.number : TextInputType.text),
        field(city, t('شہر', 'City'), hint: t('مثلاً لاہور', 'e.g. Lahore')),
        if (widget.role == Role.client) field(profession, t('پیشہ', 'Profession'), hint: t('مثلاً کاروبار، ملازمت، زمیندار', 'e.g. business, job, farmer')),
        if (widget.role == Role.lawyer) ...[
          field(license, t('بار کونسل لائسنس / انرولمنٹ نمبر', 'Bar Council licence / enrolment number'), hint: licenceHint()),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
                activeCountry.code == 'PK'
                    ? t('آپ کے صوبائی بار کونسل (یا اسلام آباد بار کونسل) کے لائسنس کارڈ پر لکھا نمبر۔ ہائی کورٹ یا سپریم کورٹ کا لائسنس ہو تو وہ نمبر بھی لکھ سکتے ہیں۔',
                        'The number on your provincial Bar Council (or Islamabad Bar Council) licence card. A High Court or Supreme Court licence number is fine too.')
                    : activeCountry.code == 'IN'
                        ? t('ریاستی بار کونسل کا انرولمنٹ نمبر، جیسے D/1234/2015۔', 'Your State Bar Council enrolment number, e.g. D/1234/2015.')
                        : t('آپ کے ملک کی بار کونسل یا لا سوسائٹی کا لائسنس / رجسٹریشن نمبر۔', 'Your licence / registration number from your country\'s Bar Council or Law Society.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8)),
            child: Text(
                t('صرف اپنا لائسنس نمبر لکھیں۔ کسی دوسرے وکیل کا نمبر ڈالنا منع ہے، شکایت ملنے پر اکاؤنٹ بند اور کاروائی ہو گی۔ ایک لائسنس نمبر پر ایک ہی اکاؤنٹ بنتا ہے، دوسرا اکاؤنٹ صرف ٹیم کی جانچ کے بعد کھلتا ہے۔',
                    'Enter only your own licence number. Using another lawyer\'s number is not allowed: on a complaint the account is closed and action is taken. One licence number has one account; a second account opens only after the team checks it.'),
                style: TextStyle(color: Colors.red.shade900, fontSize: 12)),
          ),
          if (serverMode)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: noLicence,
              onChanged: sent ? null : (v) => setState(() => noLicence = v == true),
              title: Text(t('میرے پاس لائسنس نمبر نہیں، یا میرا نمبر کام نہیں کر رہا', 'I have no licence number, or my number does not work')),
            ),
          if (noLicence) ...[
            Text(
                t('آپ کی درخواست ایپ ٹیم کو جائے گی۔ ٹیم آپ سے رابطہ کرے گی اور آپ کی بار کونسل سے خود معلوم کرے گی۔ جب تک ٹیم منظور یا رد نہ کرے، اکاؤنٹ "زیر غور" رہے گا۔',
                    'Your request goes to the app team. The team will contact you and check with your Bar Council itself. The account stays "under review" until the team approves or rejects it.'),
                style: TextStyle(color: Colors.grey.shade800, fontSize: 12)),
            const SizedBox(height: 8),
            TextField(
              controller: reviewNote,
              enabled: !sent,
              maxLines: 3,
              decoration: InputDecoration(labelText: t('اپنی صورت حال بتائیں', 'Explain your situation'),
                  hintText: t('مثلاً لائسنس گم ہو گیا، تجدید باقی ہے، نمبر یاد نہیں', 'e.g. licence lost, renewal pending, number not known')),
            ),
            const SizedBox(height: 8),
            field(reviewContact, t('رابطے کا نمبر یا ای میل', 'Phone or email to contact you'), ltr: true),
          ],
          if (!serverMode)
            field(council, t('بار کونسل / بار ایسوسی ایشن', 'Bar council / association'), hint: t('مثلاً پنجاب بار کونسل', 'e.g. Punjab Bar Council'))
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.account_balance),
                label: Text(bar == null ? t('اپنی بار ایسوسی ایشن چنیں', 'Choose your bar association') : Store.I.barName(bar)),
                onPressed: sent
                    ? null
                    : () async {
                        final b = await pickBar(context);
                        if (b != null) setState(() => bar = b);
                      },
              ),
            ),
        ],
        if (widget.role == Role.admin) field(code, t('ٹیم کوڈ', 'Team code'), ltr: true, kb: TextInputType.number),
        Text(t('ایک شناختی کارڈ پر صرف ایک اکاؤنٹ بن سکتا ہے۔', 'Only one account per ID card.'),
            style: TextStyle(color: Colors.grey.shade700)),
        if (widget.role == Role.lawyer)
          Text(t('آپ کا نام آپ کی بار کے صدر کی فہرست میں نظر آئے گا۔', 'Your name will appear in your bar president\'s list.'),
              style: TextStyle(color: Colors.grey.shade700)),
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: callConsent,
          onChanged: sent ? null : (v) => setState(() => callConsent = v!),
          title: Text(t('میں اجازت دیتا ہوں کہ پیشی کی یاد دہانی کے لیے میرے دیے گئے نمبروں پر خودکار کال اور SMS کی جائیں',
              'I allow automatic reminder calls and SMS to the numbers I give for hearings')),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: terms,
          onChanged: sent ? null : (v) => setState(() => terms = v!),
          title: Text(t('میں نے شرائط و ضوابط اور رازداری کی پالیسی پڑھ لی ہے اور منظور کرتا ہوں', 'I have read and accept the terms and privacy policy')),
          subtitle: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TermsScreen())),
              child: Text(t('شرائط پڑھیں', 'Read the terms')),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (sent && serverMode) ...[
          Text(t('لاگ ان کے لیے مضبوط پاس ورڈ بنائیں: کم از کم 8 حروف، انگریزی حروف اور ہندسے دونوں۔ اسے یاد رکھیں اور کسی کو نہ بتائیں۔',
                  'Choose a strong password for signing in: at least 8 characters with letters and numbers. Remember it and tell no one.'),
              style: TextStyle(color: Colors.grey.shade700)),
          PasswordField(controller: otp, label: t('نیا پاس ورڈ', 'New password')),
          PasswordField(controller: otp2, label: t('پاس ورڈ دوبارہ لکھیں', 'Repeat the password')),
          const CaptchaBox(),
          FilledButton(onPressed: busy ? null : _verify, child: Text(t('اکاؤنٹ بنائیں', 'Create account'))),
          TextButton(onPressed: () => setState(() => sent = false), child: Text(t('معلومات بدلیں', 'Edit details'))),
        ] else if (sent) ...[
          const OtpHint(),
          TextField(
            controller: otp,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('OTP کوڈ', 'OTP code')),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : _verify, child: Text(t('اکاؤنٹ بنائیں', 'Create account'))),
          TextButton(onPressed: () => setState(() => sent = false), child: Text(t('معلومات بدلیں', 'Edit details'))),
        ] else
          FilledButton(onPressed: busy ? null : _send, child: Text(serverMode ? t('آگے', 'Next') : t('OTP بھیجیں', 'Send OTP'))),
      ]),
    );
  }
}

/// Shown to a lawyer until the app team approves the account (licence check).
class PendingApproval extends StatefulWidget {
  const PendingApproval({super.key});
  @override
  State<PendingApproval> createState() => _PendingApprovalState();
}

class _PendingApprovalState extends State<PendingApproval> {
  late final me = Store.I.me!;
  late final note = TextEditingController(text: me.reviewNote);
  late final contact = TextEditingController(text: me.reviewContact);
  late final lic = TextEditingController(text: me.license);
  bool busy = false;

  Future<void> _send() async {
    if (note.text.trim().length < 10 || contact.text.trim().length < 5) {
      return toast(context, t('اپنی صورت حال اور رابطے کا نمبر یا ای میل لکھیں', 'Explain your situation and give a phone or email'));
    }
    setState(() => busy = true);
    try {
      await Store.I.lawyerReviewRequest(note: note.text, contact: contact.text, license: lic.text);
      if (mounted) toast(context, t('ٹیم کو بھیج دیا گیا', 'Sent to the team'));
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rejected = me.reviewState == 'rejected';
    final why = switch (me.reviewReason) {
      'duplicate' => t('اس لائسنس نمبر پر پہلے سے ایک اکاؤنٹ موجود ہے۔ اگر یہ لائسنس آپ کا ہے تو نیچے شکایت میں پوری تفصیل لکھ کر بھیجیں: کب اور کس بار کونسل سے لائسنس ملا، اور رابطے کا نمبر۔ ٹیم پہلے اکاؤنٹ والے سے وضاحت لے گی، بار کونسل سے رابطہ کرے گی اور پھر فیصلہ کرے گی۔ تب تک یہ اکاؤنٹ زیر غور رہے گا۔',
          'An account already exists on this licence number. If the licence is yours, send a complaint below with full details: when and from which Bar Council you got it, and a contact number. The team will ask the other account holder to explain, contact the Bar Council, and then decide. Until then this account stays under review.'),
      'no_licence' || 'licence_problem' => t('آپ نے بتایا کہ لائسنس نمبر نہیں ہے یا کام نہیں کر رہا۔ ٹیم آپ سے رابطہ کرے گی اور آپ کی بار کونسل سے خود معلوم کرے گی۔',
          'You told us you have no licence number or it does not work. The team will contact you and check with your Bar Council.'),
      _ => t('ایپ ٹیم آپ کا بار لائسنس ${me.license} جانچ کر منظوری دے گی۔', 'The app team will check your bar licence ${me.license} and approve your account.'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(t('کیس ڈائری', 'Case Diary')), actions: const [LangButton()]),
      body: RefreshIndicator(
        onRefresh: () => Store.I.refresh(),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          Icon(rejected ? Icons.block : Icons.hourglass_top, size: 56, color: rejected ? Colors.red : brand),
          const SizedBox(height: 12),
          Text(
              rejected
                  ? t('${me.name} صاحب، آپ کی درخواست ابھی منظور نہیں ہوئی۔', 'Your request was not approved, ${me.name}.')
                  : t('${me.name} صاحب، آپ کا اکاؤنٹ زیر غور ہے۔', 'Your account is under review, ${me.name}.'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 8),
          Text(why, textAlign: TextAlign.center),
          if (me.reviewReply.isNotEmpty)
            Card(
              color: Colors.blue.shade50,
              child: ListTile(leading: const Icon(Icons.support_agent), title: Text(t('ٹیم کا جواب', 'The team\'s answer')), subtitle: Text(me.reviewReply)),
            ),
          if (serverMode) ...[
            const SizedBox(height: 16),
            Text(t('ٹیم کے لیے تفصیل (بدل بھی سکتے ہیں)', 'Details for the team (you can change them)'), style: const TextStyle(fontWeight: FontWeight.bold)),
            TextField(controller: lic, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('لائسنس نمبر (اگر ہو)', 'Licence number (if any)'))),
            TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: t('اپنی صورت حال بتائیں', 'Explain your situation'))),
            TextField(controller: contact, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('رابطے کا نمبر یا ای میل', 'Phone or email to contact you'))),
            const SizedBox(height: 4),
            Text(t('کسی دوسرے وکیل کا لائسنس نمبر نہ لکھیں، شکایت ملنے پر کاروائی ہو گی۔', 'Do not use another lawyer\'s licence number: complaints lead to action.'),
                style: TextStyle(color: Colors.red.shade800, fontSize: 12)),
            const SizedBox(height: 8),
            FilledButton(
                onPressed: busy ? null : _send,
                child: Text(me.reviewReason == 'duplicate' ? t('شکایت ٹیم کو بھیجیں', 'Send complaint to the team') : t('ٹیم کو بھیجیں', 'Send to the team'))),
            TextButton(onPressed: () => Store.I.refresh(), child: Text(t('دوبارہ دیکھیں', 'Check again'))),
          ],
          const SizedBox(height: 16),
          OutlinedButton(onPressed: () => Store.I.logout(), child: Text(t('لاگ آؤٹ', 'Sign out'))),
        ]),
      ),
    );
  }
}

/// Account card used on settings screens.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key});
  @override
  Widget build(BuildContext context) {
    final me = Store.I.me!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (serverMode) ...[const MyPhotoEditor(radius: 30), const SizedBox(height: 8)],
          Text(me.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          Text('${t('موبائل', 'Mobile')} ${me.phone}'),
          Text('${t(activeCountry.idUr, activeCountry.idEn)} ${showCnic(me.cnic)}'),
          if (me.role == Role.lawyer && me.license.trim().isNotEmpty) Text('${t('بار کونسل لائسنس', 'Bar Council licence')} ${me.license}'),
          Text('${t('ایپ ورژن', 'App version')} build-${appBuild.isEmpty ? '?' : appBuild}', style: TextStyle(color: Colors.grey.shade600)),
          const SizedBox(height: 8),
          if (serverMode) const CountryTile(),
          if (serverMode && me.role == Role.court)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(t('میرا پروفائل (عوامی کرنا ہو تو)', 'My profile (make it public if you wish)')),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyPersonPage())),
            ),
          const AppLockTile(),
          if (serverMode && me.role != Role.admin) const TeamCallTile(),
          if (serverMode && me.role == Role.lawyer) const FreeCasesTile(),
          if (serverMode && !Store.I.isGoogleUser)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.password),
              title: Text(Store.I.usesOldPin
                  ? t('PIN کی جگہ مضبوط پاس ورڈ بنائیں', 'Change your PIN to a strong password')
                  : t('پاس ورڈ بدلیں', 'Change password')),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordPage())),
            ),
          if (serverMode) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.badge_outlined),
              title: Text(t('شناختی کارڈ کی تصویریں (آگے اور پیچھے)', 'ID card photos (front and back)')),
              subtitle: Text(t('صرف آپ اور ایپ ٹیم دیکھ سکتی ہے، بعد میں تصدیق کے لیے', 'Only you and the app team can see them, for verification later')),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const IdDocsPage())),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.support_agent),
              title: Text(t('کیس ڈائری ٹیم: تجویز، شکایت، رابطہ', 'Case Diary team: suggestion, complaint, contact')),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeamContactPage())),
            ),
          ],
          Row(children: [
            const LangButton(onBar: false),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: () => Store.I.logout(), child: Text(t('لاگ آؤٹ', 'Sign out'))),
          ]),
        ]),
      ),
    );
  }
}


/// Terms, privacy and the phone permissions the app asks for, with the reason for each.
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final items = Store.I.en
        ? const [
            ('Use of the app', 'Case Diary is a record keeping and reminder tool. Court records remain the official source; always confirm dates with the court.'),
            ('Your data', 'Your name, mobile number, national ID card number, city, profession and case records are stored securely on our server and are used only to run the app. They are never sold.'),
            ('Who can see your data', 'The app team (administrator) can see account details and case records to run, check and support the service, and keeps reports of reminder calls and SMS. Nobody else can.'),
            ('Clients', 'A lawyer may only enter a client\'s details with that client\'s consent. A client sees a case only when its lawyer allows it.'),
            ('Dealings with lawyers', 'The app only helps you find lawyers and keep your case diary. Any agreement, fee or money you give a lawyer, and the lawyer\'s work, is between you and the lawyer. The app and its team give no guarantee for it and are not responsible for any loss. Check the lawyer yourself before you pay (licence, bar, office, reviews from people you know), and get a written receipt for every payment.'),
            ('One account per ID card', 'Each national ID card can have only one account. Accounts with false details will be closed.'),
            ('Reminder calls and SMS', 'By signing up you agree that the app may call and send SMS reminders to the numbers you provide, before each hearing.'),
            ('Paid plans', 'Paid features and their prices are shown in the app before you pay.'),
            ('Lawyer public page', 'A lawyer\'s photo, name, bar, city, fields, courts, bio and pinned message form a public page that can appear on Google and in Facebook/WhatsApp previews. The mobile number shows only if the lawyer allows it. A lawyer can turn the page off any time in "My public profile".'),
            ('Public profile (your choice)', 'Any account can choose to make its profile public. Then everyone can find it in the People search and see only the items you tick: photo, status, mobile number, email, address and your introduction. Your ID card number and login details are never public. You can make the profile private again any time in "My profile".'),
            ('Your files', 'Scans and documents you add stay on your own phone, and in your own Google Drive if you turn on backup. Keep a backup before changing phones. The only exception is papers you yourself choose to share with the app team (next item).'),
            ('Sharing a case\'s papers with the team (your choice)', 'A lawyer may choose, for any one case, to share that case\'s court papers (orders, petitions, statements and the like) with the app team, so the team can check the court proceedings of cases it keeps an eye on. A member of the public may do the same for their own case to ask the team for help. It is off by default. The team may ask you for a case\'s papers; you accept or decline. Only the papers you tick are uploaded, with the case\'s name, number and court and your name and number, and the team will be able to read them. Private notes, client names and numbers, and anything you do not tick stay on your phone. You can withdraw at any time, and the shared copies are then deleted from our server.'),
            ('Phone permissions', 'Notifications: to alert you before hearings. Phone and SMS apps open only when you tap Call, WhatsApp or SMS yourself. The app does not read your contacts, messages or call log.'),
          ]
        : const [
            ('ایپ کا استعمال', 'کیس ڈائری ریکارڈ رکھنے اور یاد دہانی کا ذریعہ ہے۔ سرکاری ریکارڈ عدالت کا ہی ہے، تاریخ ہمیشہ عدالت سے بھی تصدیق کریں۔'),
            ('آپ کا ڈیٹا', 'آپ کا نام، موبائل نمبر، شناختی کارڈ، شہر، پیشہ اور مقدمات کا ریکارڈ ہمارے server پر محفوظ رہتا ہے اور صرف ایپ چلانے کے لیے استعمال ہوتا ہے۔ یہ کسی کو بیچا نہیں جاتا۔'),
            ('آپ کا ڈیٹا کون دیکھ سکتا ہے', 'ایپ ٹیم (ایڈمن) سروس چلانے، جانچنے اور مدد کے لیے اکاؤنٹ کی معلومات اور مقدمات کا ریکارڈ دیکھ سکتی ہے، اور یاد دہانی کی کالوں اور SMS کی رپورٹ رکھتی ہے۔ اس کے علاوہ کوئی نہیں دیکھ سکتا۔'),
            ('کلائنٹس', 'وکیل کلائنٹ کی معلومات اس کی رضامندی سے ہی درج کرے۔ کلائنٹ کوئی مقدمہ صرف تب دیکھ سکتا ہے جب اس کا وکیل اجازت دے۔'),
            ('وکیل سے لین دین', 'ایپ صرف وکیل ڈھونڈنے اور کیس ڈائری رکھنے میں مدد کرتی ہے۔ کسی وکیل سے ہونے والا ہر معاہدہ، فیس یا پیسوں کا لین دین، اور وکیل کا کام، آپ اور وکیل کے درمیان ہے۔ ایپ اور اس کی ٹیم اس کی کوئی گارنٹی نہیں دیتے اور کسی نقصان کے ذمہ دار نہیں۔ پیسے دینے سے پہلے وکیل کی خود جانچ کریں (لائسنس، بار، دفتر، جاننے والوں کی رائے) اور ہر ادائیگی کی لکھی ہوئی رسید لیں۔'),
            ('ایک شناختی کارڈ، ایک اکاؤنٹ', 'ہر شناختی کارڈ پر صرف ایک اکاؤنٹ بن سکتا ہے۔ غلط معلومات والے اکاؤنٹ بند کر دیے جائیں گے۔'),
            ('یاد دہانی کی کال اور SMS', 'اکاؤنٹ بنا کر آپ اجازت دیتے ہیں کہ ہر پیشی سے پہلے آپ کے دیے گئے نمبروں پر ایپ کی طرف سے کال اور SMS آئیں۔'),
            ('پیسوں والے پیکج', 'پیسوں والی سہولتیں اور ان کی قیمت ادائیگی سے پہلے ایپ میں دکھائی جائیں گی۔'),
            ('کیس کے کاغذات ٹیم کو دکھانا (آپ کی مرضی)', 'وکیل چاہے تو کسی ایک کیس کے عدالتی کاغذات (حکم نامے، درخواستیں، بیانات وغیرہ) ایپ ٹیم کو دکھا سکتا ہے، تاکہ ٹیم جن کیسوں پر نظر رکھتی ہے ان کی عدالتی کاروائی جانچ سکے۔ عام صارف بھی ٹیم سے مدد کے لیے اپنے کیس کے کاغذات اسی طرح دکھا سکتا ہے۔ یہ پہلے سے بند ہوتا ہے۔ ٹیم آپ سے کسی کیس کے کاغذات کی درخواست کر سکتی ہے، آپ مانیں یا انکار کریں۔ صرف وہ کاغذات جو آپ خود چنیں، کیس کے نام، نمبر، عدالت اور آپ کے نام اور نمبر کے ساتھ ہمارے server پر جائیں گے اور ٹیم انہیں پڑھ سکے گی۔ ذاتی نوٹ، کلائنٹ کے نام اور نمبر اور جو نہ چنا جائے وہ آپ کے فون پر ہی رہے گا۔ آپ جب چاہیں واپس لے سکتے ہیں، تب یہ کاپیاں ہمارے server سے مٹ جائیں گی۔'),
            ('وکیل کا عوامی صفحہ', 'وکیل کی تصویر، نام، بار، شہر، شعبے، عدالتیں، تعارف اور مستقل پیغام ایک کھلا صفحہ بنتے ہیں جو Google اور Facebook/WhatsApp کے preview میں آ سکتا ہے۔ موبائل نمبر صرف وکیل کی اجازت سے دکھتا ہے۔ وکیل "میرا عوامی تعارف" میں جا کر یہ صفحہ کسی بھی وقت بند کر سکتا ہے۔'),
            ('عوامی پروفائل (آپ کی مرضی)', 'ہر اکاؤنٹ اپنی مرضی سے اپنا پروفائل عوامی کر سکتا ہے۔ تب سب لوگ "لوگ" کی تلاش میں اسے دیکھ سکیں گے اور صرف وہی چیزیں دکھیں گی جن پر آپ نشان لگائیں، یعنی تصویر، سٹیٹس، موبائل نمبر، ای میل، پتہ اور تعارف۔ شناختی کارڈ نمبر اور لاگ ان کی تفصیل کبھی عوامی نہیں ہوتی۔ "میرا پروفائل" میں جا کر کسی بھی وقت پروفائل دوبارہ بند کر سکتے ہیں۔'),
            ('آپ کی فائلیں', 'آپ کی اسکین اور دستاویزات آپ کے اپنے موبائل میں رہتی ہیں، اور backup آن کریں تو آپ کے اپنے Google Drive میں۔ موبائل بدلنے سے پہلے backup ضرور لیں۔ صرف وہ کاغذات اس سے الگ ہیں جو آپ خود ٹیم کو دکھانا چنیں (اگلی شق)۔'),
            ('فون کی اجازتیں', 'نوٹیفکیشن کی اجازت پیشی سے پہلے الارم کے لیے۔ کال، WhatsApp اور SMS صرف تب کھلتے ہیں جب آپ خود بٹن دبائیں۔ ایپ آپ کے contacts، میسج یا کال لاگ نہیں پڑھتی۔'),
          ];
    return Scaffold(
      appBar: AppBar(title: Text(t('شرائط و ضوابط', 'Terms and conditions'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        for (final (h, b) in items) ...[
          Text(h, style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          Padding(padding: const EdgeInsets.only(bottom: 12, top: 2), child: Text(b)),
        ],
        Text(t('یہ آزمائشی متن ہے، ایپ store پر جانے سے پہلے وکیل سے جانچ کروا کر حتمی بنایا جائے گا۔',
            'This is draft text; it will be finalised with legal review before store release.'),
            style: TextStyle(color: Colors.grey.shade600)),
      ]),
    );
  }
}


/// "Continue with Google": Gmail accounts only, Google itself confirms the address.
class GoogleButton extends StatefulWidget {
  const GoogleButton({super.key});
  @override
  State<GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<GoogleButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        icon: busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('G', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF4285F4))),
        label: Text(t('Gmail سے جاری رکھیں', 'Continue with Gmail (Google)')),
        onPressed: busy
            ? null
            : () async {
                setState(() => busy = true);
                try {
                  await Store.I.signInWithGoogle();
                  if (context.mounted && Store.I.me != null) Navigator.popUntil(context, (r) => r.isFirst);
                } on AuthError catch (e) {
                  if (context.mounted) toast(context, t(e.ur, e.en));
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
      );
}

/// After the first Gmail sign-in: choose the account type and fill in the same form, without a PIN.
class GoogleFinishScreen extends StatelessWidget {
  const GoogleFinishScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Widget pick(Role r, IconData icon, String label) => Card(
          child: ListTile(
            leading: Icon(icon, color: brand),
            title: Text(label),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SignupScreen(role: r))),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(t('اکاؤنٹ مکمل کریں', 'Finish your account')), actions: const [LangButton()]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${t('Gmail سے تصدیق ہو گئی', 'Gmail confirmed')}: ${Store.I.googleEmail}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text(t('اب اکاؤنٹ کی قسم چنیں اور فارم بھریں۔ PIN کی ضرورت نہیں، آئندہ اسی Gmail سے لاگ ان ہوگا۔',
            'Now choose the account type and fill in the form. No PIN is needed; next time sign in with this Gmail.')),
        const SizedBox(height: 12),
        pick(Role.client, Icons.person_outline, t('عوام / کلائنٹ', 'Public / client')),
        pick(Role.lawyer, Icons.gavel, t('وکیل', 'Lawyer')),
        pick(Role.court, Icons.account_balance, t('جج / عدالتی عملہ', 'Judge / court staff')),
        const SizedBox(height: 12),
        TextButton(onPressed: () => Store.I.logout(), child: Text(t('کسی اور Gmail سے', 'Use another Gmail'))),
      ]),
    );
  }
}

String licenceHint() => switch (activeCountry.code) {
      'PK' => 'PBC/12345',
      'IN' => 'D/1234/2015',
      _ => '',
    };


/// Password box with show / hide.
class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, required this.label});
  final TextEditingController controller;
  final String label;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool hide = true;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: widget.controller,
          obscureText: hide,
          maxLength: 72,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: widget.label,
            counterText: '',
            suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hide = !hide)),
          ),
        ),
      );
}

/// Set a strong password in place of the old 6 digit PIN (or change the password).
class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key, this.fromPin = false});
  final bool fromPin;
  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final p1 = TextEditingController(), p2 = TextEditingController();
  bool busy = false;

  Future<void> _save() async {
    if (p1.text.trim() != p2.text.trim()) return toast(context, t('دونوں پاس ورڈ ایک جیسے نہیں', 'The two passwords do not match'));
    setState(() => busy = true);
    try {
      await Store.I.changePassword(p1.text);
      if (!mounted) return;
      toast(context, t('پاس ورڈ بن گیا۔ آئندہ اسی سے لاگ ان کریں۔', 'Password set. Use it to sign in from now on.'));
      Navigator.pop(context);
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('مضبوط پاس ورڈ', 'Strong password'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.fromPin)
            Card(
              color: Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(t(
                    'آپ کا اکاؤنٹ ابھی 6 ہندسوں کے PIN پر ہے جو کمزور ہے۔ اپنی حفاظت کے لیے ابھی مضبوط پاس ورڈ بنا لیں۔ آپ کا سارا ڈیٹا ویسے ہی رہے گا۔',
                    'Your account still uses a 6 digit PIN, which is weak. Set a strong password now for your safety. All your data stays as it is.')),
              ),
            ),
          const SizedBox(height: 8),
          Text(t('کم از کم 8 حروف، جن میں انگریزی حروف اور ہندسے دونوں ہوں۔', 'At least 8 characters, with both letters and numbers.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 8),
          PasswordField(controller: p1, label: t('نیا پاس ورڈ', 'New password')),
          PasswordField(controller: p2, label: t('پاس ورڈ دوبارہ لکھیں', 'Repeat the password')),
          FilledButton(onPressed: busy ? null : _save, child: Text(t('محفوظ کریں', 'Save'))),
          if (widget.fromPin) TextButton(onPressed: () => Navigator.pop(context), child: Text(t('بعد میں', 'Later'))),
        ]),
      );
}


/// Forgot password, for accounts that sign in with mobile number or ID card. The app team checks the person and
/// gives a one-time temporary password by phone.
class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});
  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final phone = TextEditingController(), cnic = TextEditingController(), contact = TextEditingController(), note = TextEditingController();
  bool busy = false, sent = false;

  Future<void> _send() async {
    setState(() => busy = true);
    try {
      await Store.I.resetRequest(phone.text, cnic.text, contact.text, note.text);
      if (mounted) setState(() => sent = true);
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('پاس ورڈ بھول گئے', 'Forgot password'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (sent)
            Card(
              color: Colors.green.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(t(
                    'آپ کی درخواست ٹیم کو مل گئی ہے۔ ٹیم آپ کے رجسٹرڈ نمبر پر رابطہ کر کے تصدیق کرے گی اور ایک عارضی پاس ورڈ بتائے گی۔ اس سے لاگ ان کر کے فوراً اپنا نیا پاس ورڈ بنا لیں۔ ٹیم کبھی آپ سے آپ کا پاس ورڈ نہیں پوچھے گی۔',
                    'Your request reached the team. The team will contact you on your registered number to confirm it is you and tell you a temporary password. Sign in with it and set your own new password right away. The team will never ask you for your password.')),
              ),
            )
          else ...[
            Text(t(
                'اگر آپ Gmail سے لاگ ان کرتے ہیں تو پاس ورڈ کی ضرورت نہیں، لاگ ان صفحے پر Gmail والا بٹن دبائیں۔ موبائل نمبر یا شناختی کارڈ والے اکاؤنٹ کے لیے یہ فارم بھریں۔',
                'If you sign in with Gmail you need no password: press the Gmail button on the sign-in page. For an account with mobile number or ID card, fill in this form.')),
            const SizedBox(height: 12),
            TextField(controller: phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t('اکاؤنٹ والا موبائل نمبر', 'Mobile number of the account'), hintText: phoneHint())),
            TextField(controller: cnic, textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t('${activeCountry.idUr} نمبر', '${activeCountry.idEn} number'), hintText: idHint())),
            TextField(controller: contact, decoration: InputDecoration(labelText: t('رابطے کا دوسرا نمبر یا ای میل (اختیاری)', 'Other contact number or email (optional)'))),
            TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: t('کچھ کہنا ہو تو (اختیاری)', 'Anything to add (optional)'))),
            const SizedBox(height: 12),
            FilledButton(onPressed: busy ? null : _send, child: Text(t('ٹیم کو درخواست بھیجیں', 'Send request to the team'))),
          ],
        ]),
      );
}
