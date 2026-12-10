import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../core/protocol_utils.dart';
import '../services/remote_session_controller.dart';
import 'prontofix_logo.dart';
import 'session_panels.dart';

class ViewerView extends StatefulWidget {
  const ViewerView({super.key, required this.controller});

  final RemoteSessionController controller;

  @override
  State<ViewerView> createState() => _ViewerViewState();
}

class _ViewerViewState extends State<ViewerView> {
  bool _zoomMode = false;
  bool _rightClickMode = false;
  bool _keyboardOpen = false;
  bool _ctrlHeld = false;
  bool _altHeld = false;
  bool _metaHeld = false;
  final TextEditingController _kbdController = TextEditingController();
  final FocusNode _kbdFocus = FocusNode();
  final TransformationController _transformController =
      TransformationController();
  int _lastMoveMs = 0;
  String _prevKbdText = '';

  @override
  void dispose() {
    _releaseModifiers();
    _kbdController.dispose();
    _kbdFocus.dispose();
    _transformController.dispose();
    super.dispose();
  }

  void _releaseModifiers() {
    if (_ctrlHeld) {
      widget.controller.sendRemoteInput({
        'kind': 'keyup',
        'key': 'Control',
        'code': 'ControlLeft',
      });
      _ctrlHeld = false;
    }
    if (_altHeld) {
      widget.controller.sendRemoteInput({
        'kind': 'keyup',
        'key': 'Alt',
        'code': 'AltLeft',
      });
      _altHeld = false;
    }
    if (_metaHeld) {
      widget.controller.sendRemoteInput({
        'kind': 'keyup',
        'key': 'Meta',
        'code': 'MetaLeft',
      });
      _metaHeld = false;
    }
  }

  ({double x, double y})? _coordsFromLocal(Offset localPos, Size boxSize) {
    final renderer = widget.controller.remoteRenderer;
    final vw = renderer.videoWidth > 0 ? renderer.videoWidth.toDouble() : 16.0;
    final vh = renderer.videoHeight > 0 ? renderer.videoHeight.toDouble() : 9.0;
    return computeVideoNormalizedCoords(
      localX: localPos.dx,
      localY: localPos.dy,
      boxWidth: boxSize.width,
      boxHeight: boxSize.height,
      videoWidth: vw,
      videoHeight: vh,
    );
  }

  void _sendTap(Offset localPos, Size boxSize, {int? overrideButton}) {
    if (!widget.controller.remoteControlActive) return;
    final coords = _coordsFromLocal(localPos, boxSize);
    if (coords == null) return;
    final btn = overrideButton ?? (_rightClickMode ? 2 : 0);
    widget.controller.sendRemoteInput({'kind': 'move', 'x': coords.x, 'y': coords.y});
    widget.controller.sendRemoteInput({'kind': 'down', 'button': btn});
    widget.controller.sendRemoteInput({'kind': 'up', 'button': btn});
    if (_rightClickMode && overrideButton == null) {
      setState(() => _rightClickMode = false);
    }
  }

  void _sendDoubleTap(Offset localPos, Size boxSize) {
    if (!widget.controller.remoteControlActive) return;
    final coords = _coordsFromLocal(localPos, boxSize);
    if (coords == null) return;
    widget.controller.sendRemoteInput({'kind': 'move', 'x': coords.x, 'y': coords.y});
    widget.controller.sendRemoteInput({'kind': 'down', 'button': 0});
    widget.controller.sendRemoteInput({'kind': 'up', 'button': 0});
    widget.controller.sendRemoteInput({'kind': 'down', 'button': 0});
    widget.controller.sendRemoteInput({'kind': 'up', 'button': 0});
  }

  void _sendSpecialKey(String key, String code) {
    widget.controller.sendRemoteInput({'kind': 'keydown', 'key': key, 'code': code});
    widget.controller.sendRemoteInput({'kind': 'keyup', 'key': key, 'code': code});
  }

