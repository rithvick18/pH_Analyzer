import 'package:flutter/material.dart';
import '../services/gemini_validator_service.dart';

class GeminiSettingsScreen extends StatefulWidget {
  const GeminiSettingsScreen({super.key});
  @override
  State<GeminiSettingsScreen> createState() => _GeminiSettingsScreenState();
}

class _GeminiSettingsScreenState extends State<GeminiSettingsScreen> {
  final controller = TextEditingController();
  bool saved = false;
  bool busy = false;
  bool visible = false;
  bool adultResearch = false;
  String? error;

  @override
  void initState() {
    super.initState();
    controller.addListener(() {
      if (mounted) setState(() {});
    });
    GeminiValidatorService.readKey()
        .then((key) {
          if (mounted) setState(() => saved = key != null && key.isNotEmpty);
        })
        .catchError((Object _) {
          if (mounted) setState(() => error = 'Could not read secure storage.');
        });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await GeminiValidatorService.testKey(controller.text);
      await GeminiValidatorService.saveKey(controller.text);
      controller.clear();
      if (mounted) setState(() => saved = true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is PadValidationException
              ? e.toString()
              : 'Could not verify or save the key. Check the connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove() async {
    try {
      await GeminiValidatorService.deleteKey();
      if (mounted) setState(() => saved = false);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not delete the saved key.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gemini validation setup')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Enter your own Gemini API key for adult research. The key is stored in this device’s secure storage. You can choose to send a photo to Gemini for a dye-pad identity check. Color comparisons are performed on this device.',
          ),
          const SizedBox(height: 20),
          Text(
            saved
                ? 'Gemini API key saved on this device.'
                : 'Color comparisons are available without an API key.',
          ),
          TextField(
            controller: controller,
            obscureText: !visible,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: saved ? 'Replace API key' : 'Gemini API key',
              suffixIcon: IconButton(
                tooltip: visible ? 'Hide key' : 'Show key',
                onPressed: () => setState(() => visible = !visible),
                icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
              ),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: adultResearch,
            onChanged: busy
                ? null
                : (value) => setState(() => adultResearch = value ?? false),
            title: const Text(
              'I am 18 or older and using Gemini for adult research.',
            ),
          ),
          FilledButton(
            onPressed: busy || !adultResearch || controller.text.trim().isEmpty
                ? null
                : save,
            child: Text(
              busy ? 'Testing connection…' : 'Test connection and save',
            ),
          ),
          if (saved)
            TextButton(
              onPressed: busy ? null : remove,
              child: const Text('Delete saved API key'),
            ),
          if (saved)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
        ],
      ),
    ),
  );
}
