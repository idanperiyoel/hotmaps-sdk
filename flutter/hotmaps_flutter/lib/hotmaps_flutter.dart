/// HotMaps recorder for Flutter apps.
///
/// ```dart
/// Future<void> main() async {
///   await HotMaps.start('site_xxxxxxxxxxxxxxxx');
///   runApp(HotMapsRecorder(child: MyApp()));
/// }
/// // and in MaterialApp: navigatorObservers: [HotMaps.navigatorObserver]
/// ```
///
/// Records screens, taps, the screen itself (replay + LIVE), Flutter/Dart
/// errors, rage and dead taps, identity and funnel events — on Android, iOS,
/// Windows, macOS and Linux. It sends to the same HotMaps backend as the web
/// tracker and the native SDKs (POST /e/native, rrweb-shaped frames), so the
/// dashboard player, LIVE view, findings and funnels work unchanged.
///
/// Prime directive: invisible to the host app. Every hook is wrapped so the
/// recorder can never throw into the app; buffers are bounded; a frame is
/// taken only after Flutter actually painted something new; unsent data is
/// kept on disk (bounded) and sent later.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'src/ai.dart';
export 'src/ai.dart' show HotMapsAi, HotMapsAiTurn;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// QA records everything at once (your own test builds). PRODUCTION records
/// nothing until [HotMaps.setConsent] (true) and then shows a "recorded" badge.
enum HotMapsMode { qa, production }

class HotMapsOptions {
  const HotMapsOptions({
    this.mode = HotMapsMode.qa,
    this.screenCapture = true,
    this.captureInterval = const Duration(milliseconds: 1000),
    this.maxFrameWidthPx = 360,
    this.maxDiskBytes = 20 * 1024 * 1024,
    this.appName = 'flutter',
    this.mediaOnWifiOnly = true,
    this.recordingBadgeText = '● מוקלט',
    this.ingestUrl = 'https://ingest.hotmaps.doogree.co.il/e/native',
    this.liveBase = 'https://live.hotmaps.doogree.co.il',
  });

  final HotMapsMode mode;
  final bool screenCapture;
  final Duration captureInterval;
  final int maxFrameWidthPx;
  final int maxDiskBytes;
  /// Your package / bundle id (com.example.app). If the HotMaps project is
  /// locked to a package id, batches from any other name are dropped.
  final String appName;

  /// Screen media waits for Wi-Fi / an unmetered link (events always go). The
  /// project owner can instead allow a daily cellular budget remotely.
  final bool mediaOnWifiOnly;
  final String recordingBadgeText;
  final String ingestUrl;
  final String liveBase;
}

/// Public API.
class HotMaps {
  HotMaps._();
  static final _Recorder _r = _Recorder();

  static Future<void> start(String siteId, {HotMapsOptions options = const HotMapsOptions()}) =>
      _r.start(siteId, options);

  /// Associate this device with a stable customer id.
  static void identify(String uid, [Map<String, Object?>? traits]) => _r.guard(() => _r.identify(uid, traits));

  /// A good event: track('purchase', {'value': 99.9}).
  static void track(String name, [Map<String, Object?>? props]) => _r.guard(() => _r.track(name, props));

  /// AI-agent monitoring: `HotMaps.ai.ask(conversationId: id, length: q.length).answer(length: r.length)`.
  /// Metadata only — the question/answer text is never sent.
  static final HotMapsAi ai = HotMapsAi(track);

  /// visitor|interested|cart|checkout|purchase|returning
  static void stage(String name) => track('__hm_stage', {'stage': name.toLowerCase()});

  /// Report a failed HTTP call. status 0 = no response.
  static void networkError(String method, String url, int status, int durationMs) =>
      _r.guard(() => _r.networkError(method, url, status, durationMs));

  /// Report a caught error to see it next to the recording.
  static void reportError(Object error, [StackTrace? stack]) => _r.guard(() => _r.error(error.toString(), stack));

  /// Name the current screen yourself (apps that don't use Navigator routes).
  static void screen(String name) => _r.guard(() => _r.screen(name));

  /// PRODUCTION mode: the user accepted (or withdrew) the recording terms.
  static Future<void> setConsent(bool granted) => _r.setConsent(granted);

  static Future<void> flush() => _r.drain();

  /// Turn recording off (false) or back on (true) at runtime — e.g. a user
  /// setting. Off drops what is buffered in memory.
  static void setEnabled(bool enabled) => _r.guard(() => _r.setEnabled(enabled));

  static String get sessionId => _r.sid;

  /// Add to MaterialApp/CupertinoApp navigatorObservers to name screens.
  static NavigatorObserver get navigatorObserver => _r.navObserver;
}

/// Wrap your app (above MaterialApp) so its screen and taps can be recorded.
class HotMapsRecorder extends StatefulWidget {
  const HotMapsRecorder({super.key, required this.child});
  final Widget child;

  @override
  State<HotMapsRecorder> createState() => _HotMapsRecorderState();
}

