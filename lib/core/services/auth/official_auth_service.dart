import 'dart:convert';
import 'package:http/http.dart' as http;

import 'qingzhou_model_channels.dart';

class OfficialApiException implements Exception {
  final int statusCode;
  final String message;

  const OfficialApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class OfficialCaptcha {
  final String id;
  final String imageDataUrl;
  final int ttl;

  const OfficialCaptcha({
    required this.id,
    required this.imageDataUrl,
    required this.ttl,
  });

  factory OfficialCaptcha.fromJson(Map<String, dynamic> json) =>
      OfficialCaptcha(
        id: (json['id'] ?? '').toString(),
        imageDataUrl: (json['image'] ?? '').toString(),
        ttl: (json['ttl'] as num?)?.toInt() ?? 180,
      );
}

class OfficialRegisterConfig {
  final bool emailEnabled;
  final List<String> emailDomains;
  final bool emailRequireCode;
  final bool emailReady;

  const OfficialRegisterConfig({
    required this.emailEnabled,
    required this.emailDomains,
    required this.emailRequireCode,
    required this.emailReady,
  });

  factory OfficialRegisterConfig.fromJson(Map<String, dynamic> json) {
    final domains = (json['email_domains'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    return OfficialRegisterConfig(
      emailEnabled: json['email_enabled'] == true,
      emailDomains: domains,
      emailRequireCode: json['email_require_code'] == true,
      emailReady: json['email_ready'] == true,
    );
  }
}

class OfficialUserProfile {
  final int id;
  final String username;
  final String email;
  final double balanceCredits;
  final double totalRechargeCredits;
  final double totalConsumeCredits;
  final int grantQuotaTotal;
  final int grantQuotaUsed;
  final int grantQuotaRemaining;
  final bool safetyCommitEnabled;
  final String? safetyCommitAt;

  const OfficialUserProfile({
    required this.id,
    required this.username,
    required this.email,
    required this.balanceCredits,
    required this.totalRechargeCredits,
    required this.totalConsumeCredits,
    required this.grantQuotaTotal,
    required this.grantQuotaUsed,
    required this.grantQuotaRemaining,
    required this.safetyCommitEnabled,
    this.safetyCommitAt,
  });

  double get balanceYuan => balanceCredits / 100.0;
  double get totalRechargeYuan => totalRechargeCredits / 100.0;
  double get totalConsumeYuan => totalConsumeCredits / 100.0;

  factory OfficialUserProfile.fromJson(Map<String, dynamic> json) =>
      OfficialUserProfile(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: (json['username'] ?? '').toString(),
        email: (json['email'] ?? '').toString(),
        balanceCredits: (json['balance_credits'] as num?)?.toDouble() ?? 0.0,
        totalRechargeCredits:
            (json['total_recharge_credits'] as num?)?.toDouble() ?? 0.0,
        totalConsumeCredits:
            (json['total_consume_credits'] as num?)?.toDouble() ?? 0.0,
        grantQuotaTotal: (json['grant_quota_total'] as num?)?.toInt() ?? 0,
        grantQuotaUsed: (json['grant_quota_used'] as num?)?.toInt() ?? 0,
        grantQuotaRemaining:
            (json['grant_quota_remaining'] as num?)?.toInt() ?? 0,
        safetyCommitEnabled: json['safety_commit_enabled'] == true,
        safetyCommitAt: json['safety_commit_at']?.toString(),
      );
}

class OfficialAuthResult {
  final String token;
  final OfficialUserProfile user;

  const OfficialAuthResult({required this.token, required this.user});
}

class OfficialPackageItem {
  final String id;
  final double amountYuan;
  final double bonusYuan;
  final double totalYuan;
  final String label;
  final String badge;

  const OfficialPackageItem({
    required this.id,
    required this.amountYuan,
    required this.bonusYuan,
    required this.totalYuan,
    required this.label,
    required this.badge,
  });

  factory OfficialPackageItem.fromJson(Map<String, dynamic> json) =>
      OfficialPackageItem(
        id: (json['id'] ?? '').toString(),
        amountYuan: (json['amount_yuan'] as num?)?.toDouble() ?? 0.0,
        bonusYuan: (json['bonus_yuan'] as num?)?.toDouble() ?? 0.0,
        totalYuan: (json['total_yuan'] as num?)?.toDouble() ?? 0.0,
        label: (json['label'] ?? '').toString(),
        badge: (json['badge'] ?? '').toString(),
      );
}

class OfficialCallLogItem {
  final int id;
  final String createdAt;
  final String model;
  final String displayName;
  final String kind;
  final String status;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int cacheHitTokens;
  final double billedCredits;
  final int durationMs;
  final int? ttftMs;
  final int? decodeMs;
  final bool stream;
  final String? source;
  final String? keyName;
  final String error;

  const OfficialCallLogItem({
    required this.id,
    required this.createdAt,
    required this.model,
    required this.displayName,
    required this.kind,
    required this.status,
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    this.cacheHitTokens = 0,
    required this.billedCredits,
    required this.durationMs,
    this.ttftMs,
    this.decodeMs,
    this.stream = false,
    this.source,
    this.keyName,
    required this.error,
  });

  double get billedYuan => billedCredits / 100.0;

  double? get tokensPerSecond {
    if (completionTokens <= 0) return null;
    final ms = (decodeMs != null && decodeMs! > 0)
        ? decodeMs!
        : (ttftMs != null && durationMs > ttftMs!
              ? durationMs - ttftMs!
              : durationMs);
    if (ms <= 0) return null;
    return completionTokens / (ms / 1000.0);
  }

  factory OfficialCallLogItem.fromJson(Map<String, dynamic> json) {
    final model = (json['model'] ?? '').toString();
    final display = (json['display_name'] ?? '').toString();
    final rawSource = json['source'];
    String? sourceLabel;
    if (rawSource is String && rawSource.trim().isNotEmpty) {
      sourceLabel = rawSource.trim();
    } else if (rawSource is Map) {
      final lbl = (rawSource['label'] ?? rawSource['name'] ?? rawSource['type'])
          ?.toString()
          .trim();
      if (lbl != null && lbl.isNotEmpty) sourceLabel = lbl;
    }
    return OfficialCallLogItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] ?? '').toString(),
      model: model,
      displayName: display.isNotEmpty ? display : model,
      kind: (json['kind'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      promptTokens: (json['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (json['completion_tokens'] as num?)?.toInt() ?? 0,
      totalTokens: (json['total_tokens'] as num?)?.toInt() ?? 0,
      cacheHitTokens: (json['cache_hit_tokens'] as num?)?.toInt() ?? 0,
      billedCredits: (json['billed_credits'] as num?)?.toDouble() ?? 0.0,
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      ttftMs: (json['ttft_ms'] as num?)?.toInt(),
      decodeMs: (json['decode_ms'] as num?)?.toInt(),
      stream: json['stream'] == true,
      source: sourceLabel,
      keyName: json['key_name']?.toString(),
      error: (json['error'] ?? '').toString(),
    );
  }
}

class OfficialCallsPageData {
  final int total;
  final int page;
  final int size;
  final int totalCalls;
  final int totalTokens;
  final double totalBilledCredits;
  final List<OfficialCallLogItem> items;

  const OfficialCallsPageData({
    required this.total,
    required this.page,
    required this.size,
    required this.totalCalls,
    required this.totalTokens,
    required this.totalBilledCredits,
    required this.items,
  });

  double get totalBilledYuan => totalBilledCredits / 100.0;
}

class OfficialRechargeChannels {
  final bool wechat;
  final bool wechatEpay;
  final bool alipay;
  final bool redeem;

  const OfficialRechargeChannels({
    required this.wechat,
    required this.wechatEpay,
    required this.alipay,
    required this.redeem,
  });

  bool get hasWechat => wechat || wechatEpay;

  factory OfficialRechargeChannels.fromJson(Map<String, dynamic> json) {
    bool enabledOf(dynamic v) => v is Map && v['enabled'] == true;
    return OfficialRechargeChannels(
      wechat: enabledOf(json['wechat']),
      wechatEpay: enabledOf(json['wechat_epay']),
      alipay: enabledOf(json['alipay']),
      redeem: json['redeem'] != false,
    );
  }
}

class OfficialRechargeOrder {
  final String orderNo;
  final String qrContent;
  final String payUrl;
  final double amountYuan;
  final String channel;

  const OfficialRechargeOrder({
    required this.orderNo,
    required this.qrContent,
    required this.payUrl,
    required this.amountYuan,
    required this.channel,
  });

  factory OfficialRechargeOrder.fromJson(
    Map<String, dynamic> json, {
    required String channel,
    required double fallbackAmount,
  }) {
    final qr = (json['qrcode'] ?? json['code_url'] ?? json['qr_code'] ?? '')
        .toString()
        .trim();
    final payUrl = (json['payurl'] ?? json['pay_url'] ?? json['url'] ?? '')
        .toString()
        .trim();
    return OfficialRechargeOrder(
      orderNo: (json['order_no'] ?? json['out_trade_no'] ?? '').toString(),
      qrContent: qr.isNotEmpty ? qr : payUrl,
      payUrl: payUrl,
      amountYuan: (json['amount_yuan'] as num?)?.toDouble() ?? fallbackAmount,
      channel: channel,
    );
  }
}

class OfficialRechargeStatus {
  final bool paid;
  final String status;
  final bool autoCancelled;
  final double? balanceCredits;

  const OfficialRechargeStatus({
    required this.paid,
    required this.status,
    required this.autoCancelled,
    this.balanceCredits,
  });

  factory OfficialRechargeStatus.fromJson(Map<String, dynamic> json) =>
      OfficialRechargeStatus(
        paid: json['paid'] == true || json['status'] == 'paid',
        status: (json['status'] ?? '').toString(),
        autoCancelled: json['auto_cancelled'] == true,
        balanceCredits: (json['balance_credits'] as num?)?.toDouble(),
      );
}

class OfficialAuthService {
  static const String baseUrl = 'https://token.duxinapi.cn';
  static const Duration _timeout = Duration(seconds: 20);

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Map<String, String> _headers([String? token]) => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  dynamic _decodeResponse(http.Response res) {
    final raw = utf8.decode(res.bodyBytes);
    dynamic parsed;
    try {
      parsed = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
    } catch (_) {
      parsed = raw;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return parsed;
    }
    String msg = '请求失败 (${res.statusCode})';
    if (parsed is Map) {
      final detail = parsed['detail'] ?? parsed['message'] ?? parsed['error'];
      if (detail is String && detail.trim().isNotEmpty) {
        msg = detail.trim();
      } else if (detail is List && detail.isNotEmpty) {
        msg = detail.first.toString();
      }
    } else if (parsed is String && parsed.trim().isNotEmpty) {
      msg = parsed.trim();
    }
    throw OfficialApiException(res.statusCode, msg);
  }

  Future<OfficialCaptcha> fetchCaptcha() async {
    final res = await http
        .get(_uri('/api/auth/captcha'), headers: _headers())
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialCaptcha.fromJson(data);
  }

  Future<OfficialRegisterConfig> fetchRegisterConfig() async {
    final res = await http
        .get(_uri('/api/auth/register-config'), headers: _headers())
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialRegisterConfig.fromJson(data);
  }

  Future<OfficialAuthResult> loginWithPassword({
    required String identifier,
    required String password,
  }) async {
    final res = await http
        .post(
          _uri('/api/user/login'),
          headers: _headers(),
          body: jsonEncode({
            'identifier': identifier.trim(),
            'password': password,
          }),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialAuthResult(
      token: (data['token'] ?? '').toString(),
      user: OfficialUserProfile.fromJson(
        (data['user'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }

  Future<void> sendEmailLoginCode({
    required String email,
    required String captchaId,
    required String captchaCode,
  }) async {
    final res = await http
        .post(
          _uri('/api/auth/email/login-code'),
          headers: _headers(),
          body: jsonEncode({
            'email': email.trim().toLowerCase(),
            'captcha_id': captchaId,
            'captcha_code': captchaCode.trim(),
          }),
        )
        .timeout(_timeout);
    _decodeResponse(res);
  }

  Future<OfficialAuthResult> loginWithEmailCode({
    required String email,
    required String code,
  }) async {
    final res = await http
        .post(
          _uri('/api/auth/email/login'),
          headers: _headers(),
          body: jsonEncode({
            'email': email.trim().toLowerCase(),
            'code': code.trim(),
          }),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialAuthResult(
      token: (data['token'] ?? '').toString(),
      user: OfficialUserProfile.fromJson(
        (data['user'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }

  Future<void> sendEmailRegisterCode({
    required String email,
    required String captchaId,
    required String captchaCode,
  }) async {
    final res = await http
        .post(
          _uri('/api/user/email-code'),
          headers: _headers(),
          body: jsonEncode({
            'email': email.trim().toLowerCase(),
            'captcha_id': captchaId,
            'captcha_code': captchaCode.trim(),
          }),
        )
        .timeout(_timeout);
    _decodeResponse(res);
  }

  Future<OfficialAuthResult> registerWithEmail({
    required String email,
    required String password,
    required String emailCode,
  }) async {
    final res = await http
        .post(
          _uri('/api/user/register-email'),
          headers: _headers(),
          body: jsonEncode({
            'email': email.trim().toLowerCase(),
            'password': password,
            'email_code': emailCode.trim(),
          }),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialAuthResult(
      token: (data['token'] ?? '').toString(),
      user: OfficialUserProfile.fromJson(
        (data['user'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }

  Future<OfficialUserProfile> fetchProfile(String token) async {
    final res = await http
        .get(_uri('/api/user/me'), headers: _headers(token))
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialUserProfile.fromJson(data);
  }

  Future<void> acceptSafetyCommit(String token) async {
    final res = await http
        .post(
          _uri('/api/user/safety-commit'),
          headers: _headers(token),
          body: jsonEncode(const <String, dynamic>{}),
        )
        .timeout(_timeout);
    _decodeResponse(res);
  }

  Future<String> createApiKey(String token, String name) async {
    final res = await http
        .post(
          _uri('/api/user/keys'),
          headers: _headers(token),
          body: jsonEncode({'name': name}),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    final key = (data['key'] ?? '').toString().trim();
    if (key.isEmpty) {
      throw const OfficialApiException(500, '服务端未返回密钥');
    }
    return key;
  }

  Future<List<OfficialPackageItem>> fetchPackages() async {
    final res = await http
        .get(_uri('/api/user/recharge/packages'), headers: _headers())
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    if (data['enabled'] == false) return const [];
    final rawItems = (data['items'] as List?) ?? const [];
    return rawItems
        .whereType<Map>()
        .map((e) => OfficialPackageItem.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<String> redeemCode(String token, String code) async {
    final res = await http
        .post(
          _uri('/api/user/redeem'),
          headers: _headers(token),
          body: jsonEncode({'code': code.trim()}),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res);
    if (data is Map && data['message'] is String) {
      return data['message'] as String;
    }
    return '兑换成功';
  }

  Future<OfficialCallsPageData> fetchCalls(
    String token, {
    int page = 1,
    int size = 20,
    int days = 7,
  }) async {
    final res = await http
        .get(
          _uri('/api/user/calls', {
            'page': '$page',
            'size': '$size',
            'days': '$days',
          }),
          headers: _headers(token),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    final stats =
        (data['stats'] as Map?)?.cast<String, dynamic>() ?? const {};
    final items = ((data['items'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => OfficialCallLogItem.fromJson(e.cast<String, dynamic>()))
        .toList();
    final total = (data['total'] as num?)?.toInt() ?? items.length;
    final totalCalls = (stats['total_calls'] as num?)?.toInt() ?? total;
    final totalTokens = (stats['total_tokens'] as num?)?.toInt() ??
        ((stats['prompt_tokens'] as num?)?.toInt() ?? 0) +
            ((stats['completion_tokens'] as num?)?.toInt() ?? 0);
    final billedCredits = (stats['billed_credits'] as num?)?.toDouble() ??
        (stats['total_credits'] as num?)?.toDouble() ??
        (stats['consume_credits'] as num?)?.toDouble() ??
        ((stats['billed_micro'] as num?)?.toDouble() ?? 0.0) / 1000000.0;
    return OfficialCallsPageData(
      total: total,
      page: (data['page'] as num?)?.toInt() ?? page,
      size: (data['size'] as num?)?.toInt() ?? size,
      totalCalls: totalCalls,
      totalTokens: totalTokens,
      totalBilledCredits: billedCredits,
      items: items,
    );
  }

  Future<List<String>> fetchAvailableModels({
    required String apiKey,
    String? jwtToken,
  }) async {
    final ids = <String>[];
    final seen = <String>{};

    void addId(dynamic raw) {
      final s = (raw ?? '').toString().trim();
      if (s.isNotEmpty && seen.add(s)) {
        ids.add(s);
      }
    }

    try {
      final res = await http
          .get(_uri('/api/pub/models'), headers: _headers(jwtToken))
          .timeout(_timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        final list = data is List
            ? data
            : (data is Map
                  ? (data['items'] ?? data['models'] ?? data['data'])
                  : null);
        if (list is List && list.isNotEmpty) {
          await QingzhouModelChannels.instance.updateFromRawList(
            list,
            preserveOrder: true,
          );
          for (final item in list) {
            if (item is Map) {
              addId(item['name'] ?? item['id'] ?? item['model']);
            } else if (item is String) {
              addId(item);
            }
          }
        }
      }
    } catch (_) {}

    if (ids.isEmpty && jwtToken != null && jwtToken.isNotEmpty) {
      try {
        final res = await http
            .get(_uri('/api/user/models'), headers: _headers(jwtToken))
            .timeout(_timeout);
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          final list = data is List
              ? data
              : (data is Map
                    ? (data['items'] ?? data['models'] ?? data['data'])
                    : null);
          if (list is List) {
            await QingzhouModelChannels.instance.updateFromRawList(
              list,
              preserveOrder: false,
            );
            for (final item in list) {
              if (item is Map) {
                addId(item['name'] ?? item['id'] ?? item['model']);
              } else if (item is String) {
                addId(item);
              }
            }
          }
        }
      } catch (_) {}
    }

    if (ids.isEmpty && apiKey.isNotEmpty) {
      try {
        final res = await http
            .get(_uri('/v1/models'), headers: _headers(apiKey))
            .timeout(_timeout);
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          if (data is Map && data['data'] is List) {
            for (final item in data['data'] as List) {
              if (item is Map) {
                addId(item['id'] ?? item['name'] ?? item['model']);
              } else if (item is String) {
                addId(item);
              }
            }
          }
        }
      } catch (_) {}
    }

    return ids;
  }

  Future<OfficialRechargeChannels> fetchRechargeChannels() async {
    final res = await http
        .get(_uri('/api/user/recharge/channels'), headers: _headers())
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialRechargeChannels.fromJson(data);
  }

  Future<OfficialRechargeOrder> createRechargeOrder({
    required String token,
    required String channel,
    required double amountYuan,
    String? packageId,
  }) async {
    final path = switch (channel) {
      'wechat' => '/api/user/recharge/wechat',
      'wechat_epay' => '/api/user/recharge/wechat-epay',
      'alipay' => '/api/user/recharge/alipay',
      _ => throw const OfficialApiException(400, '不支持的支付方式'),
    };
    final body = <String, dynamic>{
      'amount_yuan': amountYuan.round(),
      if (packageId != null && packageId.isNotEmpty) 'package_id': packageId,
    };
    final res = await http
        .post(_uri(path), headers: _headers(token), body: jsonEncode(body))
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    final order = OfficialRechargeOrder.fromJson(
      data,
      channel: channel,
      fallbackAmount: amountYuan,
    );
    if (order.qrContent.isEmpty && order.payUrl.isEmpty) {
      throw const OfficialApiException(502, '未获取到收款二维码，请稍后重试');
    }
    return order;
  }

  Future<OfficialRechargeStatus> fetchRechargeStatus({
    required String token,
    required String orderNo,
  }) async {
    final res = await http
        .get(
          _uri('/api/user/recharge/status/$orderNo'),
          headers: _headers(token),
        )
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    return OfficialRechargeStatus.fromJson(data);
  }

  Future<void> cancelRechargeOrder({
    required String token,
    required String orderNo,
  }) async {
    try {
      await http
          .post(
            _uri('/api/user/recharge/cancel/$orderNo'),
            headers: _headers(token),
            body: jsonEncode(const <String, dynamic>{}),
          )
          .timeout(_timeout);
    } catch (_) {}
  }

  Future<OfficialSubCatalog> fetchSubscriptionCatalog(String token) async {
    final res = await http
        .get(_uri('/api/sub-cards/catalog'), headers: _headers(token))
        .timeout(_timeout);
    final data = _decodeResponse(res) as Map<String, dynamic>;
    final enabled = data['enabled'] != false;

    final rawPlans = (data['plans'] as List?) ?? const [];
    final planById = <int, Map<String, dynamic>>{};
    for (final item in rawPlans) {
      if (item is Map) {
        final m = item.cast<String, dynamic>();
        final id = (m['id'] as num?)?.toInt();
        if (id != null) planById[id] = m;
      }
    }

    final rawCards = (data['my_cards'] as List?) ?? const [];
    final activeCards = <OfficialSubCard>[];
    final activeDisplayNames = <String>[];
    final seenDisplay = <String>{};
    var hasScopedActive = false;

    for (final item in rawCards) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final eff = (m['effective_status'] ?? m['status'] ?? '').toString();
      if (eff != 'active') continue;
      final planId = (m['plan_id'] as num?)?.toInt();
      final scopeType = (m['scope_type'] ?? 'all').toString();
      final plan = planId != null ? planById[planId] : null;
      final included = <String>[];
      final rawIncluded = plan?['included_models'];
      if (rawIncluded is List) {
        for (final x in rawIncluded) {
          final s = x?.toString().trim() ?? '';
          if (s.isNotEmpty) included.add(s);
        }
      }
      if (scopeType != 'all') {
        hasScopedActive = true;
        for (final dn in included) {
          if (seenDisplay.add(dn)) activeDisplayNames.add(dn);
        }
      }
      activeCards.add(
        OfficialSubCard(
          id: (m['id'] as num?)?.toInt() ?? 0,
          planId: planId,
          planName: (m['plan_name'] ?? '').toString(),
          scopeType: scopeType,
          scopeLabel: (m['scope_label'] ?? '').toString(),
          remainYuan: (m['remain_yuan'] as num?)?.toDouble() ?? 0.0,
          totalYuan: (m['total_yuan'] as num?)?.toDouble() ?? 0.0,
          pctLeft: (m['pct_left'] as num?)?.toDouble() ?? 0.0,
          expiresAt: (m['expires_at'] ?? '').toString(),
          effectiveStatus: eff,
          includedModels: included,
        ),
      );
    }

    final subscribedModelIds = <String>[];
    if (hasScopedActive && activeDisplayNames.isNotEmpty) {
      // Map display_name -> callable API model name via /api/user/models
      final displayToName = <String, String>{};
      final knownNames = <String>{};
      try {
        final mRes = await http
            .get(_uri('/api/user/models'), headers: _headers(token))
            .timeout(_timeout);
        if (mRes.statusCode >= 200 && mRes.statusCode < 300) {
          final mData = jsonDecode(utf8.decode(mRes.bodyBytes));
          final list = mData is List
              ? mData
              : (mData is Map
                    ? (mData['items'] ?? mData['models'] ?? mData['data'])
                    : null);
          if (list is List) {
            for (final item in list) {
              if (item is Map) {
                final name = (item['name'] ?? item['id'] ?? '')
                    .toString()
                    .trim();
                final disp = (item['display_name'] ?? name).toString().trim();
                if (name.isNotEmpty) {
                  knownNames.add(name);
                  if (disp.isNotEmpty) displayToName[disp] = name;
                  displayToName[name] = name;
                }
              }
            }
          }
        }
      } catch (_) {}

      final seenIds = <String>{};
      for (final dn in activeDisplayNames) {
        final resolved = displayToName[dn] ?? (knownNames.contains(dn) ? dn : dn);
        if (resolved.isNotEmpty && seenIds.add(resolved)) {
          subscribedModelIds.add(resolved);
        }
      }
    }

    return OfficialSubCatalog(
      enabled: enabled,
      activeCards: activeCards,
      subscribedModelIds: subscribedModelIds,
    );
  }
}

class OfficialSubCard {
  final int id;
  final int? planId;
  final String planName;
  final String scopeType;
  final String scopeLabel;
  final double remainYuan;
  final double totalYuan;
  final double pctLeft;
  final String expiresAt;
  final String effectiveStatus;
  final List<String> includedModels;

  const OfficialSubCard({
    required this.id,
    this.planId,
    required this.planName,
    required this.scopeType,
    required this.scopeLabel,
    required this.remainYuan,
    required this.totalYuan,
    required this.pctLeft,
    required this.expiresAt,
    required this.effectiveStatus,
    this.includedModels = const [],
  });
}

class OfficialSubCatalog {
  final bool enabled;
  final List<OfficialSubCard> activeCards;
  final List<String> subscribedModelIds;

  const OfficialSubCatalog({
    required this.enabled,
    required this.activeCards,
    required this.subscribedModelIds,
  });
}
