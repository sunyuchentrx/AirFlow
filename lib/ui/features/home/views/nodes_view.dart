import 'package:flutter/material.dart';

import '../../../../data/services/config_compiler.dart';
import '../../../../domain/models/proxy_node.dart';
import '../../../core/airflow_theme.dart';
import '../../../core/zen_widgets.dart';
import '../view_models/airflow_view_model.dart';

class NodesView extends StatefulWidget {
  const NodesView({super.key, required this.viewModel});

  final AirFlowViewModel viewModel;

  @override
  State<NodesView> createState() => _NodesViewState();
}

class _NodesViewState extends State<NodesView> {
  String _activeGroup = ConfigCompiler.autoGroupName;
  String _selectedRegion = '全部';

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final vm = widget.viewModel;
    final allNodes = vm.nodes;

    final regions = <String>['全部'];
    for (final node in allNodes) {
      if (!regions.contains(node.region)) {
        regions.add(node.region);
      }
    }
    final activeRegion = regions.contains(_selectedRegion)
        ? _selectedRegion
        : '全部';

    final filtered = activeRegion == '全部'
        ? allNodes
        : allNodes.where((n) => n.region == activeRegion).toList();

    final currentSelectedName = _activeGroup == ConfigCompiler.aiGroupName
        ? vm.aiNode?.name
        : vm.primaryNode?.name;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
      child: Column(
        children: [
          ZenSubHeader(
            title: '选择节点',
            onBack: () => vm.navigateTo(AirFlowScreen.home),
            trailing: ZenHoverButton(
              onTap: vm.testingDelays || filtered.isEmpty
                  ? null
                  : () => vm.testNodeDelays(
                      nodeNames: filtered.map((n) => n.name).toList(),
                    ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              borderRadius: 999,
              restColor: vm.testingDelays
                  ? Colors.transparent
                  : colors.surfaceSubtle,
              child: Text(
                vm.delayTestLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: vm.testingDelays ? colors.muted : colors.foreground,
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),

          ZenSegmentedControl(
            leftLabel: '常规出口',
            rightLabel: 'AI 专线',
            isLeftSelected: _activeGroup == ConfigCompiler.autoGroupName,
            onSelectLeft: () =>
                setState(() => _activeGroup = ConfigCompiler.autoGroupName),
            onSelectRight: () =>
                setState(() => _activeGroup = ConfigCompiler.aiGroupName),
          ),

          const SizedBox(height: 12),

          // Region Filter Strip
          SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: regions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final region = regions[index];
                final selected = region == activeRegion;
                return ZenHoverButton(
                  onTap: () => setState(() => _selectedRegion = region),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  borderRadius: 999,
                  restColor: selected
                      ? colors.primary
                      : colors.surfaceSubtle.withValues(alpha: 0.7),
                  hoverColor: selected
                      ? colors.primary.withValues(alpha: 0.9)
                      : colors.hoverSurface,
                  borderColor: selected ? null : colors.borderSubtle,
                  child: Center(
                    child: Text(
                      region,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: selected
                            ? colors.primaryForeground
                            : colors.muted,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 10),

          // Polished Node List
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      '暂无可用节点',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (context, index) {
                      final node = filtered[index];
                      final isSelected = node.name == currentSelectedName;
                      return _NodeRow(
                        node: node,
                        isSelected: isSelected,
                        onTap: () => vm.selectNode(
                          group: _activeGroup,
                          nodeName: node.name,
                        ),
                      );
                    },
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
              '共 ${allNodes.length} 个节点 · 点击切换并自动保留撤销快照',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _NodeRow extends StatefulWidget {
  const _NodeRow({
    required this.node,
    required this.isSelected,
    required this.onTap,
  });

  final ProxyNode node;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_NodeRow> createState() => _NodeRowState();
}

class _NodeRowState extends State<_NodeRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final node = widget.node;
    final isSelected = widget.isSelected;
    final latency = node.latencyMs;

    final String latencyLabel;
    final Color latencyFg;
    final Color latencyBg;
    if (latency == null) {
      latencyLabel = '--';
      latencyFg = colors.muted;
      latencyBg = colors.surfaceSubtle;
    } else if (latency < 0) {
      latencyLabel = '超时';
      latencyFg = colors.danger;
      latencyBg = colors.danger.withValues(alpha: 0.12);
    } else if (latency < 120) {
      latencyLabel = '${latency}ms';
      latencyFg = colors.success;
      latencyBg = colors.success.withValues(alpha: 0.12);
    } else {
      latencyLabel = '${latency}ms';
      latencyFg = colors.muted;
      latencyBg = colors.surfaceSubtle;
    }

    final multSuffix = node.multiplier == 1.0 ? '' : ' · ${node.multiplier}x';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? colors.success.withValues(alpha: 0.08)
                : (_hovered ? colors.hoverSurface.withValues(alpha: 0.7) : Colors.transparent),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? colors.success.withValues(alpha: 0.28)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: colors.foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${node.region}$multSuffix',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: latencyBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  latencyLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: latencyFg,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 17,
                color: isSelected
                    ? colors.success
                    : colors.muted.withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
