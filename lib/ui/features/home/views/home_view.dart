import 'package:flutter/material.dart';

import '../../../../domain/models/routing_intent.dart';
import '../../../core/airflow_theme.dart';
import '../../../core/zen_widgets.dart';
import '../view_models/airflow_view_model.dart';

class HomeView extends StatefulWidget {
  const HomeView({super.key, required this.viewModel});

  final AirFlowViewModel viewModel;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView>
    with SingleTickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  late final AnimationController _breathController;
  late final Animation<double> _breathScale;
  late final Animation<double> _breathOpacity;
  bool _orbHovered = false;
  bool _orbPressed = false;

  @override
  void initState() {
    super.initState();
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..repeat(reverse: true);
    _breathScale = Tween<double>(begin: 1.0, end: 1.2).animate(
      CurvedAnimation(parent: _breathController, curve: Curves.easeInOut),
    );
    _breathOpacity = Tween<double>(begin: 0.14, end: 0.02).animate(
      CurvedAnimation(parent: _breathController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _breathController.dispose();
    _inputController.dispose();
    super.dispose();
  }

  void _submitPrompt([String? overrideText]) {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty) return;
    _inputController.clear();
    widget.viewModel.sendPrompt(text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final vm = widget.viewModel;
    final connected = vm.isConnected;
    final primary = vm.primaryNode;
    final ai = vm.aiNode;
    final hasAiPreset = vm.intents.any(
      (i) => i.matchType == IntentMatchType.aiPreset,
    );

    final primarySubtitle = connected
        ? (primary == null
              ? '已就绪'
              : '${primary.name}${(primary.latencyMs != null && primary.latencyMs! > 0) ? ' · ${primary.latencyMs}ms' : ''}${vm.tunEnabled ? ' · TUN' : ''}')
        : '点击上方按钮开始';

    final showAiWhisper =
        connected && hasAiPreset && ai != null && ai.name != primary?.name;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
      child: Column(
        children: [
          // Top quiet bar with logo + hoverable links
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: [
                    BoxShadow(
                      color: colors.foreground.withValues(alpha: 0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset(
                    'assets/icon/airflow_logo.png',
                    width: 22,
                    height: 22,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'AirFlow',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.35,
                  color: colors.foreground,
                ),
              ),
              const Spacer(),
              _HeaderNavPill(
                label: '节点',
                onTap: () => vm.navigateTo(AirFlowScreen.nodes),
              ),
              const SizedBox(width: 2),
              _HeaderNavPill(
                label: '记录',
                onTap: () => vm.navigateTo(AirFlowScreen.records),
              ),
              const SizedBox(width: 2),
              _HeaderNavPill(
                label: '模型',
                onTap: () => vm.navigateTo(AirFlowScreen.modelSettings),
              ),
              const SizedBox(width: 2),
              _HeaderNavPill(
                label: '导入',
                onTap: () => vm.navigateTo(AirFlowScreen.onboarding),
              ),
            ],
          ),

          // Center Hero: Sculpted Breathing Power Orb
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _orbHovered = true),
                  onExit: (_) => setState(() {
                    _orbHovered = false;
                    _orbPressed = false;
                  }),
                  child: GestureDetector(
                    onTapDown: (_) => setState(() => _orbPressed = true),
                    onTapUp: (_) => setState(() => _orbPressed = false),
                    onTapCancel: () => setState(() => _orbPressed = false),
                    onTap: vm.toggleConnection,
                    child: Semantics(
                      button: true,
                      label: connected ? '断开连接' : '开始连接',
                      child: AnimatedScale(
                        scale: _orbPressed ? 0.94 : (_orbHovered ? 1.03 : 1.0),
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        child: SizedBox(
                          width: 152,
                          height: 152,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Multi-layer breathing halo
                              if (connected)
                                AnimatedBuilder(
                                  animation: _breathController,
                                  builder: (context, _) {
                                    return Transform.scale(
                                      scale: _breathScale.value,
                                      child: Container(
                                        width: 120,
                                        height: 120,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: RadialGradient(
                                            colors: [
                                              colors.success.withValues(
                                                alpha: _breathOpacity.value,
                                              ),
                                              Colors.transparent,
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),

                              // Precision outer ring
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                width: 118,
                                height: 118,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: connected
                                      ? colors.success.withValues(alpha: 0.05)
                                      : colors.surfaceSubtle.withValues(
                                          alpha: 0.45,
                                        ),
                                  border: Border.all(
                                    color: connected
                                        ? colors.success.withValues(alpha: 0.36)
                                        : (_orbHovered
                                              ? colors.border
                                              : colors.borderSubtle),
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: connected
                                          ? colors.success.withValues(
                                              alpha: 0.14,
                                            )
                                          : colors.foreground.withValues(
                                              alpha: 0.04,
                                            ),
                                      blurRadius: connected ? 28 : 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  // Tactile sculpted inner button
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 280),
                                    width: 84,
                                    height: 84,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: connected
                                            ? [
                                                colors.accentGlow.withValues(
                                                  alpha: 0.24,
                                                ),
                                                colors.success.withValues(
                                                  alpha: 0.10,
                                                ),
                                              ]
                                            : [
                                                colors.surface,
                                                colors.surfaceSubtle,
                                              ],
                                      ),
                                      border: Border.all(
                                        color: connected
                                            ? colors.success.withValues(
                                                alpha: 0.32,
                                              )
                                            : colors.borderSubtle,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: colors.foreground.withValues(
                                            alpha: 0.06,
                                          ),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.power_settings_new_rounded,
                                      size: 32,
                                      color: connected
                                          ? colors.success
                                          : colors.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Status indicator row
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: connected
                            ? colors.success
                            : colors.muted.withValues(alpha: 0.45),
                        boxShadow: connected
                            ? [
                                BoxShadow(
                                  color: colors.success.withValues(alpha: 0.5),
                                  blurRadius: 6,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      connected ? '已连接' : '未连接',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.25,
                        color: colors.foreground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Sleek clickable Route Capsule
                ZenHoverButton(
                  onTap: connected && vm.nodes.isNotEmpty
                      ? () => vm.navigateTo(AirFlowScreen.nodes)
                      : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  borderRadius: 999,
                  restColor: connected
                      ? colors.surfaceSubtle.withValues(alpha: 0.8)
                      : Colors.transparent,
                  borderColor: connected ? colors.borderSubtle : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        primarySubtitle,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: connected
                              ? FontWeight.w500
                              : FontWeight.w400,
                          color: connected ? colors.foreground : colors.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (connected && vm.nodes.isNotEmpty) ...[
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 14,
                          color: colors.muted,
                        ),
                      ],
                    ],
                  ),
                ),

                if (showAiWhisper) ...[
                  const SizedBox(height: 6),
                  Text(
                    'AI · ${ai.name}',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.muted.withValues(alpha: 0.85),
                    ),
                  ),
                ],
                if (vm.isDemoMode) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '演示模式',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Collapsible glass-tinted Whisper Card
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: vm.whisper.visible
                ? Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
                    decoration: BoxDecoration(
                      color: colors.surfaceSubtle.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    child: vm.whisper.loading
                        ? Row(
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.7,
                                  color: colors.success,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  vm.whisper.text,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.muted,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: colors.success,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      vm.whisper.text,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.5,
                                        color: colors.foreground,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (vm.whisper.undoVersion != null) ...[
                                    ZenHoverButton(
                                      onTap: vm.undoLast,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      borderRadius: 6,
                                      child: Text(
                                        '撤销',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: colors.success,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  ZenHoverButton(
                                    onTap: vm.dismissWhisper,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    borderRadius: 6,
                                    child: Text(
                                      '收起',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                  )
                : const SizedBox.shrink(),
          ),

          // Quiet hoverable suggestion chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _GhostSuggestion(
                  label: 'ChatGPT 打不开',
                  onTap: () => _submitPrompt('ChatGPT 打不开'),
                ),
                const SizedBox(width: 7),
                _GhostSuggestion(
                  label: '换更快的',
                  onTap: () => _submitPrompt('换更快的'),
                ),
                const SizedBox(width: 7),
                _GhostSuggestion(
                  label: '公司内网直连',
                  onTap: () => _submitPrompt('公司内网直连'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Raycast-style focus-illuminated command pill
          ZenTextField(
            controller: _inputController,
            hint: '说一句，剩下的交给我…',
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _submitPrompt(),
            borderRadius: 999,
            verticalPadding: 11,
            leading: Icon(
              Icons.auto_awesome_rounded,
              size: 15,
              color: colors.muted.withValues(alpha: 0.8),
            ),
            trailing: MouseRegion(
              cursor: vm.busy
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.click,
              child: GestureDetector(
                onTap: vm.busy ? null : () => _submitPrompt(),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: vm.busy
                        ? colors.muted.withValues(alpha: 0.3)
                        : colors.primary,
                    boxShadow: vm.busy
                        ? null
                        : [
                            BoxShadow(
                              color: colors.foreground.withValues(alpha: 0.14),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    size: 15,
                    color: colors.primaryForeground,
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

class _HeaderNavPill extends StatelessWidget {
  const _HeaderNavPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    return ZenHoverButton(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      borderRadius: 7,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.muted,
        ),
      ),
    );
  }
}

class _GhostSuggestion extends StatelessWidget {
  const _GhostSuggestion({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    return ZenHoverButton(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
      borderRadius: 999,
      restColor: colors.surfaceSubtle.withValues(alpha: 0.7),
      borderColor: colors.borderSubtle,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: colors.muted,
        ),
      ),
    );
  }
}
