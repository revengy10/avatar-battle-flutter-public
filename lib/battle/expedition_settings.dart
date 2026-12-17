import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../profile/profile_repository.dart';
import 'battle_preferences.dart';
import 'combat_journal.dart';

class ExpeditionSettings extends StatefulWidget {
  const ExpeditionSettings({super.key, required this.profile});
  final ProfileRepository profile;
  @override
  State<ExpeditionSettings> createState() => _ExpeditionSettingsState();
}

class _ExpeditionSettingsState extends State<ExpeditionSettings> {
  final preferences = BattlePreferences.instance;
  String? _message;
  bool _busy = false;
  bool get tr => Localizations.localeOf(context).languageCode == 'tr';
  String t(String a, String b) => tr ? a : b;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = t(
            'İşlem tamamlanamadı. Mevcut kayıt korunuyor.',
            'Could not finish. Your existing save is retained.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final input = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Dünya yedeğini geri yükle', 'Restore world backup')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t(
                  'Bu işlem mevcut dünya ilerlemesinin yerine yedeği yükler. Önce mevcut yedeğini kopyala.',
                  'This replaces world progress with your backup. Copy your current backup first.',
                ),
              ),
              TextField(
                controller: input,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: t('Yedek metnini yapıştır', 'Paste backup text'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Vazgeç', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, input.text),
            child: Text(t('GERİ YÜKLE', 'RESTORE')),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    input.dispose();
    if (value == null || !mounted) return;
    await widget.profile.restoreWorld(value);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: AnimatedBuilder(
      animation: preferences,
      builder: (context, _) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('Oyun ayarları', 'Game settings'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(t('Efekt sesi', 'Sound effects')),
              Slider(
                value: preferences.sound,
                onChanged: _busy
                    ? null
                    : (v) => _run(() => preferences.update(sound: v)),
              ),
              Text(t('Müzik', 'Music')),
              Slider(
                value: preferences.music,
                onChanged: _busy
                    ? null
                    : (v) => _run(() => preferences.update(music: v)),
              ),
              SwitchListTile(
                title: Text(t('Azaltılmış hareket', 'Reduced motion')),
                value: preferences.reducedMotion,
                onChanged: _busy
                    ? null
                    : (v) => _run(() => preferences.update(reducedMotion: v)),
              ),
              SwitchListTile(
                title: Text(t('Titreşim', 'Haptics')),
                value: preferences.haptics,
                onChanged: _busy
                    ? null
                    : (v) => _run(() => preferences.update(haptics: v)),
              ),
              const Divider(),
              Text(
                t(
                  'Yerel yedek · otomatik bulut eşitleme yok',
                  'Local backup · no automatic cloud sync',
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        final backup = await widget.profile.exportWorld();
                        await Clipboard.setData(ClipboardData(text: backup));
                        if (mounted) {
                          setState(
                            () => _message = t(
                              'Dünya yedeği kopyalandı. Güvenli bir dosyaya kaydet.',
                              'World backup copied. Save it to a safe file.',
                            ),
                          );
                        }
                      }),
                child: Text(t('DÜNYA YEDEĞİNİ KOPYALA', 'COPY WORLD BACKUP')),
              ),
              TextButton(
                onPressed: _busy ? null : () => _run(_restore),
                child: Text(t('YEDEKTEN GERİ YÜKLE', 'RESTORE BACKUP')),
              ),
              if (_message != null) Text(_message!, semanticsLabel: _message),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await Clipboard.setData(
                          ClipboardData(text: await CombatJournal.export()),
                        );
                        if (mounted) {
                          setState(
                            () => _message = t(
                              'Son 30 savaşın yerel ölçümleri kopyalandı.',
                              'Local diagnostics for the last 30 battles copied.',
                            ),
                          );
                        }
                      }),
                child: Text(
                  t('SAVAŞ ÖLÇÜMLERİNİ KOPYALA', 'COPY BATTLE DIAGNOSTICS'),
                ),
              ),
              const Divider(),
              const SelectableText(
                'Flutter: ${String.fromEnvironment('FLUTTER_GIT_SHA', defaultValue: 'local')}\n'
                'Unity: ${String.fromEnvironment('UNITY_GIT_SHA', defaultValue: 'local')}\n'
                'SDK: ${String.fromEnvironment('UNITY_SDK', defaultValue: 'unverified')} · '
                'Editor: ${String.fromEnvironment('UNITY_VERSION', defaultValue: 'unknown')}\n'
                'World generator: 2 · Combat protocol: 2',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