  void _toggleModifier(String mod) {
    setState(() {
      if (mod == 'Control') {
        _ctrlHeld = !_ctrlHeld;
        widget.controller.sendRemoteInput({
          'kind': _ctrlHeld ? 'keydown' : 'keyup',
          'key': 'Control',
          'code': 'ControlLeft',
        });
      } else if (mod == 'Alt') {
        _altHeld = !_altHeld;
        widget.controller.sendRemoteInput({
          'kind': _altHeld ? 'keydown' : 'keyup',
          'key': 'Alt',
          'code': 'AltLeft',
        });
      } else if (mod == 'Meta') {
        _metaHeld = !_metaHeld;
        widget.controller.sendRemoteInput({
          'kind': _metaHeld ? 'keydown' : 'keyup',
          'key': 'Meta',
          'code': 'MetaLeft',
        });
      }
    });
  }

  void _handleTextChanged(String value) {
    if (value.length > _prevKbdText.length) {
      final added = value.substring(_prevKbdText.length);
      for (final rune in added.runes) {
        final ch = String.fromCharCode(rune);
        if (ch == '\n') {
          _sendSpecialKey('Enter', 'Enter');
        } else {
          final code = _codeForChar(ch);
          widget.controller
              .sendRemoteInput({'kind': 'keydown', 'key': ch, 'code': code});
          widget.controller
              .sendRemoteInput({'kind': 'keyup', 'key': ch, 'code': code});
        }
      }
    } else if (value.length < _prevKbdText.length) {
      final diff = _prevKbdText.length - value.length;
      for (var i = 0; i < diff; i += 1) {
        _sendSpecialKey('Backspace', 'Backspace');
      }
    }
    _prevKbdText = value;
    if (value.length > 64) {
      _prevKbdText = '';
      _kbdController.clear();
    }
  }

