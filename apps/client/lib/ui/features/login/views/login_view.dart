import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/ui/features/login/view_models/login_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class LoginView extends StatelessWidget {
  const LoginView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => LoginViewModel(context.read<AuthService>()),
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Consumer<LoginViewModel>(
                builder: (context, viewModel, _) {
                  final signingInProvider = viewModel.signingInProvider;
                  final errorMessage = viewModel.errorMessage;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Sign in to Gacha',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 24),
                      _providerButton(
                        label: 'Continue with Google',
                        provider: SignInProvider.google,
                        signingInProvider: signingInProvider,
                        onPressed: viewModel.signIn,
                      ),
                      const SizedBox(height: 12),
                      _providerButton(
                        label: 'Continue with GitHub',
                        provider: SignInProvider.github,
                        signingInProvider: signingInProvider,
                        onPressed: viewModel.signIn,
                      ),
                      if (signingInProvider != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: TextButton(
                            onPressed: viewModel.cancelSignIn,
                            child: const Text('Cancel'),
                          ),
                        ),
                      if (errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            errorMessage,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _providerButton({
    required String label,
    required SignInProvider provider,
    required SignInProvider? signingInProvider,
    required Future<void> Function(SignInProvider) onPressed,
  }) {
    final isActive = signingInProvider == provider;
    return FilledButton(
      onPressed: signingInProvider != null ? null : () => onPressed(provider),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isActive) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
