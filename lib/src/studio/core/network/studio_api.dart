import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart'
    show SessionInterceptor, buildSessionDio, dioProvider;
import '../../../core/offline/offline_queue.dart';
import '../../../core/session/session_manager.dart';
import '../../../shared/app_update/app_identity_interceptor.dart';
import '../../data/api/studio_api_endpoints.dart';
import '../../data/fake/fake_studio_api.dart';
import '../../data/models/studio_models.dart' show MeProfile;
import '../../data/studio_error.dart';
import '../../data/studio_file.dart';
import '../../features/session/state/studio_session_notifier.dart'
    show studioSessionProvider;
import '../config/studio_config.dart';

export '../../data/api/studio_api_base.dart' show newRequestId;
export '../../data/studio_error.dart';

/// Frappe method prefix for every Studio endpoint.
const studioMethodPrefix = 'jarz_social.api.studio.';

/// The one door every Studio repository calls through: one typed method per
/// endpoint (generated, see `data/api/`), all built on [call]. Implemented by
/// [DioStudioApi] and the fake.
abstract class StudioApi extends StudioApiEndpoints {
  final _writes = StreamController<String>.broadcast();

  /// `group.fn` of every call that went through without an error, in order.
  /// The app listens in one place (`studioWriteRefreshProvider`) and refreshes
  /// what that write changes; no screen does it itself.
  Stream<String> get writes => _writes.stream;

  /// Like [call], with its own send / receive timeouts for the few calls that
  /// legitimately take long (the assistant's model calls). The default
  /// implementation ignores the timeouts; [DioStudioApi] applies them to that
  /// one request only. Other Studio calls keep the Dio's defaults.
  Future<dynamic> callWith(
    String method, {
    Map<String, dynamic>? params,
    bool get = false,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) => call(method, params: params, get: get);

  /// The bytes of one Studio Media file, read from the Studio's own address
  /// (`share.file`), because the browser cannot read a CloudFront or S3 object
  /// from another origin. Not part of contract 1.13 (extension group).
  Future<StudioFile> fileBytes(String mediaId) =>
      throw UnsupportedError('fileBytes');

  /// Called by an implementation after a call succeeded.
  void announceCall(String method) {
    final key = method.startsWith(studioMethodPrefix)
        ? method.substring(studioMethodPrefix.length)
        : method;
    if (!_writes.isClosed) _writes.add(key);
  }
}

/// Real client: whitelisted Frappe methods go to `/api/method/<method>`
/// (POST, or GET for pure reads), the `message` envelope is unwrapped and every
/// failure becomes a [StudioError].
class DioStudioApi extends StudioApi {
  DioStudioApi(
    this._dio, {
    this.retryDelay = const Duration(milliseconds: 1500),
    this.onDeadSession,
  });

  final Dio _dio;

  /// Called when a call (other than `session.me`, which the session notifier
  /// handles itself) found the session dead. The app uses it to offer the
  /// fingerprint sign-in; the call still fails with [StudioUnauthenticated].
  final void Function()? onDeadSession;

  /// Wait before the one automatic retry of a read that got a 502, 503 or 504.
  final Duration retryDelay;

  /// Frappe CSRF token from `session.me` (contract 1.5). Sent as
  /// `X-Frappe-CSRF-Token` on every POST while it is non-null.
  String? _csrfToken;

  /// Test hook: the token currently held.
  String? get csrfToken => _csrfToken;

  @override
  Future<MeProfile> sessionMe() async {
    final me = await super.sessionMe();
    _csrfToken = me.csrfToken;
    return me;
  }

  @override
  Future<dynamic> call(
    String method, {
    Map<String, dynamic>? params,
    bool get = false,
  }) => callWith(method, params: params, get: get);

  @override
  Future<dynamic> callWith(
    String method, {
    Map<String, dynamic>? params,
    bool get = false,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) async {
    final wire = <String, dynamic>{
      // Lists and objects travel as JSON strings, like materials_repository.
      for (final e in (params ?? const <String, dynamic>{}).entries)
        e.key: (e.value is Map || e.value is List)
            ? jsonEncode(e.value)
            : e.value,
    };
    try {
      Response<dynamic> response;
      try {
        response = await _send(method, wire, get, sendTimeout, receiveTimeout);
      } on DioException catch (e) {
        if (get && _isGatewayError(e)) {
          // A read behind a restarting or overloaded server: one quiet retry.
          await Future<void>.delayed(retryDelay);
          response = await _send(
            method,
            wire,
            get,
            sendTimeout,
            receiveTimeout,
          );
        } else if (!get && _isCsrfError(e)) {
          // A stale CSRF token: fetch a fresh one and send the request once more.
          await sessionMe();
          response = await _send(
            method,
            wire,
            get,
            sendTimeout,
            receiveTimeout,
          );
        } else {
          rethrow;
        }
      }
      final data = response.data;
      if (!get) announceCall(method);
      if (data is Map && data.containsKey('message')) return data['message'];
      return data;
    } on DioException catch (e) {
      final error = _toStudioError(e);
      if (error.deadSession && !method.endsWith('session.me')) {
        onDeadSession?.call();
      }
      throw error;
    }
  }

  @override
  Future<StudioFile> fileBytes(String mediaId) async {
    try {
      final response = await _dio.get<List<int>>(
        '/api/method/${studioMethodPrefix}share.file',
        queryParameters: {'media_id': mediaId, 'purpose': 'download'},
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(minutes: 3),
        ),
      );
      final bytes = Uint8List.fromList(response.data ?? const <int>[]);
      if (bytes.isEmpty) throw StudioNetworkError('The file came back empty.');
      final type = (response.headers.value('content-type') ?? '')
          .split(';')
          .first
          .trim();
      return StudioFile(
        bytes: bytes,
        name: fileNameFromDisposition(
          response.headers.value('content-disposition'),
          mediaId,
        ),
        mime: type.isEmpty ? 'application/octet-stream' : type,
      );
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is List<int>) {
        // An error answer is JSON even though we asked for bytes.
        e.response!.data = utf8.decode(body, allowMalformed: true);
      }
      throw _toStudioError(e);
    }
  }

