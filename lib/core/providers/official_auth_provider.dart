import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../services/auth/official_auth_service.dart';
import 'settings_provider.dart';

class OfficialAuthProvider extends ChangeNotifier {
  static const String _tokenStorageKey = 'official_auth_token_v1';
  static const String _boundApiKeyStorageKey = 'official_bound_api_key_v1';
  static const String officialProviderKey = '轻舟API';
  static const String subscriptionProviderKey = '轻舟订阅';
  static const String officialProviderBaseUrl = 'https://token.duxinapi.cn/v1';

  final OfficialAuthService service;
  final FlutterSecureStorage _secureStorage;

  String? _token;
  String? _boundApiKey;
  OfficialUserProfile? _profile;
  bool _initialized = false;
  bool _loading = false;
  String? _lastError;

  int _lastSyncedModelCount = 0;
  List<OfficialSubCard> _activeSubCards = const [];
  int _lastSyncedSubModelCount = 0;

  List<OfficialSubCard> get activeSubCards => _activeSubCards;
  int get lastSyncedSubModelCount => _lastSyncedSubModelCount;

  OfficialAuthProvider({
    OfficialAuthService? service,
    FlutterSecureStorage? secureStorage,
  }) : service = service ?? OfficialAuthService(),
       _secureStorage = secureStorage ?? const FlutterSecureStorage() {
    _restoreSession();
  }

  bool get initialized => _initialized;
  bool get loading => _loading;
  bool get isLoggedIn => _token != null && _token!.isNotEmpty;
  String? get token => _token;
  String? get boundApiKey => _boundApiKey;
  OfficialUserProfile? get profile => _profile;
  String? get lastError => _lastError;
  int get lastSyncedModelCount => _lastSyncedModelCount;

  Future<void> _restoreSession() async {
    try {
      _token = await _secureStorage.read(key: _tokenStorageKey);
      _boundApiKey = await _secureStorage.read(key: _boundApiKeyStorageKey);
    } catch (_) {
      _token = null;
      _boundApiKey = null;
    }
    _initialized = true;
    notifyListeners();
    if (isLoggedIn) {
      await refreshProfile(silent: true);
    }
  }

  Future<void> _saveAuth(OfficialAuthResult result) async {
    _token = result.token;
    _profile = result.user;
    _lastError = null;
    await _secureStorage.write(key: _tokenStorageKey, value: result.token);
    notifyListeners();
  }

