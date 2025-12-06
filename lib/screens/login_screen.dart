import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';

class LoginScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context, listen: false);

    return Scaffold(
      appBar: AppBar(title: Text('Mandi Trader - Sign in')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              'Welcome to Mandi Trader',
                style: Theme.of(context).textTheme.titleLarge,
                ),
            SizedBox(height: 24),
            ElevatedButton.icon(
              icon: Icon(Icons.login),
              label: Text('Sign in with Google'),
              onPressed: () async {
                try {
                  await auth.signInWithGoogle();
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sign-in failed: $e')));
                }
              },
            ),
            SizedBox(height: 12),
            Text('Signed-in state persists across app restarts.'),
          ]),
        ),
      ),
    );
  }
}