  Future<Response<dynamic>> _send(
    String method,
    Map<String, dynamic> wire,
    bool get, [
    Duration? sendTimeout,
    Duration? receiveTimeout,
  ]) {
    if (get) {
      return _dio.get(
        '/api/method/$method',
        queryParameters: wire,
        options: receiveTimeout == null
            ? null
            : Options(receiveTimeout: receiveTimeout),
      );
    }
    final token = _csrfToken;
    return _dio.post(
      '/api/method/$method',
      data: wire,
      options: token == null && sendTimeout == null && receiveTimeout == null
          ? null
          : Options(
              headers: token == null ? null : {'X-Frappe-CSRF-Token': token},
              sendTimeout: sendTimeout,
              receiveTimeout: receiveTimeout,
            ),
    );
  }
}

bool _isGatewayError(DioException e) {
  final code = e.response?.statusCode;
  return code == 502 || code == 503 || code == 504;
}

/// Frappe answers a POST with a missing or stale CSRF token with HTTP 400 and
/// `exc_type: CSRFTokenError`.
bool _isCsrfError(DioException e) {
  final response = e.response;
  if (response == null || response.statusCode != 400) return false;
  var body = response.data;
  if (body is String && body.trim().startsWith('{')) {
    try {
      body = jsonDecode(body);
    } catch (_) {}
  }
  return body is Map && '${body['exc_type']}' == 'CSRFTokenError';
}

StudioError _toStudioError(DioException e) {
  final response = e.response;
  if (response == null) {
    return StudioNetworkError(e.message ?? 'No connection.');
  }
  var body = response.data;
  if (body is String && body.trim().startsWith('{')) {
    try {
      body = jsonDecode(body);
    } catch (_) {}
  }
  return StudioError.fromResponse(response.statusCode, body);
}

/// Queue stand-in for the Studio's Dio: swallows what the POS interceptor
/// would park for offline replay. See README "Offline replay opt-out".
class NoReplayOfflineQueue extends OfflineQueue {
  NoReplayOfflineQueue() : super();

  @override
  Future<void> addTransaction(Map<String, dynamic> transaction) async {}
}

/// Root overrides of the Studio app (`main_studio.dart`). The POS [dioProvider]
/// stamps X-Jarz-Build and X-Jarz-Platform, which the server's POS release
/// floor turns into 426 for a Studio build. Studio reaches that provider
/// through the POS auth repository (login, biometric silent login, logout), so
/// the whole app gets a Dio without the headers. The POS app does not use
/// these overrides and keeps sending them.
List<Override> studioRootOverrides() => [
  dioProvider.overrideWith(
    (ref) =>
        buildSessionDio(ref, sendBuildIdentity: false)
          ..interceptors.add(AppIdentityInterceptor('studio')),
  ),
];

/// A Dio with the POS options and session handling (cookies, site header,
/// 401 and dead-session signals) but that never queues a failed
/// POST for replay: the POS rule replays any POST whose path contains
/// "create", and a replayed Studio write would double-create. It sends no
/// build headers: the POS release floor on the server must not gate Studio.
final studioDioProvider = Provider<Dio>((ref) {
  final posDio = ref.watch(dioProvider);
  final dio = Dio(posDio.options.copyWith());
  dio.interceptors.add(AppIdentityInterceptor('studio'));
  dio.interceptors.add(
    SessionInterceptor(
      ref.watch(sessionManagerProvider),
      NoReplayOfflineQueue(),
      dotenv.get('FRAPPE_SITE', fallback: ''),
      sendBuildIdentity: false,
    ),
  );
  return dio;
});

/// The API the whole Studio uses. The choice between real and fake is a
/// compile-time constant (`--dart-define=STUDIO_FAKE=1`), so a normal build
/// drops [FakeStudioApi] and the bundled fixtures entirely. Tests override
/// this provider with a [FakeStudioApi].
final studioApiProvider = Provider<StudioApi>((ref) {
  if (StudioConfig.fake) {
    return FakeStudioApi(
      role: StudioConfig.fakeRole,
      textDecisions: true,
      firstLogin: true,
      storyFrames: true,
      jobsWaiting: true,
    );
  }
  return DioStudioApi(
    ref.watch(studioDioProvider),
    onDeadSession: () {
      // Lazy: the session notifier depends on this provider.
      Future<void>.microtask(
        () => ref.read(studioSessionProvider.notifier).onSessionExpired(),
      );
    },
  );
});
