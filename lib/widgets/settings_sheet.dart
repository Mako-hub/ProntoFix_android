import 'package:flutter/material.dart';
import '../core/protocol_utils.dart';
import '../models/contact.dart';
import '../services/remote_session_controller.dart';
import 'prontofix_logo.dart';

void showSettingsSheet(
  BuildContext context,
  RemoteSessionController controller,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _SettingsSheetContent(controller: controller),
  );
}

class _SettingsSheetContent extends StatefulWidget {
  const _SettingsSheetContent({required this.controller});
  final RemoteSessionController controller;

  @override
  State<_SettingsSheetContent> createState() => _SettingsSheetContentState();
}

class _SettingsSheetContentState extends State<_SettingsSheetContent> {
  late final TextEditingController _serverCtrl;
  late final TextEditingController _permPinCtrl;
  late String _language;
  late String _quality;
  late bool _audio;
  String _testStatus = 'idle'; // idle, testing, ok, error
  String _testMsg = '';

  @override
  void initState() {
    super.initState();
    final p = widget.controller.preferences;
    _serverCtrl = TextEditingController(text: p.serverUrl);
    _permPinCtrl =
        TextEditingController(text: widget.controller.permanentPassword);
    _language = p.language;
    _quality = p.qualityMode;
    _audio = p.audioEnabled;
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _permPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _testServer() async {
    final t = widget.controller.t;
    final raw = _serverCtrl.text.trim();
    final normalized = normalizeServerUrl(raw);
    if (normalized.isEmpty) {
      setState(() {
        _testStatus = 'error';
        _testMsg = t['serverInvalidUrl'] ?? '';
      });
      return;
    }
    setState(() {
      _testStatus = 'testing';
      _testMsg = t['serverTesting'] ?? '';
    });
    final result = await widget.controller.testServer(normalized);
    if (!mounted) return;
    setState(() {
      _testStatus = result.ok ? 'ok' : 'error';
      _testMsg = result.ok
          ? (result.hasTurn
              ? (t['serverTestOkTurn'] ?? '')
              : (t['serverTestOk'] ?? ''))
          : (t['serverTestFail'] ?? '');
    });
  }

  Future<void> _save() async {
    final t = widget.controller.t;
    final raw = _serverCtrl.text.trim();
    final normalized =
        raw.isEmpty ? defaultSignalingServerUrl : normalizeServerUrl(raw);
    if (normalized.isEmpty) {
      setState(() {
        _testStatus = 'error';
        _testMsg = t['serverInvalidUrl'] ?? '';
      });
      return;
    }
    widget.controller.setPermanentPassword(_permPinCtrl.text);
    await widget.controller.updatePreferences(
      widget.controller.preferences.copyWith(
        language: _language,
        qualityMode: _quality,
        audioEnabled: _audio,
        serverUrl: normalized,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _confirmRegenerate() async {
    final t = widget.controller.t;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(t['regenerateIdBtn'] ?? ''),
        content: Text(t['regenerateIdConfirm'] ?? ''),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t['cancelBtn'] ?? ''),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.amber),
            child: Text(
              t['yesLabel'] ?? 'OK',
              style: const TextStyle(color: AppColors.surfaceDark),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.regenerateDeviceId();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final t = c.t;
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.88,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.settings_rounded,
                          size: 18, color: AppColors.amberLight),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t['settingsTitle'] ?? '',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close,
                            size: 20, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 10),
                  _SectionLabel(t['serverUrlLabel'] ?? ''),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _serverCtrl,
                          keyboardType: TextInputType.url,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            color: AppColors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: t['serverUrlPlaceholder'],
                            filled: true,
                            fillColor: AppColors.surfaceDark,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed:
                            _testStatus == 'testing' ? null : _testServer,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.border,
                          foregroundColor: AppColors.textPrimary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          _testStatus == 'testing'
                              ? (t['serverTesting'] ?? '')
                              : (t['serverTestBtn'] ?? ''),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t['serverUrlHint'] ?? '',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (_testMsg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _testMsg,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _testStatus == 'ok'
                              ? AppColors.emerald
                              : _testStatus == 'error'
                                  ? const Color(0xFFFCA5A5)
                                  : AppColors.amberLight,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  _SectionLabel(t['languageLabel'] ?? ''),
                  DropdownButtonFormField<String>(
                    value: _language,
                    dropdownColor: AppColors.surfaceDark,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surfaceDark,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'auto',
                        child: Text(t['langAuto'] ?? 'Auto'),
                      ),
                      const DropdownMenuItem(value: 'es', child: Text('Español')),
                      const DropdownMenuItem(value: 'en', child: Text('English')),
                      const DropdownMenuItem(value: 'de', child: Text('Deutsch')),
                      const DropdownMenuItem(value: 'it', child: Text('Italiano')),
                    ],
                    onChanged: (v) => setState(() => _language = v ?? 'auto'),
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel(t['imageQuality'] ?? ''),
                  Row(
                    children: [
                      for (final item in [
                        ('ultra', t['qualityUltra'] ?? 'Ultra'),
                        ('balanced', t['qualityBalanced'] ?? 'Normal'),
                        ('fast', t['qualityFast'] ?? 'Fast'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: OutlinedButton(
                              onPressed: () =>
                                  setState(() => _quality = item.$1),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: _quality == item.$1
                                    ? AppColors.amber
                                    : AppColors.surfaceDark,
                                foregroundColor: _quality == item.$1
                                    ? AppColors.surfaceDark
                                    : AppColors.textSecondary,
                                side: BorderSide(
                                  color: _quality == item.$1
                                      ? AppColors.amberLight
                                      : AppColors.border,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                item.$2,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel(t['audioLabel'] ?? ''),
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    tileColor: AppColors.surfaceDark,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    activeColor: AppColors.emerald,
                    title: Text(
                      t['audioSystem'] ?? '',
                      style: const TextStyle(fontSize: 13),
                    ),
                    value: _audio,
                    onChanged: (v) => setState(() => _audio = v),
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel(t['permanentPinLabel'] ?? ''),
                  TextField(
                    controller: _permPinCtrl,
                    obscureText: true,
                    maxLength: 128,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      hintText: t['permanentPinPlaceholder'],
                      filled: true,
                      fillColor: AppColors.surfaceDark,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (c.isPermanentId)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () {
                          c.clearPermanentPin();
                          _permPinCtrl.clear();
                        },
                        child: Text(
                          t['clearPermanentPin'] ?? '',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  if (c.identitySupported) ...[
                    const SizedBox(height: 12),
                    const Divider(color: AppColors.border),
                    const SizedBox(height: 10),
                    _SectionLabel(t['deviceIdentityLabel'] ?? ''),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceDark,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.shield_rounded,
                            size: 20,
                            color: c.isPermanentId
                                ? AppColors.emerald
                                : AppColors.textMuted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  formatDeviceId(c.roomId),
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                if (c.isPermanentId)
                                  Text(
                                    t['permanentIdBadge'] ?? '',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppColors.emerald,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _confirmRegenerate,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.amberLight,
                              side: const BorderSide(color: AppColors.borderLight),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 15),
                            label: Text(
                              t['regenerateIdBtn'] ?? '',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.amber,
                        foregroundColor: AppColors.surfaceDark,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        t['saveBtn'] ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
