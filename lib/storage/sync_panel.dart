import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'store.dart';
import 'firebase.dart';

class SyncPanel extends StatefulWidget {
  const SyncPanel({super.key, required this.store});
  final SakinahStore store;
  @override
  State<SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<SyncPanel> {
  final email = TextEditingController(),
      password = TextEditingController(),
      backup = TextEditingController();

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    backup.dispose();
    super.dispose();
  }

  void show(String s) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> sign(bool register) async {
    if (email.text.trim().isEmpty || password.text.length < 6) {
      show('أدخل البريد وكلمة مرور من ستة أحرف على الأقل');
      return;
    }
    final secret = password.text;
    password.clear();
    FocusScope.of(context).unfocus();
    await widget.store.login(email.text, secret, register: register);
  }

  Future<void> restore() async {
    final raw = backup.text.trim();
    if (raw.isEmpty) {
      show('ألصق نص النسخة أولًا');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('استعادة البيانات؟'),
        content: const Text(
          'ستستبدل النسخة الأقسام والأذكار الشخصية والمفضلة والعلامات والعداد التي تتضمنها، وستُصفّر تكرارات الأذكار المستعادة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    try {
      await widget.store.restore(raw);
      if (!mounted) return;
      backup.clear();
      show(widget.store.warning ?? 'تمت الاستعادة');
    } on FormatException {
      show('نص النسخة غير صالح');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final heading = Theme.of(context).textTheme.titleLarge;
    return Scaffold(
      appBar: AppBar(title: const Text('الحفظ والمزامنة')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 630),
            child: ListenableBuilder(
              listenable: s,
              builder: (_, child) => ListView(
                padding: const EdgeInsets.all(22),
                children: [
                  if (s.warning != null) ...[
                    Text(
                      s.warning!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    OutlinedButton(
                      onPressed: s.flush,
                      child: const Text('إعادة محاولة الحفظ'),
                    ),
                  ],
                  Text('على هذا الجهاز', style: heading),
                  const SizedBox(height: 10),
                  const Text(
                    'تُحفظ بياناتك محليًا دون حساب. يمكنك نقل الأقسام والأذكار الشخصية والمفضلة والعلامات والعداد بنسخة نصية. قد تحتوي النسخة على أسماء خاصة، فاحتفظ بها في مكان آمن.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: s.exportJson()),
                      );
                      show('نُسخت البيانات إلى الحافظة');
                    },
                    label: const Text('نسخ البيانات'),
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('استعادة نسخة نصية'),
                    children: [
                      TextField(
                        controller: backup,
                        minLines: 3,
                        maxLines: 6,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'نص النسخة',
                        ),
                      ),
                      OutlinedButton(
                        onPressed: restore,
                        child: const Text('استعادة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text('بين أجهزتك', style: heading),
                  const SizedBox(height: 10),
                  if (!firebaseConfigured)
                    const Text(
                      'لم تُهيّأ خدمة Firebase في هذه النسخة. يمكنك استخدام التطبيق دون تسجيل الدخول.',
                    )
                  else ...[
                    const Text(
                      'تسجيل الدخول يفعّل مزامنة الختمة وآخر موضع للقراءة وتفضيلات العرض والحساب عبر Firebase. قد تتغير بياناتك حسب آخر تعديل. استخدم حسابك الشخصي فقط. تبقى المواقع والتنبيهات والتسجيلات والأذكار الشخصية على جهازك. تنتهي الجلسة بإغلاق التطبيق بالكامل.',
                    ),
                    if (s.syncMessage != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(s.syncMessage!),
                      ),
                    if (s.syncing) const LinearProgressIndicator(),
                    if (s.signedIn) ...[
                      FilledButton(
                        onPressed: s.syncing ? null : s.synchronize,
                        child: const Text('مزامنة الآن'),
                      ),
                      TextButton(
                        onPressed: s.logout,
                        child: const Text('تسجيل الخروج'),
                      ),
                    ] else ...[
                      TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'البريد الإلكتروني',
                        ),
                      ),
                      TextField(
                        controller: password,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'كلمة المرور',
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: s.syncing ? null : () => sign(false),
                        child: const Text('دخول ومزامنة'),
                      ),
                      TextButton(
                        onPressed: s.syncing ? null : () => sign(true),
                        child: const Text('إنشاء حساب ومزامنة'),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
