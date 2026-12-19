import 'dart:ui';
import 'package:flutter/material.dart';
import 'core/native_bridge.dart';
import 'models/session_models.dart';
import 'services/remote_session_controller.dart';
import 'widgets/about_dialog.dart';
import 'widgets/contacts_sheet.dart';
import 'widgets/home_view.dart';
import 'widgets/host_view.dart';
import 'widgets/prontofix_logo.dart';
import 'widgets/settings_sheet.dart';
import 'widgets/viewer_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProntoFixApp());
}

class ProntoFixApp extends StatelessWidget {
  const ProntoFixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ProntoFix',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.amber,
          secondary: AppColors.indigo,
          surface: AppColors.surface,
          error: AppColors.red,
        ),
        useMaterial3: true,
      ),
      home: const ProntoFixHomePage(),
    );
  }
}

class ProntoFixHomePage extends StatefulWidget {
  const ProntoFixHomePage({super.key});

  @override
  State<ProntoFixHomePage> createState() => _ProntoFixHomePageState();
}

class _ProntoFixHomePageState extends State<ProntoFixHomePage> {
  final RemoteSessionController _controller = RemoteSessionController();
  final TextEditingController _roomInputController = TextEditingController();
  final TextEditingController _joinPasswordController = TextEditingController();
  final TextEditingController _hostPasswordController = TextEditingController();
  String _linkedTicket = '';

  @override
  void initState() {
    super.initState();
    final locale = PlatformDispatcher.instance.locale.languageCode;
    _controller.initialize(locale);
    NativeBridge.setDeepLinkHandler(_applyDeepLink);
    NativeBridge.consumeInitialDeepLink().then((link) {
      if (link != null && mounted) {
        _applyDeepLink(link);
      }
    });
  }

  void _applyDeepLink(Map<String, String> link) {
    final roomId = link['roomId'] ?? '';
    final ticket = link['ticket'] ?? '';
    if (roomId.length != 9) return;

    final formatted =
        '${roomId.substring(0, 3)} ${roomId.substring(3, 6)} ${roomId.substring(6)}';
    setState(() {
      _roomInputController.text = formatted;
      _linkedTicket = ticket;
    });
    _controller.clearError();
  }

  @override
  void dispose() {
    _controller.dispose();
    _roomInputController.dispose();
    _joinPasswordController.dispose();
    _hostPasswordController.dispose();
    super.dispose();
  }

  void _connectFromContact(String targetId) {
    _roomInputController.text = targetId;
    _controller.connectToSession(
      roomCode: targetId,
      password: _joinPasswordController.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.t;
        final isViewer = _controller.mode == SessionMode.viewer;

        return Scaffold(
          backgroundColor: AppColors.bg,
          body: SafeArea(
            child: Column(
              children: [
                if (!isViewer)
                  _AppHeader(
                    controller: _controller,
                    onContacts: () => showContactsSheet(
                      context,
                      _controller,
                      onConnect: _connectFromContact,
                    ),
                    onSettings: () => showSettingsSheet(context, _controller),
                    onAbout: () =>
                        showAboutProntoFixDialog(context, _controller),
                  ),
                Expanded(
                  child: switch (_controller.mode) {
                    SessionMode.home => HomeView(
                        controller: _controller,
                        roomInputController: _roomInputController,
                        joinPasswordController: _joinPasswordController,
                        hostPasswordController: _hostPasswordController,
                        linkedTicket: _linkedTicket,
                        onClearLinkedTicket: () {
                          if (mounted) setState(() => _linkedTicket = '');
                        },
                      ),
                    SessionMode.host => HostView(controller: _controller),
                    SessionMode.viewer => ViewerView(controller: _controller),
                  },
                ),
                if (!isViewer)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10, top: 4),
                    child: Text(
                      t['footerAuthor'] ?? '',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AppHeader extends StatelessWidget {
  const _AppHeader({
    required this.controller,
    required this.onContacts,
    required this.onSettings,
    required this.onAbout,
  });

  final RemoteSessionController controller;
  final VoidCallback onContacts;
  final VoidCallback onSettings;
  final VoidCallback onAbout;

  @override
  Widget build(BuildContext context) {
    final t = controller.t;
    final connected = controller.socketConnected;
    final local = controller.isLocalOnly;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xCC0F172A),
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: () => controller.resetSession(notifyServer: true),
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  children: [
                    const ProntoFixMark(size: 38),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'ProntoFix',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.amber.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: AppColors.amber.withValues(alpha: 0.3),
                                ),
                              ),
                              child: const Text(
                                'ANDROID',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.amberLight,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          t['tagline'] ?? '',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Spacer(),
              _HeaderIconBtn(
                icon: Icons.people_alt_rounded,
                badgeCount: controller.contacts.length,
                tooltip: t['contactsTitle'] ?? '',
                onTap: onContacts,
              ),
              const SizedBox(width: 6),
              _HeaderIconBtn(
                icon: Icons.settings_rounded,
                tooltip: t['settingsTitle'] ?? '',
                onTap: onSettings,
              ),
              const SizedBox(width: 6),
              _HeaderIconBtn(
                icon: Icons.info_outline_rounded,
                tooltip: t['aboutTitle'] ?? '',
                onTap: onAbout,
              ),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: onSettings,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: !connected
                    ? const Color(0x66450A0A)
                    : local
                        ? const Color(0x66451A03)
                        : const Color(0x66022C22),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: !connected
                      ? AppColors.red.withValues(alpha: 0.45)
                      : local
                          ? AppColors.amber.withValues(alpha: 0.45)
                          : AppColors.emerald.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: !connected
                          ? AppColors.red
                          : local
                              ? AppColors.amberLight
                              : AppColors.emerald,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      !connected
                          ? (t['statusDisconnected'] ?? '')
                          : local
                              ? (t['localOnlyBadge'] ?? '')
                              : '${t['wanConnectedPrefix']} ${controller.activeServerHost}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: !connected
                            ? const Color(0xFFFCA5A5)
                            : local
                                ? AppColors.amberLight
                                : AppColors.emerald,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      size: 16, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconBtn extends StatelessWidget {
  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(icon, size: 18, color: AppColors.textPrimary),
            ),
            if (badgeCount > 0)
              Positioned(
                right: -3,
                top: -3,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppColors.amber,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      color: AppColors.surfaceDark,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
