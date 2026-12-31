# سَكِينة | Sakinah

**Windows 10 / 11 · x64 · 1.7.1**

[تحميل سَكِينة لويندوز · Download for Windows](https://sakinah-windows-beta.hospitablelime4.chatgpt.site/Sakinah-Windows-1.7.1-x64.exe) &nbsp; · &nbsp; [GitHub Releases](https://github.com/MrTurkii/Sakinah/releases/tag/windows-v1.7.1) &nbsp; · &nbsp; [SHA-256](https://sakinah-windows-beta.hospitablelime4.chatgpt.site/Sakinah-Windows-1.7.1-x64.exe.sha256)

## سَكِينة لويندوز

تعرف من النظرة الأولى كم بقي على الصلاة القادمة. تعرض سَكِينة اسم الصلاة ووقتها والعدّ التنازلي فوق صورة للحرم المكي، وتجمع مواقيت اليوم في أسفل الشاشة. وعند دخول الوقت، ينتقل العدّاد إلى الإقامة حسب المدة التي اخترتها.

تقدر تضبط تذكيرًا قبل كل صلاة، وتختار صوت التنبيه أو الأذان، وتقرأ أذكارك وتكمل تلاوتك من حيث توقفت.

![واجهة سَكِينة الرئيسية ومواقيت الصلاة في ويندوز | Sakinah prayer dashboard on Windows](docs/home.jpg)

### ودجت سطح المكتب

تابع الوقت المتبقي للأذان أو الإقامة من سطح المكتب دون فتح النافذة الرئيسية. يعرض الودجت اليوم والتاريخ الهجري، وتقدر تغيّر مكانه وشفافيته.

![معاينة ودجت سَكِينة ببيانات توضيحية | Sakinah desktop widget with sample times](docs/widget.png?rev=thuluth26)

**هذا إصدار مبدئي لويندوز فقط.** سنعيد تنظيم القوائم وترتيب الصفحات، ونحسّن طريقة عرض المواقيت وخيارات التخصيص في التحديثات القادمة. نسخ **الآيفون وأندرويد وماك** قادمة قريبًا.

### التثبيت والتحديث

نزّل المثبّت وشغّله. إذا كنت تستخدم سَكِينة لويندوز من سلسلة Flutter ‏1.6 أو 1.7، اختر «التحقق من التحديثات» من الإعدادات ثم «تحميل التحديث». أغلق التطبيق وأخفِ الودجت لهذه الجلسة قبل تشغيل المثبّت فوق النسخة الحالية. لا تحذف النسخة القديمة. سلسلة 1.5 تستخدم تثبيتًا منفصلًا.

المثبّت غير موقّع رقميًا. يمكنك مقارنة بصمته برابط SHA-256 أعلاه قبل التشغيل.

---

## Sakinah for Windows

See the next prayer, its start time and a live countdown against a photograph of the Grand Mosque in Makkah. The full day's prayer times appear along the bottom. When prayer begins, the countdown switches to iqama using the interval you set.

Choose a reminder and sound for each prayer, listen to the adhan, read daily adhkar and resume your Quran reading. The desktop widget shows the weekday, Hijri date and countdown even when the main window is closed. You can move it and adjust its opacity.

**This is an early Windows-only release.** Future updates will reorganize menus and pages and refine the prayer display and customization options. **iPhone, Android and Mac versions are coming soon.**

### Install or update

Download and run the x64 installer. On compatible Flutter 1.6 and 1.7 builds, check for updates in Settings and select the download option. Close Sakinah, hide the widget for this session and run the installer over your existing copy. Version 1.5 uses a separate installation.

The installer is unsigned. You can verify it against the SHA-256 checksum linked above.

### المصدر والبناء | Building from source

يتضمن هذا المستودع كود ويندوز وكود Flutter المشترك وملفات التشغيل اللازمة للبناء. راجع تراخيص المواد المرفقة في [إشعارات الحقوق](assets/NOTICE.txt) و[مصادر الصور](assets/photos.txt) و[تراخيص ويندوز](windows/native/licenses).

On Windows x64, use Flutter 3.50.3 with the Windows desktop toolchain, Visual Studio with Desktop development with C++, .NET 8 SDK and PowerShell 7. From the repository root, run `./tool/build-windows.ps1`. To package the build, compile `windows/Setup.iss` with Inno Setup 6. See [asset notices](assets/NOTICE.txt), [photo credits](assets/photos.txt) and [Windows licenses](windows/native/licenses).
