import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/official_auth_provider.dart';
import '../../../core/services/auth/official_auth_service.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/snackbar.dart';
import '../../../theme/app_font_weights.dart';
import 'official_account_page.dart';

class OfficialUsagePage extends StatefulWidget {
  const OfficialUsagePage({super.key});

  @override
  State<OfficialUsagePage> createState() => _OfficialUsagePageState();
}

class _OfficialUsagePageState extends State<OfficialUsagePage> {
  static const List<({int days, String label})> _windows = [
    (days: 1, label: '今日'),
    (days: 7, label: '近7天'),
    (days: 30, label: '近30天'),
    (days: 0, label: '全部'),
  ];

  int _selectedDays = 7;
  int _page = 1;
  int _total = 0;
  int _totalCalls = 0;
  int _totalTokens = 0;
  double _totalBilledCredits = 0.0;
  final List<OfficialCallLogItem> _items = [];

  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reload();
    });
  }

  Future<void> _reload() async {
    final auth = context.read<OfficialAuthProvider>();
    final token = auth.token;
    if (token == null || token.isEmpty) return;

    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
    });
    try {
      await auth.refreshProfile(silent: true);
      final data = await auth.service.fetchCalls(
        token,
        page: 1,
        size: 20,
        days: _selectedDays,
      );
      if (!mounted) return;
      setState(() {
        _total = data.total;
        _totalCalls = data.totalCalls;
        _totalTokens = data.totalTokens;
        _totalBilledCredits = data.totalBilledCredits;
        _items
          ..clear()
          ..addAll(data.items);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.length >= _total) return;
    final auth = context.read<OfficialAuthProvider>();
    final token = auth.token;
    if (token == null || token.isEmpty) return;

    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final data = await auth.service.fetchCalls(
        token,
        page: nextPage,
        size: 20,
        days: _selectedDays,
      );
      if (!mounted) return;
      setState(() {
        _page = nextPage;
        _total = data.total;
        _items.addAll(data.items);
      });
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: '加载更多失败：$e',
        type: NotificationType.error,
      );
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _formatTime(String raw) {
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return raw;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  String _formatTokens(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(2)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }

  String _formatDuration(int ms) {
    if (ms <= 0) return '-';
    if (ms >= 1000) return '${(ms / 1000).toStringAsFixed(2)}s';
    return '${ms}ms';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<OfficialAuthProvider>();
    final cs = Theme.of(context).colorScheme;

    if (!auth.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('官方用量统计')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.chartColumnBig,
                  size: 44,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  '请先登录官方账号',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '登录后可实时查看账号余额、用量统计与每一笔调用日志',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final authProvider = context.read<OfficialAuthProvider>();
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const OfficialAccountPage(),
                      ),
                    );
                    if (mounted && authProvider.isLoggedIn) {
                      _reload();
                    }
                  },
                  child: const Text('前往登录 / 注册'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final profile = auth.profile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('官方用量统计'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            onPressed: _loading ? null : _reload,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _windows.map((w) {
                  final selected = _selectedDays == w.days;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(w.label),
                      selected: selected,
                      onSelected: (v) {
                        if (!v || _selectedDays == w.days) return;
                        setState(() => _selectedDays = w.days);
                        _reload();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _summaryBox(
                          cs,
                          label: '当前余额',
                          value: profile != null
                              ? '¥${profile.balanceYuan.toStringAsFixed(2)}'
                              : '--',
                          sub: profile != null
                              ? '${profile.balanceCredits.toStringAsFixed(2)} 积分'
                              : null,
                          highlight: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _summaryBox(
                          cs,
                          label: '期间消耗',
                          value:
                              '¥${(_totalBilledCredits / 100.0).toStringAsFixed(4)}',
                          sub: '${_totalBilledCredits.toStringAsFixed(2)} 积分',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _summaryBox(
                          cs,
                          label: '调用次数',
                          value: '$_totalCalls',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _summaryBox(
                          cs,
                          label: '消耗 Token',
                          value: _formatTokens(_totalTokens),
                        ),
                      ),
                    ],
                  ),
                  if (_items.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _summaryBox(
                            cs,
                            label: '平均首字延迟',
                            value: _avgTtftLabel(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _summaryBox(
                            cs,
                            label: '平均总耗时',
                            value: _avgDurationLabel(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Row(
                children: [
                  Text(
                    '调用日志',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFontWeights.semibold,
                      color: cs.onSurface.withValues(alpha: 0.85),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '共 $_total 条',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (_loading && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_error != null && _items.isEmpty)
              SectionCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      style: TextStyle(fontSize: 13, color: cs.error),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _reload,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              )
            else if (_items.isEmpty)
              SectionCard(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    '当前时间段暂无调用记录',
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else ...[
              SectionCard(
                children: [
                  for (int i = 0; i < _items.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 14,
                        endIndent: 14,
                        color: cs.outlineVariant.withValues(alpha: 0.2),
                      ),
                    _buildLogRow(cs, _items[i]),
                  ],
                ],
              ),
              if (_items.length < _total) ...[
                const SizedBox(height: 12),
                Center(
                  child: OutlinedButton(
                    onPressed: _loadingMore ? null : _loadMore,
                    child: Text(_loadingMore ? '加载中...' : '加载更多'),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _summaryBox(
    ColorScheme cs, {
    required String label,
    required String value,
    String? sub,
    bool highlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(
              sub,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  String _avgTtftLabel() {
    final samples = [
      for (final item in _items)
        if (item.ttftMs != null && item.ttftMs! > 0) item.ttftMs!,
    ];
    if (samples.isEmpty) return '--';
    final avg = samples.reduce((a, b) => a + b) ~/ samples.length;
    return _formatDuration(avg);
  }

  String _avgDurationLabel() {
    final samples = [
      for (final item in _items)
        if (item.durationMs > 0) item.durationMs,
    ];
    if (samples.isEmpty) return '--';
    final avg = samples.reduce((a, b) => a + b) ~/ samples.length;
    return _formatDuration(avg);
  }

  Widget _latencyBadge(
    ColorScheme cs, {
    required String label,
    Color? color,
  }) {
    final fg = color ?? cs.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: color != null ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: color != null
              ? AppFontWeights.semibold
              : AppFontWeights.regular,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildLogRow(ColorScheme cs, OfficialCallLogItem item) {
    final isOk = item.status == 'ok';
    final statusColor = isOk
        ? Colors.green
        : (item.status == 'processing' ? Colors.orange : cs.error);
    final statusLabel = isOk
        ? '成功'
        : (item.status == 'processing' ? '处理中' : '失败');
    final ttft = item.ttftMs;
    final ttftColor = ttft == null
        ? null
        : (ttft < 1500
              ? Colors.green
              : (ttft < 4000 ? Colors.orange : cs.error));
    final tps = item.tokensPerSecond;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: AppFontWeights.semibold,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '¥${item.billedYuan.toStringAsFixed(4)}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: AppFontWeights.semibold,
                  color: cs.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (ttft != null && ttft > 0)
                _latencyBadge(
                  cs,
                  label: '首字 ${_formatDuration(ttft)}',
                  color: ttftColor,
                ),
              _latencyBadge(
                cs,
                label: '总耗时 ${_formatDuration(item.durationMs)}',
              ),
              if (tps != null && tps > 0)
                _latencyBadge(
                  cs,
                  label: '${tps.toStringAsFixed(1)} tok/s',
                ),
              if (item.cacheHitTokens > 0)
                _latencyBadge(
                  cs,
                  label: '缓存命中 ${item.cacheHitTokens}',
                  color: Colors.teal,
                ),
              if (item.source != null && item.source!.isNotEmpty)
                _latencyBadge(cs, label: item.source!),
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                _formatTime(item.createdAt),
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
              Text(
                '输入 ${item.promptTokens} / 输出 ${item.completionTokens}',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
              if (item.keyName != null && item.keyName!.isNotEmpty)
                Text(
                  '令牌 ${item.keyName}',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
            ],
          ),
          if (item.error.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              item.error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: cs.error),
            ),
          ],
        ],
      ),
    );
  }
}
