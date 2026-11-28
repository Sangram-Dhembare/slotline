import 'package:flutter/material.dart';

/// Outbound call confirmation screen.
class DialPage extends StatelessWidget {
  const DialPage({super.key, required this.contactId});

  final String contactId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Calling...')),
      body: Center(
        child: Semantics(
          label: 'Outbound call dialer screen to peer $contactId',
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(Icons.call_made, size: 64),
              const SizedBox(height: 16),
              Text(
                'Calling Contact $contactId',
                style: const TextStyle(fontSize: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