  Future<void> loginWithPassword({
    required String identifier,
    required String password,
    required SettingsProvider settings,
  }) async {
    _setLoading(true);
    try {
      final result = await service.loginWithPassword(
        identifier: identifier,
        password: password,
      );
      await _saveAuth(result);
      await refreshProfile(silent: true);
      await ensureBoundApiKey(settings, forceNew: true);
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> loginWithEmailCode({
    required String email,
    required String code,
    required SettingsProvider settings,
  }) async {
    _setLoading(true);
    try {
      final result = await service.loginWithEmailCode(email: email, code: code);
      await _saveAuth(result);
      await refreshProfile(silent: true);
      await ensureBoundApiKey(settings, forceNew: true);
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> registerWithEmail({
    required String email,
    required String password,
    required String emailCode,
    required SettingsProvider settings,
  }) async {
    _setLoading(true);
    try {
      final result = await service.registerWithEmail(
        email: email,
        password: password,
        emailCode: emailCode,
      );
      await _saveAuth(result);
      await refreshProfile(silent: true);
      await ensureBoundApiKey(settings, forceNew: true);
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> refreshProfile({bool silent = false}) async {
    final t = _token;
    if (t == null || t.isEmpty) return;
    if (!silent) _setLoading(true);
    try {
      _profile = await service.fetchProfile(t);
      _lastError = null;
      notifyListeners();
    } on OfficialApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        _token = null;
        _profile = null;
        await _secureStorage.delete(key: _tokenStorageKey);
        notifyListeners();
      }
      _lastError = e.message;
      if (!silent) rethrow;
    } catch (e) {
      _lastError = e.toString();
      if (!silent) rethrow;
    } finally {
      if (!silent) _setLoading(false);
    }
  }

  Future<String?> ensureBoundApiKey(
    SettingsProvider settings, {
    bool forceNew = false,
  }) async {
    final t = _token;
    if (t == null || t.isEmpty) return null;

    // Directly use the logged-in account JWT (with X-XLH-Playground: 1 header
    // injected in providerDefaultHeaders) instead of creating an API key in
    // the user's web console.
    try {
      final p = _profile ?? await service.fetchProfile(t);
      _profile = p;
      if (p.safetyCommitEnabled &&
          (p.safetyCommitAt == null || p.safetyCommitAt!.isEmpty)) {
        await service.acceptSafetyCommit(t);
      }
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }

    final previousBound = _boundApiKey;
    _boundApiKey = t;
    await _secureStorage.write(key: _boundApiKeyStorageKey, value: t);

    final existing = settings.getProviderConfig(
      officialProviderKey,
      defaultName: officialProviderKey,
    );
    final existingKey = existing.apiKey.trim();
    if (forceNew ||
        existingKey.isEmpty ||
        existingKey == previousBound ||
        existingKey == t) {
      await settings.setProviderConfig(
        officialProviderKey,
        existing.copyWith(
          enabled: true,
          baseUrl: existing.baseUrl.trim().isEmpty
              ? officialProviderBaseUrl
              : existing.baseUrl,
          apiKey: t,
        ),
      );
    }
    await syncOfficialModels(settings, apiKeyOverride: t);
    await syncSubscriptionProvider(settings);
    notifyListeners();
    return t;
  }

  /// Syncs the dedicated top-pinned "轻舟订阅" provider containing ONLY the
  /// models covered by the user's active channel/single-model subscription
  /// cards, so subscribers don't have to scroll through hundreds of models.
  Future<int> syncSubscriptionProvider(SettingsProvider settings) async {
    final t = _token;
    if (t == null || t.isEmpty) {
      _activeSubCards = const [];
      _lastSyncedSubModelCount = 0;
      notifyListeners();
      return 0;
    }

    try {
      final catalog = await service.fetchSubscriptionCatalog(t);
      _activeSubCards = catalog.activeCards;
      final models = catalog.subscribedModelIds;
      _lastSyncedSubModelCount = models.length;

      if (models.isNotEmpty) {
        final existing = settings.getProviderConfig(
          subscriptionProviderKey,
          defaultName: subscriptionProviderKey,
        );
        await settings.setProviderConfig(
          subscriptionProviderKey,
          existing.copyWith(
            enabled: true,
            baseUrl: officialProviderBaseUrl,
            apiKey: t,
            models: models,
          ),
        );
        // Pin "轻舟订阅" to the very top of the provider list.
        final currentOrder = List<String>.from(settings.providersOrder);
        currentOrder.remove(subscriptionProviderKey);
        currentOrder.insert(0, subscriptionProviderKey);
        await settings.setProvidersOrder(currentOrder);
      } else if (settings.providerConfigs.containsKey(subscriptionProviderKey)) {
        await settings.removeProviderConfig(subscriptionProviderKey);
      }

      notifyListeners();
      return models.length;
    } catch (_) {
      notifyListeners();
      return _lastSyncedSubModelCount;
    }
  }

  Future<int> syncOfficialModels(
    SettingsProvider settings, {
    String? apiKeyOverride,
  }) async {
    final existing = settings.getProviderConfig(
      officialProviderKey,
      defaultName: officialProviderKey,
    );
    final key = (apiKeyOverride ?? _boundApiKey ?? existing.apiKey).trim();
    if (key.isEmpty && (_token == null || _token!.isEmpty)) {
      return 0;
    }

    final fetched = await service.fetchAvailableModels(
      apiKey: key,
      jwtToken: _token,
    );
    if (fetched.isEmpty) {
      _lastSyncedModelCount = existing.models.length;
      notifyListeners();
      return 0;
    }

    final merged = <String>[];
    final seen = <String>{};
    for (final m in fetched) {
      if (seen.add(m)) merged.add(m);
    }
    for (final m in existing.models) {
      if (seen.add(m)) merged.add(m);
    }

    await settings.setProviderConfig(
      officialProviderKey,
      existing.copyWith(
        enabled: true,
        baseUrl: existing.baseUrl.trim().isEmpty
            ? officialProviderBaseUrl
            : existing.baseUrl,
        apiKey: key.isNotEmpty ? key : existing.apiKey,
        models: merged,
      ),
    );

    if (settings.currentModelId == null ||
        settings.currentModelId!.trim().isEmpty) {
      await settings.setCurrentModel(officialProviderKey, merged.first);
    }

    _lastSyncedModelCount = fetched.length;
    notifyListeners();
    return fetched.length;
  }

  Future<void> logout(SettingsProvider settings) async {
    final oldBoundKey = _boundApiKey;
    _token = null;
    _boundApiKey = null;
    _profile = null;
    _activeSubCards = const [];
    _lastSyncedSubModelCount = 0;
    _lastError = null;
    await _secureStorage.delete(key: _tokenStorageKey);
    await _secureStorage.delete(key: _boundApiKeyStorageKey);

    if (oldBoundKey != null && oldBoundKey.isNotEmpty) {
      final existing = settings.providerConfigs[officialProviderKey];
      if (existing != null && existing.apiKey == oldBoundKey) {
        await settings.setProviderConfig(
          officialProviderKey,
          existing.copyWith(apiKey: ''),
        );
      }
    }
    if (settings.providerConfigs.containsKey(subscriptionProviderKey)) {
      await settings.removeProviderConfig(subscriptionProviderKey);
    }
    notifyListeners();
  }

  void _setLoading(bool v) {
    if (_loading == v) return;
    _loading = v;
    notifyListeners();
  }
}
