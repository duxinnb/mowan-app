import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/official_auth_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/services/auth/official_auth_service.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/snackbar.dart';
import '../../../theme/app_font_weights.dart';
import 'official_usage_page.dart';

enum _AuthMode { passwordLogin, emailLogin, emailRegister }

class OfficialAccountPage extends StatefulWidget {
  const OfficialAccountPage({super.key});

  @override
  State<OfficialAccountPage> createState() => _OfficialAccountPageState();
}

class _OfficialAccountPageState extends State<OfficialAccountPage> {
  _AuthMode _mode = _AuthMode.passwordLogin;
  final _identifierCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _captchaCtrl = TextEditingController();
  final _emailCodeCtrl = TextEditingController();
  final _customAmountCtrl = TextEditingController();

  OfficialCaptcha? _captcha;
  Uint8List? _captchaBytes;
  bool _loadingCaptcha = false;
  bool _sendingCode = false;
  bool _submitting = false;
  int _cooldownSec = 0;
  Timer? _cooldownTimer;

  OfficialRegisterConfig? _registerConfig;
  List<OfficialPackageItem> _packages = const [];
  OfficialRechargeChannels? _channels;
  bool _loadingPackages = false;
  bool _creatingOrder = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadInitialData();
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _identifierCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _captchaCtrl.dispose();
    _emailCodeCtrl.dispose();
    _customAmountCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final auth = context.read<OfficialAuthProvider>();
    _loadPackages();
    if (auth.isLoggedIn) {
      await auth.refreshProfile(silent: true);
      if (mounted) {
        await auth.syncSubscriptionProvider(context.read<SettingsProvider>());
      }
    } else {
      _loadRegisterConfig();
      _refreshCaptcha();
    }
  }

  Future<void> _loadRegisterConfig() async {
    try {
      final cfg = await context
          .read<OfficialAuthProvider>()
          .service
          .fetchRegisterConfig();
      if (mounted) {
        setState(() => _registerConfig = cfg);
      }
    } catch (_) {}
  }

  Future<void> _loadPackages() async {
    if (_loadingPackages) return;
    setState(() => _loadingPackages = true);
    try {
      final svc = context.read<OfficialAuthProvider>().service;
      final results = await Future.wait([
        svc.fetchPackages(),
        svc.fetchRechargeChannels(),
      ]);
      if (mounted) {
        setState(() {
          _packages = results[0] as List<OfficialPackageItem>;
          _channels = results[1] as OfficialRechargeChannels;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingPackages = false);
    }
  }

  Future<void> _refreshCaptcha() async {
    if (_loadingCaptcha) return;
    setState(() => _loadingCaptcha = true);
    try {
      final cap = await context
          .read<OfficialAuthProvider>()
          .service
          .fetchCaptcha();
      Uint8List? bytes;
      final commaIdx = cap.imageDataUrl.indexOf(',');
      if (commaIdx >= 0) {
        bytes = base64Decode(cap.imageDataUrl.substring(commaIdx + 1));
      }
      if (mounted) {
        setState(() {
          _captcha = cap;
          _captchaBytes = bytes;
          _captchaCtrl.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          message: '图形验证码加载失败：$e',
          type: NotificationType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _loadingCaptcha = false);
    }
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSec = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSec <= 1) {
        timer.cancel();
        setState(() => _cooldownSec = 0);
      } else {
        setState(() => _cooldownSec -= 1);
      }
    });
  }

  Future<void> _sendEmailCode() async {
    final email = _emailCtrl.text.trim();
    final capCode = _captchaCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      showAppSnackBar(
        context,
        message: '请输入正确的邮箱地址',
        type: NotificationType.error,
      );
      return;
    }
    if (_captcha == null || capCode.isEmpty) {
      showAppSnackBar(
        context,
        message: '请先输入图形验证码',
        type: NotificationType.error,
      );
      return;
    }

    setState(() => _sendingCode = true);
    try {
      final svc = context.read<OfficialAuthProvider>().service;
      if (_mode == _AuthMode.emailLogin) {
        await svc.sendEmailLoginCode(
          email: email,
          captchaId: _captcha!.id,
          captchaCode: capCode,
        );
      } else {
        await svc.sendEmailRegisterCode(
          email: email,
          captchaId: _captcha!.id,
          captchaCode: capCode,
        );
      }
      if (!mounted) return;
      _startCooldown(60);
      showAppSnackBar(
        context,
        message: '验证码已发送，请查收邮件',
        type: NotificationType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: e.toString(),
        type: NotificationType.error,
      );
      await _refreshCaptcha();
    } finally {
      if (mounted) setState(() => _sendingCode = false);
    }
  }

  Future<void> _submitAuth() async {
    final auth = context.read<OfficialAuthProvider>();
    final settings = context.read<SettingsProvider>();

    setState(() => _submitting = true);
    try {
      if (_mode == _AuthMode.passwordLogin) {
        final id = _identifierCtrl.text.trim();
        final pwd = _passwordCtrl.text;
        if (id.isEmpty || pwd.isEmpty) {
          throw const OfficialApiException(400, '请输入账号和密码');
        }
        await auth.loginWithPassword(
          identifier: id,
          password: pwd,
          settings: settings,
        );
      } else if (_mode == _AuthMode.emailLogin) {
        final email = _emailCtrl.text.trim();
        final code = _emailCodeCtrl.text.trim();
        if (email.isEmpty || code.isEmpty) {
          throw const OfficialApiException(400, '请输入邮箱和验证码');
        }
        await auth.loginWithEmailCode(
          email: email,
          code: code,
          settings: settings,
        );
      } else {
        final email = _emailCtrl.text.trim();
        final pwd = _passwordCtrl.text;
        final code = _emailCodeCtrl.text.trim();
        if (email.isEmpty || pwd.length < 6 || code.isEmpty) {
          throw const OfficialApiException(400, '请填写邮箱、验证码和 6 位以上密码');
        }
        await auth.registerWithEmail(
          email: email,
          password: pwd,
          emailCode: code,
          settings: settings,
        );
      }
      if (!mounted) return;
      final syncedCount = auth.lastSyncedModelCount;
      showAppSnackBar(
        context,
        message: syncedCount > 0
            ? '登录成功，已自动接入轻舟API并拉取 $syncedCount 个模型'
            : '登录成功，已自动绑定轻舟API',
        type: NotificationType.success,
      );
      await _loadPackages();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: e.toString(),
        type: NotificationType.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openOfficialWebsite() async {
    final uri = Uri.parse(OfficialAuthService.baseUrl);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
  }

  Future<void> _startPackageRecharge(OfficialPackageItem pkg) async {
    await _startRecharge(
      amountYuan: pkg.amountYuan,
      packageId: pkg.id,
      displayLabel: pkg.label.isNotEmpty
          ? pkg.label
          : '充${pkg.amountYuan.toStringAsFixed(0)}元',
    );
  }

  Future<void> _startCustomRecharge() async {
    final raw = _customAmountCtrl.text.trim();
    final amount = int.tryParse(raw);
    if (amount == null || amount <= 0) {
      showAppSnackBar(
        context,
        message: '请输入大于 0 的整数充值金额（元）',
        type: NotificationType.error,
      );
      return;
    }
    await _startRecharge(
      amountYuan: amount.toDouble(),
      packageId: null,
      displayLabel: '自定义充值 ¥$amount',
    );
  }

  Future<void> _startRecharge({
    required double amountYuan,
    required String? packageId,
    required String displayLabel,
  }) async {
    final auth = context.read<OfficialAuthProvider>();
    if (!auth.isLoggedIn || auth.token == null || auth.token!.isEmpty) {
      showAppSnackBar(
        context,
        message: '请先登录官方账号后再充值',
        type: NotificationType.error,
      );
      return;
    }

    var channels = _channels;
    if (channels == null) {
      try {
        channels = await auth.service.fetchRechargeChannels();
        if (mounted) setState(() => _channels = channels);
      } catch (_) {}
    }

    final options = <({String key, String label})>[];
    if (channels?.wechat == true) {
      options.add((key: 'wechat', label: '微信扫码支付'));
    } else if (channels?.wechatEpay == true) {
      options.add((key: 'wechat_epay', label: '微信扫码支付'));
    }
    if (channels?.alipay == true) {
      options.add((key: 'alipay', label: '支付宝扫码支付'));
    }

    if (options.isEmpty) {
      await _openOfficialWebsite();
      return;
    }

    if (!mounted) return;
    String? chosenChannel;
    if (options.length == 1) {
      chosenChannel = options.first.key;
    } else {
      chosenChannel = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            '选择支付方式 · ¥${amountYuan.toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: options.map((opt) {
              return ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: Icon(
                  opt.key == 'alipay'
                      ? LucideIcons.wallet
                      : LucideIcons.qrCode,
                  size: 20,
                ),
                title: Text(opt.label),
                trailing: const Icon(LucideIcons.chevronRight, size: 16),
                onTap: () => Navigator.of(ctx).pop(opt.key),
              );
            }).toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
          ],
        ),
      );
    }

    if (chosenChannel == null || !mounted) return;
    setState(() => _creatingOrder = true);
    try {
      final order = await auth.service.createRechargeOrder(
        token: auth.token!,
        channel: chosenChannel,
        amountYuan: amountYuan,
        packageId: packageId,
      );
      if (!mounted) return;
      final paid = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _RechargeQrDialog(
          auth: auth,
          order: order,
          packageLabel: displayLabel,
        ),
      );
      if (paid == true && mounted) {
        _customAmountCtrl.clear();
        await auth.refreshProfile(silent: true);
        if (!mounted) return;
        showAppSnackBar(
          context,
          message: '充值成功，余额已更新！',
          type: NotificationType.success,
        );
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: '发起充值失败：$e',
        type: NotificationType.error,
      );
    } finally {
      if (mounted) setState(() => _creatingOrder = false);
    }
  }

  Future<void> _showRedeemDialog() async {
    final codeCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('兑换码充值'),
        content: TextField(
          controller: codeCtrl,
          decoration: const InputDecoration(
            hintText: '请输入官方兑换码',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('兑换'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final code = codeCtrl.text.trim();
    if (code.isEmpty) return;

    final auth = context.read<OfficialAuthProvider>();
    final token = auth.token;
    if (token == null || token.isEmpty) return;
    try {
      final msg = await auth.service.redeemCode(token, code);
      await auth.refreshProfile(silent: true);
      if (!mounted) return;
      showAppSnackBar(context, message: msg, type: NotificationType.success);
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: e.toString(),
        type: NotificationType.error,
      );
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出官方账号'),
        content: const Text('退出后将断开官方账号直连状态，不会影响你本地的头像、用户名和聊天记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('退出登录'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final settings = context.read<SettingsProvider>();
    await context.read<OfficialAuthProvider>().logout(settings);
    if (!mounted) return;
    showAppSnackBar(
      context,
      message: '已退出官方账号',
      type: NotificationType.success,
    );
    _refreshCaptcha();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<OfficialAuthProvider>();
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('官方账号'),
        actions: [
          if (auth.isLoggedIn)
            IconButton(
              tooltip: '刷新余额',
              icon: const Icon(LucideIcons.refreshCw, size: 18),
              onPressed: auth.loading
                  ? null
                  : () async {
                      await auth.refreshProfile();
                      await _loadPackages();
                    },
            ),
        ],
      ),
      body: auth.isLoggedIn
          ? _buildLoggedInView(context, auth, cs)
          : _buildAuthForm(context, cs),
    );
  }

  Widget _buildAuthForm(BuildContext context, ColorScheme cs) {
    final allowedDomains = _registerConfig?.emailDomains ?? const ['qq.com'];
    final domainHint = allowedDomains.isNotEmpty
        ? '仅支持 ${allowedDomains.map((d) => '@$d').join(' / ')} 邮箱'
        : '请输入邮箱地址';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        SectionCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/icons/qingzhou-api.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '轻舟API 官方账号',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: AppFontWeights.semibold,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '与官网共用账号与余额，登录后自动配置轻舟API',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SegmentedButton<_AuthMode>(
                segments: const [
                  ButtonSegment(
                    value: _AuthMode.passwordLogin,
                    label: Text('密码登录', style: TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: _AuthMode.emailLogin,
                    label: Text('验证码登录', style: TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: _AuthMode.emailRegister,
                    label: Text('邮箱注册', style: TextStyle(fontSize: 12)),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (set) {
                  setState(() => _mode = set.first);
                  if (_mode != _AuthMode.passwordLogin && _captcha == null) {
                    _refreshCaptcha();
                  }
                },
              ),
              const SizedBox(height: 16),
              if (_mode == _AuthMode.passwordLogin) ...[
                TextField(
                  controller: _identifierCtrl,
                  decoration: const InputDecoration(
                    labelText: '邮箱 / 用户名 / 手机号',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '密码',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ] else ...[
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: '邮箱地址',
                    helperText: _mode == _AuthMode.emailRegister
                        ? domainHint
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _captchaCtrl,
                        decoration: const InputDecoration(
                          labelText: '图形验证码',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: _refreshCaptcha,
                      child: Container(
                        width: 112,
                        height: 44,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.6),
                          ),
                          color: cs.surfaceContainerHighest.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        alignment: Alignment.center,
                        child: _loadingCaptcha
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : (_captchaBytes != null
                                  ? Image.memory(
                                      _captchaBytes!,
                                      width: 112,
                                      height: 44,
                                      fit: BoxFit.cover,
                                    )
                                  : const Text(
                                      '点击刷新',
                                      style: TextStyle(fontSize: 12),
                                    )),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _emailCodeCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '邮箱验证码',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: (_sendingCode || _cooldownSec > 0)
                            ? null
                            : _sendEmailCode,
                        child: Text(
                          _cooldownSec > 0
                              ? '${_cooldownSec}s'
                              : (_sendingCode ? '发送中...' : '发送验证码'),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_mode == _AuthMode.emailRegister) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '设置登录密码（6-64位）',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _submitting ? null : _submitAuth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _submitting
                        ? '处理中...'
                        : (_mode == _AuthMode.emailRegister
                              ? '注册并登录'
                              : '立即登录'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '提示：登录不会修改你首页左下角原有的头像与用户名。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (_packages.isNotEmpty) ...[
          const SizedBox(height: 16),
          _buildPackagesSection(cs),
        ],
      ],
    );
  }

  Widget _buildLoggedInView(
    BuildContext context,
    OfficialAuthProvider auth,
    ColorScheme cs,
  ) {
    final profile = auth.profile;
    final balanceYuan = profile != null
        ? '¥${profile.balanceYuan.toStringAsFixed(2)}'
        : '--';

    return RefreshIndicator(
      onRefresh: () async {
        await auth.refreshProfile();
        await _loadPackages();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          SectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/icons/qingzhou-api.png',
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile?.username.isNotEmpty == true
                                ? profile!.username
                                : '已登录官方账号',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: AppFontWeights.semibold,
                              color: cs.onSurface,
                            ),
                          ),
                          if (profile?.email.isNotEmpty == true)
                            Text(
                              profile!.email,
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '额度互通',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: AppFontWeights.semibold,
                          color: cs.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _metricTile(
                        cs,
                        label: '当前余额',
                        value: balanceYuan,
                        highlight: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile(
                        cs,
                        label: '累计充值',
                        value: profile != null
                            ? '¥${profile.totalRechargeYuan.toStringAsFixed(2)}'
                            : '--',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile(
                        cs,
                        label: '累计消耗',
                        value: profile != null
                            ? '¥${profile.totalConsumeYuan.toStringAsFixed(2)}'
                            : '--',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _buildSubscriptionSection(context, auth, cs),
          const SizedBox(height: 14),
          SectionCard(
            children: [
              ListTile(
                leading: const Icon(LucideIcons.keyRound, size: 20),
                title: const Text('轻舟API 账号直连与模型', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  auth.boundApiKey != null && auth.boundApiKey!.isNotEmpty
                      ? '已直连官方账号额度，无需创建密钥（点击可刷新最新模型）'
                      : '尚未连接，点击直连官方账号并拉取模型',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                trailing: TextButton(
                  onPressed: () async {
                    final settings = context.read<SettingsProvider>();
                    final key = await auth.ensureBoundApiKey(
                      settings,
                      forceNew: true,
                    );
                    if (!context.mounted) return;
                    final count = auth.lastSyncedModelCount;
                    showAppSnackBar(
                      context,
                      message: key != null
                          ? (count > 0
                                ? '已直连官方账号并拉取 $count 个模型'
                                : '已直连官方账号到「轻舟API」')
                          : (auth.lastError ?? '同步失败'),
                      type: key != null
                          ? NotificationType.success
                          : NotificationType.error,
                    );
                  },
                  child: const Text('同步模型'),
                ),
              ),
              Divider(
                height: 1,
                indent: 52,
                color: cs.outlineVariant.withValues(alpha: 0.2),
              ),
              ListTile(
                leading: const Icon(LucideIcons.chartColumnBig, size: 20),
                title: const Text(
                  '官方用量统计与调用日志',
                  style: TextStyle(fontSize: 14),
                ),
                subtitle: Text(
                  '查看余额汇总与每一笔模型调用记录',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 16),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const OfficialUsagePage()),
                ),
              ),
              Divider(
                height: 1,
                indent: 52,
                color: cs.outlineVariant.withValues(alpha: 0.2),
              ),
              ListTile(
                leading: const Icon(LucideIcons.userCheck, size: 20),
                title: const Text(
                  '同步网站用户名到首页',
                  style: TextStyle(fontSize: 14),
                ),
                subtitle: Text(
                  '仅更新左下角用户名，不修改原有头像',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 16),
                onTap: () async {
                  final name = profile?.username.trim() ?? '';
                  if (name.isEmpty) return;
                  await context.read<UserProvider>().setName(name);
                  if (!context.mounted) return;
                  showAppSnackBar(
                    context,
                    message: '已将首页用户名同步为：$name（原头像未变动）',
                    type: NotificationType.success,
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 52,
                color: cs.outlineVariant.withValues(alpha: 0.2),
              ),
              ListTile(
                leading: const Icon(LucideIcons.ticket, size: 20),
                title: const Text('兑换码充值', style: TextStyle(fontSize: 14)),
                trailing: const Icon(LucideIcons.chevronRight, size: 16),
                onTap: _showRedeemDialog,
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildPackagesSection(cs),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: _confirmLogout,
            icon: Icon(LucideIcons.logOut, size: 16, color: cs.error),
            label: Text('退出登录', style: TextStyle(color: cs.error)),
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionSection(
    BuildContext context,
    OfficialAuthProvider auth,
    ColorScheme cs,
  ) {
    final cards = auth.activeSubCards;
    final subModelCount = auth.lastSyncedSubModelCount;
    return SectionCard(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Icon(LucideIcons.crown, size: 18, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '我的订阅卡',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: AppFontWeights.semibold,
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () async {
                final settings = context.read<SettingsProvider>();
                final count = await auth.syncSubscriptionProvider(settings);
                if (!context.mounted) return;
                showAppSnackBar(
                  context,
                  message: count > 0
                      ? '已同步「轻舟订阅」专属供应商，共 $count 款订阅模型'
                      : (auth.activeSubCards.isNotEmpty
                            ? '全站通用订阅卡可直接使用「轻舟API」全部模型'
                            : '当前暂无生效中的渠道/单模型订阅卡'),
                  type: NotificationType.success,
                );
              },
              child: const Text('刷新订阅', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (cards.isEmpty)
          Row(
            children: [
              Expanded(
                child: Text(
                  '暂无生效中的订阅卡。开通后将自动置顶「轻舟订阅」专属供应商，只显示已订阅模型。',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                ),
                onPressed: () async {
                  final uri = Uri.parse(
                    'https://token.duxinapi.cn/console/sub-cards',
                  );
                  if (!await launchUrl(
                    uri,
                    mode: LaunchMode.externalApplication,
                  )) {
                    await launchUrl(uri, mode: LaunchMode.platformDefault);
                  }
                },
                child: const Text('去开通', style: TextStyle(fontSize: 12)),
              ),
            ],
          )
        else ...[
          if (subModelCount > 0)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '已自动置顶「轻舟订阅」专属供应商（仅含 $subModelCount 款订阅模型），选模型时直接排在最前面。',
                style: TextStyle(fontSize: 12, color: cs.primary),
              ),
            ),
          for (final card in cards)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          card.planName.isNotEmpty
                              ? card.planName
                              : card.scopeLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: AppFontWeights.semibold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '剩 ¥${card.remainYuan.toStringAsFixed(2)} / ¥${card.totalYuan.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: AppFontWeights.semibold,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          card.includedModels.isNotEmpty
                              ? '${card.scopeLabel} · ${card.includedModels.length} 款模型'
                              : card.scopeLabel,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (card.expiresAt.isNotEmpty)
                        Text(
                          '至 ${card.expiresAt.split(' ').first.split('T').first}',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _metricTile(
    ColorScheme cs, {
    required String label,
    required String value,
    bool highlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: highlight
            ? cs.primary.withValues(alpha: 0.10)
            : cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: AppFontWeights.emphasis,
              color: highlight ? cs.primary : cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackagesSection(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Text(
                '官方套餐',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: AppFontWeights.semibold,
                  color: cs.onSurface.withValues(alpha: 0.85),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _openOfficialWebsite,
                child: Text(
                  '前往官网充值 >',
                  style: TextStyle(fontSize: 12, color: cs.primary),
                ),
              ),
            ],
          ),
        ),
        SectionCard(
          padding: const EdgeInsets.all(12),
          child: _loadingPackages
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : (_packages.isEmpty
                    ? ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          '访问轻舟API官网查看最新充值方案',
                          style: TextStyle(fontSize: 14),
                        ),
                        subtitle: const Text(
                          OfficialAuthService.baseUrl,
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(LucideIcons.externalLink, size: 16),
                        onTap: _openOfficialWebsite,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _packages.map((pkg) {
                              return InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: _creatingOrder
                                    ? null
                                    : () => _startPackageRecharge(pkg),
                                child: Container(
                                  width: 102,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: cs.primary.withValues(alpha: 0.35),
                                    ),
                                    color: cs.primary.withValues(alpha: 0.05),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (pkg.badge.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          margin: const EdgeInsets.only(
                                            bottom: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cs.primary,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            pkg.badge,
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: cs.onPrimary,
                                              fontWeight:
                                                  AppFontWeights.semibold,
                                            ),
                                          ),
                                        ),
                                      Text(
                                        pkg.label.isNotEmpty
                                            ? pkg.label
                                            : '充${pkg.amountYuan.toStringAsFixed(0)}元',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: AppFontWeights.semibold,
                                          color: cs.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '¥${pkg.amountYuan.toStringAsFixed(0)}',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: AppFontWeights.emphasis,
                                          color: cs.primary,
                                        ),
                                      ),
                                      if (pkg.bonusYuan > 0)
                                        Text(
                                          '送 ¥${pkg.bonusYuan.toStringAsFixed(0)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _customAmountCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: '自定义充值金额（元）',
                                    hintText: '输入整数金额，如 50',
                                    prefixText: '¥ ',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                height: 44,
                                child: FilledButton(
                                  onPressed: _creatingOrder
                                      ? null
                                      : _startCustomRecharge,
                                  child: Text(
                                    _creatingOrder ? '下单中...' : '扫码充值',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )),
        ),
      ],
    );
  }
}

class _RechargeQrDialog extends StatefulWidget {
  const _RechargeQrDialog({
    required this.auth,
    required this.order,
    required this.packageLabel,
  });

  final OfficialAuthProvider auth;
  final OfficialRechargeOrder order;
  final String packageLabel;

  @override
  State<_RechargeQrDialog> createState() => _RechargeQrDialogState();
}

class _RechargeQrDialogState extends State<_RechargeQrDialog> {
  Timer? _pollTimer;
  String _statusText = '请扫码完成支付，支付后将自动到账';
  bool _checking = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _checkStatus(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkStatus({bool manual = false}) async {
    if (_checking || _finished) return;
    final token = widget.auth.token;
    if (token == null || token.isEmpty || widget.order.orderNo.isEmpty) return;

    _checking = true;
    try {
      final st = await widget.auth.service.fetchRechargeStatus(
        token: token,
        orderNo: widget.order.orderNo,
      );
      if (!mounted || _finished) return;
      if (st.paid) {
        _finished = true;
        _pollTimer?.cancel();
        Navigator.of(context).pop(true);
      } else if (st.autoCancelled || st.status == 'cancelled') {
        _finished = true;
        _pollTimer?.cancel();
        setState(() => _statusText = '订单已超时取消，请关闭后重新发起');
      } else if (manual) {
        setState(() => _statusText = '尚未检测到付款，请完成扫码后稍候');
      }
    } catch (_) {
    } finally {
      _checking = false;
    }
  }

  Future<void> _cancelAndClose() async {
    _pollTimer?.cancel();
    final token = widget.auth.token;
    if (!_finished &&
        token != null &&
        token.isNotEmpty &&
        widget.order.orderNo.isNotEmpty) {
      unawaited(
        widget.auth.service.cancelRechargeOrder(
          token: token,
          orderNo: widget.order.orderNo,
        ),
      );
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  Future<void> _openPayUrl() async {
    final url = widget.order.payUrl.isNotEmpty
        ? widget.order.payUrl
        : widget.order.qrContent;
    if (url.isEmpty) return;
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final channelLabel = widget.order.channel == 'alipay' ? '支付宝' : '微信';

    return AlertDialog(
      title: Text(
        '$channelLabel扫码支付 · ¥${widget.order.amountYuan.toStringAsFixed(2)}',
        style: const TextStyle(fontSize: 16),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.packageLabel,
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Container(
            width: 210,
            height: 210,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: PrettyQrView.data(data: widget.order.qrContent),
          ),
          const SizedBox(height: 12),
          Text(
            _statusText,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          if (widget.order.payUrl.startsWith('http')) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _openPayUrl,
              icon: const Icon(LucideIcons.externalLink, size: 15),
              label: Text('打开$channelLabel / 浏览器支付'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _cancelAndClose,
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => _checkStatus(manual: true),
          child: const Text('我已支付'),
        ),
      ],
    );
  }
}
