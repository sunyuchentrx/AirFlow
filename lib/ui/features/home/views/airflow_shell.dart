import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/airflow_theme.dart';
import '../view_models/airflow_view_model.dart';
import 'home_view.dart';
import 'model_settings_view.dart';
import 'nodes_view.dart';
import 'onboarding_view.dart';
import 'records_view.dart';

class AirFlowShell extends StatelessWidget {
  const AirFlowShell({super.key, required this.viewModel});

  final AirFlowViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            if (viewModel.initializing) {
              return Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: colors.muted,
                  ),
                ),
              );
            }

            final connected = viewModel.isConnected;
            final showGlow =
                connected && viewModel.screen == AirFlowScreen.home;

            return LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 520;
                final child = switch (viewModel.screen) {
                  AirFlowScreen.onboarding => OnboardingView(
                    viewModel: viewModel,
                  ),
                  AirFlowScreen.home => HomeView(viewModel: viewModel),
                  AirFlowScreen.nodes => NodesView(viewModel: viewModel),
                  AirFlowScreen.records => RecordsView(viewModel: viewModel),
                  AirFlowScreen.modelSettings => ModelSettingsView(
                    viewModel: viewModel,
                  ),
                };

                final surfaceContent = Stack(
                  fit: StackFit.expand,
                  children: [
                    // Subtle atmospheric emerald mist when connected
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 650),
                          curve: Curves.easeOut,
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0, -0.35),
                              radius: 1.05,
                              colors: [
                                showGlow
                                    ? colors.success.withValues(alpha: 0.085)
                                    : colors.foreground.withValues(
                                        alpha: 0.015,
                                      ),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        top: (isMac && !isWide) ? 26 : 0,
                      ),
                      child: child,
                    ),
                  ],
                );

                if (!isWide) {
                  return ColoredBox(
                    color: colors.surface,
                    child: surfaceContent,
                  );
                }

                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 388,
                        maxHeight: 628,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: colors.borderSubtle),
                          boxShadow: [
                            BoxShadow(
                              color: colors.foreground.withValues(alpha: 0.08),
                              blurRadius: 44,
                              offset: const Offset(0, 18),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: surfaceContent,
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
