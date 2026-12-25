import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'admin.dart';
import 'alarms.dart';
import 'auto_check.dart';
import 'auth.dart';
import 'clerk.dart';
import 'bar.dart';
import 'client.dart';
import 'court.dart';
import 'common.dart';
import 'demo.dart';
import 'community.dart';
import 'lawyer.dart';
import 'i18n.dart';
import 'identity.dart';
import 'models.dart';
import 'reminder_queue.dart';
import 'share.dart';
import 'store.dart';
import 'update.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.I.load();
  AppLock.I.init();
  onOpenQueue = () => navKey.currentState?.push(MaterialPageRoute(builder: (_) => const ReminderQueuePage()));
  await initAlarms();
  scheduleAlarms();
  runApp(const CaseDiaryApp());
  startBackgroundCheck();
  AppUpdate.I.check();
}

class CaseDiaryApp extends StatelessWidget {
  const CaseDiaryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final s = Store.I;
        return MaterialApp(
          navigatorKey: navKey,
          title: t('کیس ڈائری', 'Case Diary'),
          debugShowCheckedModeBanner: false,
          locale: Locale(s.lang),
          supportedLocales: [for (final l in availableLanguages()) Locale(l)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(
            fontFamily: s.en ? 'NotoSans' : 'Naskh',
            fontFamilyFallback: const ['Naskh', 'NotoSans'],
            colorScheme: ColorScheme.fromSeed(seedColor: brand, primary: brand),
            scaffoldBackgroundColor: const Color(0xFFF3F5F8),
            appBarTheme: const AppBarTheme(backgroundColor: brand, foregroundColor: Colors.white),
            cardTheme: CardThemeData(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFDDE3EA))),
            ),
            inputDecorationTheme: const InputDecorationTheme(
              border: OutlineInputBorder(),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          home: const Root(),
        );
      },
    );
  }
}

final navKey = GlobalKey<NavigatorState>();

/// Set when a visitor closes a shared post (web ?post=ID) to go to sign-in.
final postClosed = ValueNotifier<bool>(false);

/// Sends each signed-in user to their own interface.
class Root extends StatelessWidget {
  const Root({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Store.I, postClosed]),
        // The key makes the whole screen rebuild when the language or the user changes.
        builder: (context, _) => KeyedSubtree(
          key: ValueKey('${Store.I.lang}|${Store.I.me?.id}|${Store.I.me?.role.name}|${Store.I.me?.approved}|${Store.I.me?.status}'
              '|${Store.I.teamPerms.length}|${Store.I.personalView}'),
          child: AppLockGate(child: UpdateStrip(child: _withLink(context, _screen()))),
        ),
      );

  static bool _linkDone = false;

  /// On the web, a link like ...?case=CODE or ...?lawyer=CODE (from a QR code) is handled once after sign-in.
  static bool _lockOffered = false;

  Widget _withLink(BuildContext context, Widget child) {
    if (!kIsWeb && !_lockOffered && Store.I.me != null && !Store.I.isDemo) {
      _lockOffered = true;
      // once, on a phone with a fingerprint, face or screen lock: offer the app lock
      Future.delayed(const Duration(seconds: 3), () {
        final ctx = navKey.currentContext;
        if (ctx != null && ctx.mounted) AppLock.I.offerOnce(ctx);
      });
    }
    if (kIsWeb && !_linkDone && Store.I.me != null) {
      final q = Uri.base.queryParameters;
      final kind = q.containsKey('case') ? 'case' : (q.containsKey('lawyer') ? 'lawyer' : null);
      _linkDone = true;
      final post = q['post'];
      if (post != null && post.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          navKey.currentState?.push(MaterialPageRoute(builder: (_) => PostPage(postId: post)));
        });
      } else if (kind != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = navKey.currentContext;
          if (ctx != null) handleShareCode(ctx, kind, q[kind]!);
        });
      }
    }
    return child;
  }

  Widget _screen() {
    final me = Store.I.me;
    if (me == null) {
      final post = kIsWeb ? Uri.base.queryParameters['post'] : null;
      if (post != null && post.isNotEmpty && !postClosed.value) {
        return PublicPostPage(postId: post, onClose: () => postClosed.value = true);
      }
      if (Store.I.needsProfile) return const GoogleFinishScreen();
      return const WelcomeScreen();
    }
    if (me.status != 'active' && me.role != Role.admin) return SuspendedPage(me: me);
    // an app team employee opens the team page first, and can switch to their own account
    if (me.role != Role.admin && Store.I.isTeam) {
      if (!Store.I.personalView) return const AdminHome();
      return _WithTeamBar(child: _home(me));
    }
    if (Store.I.isDemo) return DemoBar(child: _home(me));
    return _home(me);
  }

  Widget _home(AppUser me) {
    switch (me.role) {
      case Role.lawyer:
        return me.approved ? const LawyerHome() : const PendingApproval();
      case Role.client:
        return const ClientHome();
      case Role.admin:
        return const AdminHome();
      case Role.court:
        return const CourtHome();
      case Role.clerk:
        return const ClerkHome();
    }
  }
}

/// A thin bar above a team employee's own screen that leads back to the team page.
class _WithTeamBar extends StatelessWidget {
  const _WithTeamBar({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(children: [
        Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: () => Store.I.setPersonalView(false),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  const Icon(Icons.badge_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t('ٹیم کے صفحے پر واپس جائیں', 'Back to the team page'))),
                  const Icon(Icons.chevron_right, size: 18),
                ]),
              ),
            ),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
      ]);
}
