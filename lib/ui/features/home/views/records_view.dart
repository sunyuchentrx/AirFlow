import 'package:flutter/material.dart';

import '../../../core/airflow_theme.dart';
import '../../../core/zen_widgets.dart';
import '../view_models/airflow_view_model.dart';

class RecordsView extends StatefulWidget {
  const RecordsView({super.key, required this.viewModel});

  final AirFlowViewModel viewModel;

  @override
  State<RecordsView> createState() => _RecordsViewState();
}

class _RecordsViewState extends State<RecordsView> {
  bool _showYaml = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final vm = widget.viewModel;
    final reversedSnaps = vm.snapshots.reversed.toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
      child: Column(
        children: [
          ZenSubHeader(
            title: '偏好与记录',
            onBack: () => vm.navigateTo(AirFlowScreen.home),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                Text(
                  '当前偏好',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                if (vm.intents.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      '暂无自定义偏好，全部自动选路。',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  )
                else
                  ...vm.intents.map((intent) {
                    final isDirect = intent.policy == 'DIRECT';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceSubtle.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: intent.target,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: colors.foreground,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '  →  ',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.muted,
                                    ),
                                  ),
                                  TextSpan(
                                    text: intent.policyDisplay,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDirect
                                          ? colors.muted
                                          : colors.success,
                                    ),
                                  ),
                                ],
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ZenHoverButton(
                            onTap: () => vm.removeIntent(intent.id),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            borderRadius: 6,
                            child: Text(
                              '移除',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: 20),
                Text(
                  '最近变更',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                if (reversedSnaps.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      '暂无变更记录。',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  )
                else
                  ...List.generate(reversedSnaps.length, (idx) {
                    final snap = reversedSnaps[idx];
                    final isCurrent = idx == 0;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: colors.borderSubtle),
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            snap.timeLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: colors.muted,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              snap.description,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.foreground,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (isCurrent)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.success.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '当前',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: colors.success,
                                ),
                              ),
                            )
                          else
                            ZenHoverButton(
                              onTap: () {
                                vm.restoreSnapshot(snap.version);
                                vm.navigateTo(AirFlowScreen.home);
                              },
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              borderRadius: 6,
                              child: Text(
                                '恢复',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceSubtle.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '全局增强（TUN 模式）',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '接管终端与全部应用，需系统授权',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: vm.tunEnabled,
                            onChanged: vm.busy ? null : vm.toggleTun,
                            activeTrackColor: colors.success,
                          ),
                        ],
                      ),
                      Divider(height: 20, color: colors.borderSubtle),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '订阅节点 · 共 ${vm.nodes.length} 个',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.foreground,
                              ),
                            ),
                          ),
                          ZenHoverButton(
                            onTap: vm.refreshing
                                ? null
                                : vm.refreshSubscription,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            borderRadius: 999,
                            restColor: colors.surface,
                            borderColor: colors.borderSubtle,
                            child: Text(
                              vm.refreshing ? '更新中…' : '更新订阅',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.foreground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),
                ZenHoverButton(
                  onTap: () => setState(() => _showYaml = !_showYaml),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  borderRadius: 8,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _showYaml ? '收起底层配置预览' : '查看底层配置预览（只读）',
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _showYaml
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: colors.muted,
                      ),
                    ],
                  ),
                ),
                if (_showYaml) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    child: SelectableText(
                      vm.compiledYamlPreview.isEmpty
                          ? '# 尚未生成配置'
                          : vm.compiledYamlPreview,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        height: 1.45,
                        color: colors.foreground,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Quiet footer
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.borderSubtle)),
            ),
            child: Text(
              vm.coreModeSummary,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
