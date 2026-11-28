import 'package:flutter/material.dart';

/// Developer diagnostics and logs inspector screen (dev flavor only).
class DebugPage extends StatelessWidget {
  const DebugPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dev Diagnostics')),
      body: Center(
        child: Semantics(
          label: 'Developer diagnostics screen with raw logs and chain status',
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const <Widget>[
              Icon(Icons.bug_report, size: 64),
              SizedBox(height: 16),
              Text(
                'Local Validator Diagnostics',
                style: TextStyle(fontSize: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
