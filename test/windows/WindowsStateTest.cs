// Portable regression test for the real Notifications.cs, Ledger.cs and LocalAlarms.cs.
// In-memory Windows interfaces below are compiled ONLY by test/windows/Verify.csproj with State=true.
// They do not exercise Windows, play sounds or constitute evidence of notification delivery.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Xml.Linq;
using Windows.Data.Xml.Dom;
using Windows.UI.Notifications;

namespace System.Web.Script.Serialization {
    sealed class JavaScriptSerializer {
        internal string Serialize<T>(T value)=>JsonSerializer.Serialize(value);
        internal T Deserialize<T>(string value)=>JsonSerializer.Deserialize<T>(value);
    }
}
namespace Windows.Data.Xml.Dom {
    sealed class XmlDocument {
        XElement xml;
        public void LoadXml(string s){xml=XElement.Parse(s);}
        public string GetXml()=>xml.ToString(SaveOptions.DisableFormatting);
    }
}
namespace Windows.UI.Notifications {
    enum NotificationSetting { Enabled, DisabledForApplication }
    class ToastNotification {
        public bool SuppressPopup;
        public string Tag,Group;
        public XmlDocument Content;
        internal ToastNotification(XmlDocument xml){Content=xml;}
    }
    sealed class ScheduledToastNotification: ToastNotification {
        public DateTimeOffset DeliveryTime;
        internal ScheduledToastNotification(XmlDocument xml,DateTimeOffset at):base(xml){DeliveryTime=at;}
    }
    sealed class ToastNotifier {
        public bool MissingSetting;
        private NotificationSetting setting;
        public NotificationSetting Setting {
            get {if(MissingSetting)throw new System.Runtime.InteropServices.COMException("missing",unchecked((int)0x80070490));return setting;}
            set {setting=value;}
        }
        public int Operations;
        public bool SkipNext;
        public List<ScheduledToastNotification> Queue=new List<ScheduledToastNotification>();
        internal ScheduledToastNotification[] GetScheduledToastNotifications()=>Queue.ToArray();
        internal void AddToSchedule(ScheduledToastNotification t){
            Operations++;
            if(SkipNext){SkipNext=false;return;}
            Queue.Add(t);
        }
        internal void RemoveFromSchedule(ScheduledToastNotification t){Operations++;Queue.Remove(t);}
        internal void Show(ToastNotification t){ToastNotificationManager.History.Rows.Add(t);}
    }
    sealed class HistoryStore {
        public List<ToastNotification> Rows=new List<ToastNotification>();
        internal void Clear(string id){Rows.Clear();}
        internal ToastNotification[] GetHistory(string id)=>Rows.ToArray();
    }
    static class ToastNotificationManager {
        internal static HistoryStore History=new HistoryStore();
        private static ToastNotifier notifier=new ToastNotifier();
        internal static ToastNotifier CreateToastNotifier(string id)=>notifier;
    }
}
namespace Sakinah {
    static class Registration {
        internal static string Id="Sakinah.Test."+Guid.NewGuid().ToString("N");
        internal static string BasePath=Path.Combine(Path.GetTempPath(),Id);
        internal static string PrivateMutex=>Id;
        internal static string ProgramFolder;
    }
    static class Audio {
        internal static bool PrepareVoice()=>false;
        internal static void Stop(){}
        internal static Notice Previewed;
        internal static void Preview(Notice item){Previewed=item;}
        internal static string Missing;
        internal static string Source(Notice item)=>(Missing!=null && (item.Key=="fajr")== (Missing=="fajr"))?"":Path.Combine(Registration.ProgramFolder,"audio",item.Key=="fajr"?"fajr.wav":"regular.wav");
        internal static bool Play(Notice item)=>throw new NotSupportedException();
    }
    static class Jobs {
        internal const string Renew="Daily",Play="Audio";
        internal static readonly HashSet<string> Running=new HashSet<string>();
        internal static string Block;
        internal static bool LegacyJob;
        internal static bool LegacyActive()=>LegacyJob;
        internal static bool Exists(string s)=>Running.Contains(s);
        internal static void Register(string s,IEnumerable<long> times){
            if(Block==s)throw new UnauthorizedAccessException();
            Running.Add(s);
        }
        internal static void Delete(string s){Running.Remove(s);}
        internal static void UpdateAudio(IEnumerable<Notice> rows,Notice test){
            if(rows.Any(x=>x.IsMedia)||test?.IsMedia==true)Register(Play,Array.Empty<long>());else Delete(Play);
        }
    }
    static class WindowsStateTest {
        static void Check(bool v,string message){if(!v)throw new Exception(message);}
        static void Main(string[] args){
            Registration.ProgramFolder=Path.Combine(Path.GetFullPath(args[0]),"windows","native");
            try { Run(); }
            finally {
                if(File.Exists(LocalAlarms.FileName)) File.Delete(LocalAlarms.FileName);
                if(Directory.Exists(Registration.BasePath)) Directory.Delete(Registration.BasePath);
            }
        }
        static void Run(){
            var notifier=Notifications.Notifier();
            var history=ToastNotificationManager.History;
            var none=Array.Empty<Entry>();
            var rule=new Entry{
                type="rules",zone="Asia/Riyadh",city="الجبيل",method="UmmAlQura",
                lat=26.99921,lon=49.67047,hourCycle="12",preview="asr",sound="silent",beforeSound="windows",
                options=new Options{adhan=true,beforePrayer=true}
            };
            var inputs=new[]{rule};
            Func<string,Status> send=action=>Notifications.Execute(action,inputs);
            Func<string,Status> query=action=>Notifications.Execute(action,none);
            Check(!Notifications.LegacyActive(),"stale legacy file must not prevent registration");
            Jobs.LegacyJob=true;
            Check(Notifications.LegacyActive(),"old renewal job still blocks duplicate scheduling");
            Jobs.LegacyJob=false;
            notifier.Queue.Add(new ScheduledToastNotification(new XmlDocument(),DateTimeOffset.Now.AddHours(1)){Group=Schedule.Group});
            Check(Notifications.LegacyActive(),"legacy pending toast still blocks duplicate scheduling");
            notifier.Queue.Clear();
            notifier.Setting=NotificationSetting.DisabledForApplication;
            var disabled=send("alarms");
            Check(!disabled.allowed&&!disabled.saved&&!notifier.Queue.Any()&&!Jobs.Running.Any(),"blocked permission");
            notifier.Setting=NotificationSetting.Enabled;
            notifier.MissingSetting=true;
            var unknown=send("alarms");
            Check(unknown.saved && unknown.count>0 && !unknown.allowed && unknown.permissionUnknown && !unknown.audioTask,"unknown permissions: OS scheduler only");
            Check(history.Rows.Single().SuppressPopup,"silent enrollment");history.Rows.Clear();
            notifier.MissingSetting=false;
            var initial=send("alarms");
            Check(initial.allowed&&initial.saved&&initial.renewal&&!initial.audioTask&&initial.count>=890,"save");
            int baseline=notifier.Operations;
            Check(send("alarms").count==initial.count&&notifier.Operations==baseline,"identical save is a no-op");
            Check(query("renew").count==initial.count&&notifier.Operations==baseline,"background renewal from disk");
            var dup=notifier.Queue[0];
            notifier.Queue.Add(new ScheduledToastNotification(dup.Content,dup.DeliveryTime){Group=dup.Group,Tag=dup.Tag});
            query("renew");
            Check(notifier.Queue.Count==initial.count,"remove duplicate");
            var deleted=notifier.Queue[0];
            notifier.Queue.Remove(deleted);
            Jobs.Delete(Jobs.Renew);
            var repaired=query("renew");
            Check(repaired.renewal&&repaired.count==initial.count,"rebuild missing record");
            send("previewLead");
            Check(history.Rows.Single().Content.GetXml().Contains("باقي دقيقة على صلاة العصر"),"preview without save");
            Check(notifier.Queue.Count==initial.count,"preview retains plan");
            rule.sound="voice";
            var noVoice=send("alarms");
            Check(noVoice.saved&&noVoice.message.Contains("عربي")&&LocalAlarms.Read().Items[0].sound=="voice","voice preference retained");
            Check(!noVoice.audioTask&&notifier.Queue.All(t=>t.Content.GetXml().Contains("Notification.Default")),"missing voice falls back without muting prayer toasts");
            Check(query("renew").count==initial.count&&notifier.Queue.All(t=>t.Content.GetXml().Contains("Notification.Default")),"fallback survives daily renewal");
            var fallbackTrial=send("testAlarm");
            Check(fallbackTrial.testAt>0&&fallbackTrial.message.Contains("صوت ويندوز"),"missing voice still schedules test");
            notifier.Queue.RemoveAll(t=>t.Group==Schedule.Tests);
            rule.sound="adhan";
            var firstMedia=PrayerPlan.Build(inputs,DateTimeOffset.Now,TimeZoneInfo.Local).Values.First(n=>n.IsMedia);
            Audio.Missing=firstMedia.Key=="fajr"?"dhuhr":"fajr";
            // The unavailable file belongs to a later prayer than the first audio slot.
            var absent=send("alarms");
            Check(absent.saved&&absent.message.Contains("مفقود")&&LocalAlarms.Read().Items[0].sound=="adhan","later recording missing");
            Check(absent.audioTask&&LocalAlarms.Read().Audio.All(n=>(n.Key=="fajr")!=(Audio.Missing=="fajr")),"only the missing recording falls back");
            Audio.Missing=null;
            Check(query("renew").saved&&LocalAlarms.Read().Audio.Select(n=>n.Key).Distinct().Count()==5,"media restored after repair");
            Check(LocalAlarms.Read().Audio.All(n=>n.ShortAdhan && n.Volume==100),"default short adhan");
            rule.shortAdhan=false;
            rule.volume=63;
            Check(send("alarms").saved && query("renew").saved &&
                LocalAlarms.Read().Audio.All(n=>!n.ShortAdhan && n.Volume==63),"full length and volume persist through renewal");
            send("previewSound");
            Check(Audio.Previewed.Mode=="adhan" && Audio.Previewed.Volume==63 && !Audio.Previewed.ShortAdhan,
                "preview uses scheduled length and volume");
            rule.volume=0;
            Check(send("alarms").saved && !LocalAlarms.Read().Audio.Any() && !Jobs.Exists(Jobs.Play),"zero volume is silent");
            rule.volume=63;
            rule.sound="silent";
            Check(send("alarms").saved,"reset baseline");
            rule.sound="adhan";
            rule.selected=new[]{"asr"};
            rule.options.lead=7;
            notifier.SkipNext=true;
            bool failed=false;
            try{send("alarms");}catch(InvalidOperationException){failed=true;}
            Check(failed&&notifier.Queue.Count==initial.count&&LocalAlarms.Read().Items[0].sound=="silent","unconfirmed changes rolled back");
            Jobs.Block=Jobs.Play;
            rule.beforeSound="silent";
            var blocked=send("alarms");
            Check(!blocked.audioTask&&blocked.message.Contains("الصوت"),"custom audio denied surfaced");
            Check(!LocalAlarms.Read().Audio.Any() && LocalAlarms.Read().Items[0].sound=="adhan" &&
                notifier.Queue.Where(t=>t.Content.GetXml().Contains("حان الآن")).All(t=>t.Content.GetXml().Contains("Notification.Default")) &&
                notifier.Queue.Where(t=>t.Content.GetXml().Contains("باقي")).All(t=>t.Content.GetXml().Contains("silent=\"true\"")),
                "denied audio task retains user choice but uses OS sound");
            var deniedTest=send("testAlarm");
            Check(deniedTest.message.Contains("صوت ويندوز") && !LocalAlarms.Read().Test.IsMedia &&
                notifier.Queue.Single(t=>t.Group==Schedule.Tests).Content.GetXml().Contains("Notification.Default"),
                "denied audio task falls back for scheduled tests too");
            notifier.Queue.RemoveAll(t=>t.Group==Schedule.Tests);
            Jobs.Block=null;
            var again=query("renew");
            Check(again.audioTask&&again.count>=178&&again.count<=180,"restore audio task from saved rule");
            Check(notifier.Queue.All(x=>x.Content.GetXml().Contains("العصر")),"disable other prayers");
            notifier.SkipNext=true;
            var partial=send("pair");
            Check(partial.testAt==0&&partial.message.Contains("لم يؤكد")&&!notifier.Queue.Any(t=>t.Group==Schedule.Tests)&&LocalAlarms.Read().Test==null,"reject partial pair");
            rule.beforeSound="silent";
            var pair=send("pair");
            var slots=notifier.Queue.Where(n=>n.Group==Schedule.Tests).OrderBy(n=>n.DeliveryTime).ToArray();
            Check(pair.testAt>0&&slots.Length==2&&(slots[1].DeliveryTime-slots[0].DeliveryTime).TotalSeconds==60,"1 minute pair");
            Check(slots[0].Content.GetXml().Contains("silent=\"true\""),"silent reminder preview");
            var trial=send("testAlarm");
            var replacement=send("testAlarm");
            Check(trial.testAt>0&&replacement.testAt>0&&notifier.Queue.Count(n=>n.Group==Schedule.Tests)==1,"replace pending test");
            Check(query("renew").testAt==replacement.testAt,"keep test during renewal");
            var pending=notifier.Queue.Single(n=>n.Group==Schedule.Tests);
            notifier.Queue.Remove(pending);
            var data=LocalAlarms.Read();
            data.Test.At=DateTimeOffset.Now.ToUnixTimeMilliseconds()-1000;
            data.Write();
            var missing=query("alarmStatus");
            Check(missing.testElapsed&&!missing.testInHistory&&missing.testSound=="unconfirmed","do not claim delivery from a missing schedule");
            var finished=data.Test.At;
            data.CompletedSound=finished;data.Write();
            pending.Tag=Schedule.Key(finished);
            history.Rows.Add(pending);
            var present=query("alarmStatus");
            Check(present.testInHistory&&present.testSound=="complete","history and playback statuses distinguished");
            rule.byPrayer=new Dictionary<string,PrayerAlert>{{"asr",new PrayerAlert{lead=0,sound="silent"}}};
            var custom=send("alarms");
            Check(custom.saved && custom.count<=90 && custom.count>=89,"per prayer on disk");
            Check(LocalAlarms.Read().Items[0].byPrayer["asr"].lead==0 && query("renew").count==custom.count,"renew prayer overrides");
            rule.options.adhan=false;
            Check(send("alarms").saved && !notifier.Queue.Any(),"last pre-alert disabled clears pending");
            var cleared=query("alarms");
            Check(cleared.saved&&!notifier.Queue.Any()&&!Jobs.Running.Any()&&!history.Rows.Any(),"clear all");
            Check(!LocalAlarms.Read().Items.Any()&&query("renew").count==0,"disable survives renewal");
            Console.WriteLine("Offline state test with Windows APIs substituted: permission deny, repeat save, renew/recover, duplicate removal, rollback, missing voice, task failure, test replacement, history and disable passed. No system delivery tested.");
        }
    }
}