class _HotMapsRecorderState extends State<HotMapsRecorder> {
  @override
  Widget build(BuildContext context) {
    final r = HotMaps._r;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => r.interacted(),
      onPointerMove: (_) => r.interacted(),
      onPointerSignal: (_) => r.interacted(),
      onPointerUp: (e) => r.guard(() => r.onTap(e.position, context)),
      child: Stack(
        textDirection: TextDirection.ltr,
        children: [
          RepaintBoundary(key: r.boundaryKey, child: widget.child),
          ValueListenableBuilder<bool>(
            valueListenable: r.badge,
            builder: (_, show, __) => !show
                ? const SizedBox.shrink()
                : Positioned(
                    top: 40,
                    right: 12,
                    child: IgnorePointer(
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          color: const Color(0xAAC81E1E),
                          child: Text(r.opts.recordingBadgeText,
                              style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 11)),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Never show [child] in the screen recording (painted over on the device).
class HotMapsMask extends StatefulWidget {
  const HotMapsMask({super.key, required this.child});
  final Widget child;

  @override
  State<HotMapsMask> createState() => _HotMapsMaskState();
}

class _HotMapsMaskState extends State<HotMapsMask> {
  final GlobalKey _k = GlobalKey();

  @override
  void initState() {
    super.initState();
    HotMaps._r.masks.add(_k);
  }

  @override
  void dispose() {
    HotMaps._r.masks.remove(_k);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: _k, child: widget.child);
}

// ---------------------------------------------------------------------------

class _Recorder with WidgetsBindingObserver {
  static const _sessionGap = Duration(minutes: 15);
  static const _liveInterval = Duration(milliseconds: 500);
  static const _maxEvents = 500;
  static const _maxMediaChars = 3 * 1024 * 1024;
  static const _deadTap = Duration(milliseconds: 1000);
  static const _rageWindowMs = 800;
  static const _rageRadius = 40.0;
  static const _version = '0.2.0';
  static const _gzipMin = 500; // below this the gzip envelope isn't worth it
  static const _killPingMs = 60000; // while remote-killed: one tiny config ping/min
  static const _idleGapMs = 6000; // touch mode: no interaction this long → pause frames
  static const _anrMs = 5000;
  static const _modeTouch = 0, _modeChange = 1, _modeAlways = 2;

  HotMapsOptions opts = const HotMapsOptions();
  final GlobalKey boundaryKey = GlobalKey();
  final Set<GlobalKey> masks = {};
  final ValueNotifier<bool> badge = ValueNotifier(false);
  late final NavigatorObserver navObserver = _NavObserver(this);

  bool _started = false;
  String _site = '';
  String vid = '';
  String sid = '';
  int _start = 0;
  int _lastActive = 0;
  int _lastSaved = 0;
  bool _consent = false;
  bool _firstScreen = true;
  String? _uid;
  String _screen = '/';
  bool _foreground = true;

  final Queue<Map<String, Object?>> _events = Queue();
  final Queue<Map<String, Object?>> _media = Queue();
  int _mediaChars = 0;
  Directory? _dir;
  int _spillSeq = 0;
  bool _draining = false;

  // capture
  bool _dirty = true;
  bool _busy = false;
  bool _needFull = true;
  int _lastFrameAt = 0;
  String? _lastSrc;
  Timer? _captureTimer;
  Duration _captureEvery = const Duration(seconds: 1);
  bool _liveOn = false;
  final List<List<num>> _recentTaps = [];
  bool _enabled = true;
  int _lastInteract = 0;

  // ---- remote config (x-hm-cfg on every /e/native flush) --------------------
  // The SERVER dials these for every installed app with no new release. The
  // defaults below are the behaviour when the project has no config.
  bool _cfgKill = false; // kill=1 → stop all capture now
  bool _cfgCap = true; // cap=0 → events only, no screen frames
  int _cfgSmp = 100; // smp → record the screen for only this % of sessions
  int _cfgFlushMs = 8000; // flush → upload interval
  int _cfgPollMs = 5000; // poll → LIVE status poll interval
  int _cfgCellKb = -1; // cellKB → daily cellular media budget (-1 = Wi-Fi only)
  int _cfgMode = _modeTouch; // mode → touch | change ("c") | always ("a")
  int _cfgIdleMs = _idleGapMs; // idleMs → touch-mode idle pause
  int _cfgCapMs = -1; // capMs → min ms between frames (-1 = options)
  int _cfgFpm = 0; // fpm → change/always frames-per-minute cap (0 = off)
  bool _screenThisSession = true;
  int _fpmStart = 0, _fpmCount = 0;
  int _cellDay = 0, _cellBytes = 0;
  int _lastKillPing = 0;
  bool _metered = false;
  int _meteredAt = 0;
  Timer? _flushTimer, _pollTimer;
  SendPort? _watchdog;

  bool get _recording => _started && _enabled && !_cfgKill && (opts.mode == HotMapsMode.qa || _consent);
  bool get _screenAllowed => _recording && opts.screenCapture && _cfgCap && _screenThisSession;
  int get _now => DateTime.now().millisecondsSinceEpoch;

  void guard(void Function() f) {
    try {
      f();
    } catch (e) {
      if (kDebugMode) debugPrint('[HotMaps] swallowed: $e');
    }
  }

  Future<void> start(String siteId, HotMapsOptions o) async {
    if (_started) return;
    try {
      WidgetsFlutterBinding.ensureInitialized();
      _site = siteId;
      opts = o;
      _captureEvery = o.captureInterval;
      final base = await getApplicationSupportDirectory();
      _dir = Directory('${base.path}${Platform.pathSeparator}hotmaps')..createSync(recursive: true);
      _loadState();
      _started = true;
      _resumeOrRotate();
      badge.value = opts.mode == HotMapsMode.production && _consent;
      WidgetsBinding.instance.addObserver(this);
      SchedulerBinding.instance.addPersistentFrameCallback((_) {
        _dirty = true;
        _lastFrameAt = _now;
      });
      _hookErrors();
      _lastInteract = _now;
      if (opts.screenCapture) _restartCapture();
      // Self-rescheduling so a server-dialed interval takes effect with no release.
      _scheduleFlush();
      _schedulePoll();
      _startWatchdog();
    } catch (e) {
      if (kDebugMode) debugPrint('[HotMaps] start failed: $e');
    }
  }

  void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(Duration(milliseconds: _cfgFlushMs), () async {
      await drain();
      if (_started) _scheduleFlush();
    });
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer(Duration(milliseconds: _cfgPollMs), () async {
      await _pollLive();
      if (_started) _schedulePoll();
    });
  }

  void interacted() => _lastInteract = _now;

  void setEnabled(bool on) {
    _enabled = on;
    if (!on) {
      _events.clear();
      _media.clear();
      _mediaChars = 0;
    }
  }

  // Per-session screen-sampling roll — stable for the session's lifetime.
  void _rollSampling() {
    _screenThisSession = _cfgSmp >= 100 || (int.parse(_hash(sid), radix: 16) % 100) < _cfgSmp;
  }

  // ---- state ---------------------------------------------------------------

  File get _stateFile => File('${_dir!.path}${Platform.pathSeparator}state.json');

  void _loadState() {
    try {
      final m = jsonDecode(_stateFile.readAsStringSync()) as Map<String, dynamic>;
      vid = (m['vid'] as String?) ?? '';
      sid = (m['sid'] as String?) ?? '';
      _start = (m['start'] as int?) ?? 0;
      _lastActive = (m['active'] as int?) ?? 0;
      _consent = (m['consent'] as bool?) ?? false;
    } catch (_) {}
    if (vid.isEmpty) vid = _uuid();
  }

  void _saveState() {
    try {
      _stateFile.writeAsStringSync(jsonEncode(
          {'vid': vid, 'sid': sid, 'start': _start, 'active': _lastActive, 'consent': _consent}));
      _lastSaved = _now;
    } catch (_) {}
  }

  void _touch() {
    _lastActive = _now;
    if (_lastActive - _lastSaved > 5000) _saveState();
  }

  // Continue the stored session if the user was active < 15 min ago (even after
  // the app was killed), else start a new one.
  void _resumeOrRotate() {
    final now = _now;
    if (sid.isNotEmpty && now - _lastActive < _sessionGap.inMilliseconds) {
      if (_firstScreen && _lastActive != 0 && _start != 0) _firstScreen = false;
      _rollSampling();
      return;
    }
    if (sid.isNotEmpty) {
      final tails = _takeAll();
      for (final t in tails) {
        _sendOrSpill(t.$1, t.$2);
      }
    }
    sid = _uuid();
    _start = now;
    _lastActive = now;
    _firstScreen = true;
    _needFull = true;
    _rollSampling();
    _saveState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    guard(() {
      if (s == AppLifecycleState.resumed) {
        _foreground = true;
        _resumeOrRotate();
        _needFull = true;
        _dirty = true;
        _lastInteract = _now;
      } else if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
        _foreground = false;
        _saveState();
        drain();
      }
    });
  }

  Future<void> setConsent(bool granted) async {
    _consent = granted;
    if (!granted) {
      _events.clear();
      _media.clear();
      _mediaChars = 0;
    }
    badge.value = opts.mode == HotMapsMode.production && granted;
    _saveState();
  }

  // ---- events --------------------------------------------------------------

  Map<String, Object?> _ev(String t) => {'t': t, 'ts': _now - _start};

  void _enqueue(Map<String, Object?> e) {
    _events.addLast(e);
    while (_events.length > _maxEvents) {
      _events.removeFirst();
    }
    _touch();
    _lastInteract = _now;
    if (_events.length >= 128) drain();
  }

  ({int w, int h}) _viewDp() {
    final v = ui.PlatformDispatcher.instance.views.first;
    return (w: (v.physicalSize.width / v.devicePixelRatio).round(), h: (v.physicalSize.height / v.devicePixelRatio).round());
  }

  void screen(String name) {
    if (!_recording) return;
    _screen = '/${name.replaceFirst(RegExp(r'^/+'), '')}';
    final d = _viewDp();
    final e = _ev('pv')
      ..addAll({
        'url': _screen, 'title': name, 'pathname': _screen, 'pageHash': _hash(_screen),
        'vw': d.w, 'vh': d.h, 'dw': d.w, 'dh': d.h,
        'ua': 'HotMaps-Flutter/$_version (${Platform.operatingSystem} ${Platform.operatingSystemVersion})',
      });
    if (_firstScreen) {
      e['first'] = true;
      _firstScreen = false;
    }
    _enqueue(e);
    _needFull = true;
    _dirty = true;
  }

  void identify(String uid, Map<String, Object?>? traits) {
    if (!_recording) return;
    _uid = uid;
    _enqueue(_ev('id')..addAll({'uid': uid, if (traits != null) 'traits': traits}));
  }

  void track(String name, Map<String, Object?>? props) {
    if (!_recording) return;
    _enqueue(_ev('ev')..addAll({'name': name, if (props != null) 'props': props}));
  }

  void networkError(String method, String url, int status, int durationMs) {
    if (!_recording) return;
    _enqueue(_ev('net')
      ..addAll({
        'method': method.toUpperCase(), 'url': url.split('?').first, 'status': status,
        'durationMs': durationMs, 'kind': 'fetch',
      }));
  }

  void error(String message, StackTrace? st) {
    if (!_recording) return;
    final m = message.length > 500 ? message.substring(0, 500) : message;
    final s = st?.toString();
    _enqueue(_ev('err')
      ..addAll({
        'kind': 'error', 'message': m,
        if (s != null) 'stack': s.length > 2000 ? s.substring(0, 2000) : s,
        'source': _screen,
      }));
    // The app may be about to die — keep a copy on disk right away.
    for (final t in _takeAll()) {
      _spill(t.$1, t.$2);
    }
  }

  void _hookErrors() {
    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      guard(() => error('Flutter error: ${details.exceptionAsString()}', details.stack));
      prevFlutter?.call(details);
    };
    final prevPlatform = ui.PlatformDispatcher.instance.onError;
    ui.PlatformDispatcher.instance.onError = (e, st) {
      guard(() => error('Uncaught: $e', st));
      return prevPlatform?.call(e, st) ?? false;
    };
  }

  // ---- taps: click + rage + dead -------------------------------------------

  void onTap(Offset pos, BuildContext ctx) {
    if (!_recording) return;
    final d = _viewDp();
    final x = pos.dx.round(), y = pos.dy.round();
    final info = _describe(pos, ctx);
    _enqueue(_ev('c')
      ..addAll({'x': x, 'y': y, 'px': x, 'py': y, 'vw': d.w, 'vh': d.h, 'dw': d.w, 'dh': d.h, ...info.json}));
    if (_screenAllowed) _enqueueMedia(_Rr.tap(x, y, _now), 200);
    final now = _now;
    _rage(now, x, y, info);
    if (info.looksTappable) {
      Timer(_deadTap, () {
        guard(() {
          if (_lastFrameAt < now + 16) {
            _enqueue({'t': 'dead', 'ts': now - _start, 'x': x, 'y': y, ...info.json});
          }
        });
      });
    }
  }

  _Target _describe(Offset pos, BuildContext ctx) {
    try {
      final result = HitTestResult();
      WidgetsBinding.instance.hitTestInView(result, pos, View.of(ctx).viewId);
      String? txt;
      String tag = 'other';
      var tappable = false;
      for (final entry in result.path) {
        final t = entry.target;
        if (t is RenderEditable) {
          tag = 'input';
          tappable = true;
          txt = null;
          break;
        }
        if (t is RenderParagraph && txt == null) {
          txt = t.text.toPlainText();
          tag = 'text';
          tappable = true;
        } else if (t is RenderImage && !tappable) {
          tag = 'image';
          tappable = true;
        }
      }
      // Plain (non-interactive) Text only joins the hit-test path when the
      // finger lands exactly on a glyph — so look it up by position instead.
      // Exactly the case we care about: text that looks tappable but isn't.
      if (!tappable) {
        final found = _visualAt(pos);
        if (found is RenderParagraph) {
          txt = found.text.toPlainText();
          tag = 'text';
          tappable = true;
        } else if (found is RenderImage) {
          tag = 'image';
          tappable = true;
        }
      }
      txt = txt?.trim();
      if (txt != null && txt.length > 40) txt = txt.substring(0, 40);
      return _Target(tag, txt, tappable);
    } catch (_) {
      return const _Target('other', null, false);
    }
  }

  /// The deepest Text/Image whose on-screen box contains [pos] (global, logical).
  RenderObject? _visualAt(Offset pos) {
    final root = boundaryKey.currentContext?.findRenderObject();
    if (root == null) return null;
    RenderObject? best;
    var budget = 5000;
    void walk(RenderObject o) {
      if (--budget < 0) return;
      if (o is RenderBox && o.hasSize && o.attached) {
        try {
          final r = o.localToGlobal(Offset.zero) & o.size;
          if (!r.contains(pos)) return; // children of a box lie inside it
          if (o is RenderParagraph || o is RenderImage) best = o;
        } catch (_) {
          return;
        }
      }
      o.visitChildren(walk);
    }
    root.visitChildren(walk);
    return best;
  }

  void _rage(int now, int x, int y, _Target info) {
    _recentTaps.removeWhere((t) => now - t[0] > _rageWindowMs);
    _recentTaps.add([now, x, y]);
    final near = _recentTaps.where((t) => math.sqrt(math.pow(t[1] - x, 2) + math.pow(t[2] - y, 2)) <= _rageRadius).toList();
    if (near.length >= 3) {
      _enqueue({
        't': 'rage', 'ts': near.first[0].toInt() - _start, 'endTs': now - _start, 'count': near.length,
        'x': x, 'y': y, ...info.json,
      });
      _recentTaps.clear();
    }
  }

  // ---- screen frames -------------------------------------------------------

  Duration get _resolvedInterval => _liveOn
      ? _liveInterval
      : (_cfgCapMs > 0 ? Duration(milliseconds: _cfgCapMs) : opts.captureInterval);

  void _restartCapture() {
    _captureEvery = _resolvedInterval;
    _captureTimer?.cancel();
    _captureTimer = Timer.periodic(_captureEvery, (_) => _tick());
  }

  Future<void> _tick() async {
    if (!_screenAllowed || !_foreground || _busy) return;
    // In Flutter every visible change is a repaint, so "change" and "always"
    // both capture on every repaint (identical frames are still dropped).
    if (!_dirty && !_needFull) return;
    // TOUCH mode (default): the user hasn't touched or navigated for the idle
    // gap → pause frames (the screen is just sitting there). Any touch resumes.
    // CHANGE/ALWAYS never idle-pause, so a screen that updates by itself (a new
    // order, a push banner) is still caught. LIVE is never paused.
    if (_cfgMode == _modeTouch && !_liveOn && _now - _lastInteract > _cfgIdleMs) return;
    final ctx = boundaryKey.currentContext;
    if (ctx == null) return;
    final ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
    _dirty = false;
    _busy = true;
    try {
      final size = ro.size;
      final ratio = math.min(1.0, opts.maxFrameWidthPx / size.width);
      var img = await ro.toImage(pixelRatio: ratio);
      final rects = _maskRects(ro);
      if (rects.isNotEmpty) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        c.drawImage(img, Offset.zero, Paint());
        final black = Paint()..color = const Color(0xFF000000);
        for (final r in rects) {
          c.drawRect(Rect.fromLTRB(r.left * ratio, r.top * ratio, r.right * ratio + 1, r.bottom * ratio + 1), black);
        }
        final masked = await rec.endRecording().toImage(img.width, img.height);
        img.dispose();
        img = masked;
      }
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bytes == null) return;
      final src = 'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}';
      if (src == _lastSrc && !_needFull) return; // nothing visibly changed
      _lastSrc = src;
      _onFrame(src, size.width.round(), size.height.round());
    } catch (_) {
      // never surface
    } finally {
      _busy = false;
    }
  }

  /// Masked regions in the boundary's coordinates: HotMapsMask widgets and every
  /// obscured (password) text field.
  List<Rect> _maskRects(RenderRepaintBoundary root) {
    final out = <Rect>[];
    for (final k in masks) {
      final ro = k.currentContext?.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final o = ro.localToGlobal(Offset.zero, ancestor: root);
        out.add(o & ro.size);
      }
    }
    var budget = 5000;
    void walk(RenderObject o) {
      if (--budget < 0) return;
      if (o is RenderEditable && o.obscureText && o.attached && o.hasSize) {
        final p = o.localToGlobal(Offset.zero, ancestor: root);
        out.add(p & o.size);
        return;
      }
      o.visitChildren(walk);
    }
    root.visitChildren(walk);
    return out;
  }