  String _codeForChar(String ch) {
    if (ch == ' ') return 'Space';
    final upper = ch.toUpperCase();
    if (upper.length == 1 && upper.codeUnitAt(0) >= 65 && upper.codeUnitAt(0) <= 90) {
      return 'Key$upper';
    }
    if (ch.length == 1 && ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) {
      return 'Digit$ch';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final t = c.t;
    final connectionText = c.rtcState == 'connected'
        ? (t['statusConnected'] ?? '')
        : c.rtcState == 'failed'
            ? (t['statusConnectionFailed'] ?? '')
            : (t['statusConnecting'] ?? '');

    return Column(
      children: [
        // Top viewer toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: const BoxDecoration(
            color: AppColors.surfaceDark,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.rtcState == 'connected'
                              ? AppColors.emerald
                              : AppColors.amber,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        connectionText,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: c.rtcState == 'connected'
                              ? AppColors.emerald
                              : AppColors.amberLight,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: (!c.dataChannelOpen ||
                          (!c.remoteControlSupported && !c.remoteControlActive))
                      ? null
                      : c.toggleRemoteControl,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.remoteControlActive
                        ? AppColors.emerald
                        : (c.dataChannelOpen && c.remoteControlSupported)
                            ? AppColors.amber
                            : AppColors.border,
                    foregroundColor: AppColors.surfaceDark,
                    disabledBackgroundColor: AppColors.border,
                    disabledForegroundColor: AppColors.textMuted,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.bolt_rounded, size: 15),
                  label: Text(
                    c.remoteControlActive
                        ? (t['remoteControlActive'] ?? '')
                        : c.remoteControlRequested
                            ? (t['remoteControlRequesting'] ?? '')
                            : c.remoteControlSupported
                                ? (t['activateRemoteControl'] ?? '')
                                : (t['remoteControlUnavailable'] ?? ''),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (c.remoteControlActive) ...[
                  _ToolbarChip(
                    active: _zoomMode,
                    icon: _zoomMode
                        ? Icons.zoom_in_rounded
                        : Icons.touch_app_rounded,
                    label: _zoomMode
                        ? (t['touchModeZoom'] ?? 'Zoom')
                        : (t['touchModeDirect'] ?? 'Touch'),
                    onTap: () => setState(() => _zoomMode = !_zoomMode),
                  ),
                  const SizedBox(width: 6),
                  _ToolbarChip(
                    active: _rightClickMode,
                    icon: Icons.mouse_rounded,
                    label: t['rightClickMode'] ?? 'Right',
                    onTap: () =>
                        setState(() => _rightClickMode = !_rightClickMode),
                  ),
                  const SizedBox(width: 6),
                  _ToolbarChip(
                    active: _keyboardOpen,
                    icon: Icons.keyboard_rounded,
                    label: 'ABC',
                    onTap: () {
                      setState(() => _keyboardOpen = !_keyboardOpen);
                      if (_keyboardOpen) {
                        Future<void>.delayed(
                          const Duration(milliseconds: 80),
                          () => _kbdFocus.requestFocus(),
                        );
                      } else {
                        _kbdFocus.unfocus();
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                _ToolbarIconButton(
                  icon: Icons.folder_outlined,
                  tooltip: t['filesTitle'] ?? '',
                  onTap: () => showFilesSheet(context, c),
                ),
                const SizedBox(width: 6),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _ToolbarIconButton(
                      icon: Icons.chat_bubble_outline_rounded,
                      tooltip: t['chatTitle'] ?? '',
                      onTap: () => showChatSheet(context, c),
                    ),
                    if (c.messages.isNotEmpty)
                      Positioned(
                        right: -3,
                        top: -3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.amberLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${c.messages.length}',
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
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () => c.resetSession(notifyServer: true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.red,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.call_end_rounded, size: 15),
                  label: Text(
                    t['disconnectBtn'] ?? '',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (c.errorMsg.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: const Color(0xFF450A0A),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c.errorMsg,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFFECACA),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: c.clearError,
                  icon: const Icon(Icons.close,
                      size: 16, color: Color(0xFFFECACA)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        // Video Stage
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.black,
              border: c.remoteControlActive
                  ? Border.all(
                      color: AppColors.emerald.withValues(alpha: 0.7),
                      width: 2,
                    )
                  : null,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final boxSize = constraints.biggest;
                      final videoWidget = RTCVideoView(
                        c.remoteRenderer,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                      );

                      if (_zoomMode || !c.remoteControlActive) {
                        return InteractiveViewer(
                          transformationController: _transformController,
                          minScale: 1.0,
                          maxScale: 4.5,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: c.remoteControlActive
                                ? (d) => _sendTap(d.localPosition, boxSize)
                                : null,
                            onDoubleTapDown: c.remoteControlActive
                                ? (d) => _sendDoubleTap(d.localPosition, boxSize)
                                : null,
                            onLongPressStart: c.remoteControlActive
                                ? (d) => _sendTap(
                                      d.localPosition,
                                      boxSize,
                                      overrideButton: 2,
                                    )
                                : null,
                            child: videoWidget,
                          ),
                        );
                      }

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _sendTap(d.localPosition, boxSize),
                        onDoubleTapDown: (d) =>
                            _sendDoubleTap(d.localPosition, boxSize),
                        onLongPressStart: (d) => _sendTap(
                          d.localPosition,
                          boxSize,
                          overrideButton: 2,
                        ),
                        onPanStart: (d) {
                          final coords =
                              _coordsFromLocal(d.localPosition, boxSize);
                          if (coords == null) return;
                          c.sendRemoteInput({
                            'kind': 'move',
                            'x': coords.x,
                            'y': coords.y,
                          });
                          c.sendRemoteInput({'kind': 'down', 'button': 0});
                        },
                        onPanUpdate: (d) {
                          final now = DateTime.now().millisecondsSinceEpoch;
                          if (now - _lastMoveMs < 18) return;
                          final coords =
                              _coordsFromLocal(d.localPosition, boxSize);
                          if (coords == null) return;
                          _lastMoveMs = now;
                          c.sendRemoteInput({
                            'kind': 'move',
                            'x': coords.x,
                            'y': coords.y,
                          });
                        },
                        onPanEnd: (_) {
                          c.sendRemoteInput({'kind': 'up', 'button': 0});
                        },
                        child: videoWidget,
                      );
                    },
                  ),
                ),
                if (!c.remoteControlActive &&
                    c.dataChannelOpen &&
                    c.remoteControlSupported)
                  Positioned(
                    bottom: 14,
                    left: 16,
                    right: 16,
                    child: Center(
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: AppColors.borderLight),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: AppColors.amberLight,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  t['viewerNotice'] ?? '',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Virtual Keyboard + Special Keys Bar
        if (c.remoteControlActive && _keyboardOpen)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            decoration: const BoxDecoration(
              color: AppColors.surfaceDark,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _KeyPill(
                        label: 'Esc',
                        onTap: () => _sendSpecialKey('Escape', 'Escape'),
                      ),
                      _KeyPill(
                        label: 'Tab',
                        onTap: () => _sendSpecialKey('Tab', 'Tab'),
                      ),
                      _KeyPill(
                        label: 'Ctrl',
                        active: _ctrlHeld,
                        onTap: () => _toggleModifier('Control'),
                      ),
                      _KeyPill(
                        label: 'Alt',
                        active: _altHeld,
                        onTap: () => _toggleModifier('Alt'),
                      ),
                      _KeyPill(
                        label: 'Win',
                        active: _metaHeld,
                        onTap: () => _toggleModifier('Meta'),
                      ),
                      _KeyPill(
                        label: '↑',
                        onTap: () => _sendSpecialKey('ArrowUp', 'ArrowUp'),
                      ),
                      _KeyPill(
                        label: '↓',
                        onTap: () => _sendSpecialKey('ArrowDown', 'ArrowDown'),
                      ),
                      _KeyPill(
                        label: '←',
                        onTap: () => _sendSpecialKey('ArrowLeft', 'ArrowLeft'),
                      ),
                      _KeyPill(
                        label: '→',
                        onTap: () => _sendSpecialKey('ArrowRight', 'ArrowRight'),
                      ),
                      _KeyPill(
                        label: 'Del',
                        onTap: () => _sendSpecialKey('Delete', 'Delete'),
                      ),
                      _KeyPill(
                        label: '⌫',
                        onTap: () => _sendSpecialKey('Backspace', 'Backspace'),
                      ),
                      _KeyPill(
                        label: 'Enter',
                        onTap: () => _sendSpecialKey('Enter', 'Enter'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _kbdController,
                        focusNode: _kbdFocus,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: _handleTextChanged,
                        onSubmitted: (_) => _sendSpecialKey('Enter', 'Enter'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: t['keyboardHint'],
                          hintStyle: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                          filled: true,
                          fillColor: AppColors.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () {
                        c.sendRemoteInput({'kind': 'wheel', 'dx': 0, 'dy': -180});
                      },
                      icon: const Icon(Icons.keyboard_arrow_up_rounded,
                          color: AppColors.textSecondary),
                      tooltip: 'Scroll Up',
                    ),
                    IconButton(
                      onPressed: () {
                        c.sendRemoteInput({'kind': 'wheel', 'dx': 0, 'dy': 180});
                      },
                      icon: const Icon(Icons.keyboard_arrow_down_rounded,
                          color: AppColors.textSecondary),
                      tooltip: 'Scroll Down',
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ToolbarChip extends StatelessWidget {
  const _ToolbarChip({
    required this.active,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? AppColors.amber : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? AppColors.amberLight : AppColors.borderLight,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? AppColors.surfaceDark : AppColors.textPrimary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: active ? AppColors.surfaceDark : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarIconButton extends StatelessWidget {
  const _ToolbarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Icon(icon, size: 17, color: AppColors.textPrimary),
        ),
      ),
    );
  }
}

class _KeyPill extends StatelessWidget {
  const _KeyPill({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? AppColors.amber : AppColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? AppColors.amberLight : AppColors.borderLight,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: active ? AppColors.surfaceDark : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
