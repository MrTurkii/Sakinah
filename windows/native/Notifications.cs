using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Windows.Data.Xml.Dom;
using Windows.UI.Notifications;

namespace Sakinah {
    internal sealed class Status {
        public bool legacyActive {get;set;}
        public bool allowed {get;set;}
        public bool permissionUnknown {get;set;}
        public bool renewal {get;set;}
        public long next {get;set;}
        public long testAt {get;set;}
        public bool saved {get;set;}
        public string action {get;set;}
        public bool testLeadInHistory {get;set;}
        public bool testMainInHistory {get;set;}
        public bool testInHistory {get;set;}
        public bool testElapsed {get;set;}
        public string testSound {get;set;}="";
        public bool audioTask {get;set;}
        public long renewedAt {get;set;}
        public long until {get;set;}
        public int count {get;set;}
        public string message {get;set;}="";
    }

    internal static class Notifications {
        private static string Logo => new Uri(Path.Combine(Registration.ProgramFolder,"Sakinah.png")).AbsoluteUri;
        internal static ToastNotifier Notifier() {
            return ToastNotificationManager.CreateToastNotifier(Registration.Id);
        }
        internal static bool LegacyActive() {
            if(Jobs.LegacyActive())return true;
            try {
                return ToastNotificationManager.CreateToastNotifier("Sakinah.Daily.Desktop")
                    .GetScheduledToastNotifications().Any(t=>t.Group==Schedule.Group && t.DeliveryTime>DateTimeOffset.Now);
            } catch(Exception) { return true; } // Do not risk duplicate deliveries on access denial.
        }
        private static XmlDocument Content(Notice item) {
            var xml=new XmlDocument();
            xml.LoadXml(Schedule.Markup(item,Logo));
            return xml;
        }
        private static ScheduledToastNotification Create(string group,Notice item) {
            return new ScheduledToastNotification(Content(item),DateTimeOffset.FromUnixTimeMilliseconds(item.At)){
                Tag=Schedule.Key(item.At), Group=group
            };
        }
        private static void Cancel(ToastNotifier notifier,bool testsOnly){
            foreach(var item in notifier.GetScheduledToastNotifications().ToArray())
                if(item.Group==Schedule.Tests||(!testsOnly && item.Group==Schedule.Group))notifier.RemoveFromSchedule(item);
        }
        internal static void Clear() {
            Audio.Stop();
            new LocalAlarms().Write();
            try {
                Cancel(Notifier(),false);
                ToastNotificationManager.History.Clear(Registration.Id);
            } finally {
                try { Jobs.Delete(Jobs.Play); } finally { Jobs.Delete(Jobs.Renew); }
            }
        }
        private static string VerifySound(Notice n){
            if(n==null||!n.IsMedia)return "";
            if(n.Mode=="voice" && !Audio.PrepareVoice())
                return "لم أجد صوتًا عربيًا. أضف صوتًا عربيًا من إعدادات النطق في ويندوز أو اختر تسجيل WAV شخصيًا ثم أعد الحفظ.";
            return Recording.Ready(Audio.Source(n))?"":"ملف الصوت مفقود أو تالف. أعد تثبيت سَكِينة أو اختر تسجيلًا آخر.";
        }
        // Validate each distinct recording once. A missing optional sound must
        // never discard the whole schedule. Keep the saved preferences intact
        // so renewal automatically retries after a voice or WAV is installed.
        private static string ResolveAudio(IEnumerable<Notice> notices) {
            var warnings=new List<string>();
            foreach(var group in notices.Where(x=>x.IsMedia)
                .GroupBy(x=>x.Mode=="adhan" && x.Key=="fajr"?"fajr":x.Mode)) {
                var error=VerifySound(group.First());
                if(error=="")continue;
                foreach(var n in group)n.Mode="windows";
                warnings.Add(error);
            }
            return warnings.Count==0?"":" استُخدم صوت ويندوز للتنبيهات المتأثرة. "+string.Join(" ",warnings.Distinct());
        }
        private static void Preview(ToastNotifier notifier,Notice n){
            var sample=new ToastNotification(Content(n)){Tag="sample",Group=Schedule.Tests};
            Audio.Preview(n);
            notifier.Show(sample);
        }
        private static void Apply(ToastNotifier notifier,SortedDictionary<long,Notice> plan) {
            // Compare full XML so a sound, city or format change also updates existing entries.
            var pending=new SortedDictionary<long,Notice>(plan);
            foreach(var old in notifier.GetScheduledToastNotifications().Where(n=>n.Group==Schedule.Group).ToArray()) {
                long at=old.DeliveryTime.ToUnixTimeMilliseconds();
                Notice item;
                if(pending.TryGetValue(at,out item) && old.Content.GetXml()==Content(item).GetXml())pending.Remove(at);
                else notifier.RemoveFromSchedule(old);
            }
            foreach (var item in pending.Values) {
                if (item.At>DateTimeOffset.Now.ToUnixTimeMilliseconds()+200)
                    notifier.AddToSchedule(Create(Schedule.Group,item));
            }
        }
        internal static Status Execute(string action,Entry[] entries) {
            return LocalAlarms.Locked(()=>ExecuteLocked(action,entries));
        }
        private static Status ExecuteLocked(string action,Entry[] entries) {
            var data=LocalAlarms.Read();
            var now=DateTimeOffset.Now;
            var notifier=Notifier();
            var status=new Status();
            try {status.allowed=notifier.Setting==NotificationSetting.Enabled;}
            catch(Exception e) when ((uint)e.HResult==0x80070490) {
                // The per-app settings entry may not exist on first use. Only
                // use OS-managed delivery, and never claim permission was given.
                notifier.GetScheduledToastNotifications();
                status.permissionUnknown=true;
                if ((action=="alarms" && entries.Length>0) || action=="pair" || action=="testAlarm") {
                    var notice=new Notice{Text="جارٍ إعداد تذكيرات سَكِينة",Mode="silent"};
                    var welcome=new ToastNotification(Content(notice)) {
                        Tag="start",Group="Setup",SuppressPopup=true
                    };
                    notifier.Show(welcome);
                    for(int attempt=0;attempt<10;attempt++) {
                        System.Threading.Thread.Sleep(250);
                        try {
                            notifier=Notifier();
                            status.allowed=notifier.Setting==NotificationSetting.Enabled;
                            status.permissionUnknown=false;
                            break;
                        } catch(Exception missing) when ((uint)missing.HResult==0x80070490) {}
                    }
                }
            }
            if(action=="alarms" && entries.Length==0){
                Clear();
                status.saved=true;
                status.message="أوقفت التنبيهات وتجديد الجدول على ويندوز";
                return status;
            }
            bool pair=action=="pair";
            if(pair)action="testAlarm";
            if(action=="previewSound"||action=="previewLead"||action=="testAlarm"){
                if(!status.allowed && !status.permissionUnknown){status.message="فعّل إشعارات سَكِينة من إعدادات ويندوز.";return status;}
                var rules=entries.FirstOrDefault(e=>e?.type=="rules");
                var sample=rules!=null?PrayerPlan.Example(rules,now,action=="previewLead"):
                    new Notice{Text="تنبيه تجريبي من سَكِينة",Mode="windows",Key="test"};
                if(status.permissionUnknown && sample.IsMedia)sample.Mode="windows";
                var audioWarning=ResolveAudio(new[]{sample});
                if(action=="testAlarm"){
                    bool replaceAudioTest=data.Test?.IsMedia==true;
                    sample.At=((DateTimeOffset.Now.ToUnixTimeMilliseconds()+60999)/1000)*1000;
                    Cancel(notifier,true);
                    if(pair){
                        sample.TestLeadAt=sample.At;
                        var early=new Notice{Priority=8,At=sample.At,Text="تجربة • باقي دقيقة على صلاة العصر",Detail=sample.Detail,Mode=rules?.beforeSound=="silent"?"silent":"windows"};
                        sample.At+=60000;
                        notifier.AddToSchedule(Create(Schedule.Tests,early));
                    }
                    // A failed task must not leave a silently scheduled media test.
                    if(sample.IsMedia){
                        try{Jobs.UpdateAudio(data.Audio,sample);}
                        catch(Exception){
                            sample.Mode="windows";
                            audioWarning+=" تعذّرت جدولة الصوت المخصص. استُخدم صوت ويندوز للتجربة.";
                        }
                    }
                    notifier.AddToSchedule(Create(Schedule.Tests,sample));
                    var scheduled=notifier.GetScheduledToastNotifications().Where(t=>t.Group==Schedule.Tests)
                        .Select(t=>t.DeliveryTime.ToUnixTimeMilliseconds()).ToArray();
                    if(!scheduled.Contains(sample.At)||(pair&&!scheduled.Contains(sample.At-60000))){
                        Cancel(notifier,true);
                        data.Test=null;
                        data.Write();
                        Jobs.UpdateAudio(data.Audio,null);
                        status.message="لم يؤكد ويندوز جدولة جميع إشعارات التجربة. أعد المحاولة.";
                        return status;
                    }
                    data.Test=sample;
                    data.Error="";
                    data.Write();
                    status.message=pair?"جُدولت تجربة العصر بعد دقيقة ودقيقتين.":"جُدول تنبيه بعد دقيقة. تقدر تقفل النافذة الآن.";
                    if(!sample.IsMedia && replaceAudioTest) {
                        try{Jobs.UpdateAudio(data.Audio,null);}
                        catch(Exception){status.message+=" تعذّر تحديث مهمة الصوت للصلاة.";}
                    }
                } else {
                    data.Error="";
                    data.Write();
                    Preview(notifier,sample);
                    status.message="طُلب عرض تجربة الآن. راجع مركز الإشعارات والصوت.";
                }
                status.message+=audioWarning;
            } else if(action=="alarms"||action=="refreshAlarms"||action=="renew"){
                if(action=="renew")entries=data.Items;
                if(entries.Length==0)return status;
                var plan=PrayerPlan.Build(entries,now,TimeZoneInfo.Local);
                var chosen=entries.FirstOrDefault(x=>x.type=="rules");
                // Explicitly opting out of every pre-alert must remove old slots
                // even with a non-empty prayer selection.
                var options=chosen?.options;
                bool noPreviews=options?.beforePrayer==true && !options.adhan && !options.iqama &&
                    !options.dawn && !options.duha && !options.jumua && !options.kahf &&
                    !options.night && !options.white && !options.varied &&
                    PrayerPlan.Keys.Select((key,index)=>new{key,index}).Where(k=>k.index!=1 &&
                        (chosen.selected==null || chosen.selected.Contains(k.key)))
                        .All(k=>PrayerPlan.Lead(chosen,k.index)==0);
                if(plan.Count==0 && action=="alarms" && (chosen?.selected?.Length==0||noPreviews)){
                    Clear();
                    status.saved=true;
                    status.message=noPreviews?"أُوقف التذكير المسبق لجميع الصلوات المحددة.":"أوقفت التنبيهات لأنك ألغيت تحديد جميع الصلوات.";
                    return status;
                }
                if(plan.Count==0){status.message="لا توجد مواعيد صالحة. راجع الموقع والصلوات المحددة.";return status;}
                if(!status.allowed && !status.permissionUnknown){
                    status.message="فعّل إشعارات سَكِينة في إعدادات ويندوز ثم أعد المحاولة.";
                    return status;
                }
                if(status.permissionUnknown)foreach(var n in plan.Values.Where(x=>x.IsMedia))n.Mode="windows";
                var audioWarning=ResolveAudio(plan.Values);
                var expected=plan.Keys.ToArray();
                var previous=data;
                var next=new LocalAlarms{Items=entries,Updated=now.ToUnixTimeMilliseconds(),Played=data.Played,
                    CompletedSound=data.CompletedSound,InterruptedSound=data.InterruptedSound,
                    Audio=plan.Values.Where(x=>x.IsMedia).ToArray(),Test=data.Test?.At>now.AddDays(-1).ToUnixTimeMilliseconds()?data.Test:null};
                bool restore=previous.Items.Length>0;
                // The same per-user lock guards worker claims. If registration
                // fails, scheduled toasts must carry their own sound. Persist no
                // media claims in that case, even if an earlier task survives.
                bool registered=false;
                try {
                    Jobs.UpdateAudio(next.Audio,next.Test);
                    registered=true;
                } catch(Exception){
                    if(next.Audio.Length>0){
                        foreach(var n in next.Audio)n.Mode="windows";
                        next.Audio=Array.Empty<Notice>();
                        audioWarning+=" تعذّرت جدولة الصوت المخصص. استُخدم صوت ويندوز للصلاة حتى التجديد.";
                    }
                    if(next.Test?.IsMedia==true && next.Test.At>now.ToUnixTimeMilliseconds())
                        audioWarning+=" لم يتأكد تسجيل صوت التجربة السابقة.";
                }
                try {
                    Apply(notifier,plan);
                    var confirmed=notifier.GetScheduledToastNotifications().Where(n=>n.Group==Schedule.Group)
                        .Select(n=>n.DeliveryTime.ToUnixTimeMilliseconds()).ToArray();
                    if(expected.Except(confirmed).Any(ms=>ms>DateTimeOffset.Now.ToUnixTimeMilliseconds()+2500))
                        throw new InvalidOperationException("Schedule confirmation missing");
                    next.Write();
                    status.saved=true;
                } catch(Exception){
                    if(registered)try{Jobs.UpdateAudio(previous.Audio,previous.Test);}catch(Exception){}
                    try{if(restore){
                        var oldPlan=PrayerPlan.Build(previous.Items,DateTimeOffset.Now,TimeZoneInfo.Local);
                        var claimed=new HashSet<long>(previous.Audio.Select(n=>n.At));
                        foreach(var n in oldPlan.Values.Where(n=>n.IsMedia && !claimed.Contains(n.At)))n.Mode="windows";
                        ResolveAudio(oldPlan.Values);
                        Apply(notifier,oldPlan);
                    }
                    else Apply(notifier,new SortedDictionary<long,Notice>());}catch(Exception){}
                    throw;
                }
                if(action=="alarms")status.message="حُفظت التنبيهات في ويندوز.";
                try {
                    if(action!="renew"||!Jobs.Exists(Jobs.Renew))Jobs.Register(Jobs.Renew,Array.Empty<long>());
                } catch (Exception){next.Error="تعذّر التجديد اليومي. راجع «جدولة المهام» في ويندوز.";}
                next.Error+=audioWarning;
                if(next.Error!=""){next.Write();status.message=next.Error;}
                data=next;
            }
            var saved=notifier.GetScheduledToastNotifications().ToArray();
            var list=saved.Where(t=>t.Group==Schedule.Group).Select(t=>t.DeliveryTime.ToUnixTimeMilliseconds()).OrderBy(t=>t).ToArray();
            status.count=list.Length;
            status.next=list.FirstOrDefault();
            status.until=list.LastOrDefault();
            status.testAt=saved.Where(t=>t.Group==Schedule.Tests).Select(t=>t.DeliveryTime.ToUnixTimeMilliseconds()).OrderBy(ms=>ms).FirstOrDefault();
            status.renewal=Jobs.Exists(Jobs.Renew);
            status.renewedAt=data.Updated;
            status.audioTask=Jobs.Exists(Jobs.Play);
            if(data.Test!=null && data.Test.At<=now.ToUnixTimeMilliseconds() && data.Test.At>now.AddDays(-1).ToUnixTimeMilliseconds()){
                status.testElapsed=true;
                if(data.Test.IsMedia){
                    long at=data.Test.At;
                    status.testSound=data.CompletedSound==at?"complete":data.InterruptedSound==at?"interrupted":
                        data.Played.Contains(at) && now.ToUnixTimeMilliseconds()-at<420000?"started":"unconfirmed";
                }
                try {
                    var tag=Schedule.Key(data.Test.At);
                    var history=ToastNotificationManager.History.GetHistory(Registration.Id)
                        .Where(t=>t.Group==Schedule.Tests).Select(t=>t.Tag).ToArray();
                    status.testMainInHistory=history.Contains(tag);
                    status.testLeadInHistory=data.Test.TestLeadAt>0 && history.Contains(Schedule.Key(data.Test.TestLeadAt));
                    status.testInHistory=status.testMainInHistory && (data.Test.TestLeadAt==0 || status.testLeadInHistory);
                } catch(Exception) { /* History may be restricted or cleared by the user. */ }
            }
            if(status.message=="" && data.Error!="")status.message=data.Error;
            if(action=="testAlarm" && status.testAt==0)status.message="لم يؤكد ويندوز جدولة التجربة.";
            if(status.permissionUnknown)status.message+=" تعذّرت قراءة إذن ويندوز. يتحكم النظام بالإشعار وصوته. لم يتأكد الوصول.";
            return status;
        }
    }
}