  void _onFrame(String src, int w, int h) {
    if (!_screenAllowed) return;
    final now = _now;
    // Frames-per-minute cap (CHANGE/ALWAYS): an endless animation (a clock, a
    // spinner) can't flood uploads. LIVE viewing is never throttled.
    if (!_liveOn && _cfgFpm > 0 && _cfgMode != _modeTouch) {
      if (now - _fpmStart >= 60000) {
        _fpmStart = now;
        _fpmCount = 0;
      }
      if (_fpmCount >= _cfgFpm && !_needFull) return;
      _fpmCount++;
    }
    final List<Map<String, Object?>> rr;
    if (_needFull) {
      _needFull = false;
      rr = [_Rr.meta('app://${opts.appName}$_screen', w, h, now), _Rr.full(src, w, h, now)];
    } else {
      rr = [_Rr.frame(src, now)];
    }
    _enqueueMedia(rr, src.length);
  }

  void _enqueueMedia(List<Map<String, Object?>> rr, int chars) {
    _media.addLast({'t': 'rr', 'ts': _now - _start, 'events': rr});
    _mediaChars += chars;
    _touch();
    if (_liveOn) _post('${_liveUrl()}/publish', jsonEncode({'events': rr}));
    if (_mediaChars >= _maxMediaChars) drain();
  }

