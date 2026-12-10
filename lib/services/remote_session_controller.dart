import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../core/native_bridge.dart';
import '../core/protocol_utils.dart';
import '../core/translations.dart';
import '../models/contact.dart';
import '../models/session_models.dart';
import 'storage_service.dart';

const List<Map<String, dynamic>> _defaultIceServers = [
  {'urls': 'stun:stun.l.google.com:19302'},
  {'urls': 'stun:stun1.l.google.com:19302'},
  {'urls': 'stun:stun.cloudflare.com:3478'},
];
const int _maxChatLength = 4000;
const int _maxFileSize = 50 * 1024 * 1024;
const int _fileChunkSize = 64 * 1024;

class _IncomingFileBuffer {
  _IncomingFileBuffer({
    required this.id,
    required this.name,
    required this.mime,
    required this.size,
  });

  final String id;
  final String name;
  final String mime;
  final int size;
  final BytesBuilder builder = BytesBuilder(copy: false);
  int received = 0;
  int chunks = 0;
  bool errored = false;
}

class RemoteSessionController extends ChangeNotifier {
  RemoteSessionController();

  // Preferences & localization
  AppPreferences _preferences = const AppPreferences();
  String _systemLocale = 'es';
  String _permanentPassword = '';

  // Contacts & recents
  List<Contact> _contacts = [];
  List<RecentEntry> _recents = [];
  List<Contact> _trash = [];
  Map<String, OnlineStatus> _onlineStatuses = {};

  // Connection & session state
  io.Socket? _socket;
  bool _socketConnected = false;
  SessionMode _mode = SessionMode.home;
  String _roomId = generateRandomDeviceId();
  bool _isPermanentId = false;
  bool _identitySupported = false;
  DeviceIdentity? _identity;
  int _regRetries = 0;

  bool _hostStarting = false;
  bool _joinStarting = false;
  String? _pendingViewerId;
  String _rtcState = 'idle';
  bool _dataChannelOpen = false;
  String _errorMsg = '';

  // Remote control state
  bool _localControlSupported = false;
  String _localControlBackend = 'unsupported';
  bool _hostControlEnabled = false;
  bool _hostControlPending = false;
  bool _controlRequestPending = false;

  bool _remoteControlSupported = false;
  bool _remoteControlGranted = false;
  bool _remoteControlRequested = false;
  bool _remoteControlActive = false;

  // Chat & files
  final List<ChatMessage> _messages = [];
  final List<FileTransferItem> _transfers = [];
  bool _sendingFile = false;
  _IncomingFileBuffer? _incomingFile;

  // WebRTC objects
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _dataChannel;
  MediaStream? _localStream;
  String? _activePeerId;
  ({String roomId, String hostOs})? _joinedInfo;
  bool _remoteDescriptionSet = false;
  final List<RTCIceCandidate> _pendingIce = [];
  bool _flushingIce = false;
  bool _capturePending = false;
  int _operationEpoch = 0;
  List<Map<String, dynamic>> _iceServers = _defaultIceServers;
  StreamSubscription<NativeRemoteInputStatus>? _remoteInputSub;
  bool _disposed = false;

  // Getters
  AppPreferences get preferences => _preferences;
  String get activeLang =>
      AppTranslations.resolveLanguage(_preferences.language, _systemLocale);
  Map<String, String> get t => AppTranslations.of(activeLang);
  String get permanentPassword => _permanentPassword;

  List<Contact> get contacts => List.unmodifiable(_contacts);
  List<RecentEntry> get recents => List.unmodifiable(_recents);
  List<Contact> get trash => List.unmodifiable(_trash);
  Map<String, OnlineStatus> get onlineStatuses => Map.unmodifiable(_onlineStatuses);

  bool get socketConnected => _socketConnected;
  SessionMode get mode => _mode;
  String get roomId => _roomId;
  bool get isPermanentId => _isPermanentId;
  bool get identitySupported => _identitySupported;
  bool get hostStarting => _hostStarting;
  bool get joinStarting => _joinStarting;
  String? get pendingViewerId => _pendingViewerId;
  String get rtcState => _rtcState;
  bool get dataChannelOpen => _dataChannelOpen;
  String get errorMsg => _errorMsg;

  bool get localControlSupported => _localControlSupported;
  String get localControlBackend => _localControlBackend;
  bool get hostControlEnabled => _hostControlEnabled;
  bool get hostControlPending => _hostControlPending;
  bool get controlRequestPending => _controlRequestPending;

  bool get remoteControlSupported => _remoteControlSupported;
  bool get remoteControlGranted => _remoteControlGranted;
  bool get remoteControlRequested => _remoteControlRequested;
  bool get remoteControlActive => _remoteControlActive;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  List<FileTransferItem> get transfers => List.unmodifiable(_transfers);

  String get activeServerOrigin =>
      normalizeServerUrl(_preferences.serverUrl).isNotEmpty
          ? normalizeServerUrl(_preferences.serverUrl)
          : defaultSignalingServerUrl;

  bool get isLocalOnly => isLocalOrigin(activeServerOrigin);

  String get activeServerHost {
    try {
      return Uri.parse(activeServerOrigin).host;
    } catch (_) {
      return activeServerOrigin;
    }
  }

