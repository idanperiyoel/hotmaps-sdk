/// AI-agent monitoring — report your chatbot / AI agent turns so HotMaps can
/// show what the USER did after each answer (asked again, rage-tapped, left,
/// asked for a human). METADATA ONLY: never pass the question or answer text —
/// only lengths, latency and ok/error. Same wire event as the web SDK
/// (`__hm_ai`, see docs/VISITOR_EVENTS_CONTRACT.md §AI).
///
/// ```dart
/// final turn = HotMaps.ai.ask(conversationId: id, length: q.length);
/// try { final r = await bot(q); turn.answer(length: r.length); }
/// catch (_) { turn.fail('timeout'); }
/// ```
library;

typedef HotMapsAiSink = void Function(String name, Map<String, Object?> props);

class HotMapsAi {
  HotMapsAi(this._sink, {int Function()? clock}) : _clock = clock ?? _now;

  static const eventName = '__hm_ai';
  static int _now() => DateTime.now().millisecondsSinceEpoch;
  static final _err = RegExp(r'[^A-Za-z0-9_.:-]');

  final HotMapsAiSink _sink;
  final int Function() _clock;
  final Map<String, _Conv> _convs = {};

  /// The user asked. [length] = question length in chars.
  HotMapsAiTurn ask({String? conversationId, int? length, String? agent}) {
    final st = _conv(conversationId);
    st.n += 1;
    st.askedAt = _clock();
    final n = st.n;
    final at = st.askedAt!;
    _send('ask', conversationId, n, agent, len: length);
    return HotMapsAiTurn._(this, conversationId, n, agent, at);
  }

  /// An answer without a turn handle (latency measured from the last [ask]).
  void answer({String? conversationId, int? length, bool ok = true, String? error, String? agent, int? latencyMs}) {
    final st = _conv(conversationId);
    final ms = latencyMs ?? (st.askedAt != null ? _clock() - st.askedAt! : null);
    _send('answer', conversationId, st.n, agent, ms: ms, ok: ok, error: error, len: length);
  }

  /// The user asked for a new answer ("regenerate" / "try again").
  void retry({String? conversationId, String? agent}) => _send('retry', conversationId, _conv(conversationId).n, agent);

  /// Thumbs up (true) / down (false) on the last answer.
  void feedback(bool up, {String? conversationId, String? agent}) =>
      _send('feedback', conversationId, _conv(conversationId).n, agent, rating: up ? 1 : -1);

  /// The user asked to talk to a human.
  void handoff({String? conversationId, String? agent}) => _send('handoff', conversationId, _conv(conversationId).n, agent);

  _Conv _conv(String? id) => _convs.putIfAbsent(id ?? '', _Conv.new);

  /// Builds ONLY the whitelisted metadata keys — there is no way to pass text.
  static Map<String, Object?> buildProps(String phase, String? c, int n, String? agent,
      {int? ms, bool? ok, String? error, int? len, int? rating}) {
    final p = <String, Object?>{'p': phase};
    if (c != null && c.isNotEmpty) p['c'] = c.length > 64 ? c.substring(0, 64) : c;
    if (n > 0) p['n'] = n;
    if (agent != null && agent.isNotEmpty) p['a'] = agent.length > 40 ? agent.substring(0, 40) : agent;
    if (ms != null) p['ms'] = ms.clamp(0, 3600000);
    String? e = error == null ? null : (error.length > 40 ? error.substring(0, 40) : error).replaceAll(_err, '_');
    if (e != null && e.isEmpty) e = null;
    if (phase == 'answer') p['ok'] = e != null ? false : (ok ?? true);
    if (e != null) p['e'] = e;
    if (len != null) p['len'] = len < 0 ? 0 : len;
    if (rating != null) p['r'] = rating;
    return p;
  }

  void _send(String phase, String? c, int n, String? agent, {int? ms, bool? ok, String? error, int? len, int? rating}) {
    try {
      _sink(eventName, buildProps(phase, c, n, agent, ms: ms, ok: ok, error: error, len: len, rating: rating));
    } catch (_) {/* never break the host chat */}
  }
}

/// One question/answer pair. Call [answer] or [fail] once; later calls are ignored.
class HotMapsAiTurn {
  HotMapsAiTurn._(this._ai, this._c, this._n, this._agent, this._askedAt);
  final HotMapsAi _ai;
  final String? _c;
  final int _n;
  final String? _agent;
  final int _askedAt;
  bool _done = false;

  /// The agent answered. [length] = answer length in chars (0 = empty answer).
  void answer({int? length, bool ok = true, String? error}) {
    if (_done) return;
    _done = true;
    _ai._send('answer', _c, _n, _agent, ms: _ai._clock() - _askedAt, ok: ok, error: error, len: length);
  }

  /// The agent failed (timeout, HTTP error, exception). [error] = a short machine code.
  void fail([String error = 'error']) => answer(ok: false, error: error);
}

class _Conv {
  int n = 0;
  int? askedAt;
}
