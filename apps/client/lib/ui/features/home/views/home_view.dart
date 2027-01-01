import 'dart:async';
import 'dart:math' as math;

import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:quaky/quaky.dart';

class HomeView extends StatefulWidget {
  const HomeView({super.key});

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  bool _initialized = false;
  double _autoCollapseSeconds = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final delay = context.read<QuakyWindowHost?>()?.autoCollapseDelay;
    if (delay != null) {
      _autoCollapseSeconds = delay.inSeconds.clamp(0, 5).toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    final windowHost = context.read<QuakyWindowHost?>();
    final seconds = _autoCollapseSeconds.round();
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Gacha'),
            TextButton(
              onPressed: () => unawaited(context.read<AuthService>().signOut()),
              child: const Text('Sign out'),
            ),
            if (windowHost != null) ...[
              ValueListenableBuilder<bool>(
                valueListenable: windowHost.pinned,
                builder: (context, pinned, _) => TextButton(
                  onPressed: windowHost.togglePin,
                  child: Text(pinned ? 'Unpin' : 'Pin'),
                ),
              ),
              TextButton(
                onPressed: () {
                  windowHost.setKeepCollapsed(true);
                  Future<void>.delayed(
                    const Duration(seconds: 5),
                    () => windowHost.setKeepCollapsed(false),
                  );
                },
                child: const Text('Keep collapsed 5s'),
              ),
              TextButton(
                onPressed: () {
                  windowHost.collapse();
                  Future<void>.delayed(
                    const Duration(seconds: 3),
                    () => windowHost.expand(takeFocus: false),
                  );
                },
                child: const Text('Expand without focus 3s'),
              ),
              Text('Auto collapse: ${seconds}s'),
              SizedBox(
                width: 200,
                child: Slider(
                  value: _autoCollapseSeconds,
                  min: 0,
                  max: 5,
                  divisions: 5,
                  onChanged: (value) {
                    setState(() => _autoCollapseSeconds = value);
                    windowHost.setAutoCollapseDelay(
                      Duration(seconds: value.round()),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                key: const Key('auto-collapse-progress'),
                width: 200,
                height: 1,
                child: _AutoCollapseBar(windowHost: windowHost),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AutoCollapseBar extends StatelessWidget {
  const _AutoCollapseBar({required this.windowHost});

  final QuakyWindowHost windowHost;

  double _displayRemaining() {
    final delay = windowHost.autoCollapseDelay;
    if (delay == Duration.zero) return 1;
    final delayMicros = delay.inMicroseconds.toDouble();
    final padding = math.min(
      delayMicros * 0.1,
      Duration.microsecondsPerSecond.toDouble(),
    );
    final elapsed = 1 - windowHost.autoCollapseRemaining.value;
    return 1 - elapsed * delayMicros / (delayMicros + padding);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: windowHost.autoCollapseRemaining,
      builder: (context, _) {
        final remaining = _displayRemaining();
        final progress = 1 - remaining;
        return Transform.scale(
          scaleX: remaining,
          alignment: Alignment.center,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.from(
                alpha: 0.2 + progress * 0.8,
                red: 1,
                green: 1 - progress * 0.7,
                blue: 1 - progress * 0.6,
              ),
              borderRadius: BorderRadius.circular(0.5),
            ),
          ),
        );
      },
    );
  }
}
