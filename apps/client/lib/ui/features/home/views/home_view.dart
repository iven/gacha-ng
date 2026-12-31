import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:quaky/quaky.dart';

class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    final windowHost = context.read<QuakyWindowHost?>();
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Gacha'),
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
            ],
          ],
        ),
      ),
    );
  }
}
