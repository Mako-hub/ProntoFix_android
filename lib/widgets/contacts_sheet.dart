import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/protocol_utils.dart';
import '../models/contact.dart';
import '../services/remote_session_controller.dart';
import 'prontofix_logo.dart';

void showContactsSheet(
  BuildContext context,
  RemoteSessionController controller, {
  required void Function(String targetId) onConnect,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ContactsSheetContent(
      controller: controller,
      onConnect: onConnect,
    ),
  );
}

class _ContactsSheetContent extends StatefulWidget {
  const _ContactsSheetContent({
    required this.controller,
    required this.onConnect,
  });

  final RemoteSessionController controller;
  final void Function(String targetId) onConnect;

  @override
  State<_ContactsSheetContent> createState() => _ContactsSheetContentState();
}

class _ContactsSheetContentState extends State<_ContactsSheetContent> {
  String _tab = 'all'; // all, favorites, recents, trash
  String _search = '';
  String _selectedTag = '';
  String _feedback = '';
  bool _feedbackError = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.queryContactsOnlineStatus();
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      widget.controller.queryContactsOnlineStatus();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _setFeedback(String msg, {bool isError = false}) {
    setState(() {
      _feedback = msg;
      _feedbackError = isError;
    });
  }

  Future<void> _exportJson() async {
    try {
      final json = exportContactsPayload(widget.controller.contacts);
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/prontofix-contacts.json');
      await file.writeAsString(json, flush: true);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'application/json')]),
      );
    } catch (_) {
      _setFeedback(widget.controller.t['storageError'] ?? '', isError: true);
    }
  }

  Future<void> _importJson() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      final content = file.bytes != null
          ? utf8.decode(file.bytes!)
          : (file.path != null ? await File(file.path!).readAsString() : '');
      final parsed = parseImportedContactsDetailed(content);
      final result = await widget.controller.importContacts(parsed.contacts);
      if (result.ok) {
        _setFeedback(
          '${widget.controller.t['importSuccess']} (+${result.added} / ~${result.updated})',
        );
      } else {
        _setFeedback(widget.controller.t['importError'] ?? '', isError: true);
      }
    } catch (_) {
      _setFeedback(widget.controller.t['importError'] ?? '', isError: true);
    }
  }

  Future<void> _openEditor({Contact? existing, String? prefillId, String? prefillOs}) async {
    final t = widget.controller.t;
    final idCtrl = TextEditingController(text: existing?.id ?? prefillId ?? '');
    final aliasCtrl = TextEditingController(text: existing?.alias ?? '');
    final deviceCtrl = TextEditingController(text: existing?.deviceName ?? '');
    final tagsCtrl = TextEditingController(text: existing?.tags.join(', ') ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    var osValue = existing?.os ?? prefillOs ?? '';
    var favorite = existing?.favorite ?? false;
    String? validationErr;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: AppColors.border),
              ),
              title: Text(
                existing != null
                    ? (t['editContactTitle'] ?? '')
                    : (t['addContactTitle'] ?? ''),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DialogField(
                      label: t['aliasLabel'] ?? '',
                      hint: t['aliasPlaceholder'] ?? '',
                      controller: aliasCtrl,
                    ),
                    const SizedBox(height: 10),
                    _DialogField(
                      label: t['codeLabel'] ?? '',
                      hint: '482910384',
                      controller: idCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d\s]')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _DialogField(
                      label: t['deviceNameLabel'] ?? '',
                      hint: t['deviceNamePlaceholder'] ?? '',
                      controller: deviceCtrl,
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: validOperatingSystems.contains(osValue) ? osValue : '',
                      dropdownColor: AppColors.surfaceDark,
                      decoration: InputDecoration(
                        labelText: t['osLabel'],
                        labelStyle: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                        filled: true,
                        fillColor: AppColors.surfaceDark,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: Text(t['osAuto'] ?? 'Auto',
                              style: const TextStyle(fontSize: 13)),
                        ),
                        const DropdownMenuItem(value: 'windows', child: Text('Windows')),
                        const DropdownMenuItem(value: 'linux', child: Text('Linux')),
                        const DropdownMenuItem(value: 'macos', child: Text('macOS')),
                        const DropdownMenuItem(value: 'android', child: Text('Android')),
                      ],
                      onChanged: (v) => setDialogState(() => osValue = v ?? ''),
                    ),
                    const SizedBox(height: 10),
                    _DialogField(
                      label: t['tagsLabel'] ?? '',
                      hint: t['tagsPlaceholder'] ?? '',
                      controller: tagsCtrl,
                    ),
                    const SizedBox(height: 10),
                    _DialogField(
                      label: t['noteLabel'] ?? '',
                      hint: t['notePlaceholder'] ?? '',
                      controller: noteCtrl,
                    ),
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: AppColors.amber,
                      value: favorite,
                      onChanged: (v) => setDialogState(() => favorite = v ?? false),
                      title: Text(
                        t['favoriteLabel'] ?? '',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    if (validationErr != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          validationErr!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFFCA5A5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text(t['cancelBtn'] ?? ''),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final cleanId =
                        idCtrl.text.replaceAll(RegExp(r'\s+'), '').trim();
                    final cleanAlias = aliasCtrl.text.trim();
                    if (cleanAlias.isEmpty || !roomIdRegex.hasMatch(cleanId)) {
                      setDialogState(
                        () => validationErr = t['contactValidationError'],
                      );
                      return;
                    }
                    final contact = Contact.sanitize({
                      'id': cleanId,
                      'alias': cleanAlias,
                      'deviceName': deviceCtrl.text,
                      'os': osValue,
                      'tags': tagsCtrl.text,
                      'note': noteCtrl.text,
                      'favorite': favorite,
                      'createdAt': existing?.createdAt ??
                          DateTime.now().millisecondsSinceEpoch,
                      'lastConnected': existing?.lastConnected,
                    });
                    if (contact == null) {
                      setDialogState(
                        () => validationErr = t['contactValidationError'],
                      );
                      return;
                    }
                    final res = await widget.controller.saveContact(
                      contact,
                      originalId: existing?.id,
                    );
                    if (!res.ok) {
                      setDialogState(
                        () => validationErr = t[res.code] ?? t['storageError'],
                      );
                      return;
                    }
                    if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: AppColors.surfaceDark,
                  ),
                  child: Text(
                    t['saveContactBtn'] ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    idCtrl.dispose();
    aliasCtrl.dispose();
    deviceCtrl.dispose();
    tagsCtrl.dispose();
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final t = c.t;
        final allTags = <String>{
          for (final item in c.contacts) ...item.tags,
        }.toList()
          ..sort();

        final query = _search.trim().toLowerCase();
        final filteredContacts = c.contacts.where((item) {
          if (_tab == 'favorites' && !item.favorite) return false;
          if (_selectedTag.isNotEmpty && !item.tags.contains(_selectedTag)) {
            return false;
          }
          if (query.isEmpty) return true;
          return item.alias.toLowerCase().contains(query) ||
              item.id.contains(query) ||
              item.deviceName.toLowerCase().contains(query) ||
              item.tags.any((tag) => tag.toLowerCase().contains(query));
        }).toList();

        return SizedBox(
          height: MediaQuery.of(context).size.height * 0.86,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
                decoration: const BoxDecoration(
                  color: AppColors.surfaceDark,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.people_alt_rounded,
                            size: 20, color: AppColors.amberLight),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t['contactsTitle'] ?? '',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                t['contactsSubtitle'] ?? '',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: _importJson,
                          tooltip: t['importBtn'],
                          icon: const Icon(Icons.file_upload_outlined,
                              size: 20, color: AppColors.textSecondary),
                        ),
                        IconButton(
                          onPressed: c.contacts.isEmpty ? null : _exportJson,
                          tooltip: t['exportBtn'],
                          icon: const Icon(Icons.file_download_outlined,
                              size: 20, color: AppColors.textSecondary),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _openEditor(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.amber,
                            foregroundColor: AppColors.surfaceDark,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 32),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: Text(
                            t['newContactBtn'] ?? '',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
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
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _TabPill(
                            label: '${t['tabContacts']} (${c.contacts.length})',
                            selected: _tab == 'all',
                            onTap: () => setState(() => _tab = 'all'),
                          ),
                          _TabPill(
                            label:
                                '${t['tabFavorites']} (${c.contacts.where((x) => x.favorite).length})',
                            selected: _tab == 'favorites',
                            onTap: () => setState(() => _tab = 'favorites'),
                          ),
                          _TabPill(
                            label: '${t['tabRecents']} (${c.recents.length})',
                            selected: _tab == 'recents',
                            onTap: () => setState(() => _tab = 'recents'),
                          ),
                          _TabPill(
                            label: '${t['tabTrash']} (${c.trash.length})',
                            selected: _tab == 'trash',
                            onTap: () => setState(() => _tab = 'trash'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_feedback.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  color: _feedbackError
                      ? const Color(0xFF450A0A)
                      : const Color(0xFF064E3B),
                  child: Text(
                    _feedback,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                ),
              if (_tab == 'all' || _tab == 'favorites')
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: Column(
                    children: [
                      TextField(
                        onChanged: (v) => setState(() => _search = v),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded,
                              size: 18, color: AppColors.textMuted),
                          hintText: t['searchContactsPlaceholder'],
                          hintStyle: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                          filled: true,
                          fillColor: AppColors.surfaceDark,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                        ),
                      ),
                      if (allTags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            height: 30,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: [
                                _TabPill(
                                  label: t['allTags'] ?? 'All',
                                  selected: _selectedTag.isEmpty,
                                  onTap: () => setState(() => _selectedTag = ''),
                                ),
                                for (final tag in allTags)
                                  _TabPill(
                                    label: tag,
                                    selected: _selectedTag == tag,
                                    onTap: () => setState(() => _selectedTag =
                                        _selectedTag == tag ? '' : tag),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: _buildTabBody(context, c, t, filteredContacts),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Text(
                  t['contactsPrivacyNote'] ?? '',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTabBody(
    BuildContext context,
    RemoteSessionController c,
    Map<String, String> t,
    List<Contact> filteredContacts,
  ) {
    if (_tab == 'recents') {
      if (c.recents.isEmpty) {
        return Center(
          child: Text(
            t['emptyRecents'] ?? '',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        );
      }
      return ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: c.recents.length,
        itemBuilder: (_, idx) {
          final item = c.recents[idx];
          final existing = c.contacts.where((x) => x.id == item.id).firstOrNull;
          final status = c.onlineStatuses[item.id];
          final online = status?.online == true;
          return _ContactRowCard(
            title: existing?.alias ?? formatDeviceId(item.id),
            subtitle: formatDeviceId(item.id),
            os: item.os.isNotEmpty ? item.os : (status?.os ?? ''),
            online: online,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (existing == null)
                  TextButton(
                    onPressed: () => _openEditor(
                      prefillId: item.id,
                      prefillOs: item.os,
                    ),
                    child: Text(t['saveFromRecentBtn'] ?? '',
                        style: const TextStyle(fontSize: 12)),
                  ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onConnect(item.id);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: AppColors.surfaceDark,
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(
                    t['connectQuickBtn'] ?? '',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (_tab == 'trash') {
      if (c.trash.isEmpty) {
        return Center(
          child: Text(
            t['emptyTrashText'] ?? '',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        );
      }
      return Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 14, top: 6),
              child: TextButton.icon(
                onPressed: () => c.emptyTrash(),
                icon: const Icon(Icons.delete_sweep_rounded,
                    size: 16, color: AppColors.red),
                label: Text(
                  t['emptyTrashBtn'] ?? '',
                  style: const TextStyle(color: AppColors.red, fontSize: 12),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: c.trash.length,
              itemBuilder: (_, idx) {
                final item = c.trash[idx];
                return _ContactRowCard(
                  title: item.alias,
                  subtitle: formatDeviceId(item.id),
                  os: item.os,
                  online: false,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => c.restoreContact(item.id),
                        child: Text(t['restoreBtn'] ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.emerald,
                            )),
                      ),
                      TextButton(
                        onPressed: () => c.deleteContactForever(item.id),
                        child: Text(t['deleteForeverBtn'] ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.red,
                            )),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    if (filteredContacts.isEmpty) {
      return Center(
        child: Text(
          _tab == 'favorites'
              ? (t['emptyFavorites'] ?? '')
              : (t['emptyContacts'] ?? ''),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: filteredContacts.length,
      itemBuilder: (_, idx) {
        final item = filteredContacts[idx];
        final status = c.onlineStatuses[item.id];
        final online = status?.online == true;
        return _ContactRowCard(
          title: item.alias,
          subtitle:
              '${formatDeviceId(item.id)}${item.deviceName.isNotEmpty ? ' • ${item.deviceName}' : ''}',
          os: item.os.isNotEmpty ? item.os : (status?.os ?? ''),
          tags: item.tags,
          note: item.note,
          online: online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () => c.toggleFavorite(item.id),
                icon: Icon(
                  item.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 20,
                  color: item.favorite ? AppColors.amberLight : AppColors.textMuted,
                ),
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                onPressed: () => _openEditor(existing: item),
                icon: const Icon(Icons.edit_outlined,
                    size: 18, color: AppColors.textSecondary),
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                onPressed: () => c.deleteContact(item.id),
                icon: const Icon(Icons.delete_outline_rounded,
                    size: 18, color: AppColors.textMuted),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 4),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onConnect(item.id);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.amber,
                  foregroundColor: AppColors.surfaceDark,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(
                  t['connectQuickBtn'] ?? '',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ContactRowCard extends StatelessWidget {
  const _ContactRowCard({
    required this.title,
    required this.subtitle,
    required this.os,
    required this.online,
    required this.trailing,
    this.tags = const [],
    this.note = '',
  });

  final String title;
  final String subtitle;
  final String os;
  final bool online;
  final Widget trailing;
  final List<String> tags;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: online ? AppColors.emerald : AppColors.textMuted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (os.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.borderLight),
                            ),
                            child: Text(
                              os.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 17),
              child: Text(
                note,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 17),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in tags)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.amber.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        tag,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.amberLight,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.amber : AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.amberLight : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.surfaceDark : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogField extends StatelessWidget {
  const _DialogField({
    required this.label,
    required this.hint,
    required this.controller,
    this.keyboardType,
    this.inputFormatters,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle:
            const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        hintStyle: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        filled: true,
        fillColor: AppColors.surfaceDark,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