  // ---- LIVE (nothing streams unless someone is watching) --------------------

  String _liveUrl() => '${opts.liveBase}/sites/$_site/sessions/$sid/live';

  Future<void> _pollLive() async {
    if (!_screenAllowed || !_foreground) {
      _setLive(false);
      return;
    }
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 5);
      final req = await c.getUrl(Uri.parse('${_liveUrl()}/status'));
      final res = await req.close().timeout(const Duration(seconds: 5));
      final body = await res.transform(utf8.decoder).join();
      c.close();
      final viewers = (jsonDecode(body) as Map<String, dynamic>)['viewers'];
      _setLive(viewers is num && viewers > 0);
    } catch (_) {
      _setLive(false);
    }
  }

  void _setLive(bool on) {
    if (on == _liveOn) return;
    _liveOn = on;
    if (on) {
      _needFull = true; // the viewer sees the screen at once
      _dirty = true;
    }
    if (opts.screenCapture && _started) _restartCapture();
  }

  // ---- buffer → drain → (send | disk) ---------------------------------------

  String _body(List<Map<String, Object?>> list) => jsonEncode({
        's': _site, 'sid': sid, 'vid': vid, 'pathname': _screen, 'pageHash': _hash(_screen),
        'start': _start, 'app': 'app://${opts.appName}', if (_uid != null) 'uid': _uid, 'events': list,
      });

  List<(String, String)> _takeAll() {
    final out = <(String, String)>[];
    if (_events.isNotEmpty) {
      out.add(('e', _body(_events.toList())));
      _events.clear();
    }
    if (_media.isNotEmpty) {
      out.add(('m', _body(_media.toList())));
      _media.clear();
      _mediaChars = 0;
    }
    return out;
  }

  Future<void> drain() async {
    if (!_started || _draining) return;
    _draining = true;
    try {
      for (final t in _takeAll()) {
        await _sendOrSpill(t.$1, t.$2);
      }
      // Catch up on anything left from before (offline, crash, freeze report,
      // media waiting for Wi-Fi).
      final dir = _spillDir();
      if (dir != null) {
        final media = await _mediaAllowed();
        final files = dir
            .listSync()
            .whereType<File>()
            .where((f) => media || f.path.endsWith('-e.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files.take(8)) {
          final body = f.readAsStringSync();
          final ok = await _post(opts.ingestUrl, body);
          if (!ok) break;
          if (f.path.endsWith('-m.json')) await _countCell(body.length);
          f.deleteSync();
        }
      }
      await _killHeartbeat();
    } catch (_) {
    } finally {
      _draining = false;
    }
  }

  // Under a remote kill nothing is captured, so nothing is posted and the SDK
  // would never hear an UN-kill. While killed and in the foreground, send one
  // tiny empty batch per minute purely to re-read x-hm-cfg (the server stores
  // nothing on the kill path).
  Future<void> _killHeartbeat() async {
    if (!_cfgKill || !_foreground || _now - _lastKillPing < _killPingMs) return;
    _lastKillPing = _now;
    await _post(opts.ingestUrl, _body(const []));
  }

  Future<void> _sendOrSpill(String kind, String body) async {
    if (kind == 'e' || await _mediaAllowed()) {
      if (await _post(opts.ingestUrl, body)) {
        if (kind == 'm') await _countCell(body.length);
        return;
      }
    }
    _spill(kind, body);
  }

  // ---- network: Wi-Fi vs cellular ------------------------------------------
  // No plugin needed: on phones, a Wi-Fi/Ethernet interface (wlan*, en*, eth*)
  // with an address means an unmetered link; only cellular ones (rmnet*,
  // ccmni*, pdp_ip*) means metered. Desktop is never metered. Cached 10s.
  Future<bool> _isMetered() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return false;
    if (_now - _meteredAt < 10000) return _metered;
    try {
      final ifs = await NetworkInterface.list(includeLoopback: false);
      final names = ifs.map((i) => i.name.toLowerCase());
      _metered = !names.any((n) => n.startsWith('wlan') || n.startsWith('en') || n.startsWith('eth'));
    } catch (_) {
      _metered = true; // unknown → assume metered (never spend the user's data plan by mistake)
    }
    _meteredAt = _now;
    return _metered;
  }

  // LIVE always flows; Wi-Fi always flows; on cellular: the owner's daily
  // budget if one is set remotely, else the mediaOnWifiOnly option.
  Future<bool> _mediaAllowed() async {
    if (_liveOn) return true;
    if (!await _isMetered()) return true;
    if (_cfgCellKb >= 0) {
      _rollCellDay();
      return _cellBytes < _cfgCellKb * 1024;
    }
    return !opts.mediaOnWifiOnly;
  }

  Future<void> _countCell(int bytes) async {
    if (!await _isMetered()) return;
    _rollCellDay();
    _cellBytes += bytes;
  }

  void _rollCellDay() {
    final day = _now ~/ 86400000;
    if (day != _cellDay) {
      _cellDay = day;
      _cellBytes = 0;
    }
  }

  Directory? _spillDir() {
    final d = _dir;
    if (d == null) return null;
    final s = Directory('${d.path}${Platform.pathSeparator}spill');
    if (!s.existsSync()) s.createSync(recursive: true);
    return s;
  }

  // Bounded: when over the cap, the OLDEST local unsent batch is dropped (only
  // the device's own copy — nothing on the server is ever touched).
  void _spill(String kind, String body) {
    try {
      final dir = _spillDir();
      if (dir == null) return;
      final name = '${_now.toString().padLeft(15, '0')}-${(_spillSeq++).toString().padLeft(6, '0')}-$kind.json';
      File('${dir.path}${Platform.pathSeparator}$name').writeAsStringSync(body);
      final files = dir.listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path));
      var total = files.fold<int>(0, (s, f) => s + f.lengthSync());
      for (final f in files) {
        if (total <= opts.maxDiskBytes) break;
        total -= f.lengthSync();
        f.deleteSync();
      }
    } catch (_) {}
  }

  // Gzip on the wire to INGEST (the server gunzips Content-Encoding: gzip). The
  // /e/native response carries x-hm-cfg — the remote control plane — read on
  // every ingest post; absent = back to the SDK defaults.
  Future<bool> _post(String url, String body) async {
    try {
      final isIngest = url == opts.ingestUrl;
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await c.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      final raw = utf8.encode(body);
      if (isIngest && raw.length >= _gzipMin) {
        req.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
        req.add(gzip.encode(raw));
      } else {
        req.add(raw);
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
      c.close();
      if (isIngest) guard(() => _applyCfg(res.headers.value('x-hm-cfg')));
      final s = res.statusCode;
      return (s >= 200 && s < 300) || s == 400 || s == 413; // 4xx won't ever be accepted — don't retry forever
    } catch (_) {
      return false;
    }
  }

  // Apply x-hm-cfg: compact JSON {kill,cap,smp,flush,poll,cellKB,mode,idleMs,capMs,fpm}.
  void _applyCfg(String? header) {
    Map<String, dynamic> o = const {};
    if (header != null && header.trim().isNotEmpty) {
      try {
        o = jsonDecode(header) as Map<String, dynamic>;
      } catch (_) {
        return;
      }
    }
    int num0(String k, int d, int lo, int hi) {
      final v = o[k];
      return v is num ? v.toInt().clamp(lo, hi) : d;
    }

    final oldSmp = _cfgSmp, oldCap = _cfgCapMs, oldFlush = _cfgFlushMs, oldPoll = _cfgPollMs;
    _cfgKill = o['kill'] == 1;
    _cfgCap = o['cap'] != 0;
    _cfgSmp = num0('smp', 100, 0, 100);
    _cfgFlushMs = num0('flush', 8000, 1000, 600000);
    _cfgPollMs = num0('poll', 5000, 2000, 600000);
    _cfgCellKb = o['cellKB'] is num ? (o['cellKB'] as num).toInt() : -1;
    _cfgMode = switch (o['mode']) { 'c' => _modeChange, 'a' => _modeAlways, _ => _modeTouch };
    _cfgIdleMs = num0('idleMs', _idleGapMs, 500, 3600000);
    _cfgCapMs = o['capMs'] is num ? (o['capMs'] as num).toInt().clamp(200, 60000) : -1;
    _cfgFpm = num0('fpm', 0, 0, 600);
    if (_cfgSmp != oldSmp) _rollSampling();
    if (_cfgCapMs != oldCap && opts.screenCapture) _restartCapture();
    if (_cfgFlushMs != oldFlush) _scheduleFlush();
    if (_cfgPollMs != oldPoll) _schedulePoll();
    if (_cfgKill) _setLive(false);
  }

  // ---- freeze (ANR) watchdog ------------------------------------------------
  // A frozen UI isolate can't report itself, so a second isolate watches a 1s
  // heartbeat. No heartbeat for 5s while in the foreground = a freeze: the
  // watchdog writes the report straight to the disk queue, so it is sent when
  // the app recovers — or on the next launch if the user had to kill it.
  // (Dart can't sample a frozen isolate's stack; the report says where — the
  // screen — and for how long.)
  void _startWatchdog() {
    final dir = _spillDir();
    if (dir == null) return;
    final back = ReceivePort();
    Isolate.spawn(_watchdogMain, [back.sendPort, dir.path, _anrMs], errorsAreFatal: false).then((_) async {
      _watchdog = await back.first as SendPort;
      Timer.periodic(const Duration(seconds: 1), (_) {
        guard(() => _watchdog?.send({
              'hb': _now,
              'fg': _foreground && _recording,
              'ctx': {
                's': _site, 'sid': sid, 'vid': vid, 'pathname': _screen, 'pageHash': _hash(_screen),
                'start': _start, 'app': 'app://${opts.appName}', if (_uid != null) 'uid': _uid,
              },
            }));
      });
    }).catchError((Object _) {});
  }

  // ---- helpers --------------------------------------------------------------

  static String _hash(String s) {
    var h = 5381;
    for (final c in s.codeUnits) {
      h = ((h * 33) ^ c) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  static String _uuid() {
    final r = math.Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hx(int i) => b[i].toRadixString(16).padLeft(2, '0');
    final s = List.generate(16, hx).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }
}

class _Target {
  const _Target(this.tag, this.txt, this.looksTappable);
  final String tag;
  final String? txt;
  final bool looksTappable;
  Map<String, Object?> get json => {'tag': tag, 'sel': tag, if (txt != null && txt!.isNotEmpty) 'txt': txt};
}

class _NavObserver extends NavigatorObserver {
  _NavObserver(this.r);
  final _Recorder r;

  void _named(Route<dynamic>? route) {
    if (route is! PageRoute) return; // dialogs/sheets are not screens
    final n = route.settings.name;
    r.guard(() => r.screen((n == null || n.isEmpty || n == '/') ? (n == '/' ? 'home' : route.runtimeType.toString()) : n));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _named(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _named(previousRoute);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _named(newRoute);
}

/// rrweb-shaped frames — the same format the web tracker and the Android SDK
/// produce, so the dashboard player and LIVE relay need nothing new. A screen
/// is a one-element page (`<body><img src=frame></body>`); node ids are fixed.
class _Rr {
  static const imgId = 6;

  static Map<String, Object?> meta(String href, int w, int h, int at) =>
      {'type': 4, 'timestamp': at, 'data': {'href': href, 'width': w, 'height': h}};

  static Map<String, Object?> full(String src, int w, int h, int at) {
    Map<String, Object?> el(String tag, int id, Map<String, Object?> attrs, [List<Object?> kids = const []]) =>
        {'type': 2, 'tagName': tag, 'attributes': attrs, 'childNodes': kids, 'id': id};
    final img = el('img', imgId, {'src': src, 'style': 'display:block;width:${w}px;height:${h}px'});
    final body = el('body', 5, {'style': 'margin:0;background:#111;overflow:hidden'}, [img]);
    final html = el('html', 3, {}, [el('head', 4, {}), body]);
    final doctype = {'type': 1, 'name': 'html', 'publicId': '', 'systemId': '', 'id': 2};
    return {
      'type': 2,
      'timestamp': at,
      'data': {
        'node': {'type': 0, 'childNodes': [doctype, html], 'id': 1},
        'initialOffset': {'left': 0, 'top': 0},
      },
    };
  }

  static Map<String, Object?> frame(String src, int at) => {
        'type': 3,
        'timestamp': at,
        'data': {
          'source': 0, 'texts': [], 'removes': [], 'adds': [],
          'attributes': [
            {'id': imgId, 'attributes': {'src': src}}
          ],
        },
      };

  static List<Map<String, Object?>> tap(int x, int y, int at) => [
        {
          'type': 3, 'timestamp': at,
          'data': {'source': 1, 'positions': [{'x': x, 'y': y, 'id': imgId, 'timeOffset': 0}]},
        },
        {'type': 3, 'timestamp': at, 'data': {'source': 2, 'type': 2, 'id': imgId, 'x': x, 'y': y}},
      ];
}

/// Runs in its own isolate. See _Recorder._startWatchdog.
@pragma('vm:entry-point')
void _watchdogMain(List<Object?> args) {
  final back = args[0] as SendPort;
  final dir = args[1] as String;
  final anrMs = args[2] as int;
  final rp = ReceivePort();
  back.send(rp.sendPort);
  var lastHb = 0;
  var fg = false;
  var reported = false;
  Map<String, Object?> ctx = const {};
  var lastTick = DateTime.now().millisecondsSinceEpoch;
  rp.listen((m) {
    if (m is! Map) return;
    lastHb = (m['hb'] as int?) ?? lastHb;
    fg = (m['fg'] as bool?) ?? false;
    final c = m['ctx'];
    if (c is Map) ctx = Map<String, Object?>.from(c);
    reported = false; // the UI isolate is alive again
  });
  Timer.periodic(const Duration(seconds: 1), (_) {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // If THIS isolate was itself suspended (app in background), the gap is
      // not a freeze — re-baseline.
      if (now - lastTick > 3000) lastHb = now;
      lastTick = now;
      if (!fg || lastHb == 0 || reported || now - lastHb < anrMs) return;
      reported = true;
      final start = (ctx['start'] as int?) ?? now;
      final screen = (ctx['pathname'] as String?) ?? '/';
      final body = jsonEncode({
        ...ctx,
        'events': [
          {
            't': 'err', 'ts': lastHb - start, 'kind': 'error',
            'message': 'ANR: app frozen ≥${anrMs ~/ 1000}s on $screen',
            'stack': 'Flutter UI isolate unresponsive for ≥${anrMs ~/ 1000}s (Dart cannot sample a frozen isolate)',
            'source': 'main',
          }
        ],
      });
      File('$dir${Platform.pathSeparator}${now.toString().padLeft(15, '0')}-anr000-e.json').writeAsStringSync(body);
    } catch (_) {}
  });
}
