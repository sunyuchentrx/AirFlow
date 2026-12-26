import 'package:flutter/material.dart';

import '../../../core/airflow_theme.dart';
import '../../../core/zen_widgets.dart';
import '../view_models/airflow_view_model.dart';

class OnboardingView extends StatefulWidget {
  const OnboardingView({super.key, required this.viewModel});

  final AirFlowViewModel viewModel;

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends State<OnboardingView> {
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: widget.viewModel.subscriptionUrl ?? '',
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final vm = widget.viewModel;
    final canGoBack = vm.nodes.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
      child: Column(
        children: [
          Row(
            children: [
              if (canGoBack)
                ZenHoverButton(
                  onTap: () => vm.navigateTo(AirFlowScreen.home),
                  padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                  borderRadius: 999,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.chevron_left_rounded,
                        size: 18,
                        color: colors.muted,
                      ),
                      Text(
                        '返回',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              const Spacer(),
            ],
          ),
          Expanded(
            child: Center(
              child: vm.importing
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.success,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          vm.importProgress.isEmpty
                              ? '正在处理…'
                              : vm.importProgress,
                          style: TextStyle(fontSize: 12, color: colors.muted),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Logo with subtle ambient aura
                        SizedBox(
                          width: 108,
                          height: 108,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 108,
                                height: 108,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      colors.success.withValues(alpha: 0.16),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  boxShadow: [
                                    BoxShadow(
                                      color: colors.foreground.withValues(
                                        alpha: 0.16,
                                      ),
                                      blurRadius: 20,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(18),
                                  child: Image.asset(
                                    'assets/icon/airflow_logo.png',
                                    width: 68,
                                    height: 68,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '粘贴订阅链接',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.45,
                            color: colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '剩下的自动配置与选路，全部交给我',
                          style: TextStyle(fontSize: 12.5, color: colors.muted),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        ZenTextField(
                          controller: _urlController,
                          hint: 'https://...',
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.go,
                          onSubmitted: (v) => vm.importSubscription(v),
                          borderRadius: 999,
                          verticalPadding: 13,
                        ),
                        if (vm.importError != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            vm.importError!,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.danger,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () =>
                                vm.importSubscription(_urlController.text),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: colors.primaryForeground,
                              elevation: 2,
                              shadowColor: colors.foreground.withValues(
                                alpha: 0.2,
                              ),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              textStyle: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            child: const Text('开始连接'),
                          ),
                        ),
                        const SizedBox(height: 14),
                        ZenHoverButton(
                          onTap: () => vm.importDemoSubscription(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          borderRadius: 999,
                          child: Text(
                            '使用示例链接体验',
                            style: TextStyle(fontSize: 12, color: colors.muted),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