  Future<void> initialize(String systemLocale) async {
    _systemLocale = systemLocale;
    if (!_renderersInitialized) {
      await remoteRenderer.initialize();
      await localRenderer.initialize();
      _renderersInitialized = true;
    }

    final results = await Future.wait([
      StorageService.loadPreferences(),
      StorageService.loadContacts(),
      StorageService.loadRecents(),
      StorageService.loadTrash(),
      NativeBridge.isIdentityAvailable(),
      NativeBridge.getRemoteInputStatus(),
    ]);

    _preferences = results[0] as AppPreferences;
    _contacts = results[1] as List<Contact>;
    _recents = results[2] as List<RecentEntry>;
    _trash = results[3] as List<Contact>;
    _identitySupported = results[4] as bool;
    final inputStatus = results[5] as NativeRemoteInputStatus;
    _applyNativeInputStatus(inputStatus, notifyPeer: false);

    _remoteInputSub?.cancel();
    _remoteInputSub = NativeBridge.remoteInputStateStream.listen((state) {
      _applyNativeInputStatus(state, notifyPeer: true);
    });

    _safeNotify();
    await _connectSocket();
  }

  void _applyNativeInputStatus(
    NativeRemoteInputStatus status, {
    required bool notifyPeer,
  }) {
    _localControlSupported = status.available;
    _localControlBackend = status.backend;
    _hostControlEnabled = status.enabled;
    if (!status.enabled) _controlRequestPending = false;
    if (notifyPeer && _mode == SessionMode.host) {
      _sendProtocolMessage({
        'type': 'control-status',
        'supported': _localControlSupported,
        'enabled': _hostControlEnabled,
        'backend': _localControlBackend,
      });
    }
    _safeNotify();
  }

  void clearError() {
    if (_errorMsg.isEmpty) return;
    _errorMsg = '';
    _safeNotify();
  }

  void setPermanentPassword(String value) {
    _permanentPassword = value;
    _safeNotify();
  }

  Future<void> updatePreferences(AppPreferences next) async {
    final serverChanged =
        normalizeServerUrl(next.serverUrl) != normalizeServerUrl(_preferences.serverUrl);
    _preferences = next;
    await StorageService.savePreferences(next);
    _safeNotify();
    if (serverChanged) {
      resetSession(notifyServer: true);
      await _connectSocket();
    }
  }

  Future<({bool ok, bool hasTurn})> testServer(String url) async {
    final normalized = normalizeServerUrl(url);
    if (normalized.isEmpty) return (ok: false, hasTurn: false);
    try {
      final res = await http
          .get(Uri.parse('$normalized/health'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return (ok: false, hasTurn: false);
      final data = jsonDecode(res.body);
      if (data is Map && data['ok'] == true) {
        return (ok: true, hasTurn: data['hasTurn'] == true);
      }
    } catch (_) {}
    return (ok: false, hasTurn: false);
  }

  Future<void> _fetchIceConfig(String baseOrigin) async {
    try {
      final res = await http
          .get(Uri.parse('$baseOrigin/api/ice-config'))
          .timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = data is Map ? data['iceServers'] : null;
        if (list is List && list.isNotEmpty) {
          final parsed = <Map<String, dynamic>>[];
          for (final item in list) {
            if (item is Map) {
              parsed.add(item.map((k, v) => MapEntry(k.toString(), v)));
            }
          }
          if (parsed.isNotEmpty) {
            _iceServers = parsed;
            return;
          }
        }
      }
    } catch (_) {}
    _iceServers = _defaultIceServers;
  }

  Future<void> _connectSocket() async {
    _disconnectSocket();
    final origin = activeServerOrigin;
    _socketConnected = false;
    _isPermanentId = false;
    _errorMsg = '';
    _safeNotify();

    unawaited(_fetchIceConfig(origin));

    final socket = io.io(
      origin,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .disableAutoConnect()
          .enableForceNew()
          .setReconnectionAttempts(999)
          .setReconnectionDelay(1500)
          .setReconnectionDelayMax(6000)
          .build(),
    );
    _socket = socket;

    socket.onConnect((_) {
      if (_disposed || _socket != socket) return;
      _socketConnected = true;
      _errorMsg = '';
      _safeNotify();
    });

    socket.onConnectError((_) {
      if (_disposed || _socket != socket) return;
      _socketConnected = false;
      _reportError('serverUnreachable');
    });

    socket.on('auth-challenge', (data) {
      if (_disposed || _socket != socket) return;
      final nonce = data is Map ? data['nonce'] : null;
      if (nonce is String && nonce.isNotEmpty) {
        unawaited(_registerIdentity(socket, nonce));
      }
    });

    socket.on('assign-room-id', (data) {
      if (_disposed || _socket != socket) return;
      final assigned = data is Map ? data['roomId'] : null;
      if (assigned is String && roomIdRegex.hasMatch(assigned)) {
        _roomId = assigned;
        _isPermanentId = false;
        _safeNotify();
      }
    });

    socket.on('device-registered', (data) {
      if (_disposed || _socket != socket) return;
      final registered = data is Map ? data['roomId'] : null;
      if (registered is String && roomIdRegex.hasMatch(registered)) {
        _regRetries = 0;
        _roomId = registered;
        _isPermanentId = true;
        _safeNotify();
      }
    });

    socket.on('device-register-rejected', (data) async {
      if (_disposed || _socket != socket) return;
      final reason = data is Map ? data['reason'] : null;
      if ((reason == 'id-taken' || reason == 'id-unavailable') && _regRetries < 3) {
        _regRetries += 1;
        _identity = await NativeBridge.regenerateIdentity();
        socket.emit('request-auth-challenge');
      } else if (reason != 'id-taken' && reason != 'id-unavailable') {
        _isPermanentId = false;
        _safeNotify();
      }
    });

    socket.on('online-status', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      final rawStatuses = data['statuses'];
      if (rawStatuses is! Map) return;
      final next = Map<String, OnlineStatus>.from(_onlineStatuses);
      var contactsChanged = false;
      final updatedContacts = List<Contact>.from(_contacts);

      rawStatuses.forEach((key, value) {
        if (key is String && value is Map) {
          final status = OnlineStatus.fromMap(value);
          next[key] = status;
          if (status.os.isNotEmpty) {
            for (var i = 0; i < updatedContacts.length; i += 1) {
              if (updatedContacts[i].id == key && updatedContacts[i].os.isEmpty) {
                updatedContacts[i] = updatedContacts[i].copyWith(os: status.os);
                contactsChanged = true;
              }
            }
          }
        }
      });

      _onlineStatuses = next;
      if (contactsChanged) {
        _contacts = updatedContacts;
        unawaited(StorageService.saveContacts(_contacts));
      }
      _safeNotify();
    });

    socket.on('session-started', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      final reqId = data['requestId'];
      if (reqId != null && int.tryParse(reqId.toString()) != _operationEpoch) return;
      _hostStarting = false;
      final startedRoom = data['roomId'];
      if (startedRoom is String && roomIdRegex.hasMatch(startedRoom)) {
        _roomId = startedRoom;
      }
      _errorMsg = '';
      _setMode(SessionMode.host);
    });

    socket.on('join-success', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      final reqId = data['requestId'];
      if (reqId != null && int.tryParse(reqId.toString()) != _operationEpoch) return;
      _joinStarting = false;
      _activePeerId = data['hostId'] as String?;
      _joinedInfo = (
        roomId: (data['roomId'] as String?) ?? '',
        hostOs: (data['hostOs'] as String?) ?? '',
      );
      _rtcState = 'signaling';
      _setMode(SessionMode.viewer);
    });

    socket.on('join-error', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      final reqId = data['requestId'];
      if (reqId != null && int.tryParse(reqId.toString()) != _operationEpoch) return;
      _hostStarting = false;
      _joinStarting = false;
      _setMode(SessionMode.home);
      _reportError(
        (data['code'] as String?) ?? 'generic',
        fallback: (data['message'] as String?) ?? '',
      );
    });

    socket.on('viewer-connected', (data) {
      if (_disposed || _socket != socket || _mode != SessionMode.host || data is! Map) {
        return;
      }
      final viewerId = data['viewerId'];
      if (viewerId is String) {
        _pendingViewerId = viewerId;
        _safeNotify();
      }
    });

    socket.on('viewer-disconnected', (data) {
      if (_disposed || _socket != socket || _mode != SessionMode.host || data is! Map) {
        return;
      }
      final viewerId = data['viewerId'];
      if (_activePeerId != null && viewerId != _activePeerId) return;
      _operationEpoch += 1;
      _activePeerId = null;
      _pendingViewerId = null;
      unawaited(_closePeer());
    });

    socket.on('offer', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      unawaited(_handleOffer(data));
    });

    socket.on('answer', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      unawaited(_handleAnswer(data));
    });

    socket.on('ice-candidate', (data) {
      if (_disposed || _socket != socket || data is! Map) return;
      _handleIncomingIce(data);
    });

    socket.on('session-ended', (data) {
      if (_disposed || _socket != socket) return;
      resetSession(notifyServer: false);
      final code = data is Map ? (data['code'] as String?) : null;
      _reportError(code ?? 'sessionEnded');
    });

    socket.onDisconnect((_) {
      if (_disposed || _socket != socket) return;
      _socketConnected = false;
      _isPermanentId = false;
      _pendingViewerId = null;
      _onlineStatuses = {};
      _activePeerId = null;
      _joinedInfo = null;
      _messages.clear();
      unawaited(_closePeer());
      _setMode(SessionMode.home);
      _reportError('socketDisconnected');
    });

    socket.connect();
  }

  void _disconnectSocket() {
    final old = _socket;
    _socket = null;
    if (old != null) {
      old.clearListeners();
      old.disconnect();
      old.dispose();
    }
  }

  Future<void> _registerIdentity(io.Socket socket, String nonce) async {
    if (!_identitySupported) return;
    try {
      final id = _identity ?? await NativeBridge.getOrCreateIdentity();
      if (id == null) return;
      _identity = id;
      final signature = await NativeBridge.signAuthChallenge(nonce);
      if (signature != null && socket.connected && _socket == socket) {
        socket.emit('register-device', {
          'roomId': id.deviceId,
          'publicKeySpki': id.publicKeySpki,
          'signature': signature,
          'os': 'android',
        });
      }
    } catch (_) {}
  }

  void _setMode(SessionMode next) {
    _mode = next;
    if (next == SessionMode.home) {
      unawaited(WakelockPlus.disable());
    } else {
      unawaited(WakelockPlus.enable());
    }
    _safeNotify();
  }

  void _reportError(String code, {String fallback = ''}) {
    final translations = t;
    final key = 'error_$code';
    _errorMsg = translations[key] ??
        (fallback.isNotEmpty ? fallback : (translations['errorGeneric'] ?? code));
    _safeNotify();
  }

  void hostSession({required String password}) {
    final socket = _socket;
    if (socket == null || !socket.connected || _hostStarting) return;
    final op = ++_operationEpoch;
    _hostStarting = true;
    _errorMsg = '';
    _safeNotify();
    socket.emit('host-start', {
      'requestId': op.toString(),
      'password': password,
      'permanentPassword': _permanentPassword,
      'os': 'android',
    });
  }

  void connectToSession({required String roomCode, String password = ''}) {
    final socket = _socket;
    if (socket == null || !socket.connected || _joinStarting) return;
    final cleanId = roomCode.replaceAll(RegExp(r'\s+'), '');
    if (!roomIdRegex.hasMatch(cleanId)) {
      _reportError('invalidCode');
      return;
    }
    final op = ++_operationEpoch;
    _joinStarting = true;
    _errorMsg = '';
    _safeNotify();
    socket.emit('viewer-join', {
      'requestId': op.toString(),
      'roomId': cleanId,
      'password': password,
    });
  }

  Future<void> acceptViewer({bool autoEnableControl = false}) async {
    final viewerId = _pendingViewerId;
    if (viewerId == null || _capturePending || _mode != SessionMode.host) return;

    _capturePending = true;
    final generation = ++_operationEpoch;
    _activePeerId = viewerId;
    _pendingViewerId = null;
    _rtcState = 'capturing';
    _errorMsg = '';
    _safeNotify();

    try {
      // Android 14+ requires requesting MediaProjection permission BEFORE
      // starting the mediaProjection foreground service, and starting the
      // foreground service BEFORE creating the MediaProjection capturer.
      if (Platform.isAndroid) {
        final granted = await Helper.requestCapturePermission();
        if (!granted) {
          throw Exception('USER_CANCELLED_CAPTURE');
        }
        final started = await NativeBridge.startScreenShareService();
        if (!started) {
          throw Exception('FOREGROUND_SERVICE_NOT_READY');
        }
      }

      final stream = await navigator.mediaDevices.getDisplayMedia(<String, dynamic>{
        'video': true,
        'audio': false,
      });

      if (_operationEpoch != generation ||
          _mode != SessionMode.host ||
          _activePeerId != viewerId) {
        for (final track in stream.getTracks()) {
          await track.stop();
        }
        await stream.dispose();
        await NativeBridge.stopScreenShareService();
        return;
      }

      _localStream = stream;
      localRenderer.srcObject = stream;

      final pc = await _createPeerConnection(
        targetId: viewerId,
        role: 'host',
        generation: generation,
      );

      final dcInit = RTCDataChannelInit()..ordered = true;
      final channel = await pc.createDataChannel('prontofix', dcInit);
      _setupDataChannel(channel, generation);

      for (final track in stream.getTracks()) {
        await pc.addTrack(track, stream);
      }

      final videoTracks = stream.getVideoTracks();
      if (videoTracks.isNotEmpty) {
        videoTracks.first.onEnded = () {
          if (_operationEpoch == generation) {
            resetSession(notifyServer: true);
          }
        };
      }

      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      if (_operationEpoch != generation || _peerConnection != pc) return;

      _socket?.emit('offer', {
        'target': viewerId,
        'sdp': {'type': offer.type, 'sdp': offer.sdp},
      });

      if (autoEnableControl && _localControlSupported) {
        await enableHostControl();
      }
    } catch (e) {
      if (_operationEpoch != generation) return;
      await NativeBridge.stopScreenShareService();
      resetSession(notifyServer: true);
      _reportError('captureFailed', fallback: e.toString());
    } finally {
      _capturePending = false;
    }
  }

  void rejectViewer() {
    final viewerId = _pendingViewerId;
    if (viewerId != null) {
      _socket?.emit('viewer-reject', {'viewerId': viewerId});
    }
    _activePeerId = null;
    _pendingViewerId = null;
    _safeNotify();
  }

  Future<bool> enableHostControl() async {
    final status = await NativeBridge.getRemoteInputStatus();
    _localControlSupported = status.available;
    _localControlBackend = status.backend;
    if (!status.available) {
      _reportError('remoteControlUnsupported');
      _safeNotify();
      return false;
    }
    _hostControlPending = true;
    _controlRequestPending = false;
    _safeNotify();
    try {
      final res = await NativeBridge.enableRemoteInput();
      if (res['ok'] == true) {
        _hostControlEnabled = true;
        _sendProtocolMessage({
          'type': 'control-status',
          'supported': true,
          'enabled': true,
          'backend': (res['backend'] as String?) ?? _localControlBackend,
        });
        return true;
      }
      _hostControlEnabled = false;
      _sendProtocolMessage({
        'type': 'control-denied',
        'reason': (res['error'] as String?) ?? 'failed',
      });
      _reportError('remoteControlEnableFailed');
      return false;
    } finally {
      _hostControlPending = false;
      _safeNotify();
    }
  }

  Future<void> disableHostControl() async {
    _controlRequestPending = false;
    _hostControlPending = false;
    _hostControlEnabled = false;
    await NativeBridge.disableRemoteInput();
    _sendProtocolMessage({
      'type': 'control-status',
      'supported': _localControlSupported,
      'enabled': false,
      'backend': _localControlBackend,
    });
    _safeNotify();
  }

  void rejectControlRequest() {
    _controlRequestPending = false;
    _sendProtocolMessage({'type': 'control-denied', 'reason': 'host_rejected'});
    _safeNotify();
  }

  Future<void> openAccessibilitySettings() async {
    await NativeBridge.openAccessibilitySettings();
  }

  void toggleRemoteControl() {
    if (_mode != SessionMode.viewer || !_dataChannelOpen) {
      _reportError('channelNotReady');
      return;
    }
    if (!_remoteControlSupported) {
      _reportError('remoteControlHostDesktopRequired');
      return;
    }
    if (_remoteControlActive) {
      _sendProtocolMessage({'type': 'input', 'kind': 'release'});
      _remoteControlActive = false;
      _safeNotify();
      return;
    }
    if (_remoteControlGranted) {
      _remoteControlActive = true;
      _safeNotify();
      return;
    }
    _remoteControlRequested = true;
    _sendProtocolMessage({'type': 'control-request'});
    _safeNotify();
  }

  bool sendRemoteInput(Map<String, dynamic> event) {
    if (_mode != SessionMode.viewer ||
        !_remoteControlActive ||
        !_remoteControlGranted ||
        !_dataChannelOpen) {
      return false;
    }
    return _sendProtocolMessage({'type': 'input', ...event});
  }

  Future<void> _handleOffer(Map<dynamic, dynamic> data) async {
    final sender = data['sender'];
    final sdpMap = data['sdp'];
    if (_mode != SessionMode.viewer ||
        sender != _activePeerId ||
        sdpMap is! Map ||
        sdpMap['type'] != 'offer') {
      return;
    }
    final generation = _operationEpoch;
    try {
      final pc = await _createPeerConnection(
        targetId: sender as String,
        role: 'viewer',
        generation: generation,
      );
      await pc.setRemoteDescription(
        RTCSessionDescription(sdpMap['sdp'] as String?, sdpMap['type'] as String?),
      );
      _remoteDescriptionSet = true;
      await _flushIce(pc);

      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      if (_operationEpoch != generation || _peerConnection != pc) return;
      _socket?.emit('answer', {
        'target': sender,
        'sdp': {'type': answer.type, 'sdp': answer.sdp},
      });
    } catch (_) {
      if (_operationEpoch == generation) {
        resetSession(notifyServer: true);
        _reportError('connectionFailed');
      }
    }
  }

  Future<void> _handleAnswer(Map<dynamic, dynamic> data) async {
    final sender = data['sender'];
    final sdpMap = data['sdp'];
    final pc = _peerConnection;
    if (pc == null ||
        sender != _activePeerId ||
        sdpMap is! Map ||
        sdpMap['type'] != 'answer') {
      return;
    }
    try {
      await pc.setRemoteDescription(
        RTCSessionDescription(sdpMap['sdp'] as String?, sdpMap['type'] as String?),
      );
      _remoteDescriptionSet = true;
      await _flushIce(pc);
    } catch (_) {}
  }

  void _handleIncomingIce(Map<dynamic, dynamic> data) {
    final sender = data['sender'];
    final candMap = data['candidate'];
    final pc = _peerConnection;
    if (pc == null || sender != _activePeerId || candMap is! Map) return;
    final candidateStr = candMap['candidate'];
    if (candidateStr is! String) return;

    final candidate = RTCIceCandidate(
      candidateStr,
      candMap['sdpMid'] as String?,
      candMap['sdpMLineIndex'] is int
          ? candMap['sdpMLineIndex'] as int
          : int.tryParse('${candMap['sdpMLineIndex']}'),
    );
    if (_remoteDescriptionSet) {
      pc.addCandidate(candidate).catchError((_) {});
    } else if (_pendingIce.length < 256) {
      _pendingIce.add(candidate);
    }
  }

  Future<void> _flushIce(RTCPeerConnection pc) async {
    if (_flushingIce) return;
    _flushingIce = true;
    try {
      while (_remoteDescriptionSet && _pendingIce.isNotEmpty && _peerConnection == pc) {
        final candidate = _pendingIce.removeAt(0);
        try {
          await pc.addCandidate(candidate);
        } catch (_) {}
      }
    } finally {
      _flushingIce = false;
    }
  }

  Future<RTCPeerConnection> _createPeerConnection({
    required String targetId,
    required String role,
    required int generation,
  }) async {
    await _closePeer(keepLocalStream: role == 'host');

    final config = <String, dynamic>{
      'iceServers': _iceServers,
      'sdpSemantics': 'unified-plan',
    };
    final pc = await createPeerConnection(config);
    _peerConnection = pc;
    _remoteDescriptionSet = false;
    _pendingIce.clear();
    _rtcState = 'connecting';
    _safeNotify();

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null &&
          _operationEpoch == generation &&
          _peerConnection == pc) {
        _socket?.emit('ice-candidate', {
          'target': targetId,
          'candidate': {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        });
      }
    };

    pc.onTrack = (event) {
      if (role == 'viewer' && _peerConnection == pc) {
        if (event.streams.isNotEmpty) {
          remoteRenderer.srcObject = event.streams.first;
          _safeNotify();
        }
      }
    };

    pc.onAddStream = (stream) {
      if (role == 'viewer' && _peerConnection == pc && remoteRenderer.srcObject == null) {
        remoteRenderer.srcObject = stream;
        _safeNotify();
      }
    };

    pc.onDataChannel = (channel) {
      if (_peerConnection == pc) {
        _setupDataChannel(channel, generation);
      }
    };

    pc.onConnectionState = (state) {
      if (_peerConnection != pc) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _rtcState = 'connected';
          final info = _joinedInfo;
          if (info != null) {
            unawaited(_recordConnectionHistory(info.roomId, info.hostOs));
          }
        case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
          _rtcState = 'connecting';
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _rtcState = 'failed';
          _reportError('connectionFailed');
          resetSession(notifyServer: true);
          return;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _rtcState = 'disconnected';
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
          _rtcState = 'closed';
        default:
          break;
      }
      _safeNotify();
    };

    return pc;
  }

  void _setupDataChannel(RTCDataChannel channel, int generation) {
    _dataChannel = channel;
    channel.onDataChannelState = (state) {
      if (_dataChannel != channel) return;
      if (state == RTCDataChannelState.RTCDataChannelOpen &&
          _operationEpoch == generation) {
        _dataChannelOpen = true;
        if (_mode == SessionMode.host) {
          _sendProtocolMessage({
            'type': 'control-status',
            'supported': _localControlSupported,
            'enabled': _hostControlEnabled,
            'backend': _localControlBackend,
          });
        }
        _safeNotify();
      } else if (state == RTCDataChannelState.RTCDataChannelClosed ||
          state == RTCDataChannelState.RTCDataChannelClosing) {
        _dataChannel = null;
        _dataChannelOpen = false;
        _remoteControlActive = false;
        _safeNotify();
      }
    };

    channel.onMessage = _handleChannelMessage;

    if (channel.state == RTCDataChannelState.RTCDataChannelOpen &&
        _operationEpoch == generation) {
      _dataChannelOpen = true;
      _safeNotify();
    }
  }

  bool _sendProtocolMessage(Map<String, dynamic> payload) {
    final channel = _dataChannel;
    if (channel == null ||
        channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      return false;
    }
    try {
      channel.send(RTCDataChannelMessage(jsonEncode(payload)));
      return true;
    } catch (_) {
      return false;
    }
  }

  void _handleChannelMessage(RTCDataChannelMessage message) {
    if (message.isBinary) {
      final incoming = _incomingFile;
      if (incoming == null || incoming.errored) return;
      final bytes = message.binary;
      if (bytes.isEmpty || incoming.received + bytes.length > incoming.size) {
        incoming.errored = true;
        _updateTransfer(incoming.id, (item) => item.copyWith(status: 'error'));
        _sendProtocolMessage({
          'type': 'file-error',
          'id': incoming.id,
          'reason': 'size_mismatch',
        });
        _incomingFile = null;
        return;
      }
      incoming.builder.add(bytes);
      incoming.received += bytes.length;
      incoming.chunks += 1;
      if (incoming.chunks % 8 == 0 || incoming.received == incoming.size) {
        _updateTransfer(
          incoming.id,
          (item) => item.copyWith(received: incoming.received),
        );
      }
      return;
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(message.text);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    if (type is! String) return;

    if (type == 'chat' && decoded['text'] is String) {
      final rawText = decoded['text'] as String;
      final text = rawText.length > _maxChatLength
          ? rawText.substring(0, _maxChatLength)
          : rawText;
      if (text.trim().isEmpty) return;
      if (_messages.length >= 500) _messages.removeAt(0);
      _messages.add(ChatMessage(
        id: (decoded['id'] as String?) ?? '${DateTime.now().microsecondsSinceEpoch}',
        sender: 'peer',
        text: text,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      ));
      _safeNotify();
      return;
    }

    if (type == 'file-meta') {
      final id = decoded['id'];
      final name = decoded['name'];
      final sizeRaw = decoded['size'];
      final size = sizeRaw is int ? sizeRaw : int.tryParse('$sizeRaw') ?? -1;
      if (id is! String ||
          name is! String ||
          size <= 0 ||
          size > _maxFileSize ||
          _incomingFile != null) {
        _sendProtocolMessage({
          'type': 'file-error',
          'id': '$id',
          'reason': 'invalid_metadata',
        });
        return;
      }
      final cleanId = id.length > 80 ? id.substring(0, 80) : id;
      final cleanName =
          name.isEmpty ? 'file' : (name.length > 255 ? name.substring(0, 255) : name);
      final rawMime = decoded['mime'];
      final mime = rawMime is String && rawMime.isNotEmpty
          ? (rawMime.length > 120 ? rawMime.substring(0, 120) : rawMime)
          : 'application/octet-stream';

      _incomingFile = _IncomingFileBuffer(
        id: cleanId,
        name: cleanName,
        mime: mime,
        size: size,
      );
      _addTransfer(FileTransferItem(
        id: cleanId,
        name: cleanName,
        mime: mime,
        size: size,
        direction: 'received',
        status: 'receiving',
      ));
      return;
    }

    if (type == 'file-end') {
      final incoming = _incomingFile;
      if (incoming == null || incoming.id != decoded['id']) return;
      if (incoming.received != incoming.size) {
        _updateTransfer(incoming.id, (item) => item.copyWith(status: 'error'));
      } else {
        final fullBytes = incoming.builder.takeBytes();
        _updateTransfer(
          incoming.id,
          (item) => item.copyWith(
            status: 'complete',
            received: incoming.received,
            bytes: fullBytes,
          ),
        );
      }
      _incomingFile = null;
      return;
    }

    if (type == 'file-error' && decoded['id'] is String) {
      _updateTransfer(
        decoded['id'] as String,
        (item) => item.copyWith(status: 'error'),
      );
      _sendingFile = false;
      return;
    }

    if (type == 'control-status' && _mode == SessionMode.viewer) {
      final supported = decoded['supported'] == true;
      final enabled = decoded['enabled'] == true;
      _remoteControlSupported = supported;
      _remoteControlGranted = enabled;
      _remoteControlRequested = false;
      _remoteControlActive = enabled;
      _safeNotify();
      return;
    }

    if (type == 'control-denied' && _mode == SessionMode.viewer) {
      _remoteControlRequested = false;
      _remoteControlGranted = false;
      _remoteControlActive = false;
      _reportError('remoteControlDenied');
      return;
    }

    if (type == 'control-request' && _mode == SessionMode.host) {
      if (!_localControlSupported) {
        _sendProtocolMessage({
          'type': 'control-status',
          'supported': false,
          'enabled': false,
        });
        return;
      }
      if (_hostControlEnabled) {
        _sendProtocolMessage({
          'type': 'control-status',
          'supported': true,
          'enabled': true,
          'backend': _localControlBackend,
        });
        return;
      }
      _controlRequestPending = true;
      _safeNotify();
      return;
    }

    if (type == 'input' && _mode == SessionMode.host && _hostControlEnabled) {
      final event = decoded.map((k, v) => MapEntry(k.toString(), v));
      unawaited(NativeBridge.injectRemoteInput(event));
    }
  }

  bool sendChat(String text) {
    final clean = text.trim();
    if (clean.isEmpty || clean.length > _maxChatLength || !_dataChannelOpen) {
      _reportError('channelNotReady');
      return false;
    }
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_messages.length}';
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final ok = _sendProtocolMessage({
      'type': 'chat',
      'id': id,
      'text': clean,
      'timestamp': timestamp,
    });
    if (!ok) {
      _reportError('channelNotReady');
      return false;
    }
    if (_messages.length >= 500) _messages.removeAt(0);
    _messages.add(ChatMessage(
      id: id,
      sender: 'me',
      text: clean,
      timestamp: timestamp,
    ));
    _safeNotify();
    return true;
  }

  Future<bool> sendFile({
    required String name,
    required Uint8List bytes,
    String mime = 'application/octet-stream',
  }) async {
    if (_sendingFile || !_dataChannelOpen) {
      _reportError('channelNotReady');
      return false;
    }
    if (bytes.isEmpty || bytes.length > _maxFileSize) {
      _reportError('fileTooLarge');
      return false;
    }

    _sendingFile = true;
    final generation = _operationEpoch;
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    _addTransfer(FileTransferItem(
      id: id,
      name: name,
      mime: mime,
      size: bytes.length,
      direction: 'sent',
      status: 'sending',
    ));

    try {
      final channel = _dataChannel;
      if (channel == null ||
          _operationEpoch != generation ||
          channel.state != RTCDataChannelState.RTCDataChannelOpen) {
        throw Exception('CHANNEL_CLOSED');
      }

      await channel.send(RTCDataChannelMessage(jsonEncode({
        'type': 'file-meta',
        'id': id,
        'name': name,
        'mime': mime,
        'size': bytes.length,
      })));

      var chunkIndex = 0;
      for (var offset = 0; offset < bytes.length; offset += _fileChunkSize) {
        if (_operationEpoch != generation ||
            channel.state != RTCDataChannelState.RTCDataChannelOpen) {
          throw Exception('CHANNEL_CLOSED');
        }
        final end =
            (offset + _fileChunkSize > bytes.length) ? bytes.length : offset + _fileChunkSize;
        final chunk = Uint8List.sublistView(bytes, offset, end);
        await channel.send(RTCDataChannelMessage.fromBinary(chunk));

        chunkIndex += 1;
        if (chunkIndex % 4 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 8));
        }
        if (chunkIndex % 8 == 0 || end == bytes.length) {
          _updateTransfer(id, (item) => item.copyWith(sent: end));
        }
      }

      await channel.send(RTCDataChannelMessage(jsonEncode({
        'type': 'file-end',
        'id': id,
      })));
      _updateTransfer(
        id,
        (item) => item.copyWith(sent: bytes.length, status: 'complete'),
      );
      return true;
    } catch (_) {
      _updateTransfer(id, (item) => item.copyWith(status: 'error'));
      _reportError('fileTransferFailed');
      return false;
    } finally {
      _sendingFile = false;
    }
  }

  Future<String?> saveReceivedFile(FileTransferItem item) async {
    final bytes = item.bytes;
    if (bytes == null) return null;
    final saved = await NativeBridge.saveFileToDownloads(
      name: item.name,
      mime: item.mime,
      bytes: bytes,
    );
    if (saved != null) {
      _updateTransfer(item.id, (t) => t.copyWith(savedPath: saved));
    }
    return saved;
  }

  void _addTransfer(FileTransferItem item) {
    _transfers.removeWhere((e) => e.id == item.id);
    _transfers.add(item);
    _safeNotify();
  }

  void _updateTransfer(
    String id,
    FileTransferItem Function(FileTransferItem) updater,
  ) {
    final idx = _transfers.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    _transfers[idx] = updater(_transfers[idx]);
    _safeNotify();
  }

  void clearPermanentPin() {
    _socket?.emit('clear-permanent-pin');
    _permanentPassword = '';
    _safeNotify();
  }

  Future<bool> regenerateDeviceId() async {
    if (!_identitySupported || _socket == null) return false;
    resetSession(notifyServer: true);
    final fresh = await NativeBridge.regenerateIdentity();
    if (fresh != null) {
      _identity = fresh;
      _roomId = fresh.deviceId;
      _isPermanentId = false;
      _socket?.emit('request-auth-challenge');
      _safeNotify();
      return true;
    }
    return false;
  }

  void queryContactsOnlineStatus() {
    final socket = _socket;
    if (socket == null || !socket.connected) return;
    final ids = <String>{
      ..._contacts.map((c) => c.id),
      ..._recents.map((r) => r.id),
    }.toList(growable: false);
    if (ids.isEmpty) return;

    for (var offset = 0; offset < ids.length; offset += 50) {
      final end = (offset + 50 > ids.length) ? ids.length : offset + 50;
      socket.emit('check-online-status', {
        'requestId': '${DateTime.now().millisecondsSinceEpoch}-$offset',
        'roomIds': ids.sublist(offset, end),
      });
    }
  }

  // Contacts CRUD (matches desktop behavior)
  Future<void> _recordConnectionHistory(String connectedRoomId, String remoteOs) async {
    if (!roomIdRegex.hasMatch(connectedRoomId)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final previousRecent = _recents.where((r) => r.id == connectedRoomId).firstOrNull;
    final nextRecents = [
      RecentEntry(
        id: connectedRoomId,
        os: remoteOs.isNotEmpty ? remoteOs : (previousRecent?.os ?? ''),
        lastConnected: now,
      ),
      ..._recents.where((r) => r.id != connectedRoomId),
    ];
    _recents = await StorageService.saveRecents(nextRecents);

    if (_contacts.any((c) => c.id == connectedRoomId)) {
      final nextContacts = _contacts
          .map((c) => c.id == connectedRoomId
              ? c.copyWith(
                  os: remoteOs.isNotEmpty ? remoteOs : c.os,
                  lastConnected: now,
                )
              : c)
          .toList(growable: false);
      _contacts = await StorageService.saveContacts(nextContacts);
    }
    _safeNotify();
  }

  Future<({bool ok, String? code})> saveContact(Contact contact, {String? originalId}) async {
    try {
      final duplicate = _contacts.any((c) => c.id == contact.id && c.id != originalId);
      if (duplicate) return (ok: false, code: 'duplicateContact');

      final existing = _contacts
          .where((c) => c.id == originalId || c.id == contact.id)
          .firstOrNull;
      final merged = contact.copyWith(
        lastConnected: existing?.lastConnected ?? contact.lastConnected,
        createdAt: existing?.createdAt ?? contact.createdAt,
      );
      final next = [
        merged,
        ..._contacts.where((c) => c.id != contact.id && c.id != originalId),
      ];
      _contacts = await StorageService.saveContacts(next);

      if (originalId != null && originalId != contact.id) {
        final migrated = <String, RecentEntry>{};
        for (final r in _recents) {
          final targetId = r.id == originalId ? contact.id : r.id;
          migrated[targetId] = RecentEntry(
            id: targetId,
            os: r.os,
            lastConnected: r.lastConnected,
          );
        }
        _recents = await StorageService.saveRecents(migrated.values.toList());
      }
      _safeNotify();
      return (ok: true, code: null);
    } catch (_) {
      return (ok: false, code: 'storageError');
    }
  }

  Future<({bool ok, String? code})> deleteContact(String id) async {
    try {
      final target = _contacts.where((c) => c.id == id).firstOrNull;
      if (target == null) return (ok: true, code: null);
      if (_trash.length >= maxTrash) return (ok: false, code: 'trashFull');

      final nextTrash = [
        target.copyWith(deletedAt: DateTime.now().millisecondsSinceEpoch),
        ..._trash.where((c) => c.id != id),
      ];
      _trash = await StorageService.saveTrash(nextTrash);
      _contacts = await StorageService.saveContacts(
        _contacts.where((c) => c.id != id).toList(growable: false),
      );
      _safeNotify();
      return (ok: true, code: null);
    } catch (_) {
      return (ok: false, code: 'storageError');
    }
  }

  Future<({bool ok, String? code})> restoreContact(String id) async {
    try {
      final target = _trash.where((c) => c.id == id).firstOrNull;
      if (target == null) return (ok: true, code: null);
      if (_contacts.any((c) => c.id == id)) {
        return (ok: false, code: 'duplicateContact');
      }
      _contacts = await StorageService.saveContacts([
        target.copyWith(clearDeletedAt: true),
        ..._contacts,
      ]);
      _trash = await StorageService.saveTrash(
        _trash.where((c) => c.id != id).toList(growable: false),
      );
      _safeNotify();
      return (ok: true, code: null);
    } catch (_) {
      return (ok: false, code: 'storageError');
    }
  }

  Future<void> deleteContactForever(String id) async {
    _trash = await StorageService.saveTrash(
      _trash.where((c) => c.id != id).toList(growable: false),
    );
    _safeNotify();
  }

  Future<void> emptyTrash() async {
    _trash = await StorageService.saveTrash([]);
    _safeNotify();
  }

  Future<void> toggleFavorite(String id) async {
    _contacts = await StorageService.saveContacts(
      _contacts
          .map((c) => c.id == id ? c.copyWith(favorite: !c.favorite) : c)
          .toList(growable: false),
    );
    _safeNotify();
  }

  Future<({bool ok, int added, int updated})> importContacts(List<Contact> imported) async {
    final map = <String, Contact>{for (final c in _contacts) c.id: c};
    var added = 0;
    var updated = 0;
    for (final item in imported) {
      final existing = map[item.id];
      if (existing != null) {
        map[item.id] = item.copyWith(
          createdAt: existing.createdAt,
          lastConnected: existing.lastConnected ?? item.lastConnected,
        );
        updated += 1;
      } else if (map.length < maxContacts) {
        map[item.id] = item;
        added += 1;
      }
    }
    _contacts = await StorageService.saveContacts(map.values.toList());
    _safeNotify();
    return (ok: added + updated > 0, added: added, updated: updated);
  }

  Future<void> _closePeer({bool keepLocalStream = false}) async {
    if (_hostControlEnabled) {
      unawaited(NativeBridge.disableRemoteInput());
    }
    _hostControlEnabled = false;
    _hostControlPending = false;
    _controlRequestPending = false;
    _remoteControlSupported = false;
    _remoteControlGranted = false;
    _remoteControlRequested = false;
    _remoteControlActive = false;

    final dc = _dataChannel;
    _dataChannel = null;
    if (dc != null) {
      try {
        await dc.close();
      } catch (_) {}
    }

    final pc = _peerConnection;
    _peerConnection = null;
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
    }

    if (!keepLocalStream) {
      final stream = _localStream;
      _localStream = null;
      if (stream != null) {
        for (final track in stream.getTracks()) {
          try {
            await track.stop();
          } catch (_) {}
        }
        try {
          await stream.dispose();
        } catch (_) {}
      }
      if (_renderersInitialized) {
        localRenderer.srcObject = null;
      }
      await NativeBridge.stopScreenShareService();
    }

    if (_renderersInitialized) {
      remoteRenderer.srcObject = null;
    }
    _remoteDescriptionSet = false;
    _pendingIce.clear();
    _incomingFile = null;
    _sendingFile = false;
    _dataChannelOpen = false;
    _rtcState = 'idle';
    _transfers.clear();
    _safeNotify();
  }

  void resetSession({bool notifyServer = true}) {
    _operationEpoch += 1;
    if (notifyServer) {
      _socket?.emit('leave-session');
    }
    _activePeerId = null;
    _joinedInfo = null;
    _capturePending = false;
    _pendingViewerId = null;
    _hostStarting = false;
    _joinStarting = false;
    _messages.clear();
    unawaited(_closePeer());
    _setMode(SessionMode.home);
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _remoteInputSub?.cancel();
    _disconnectSocket();
    unawaited(_closePeer());
    if (_renderersInitialized) {
      unawaited(remoteRenderer.dispose());
      unawaited(localRenderer.dispose());
    }
    unawaited(WakelockPlus.disable());
    super.dispose();
  }
}
