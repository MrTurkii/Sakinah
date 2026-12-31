// Run with dotnet 8 (no WinForms runtime needed). This does NOT establish OS toast delivery.
using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Xml.Linq;
using System.Xml.Schema;

namespace Sakinah {
    static class WindowsPlanTest {
        static void Ensure(bool assertion, string text) { if (!assertion)throw new Exception(text); }
        static long Time(string value){ return DateTimeOffset.Parse(value).ToUnixTimeMilliseconds(); }
        static Entry Rule() {
            return new Entry {type="rules",city="الجبيل",lat=26.99921,lon=49.67047,zone="Asia/Riyadh",method="UmmAlQura",
                options=new Options{beforePrayer=true,adhan=true}, hourCycle="12"};
        }
        static void CheckDateLine() {
            var zone=TimeZoneInfo.CreateCustomTimeZone("UTC+14",TimeSpan.FromHours(14),"Kiritimati","Kiritimati");
            var city=new Entry{type="rules",lat=1.87,lon=-157.4,method="UmmAlQura",preview="dhuhr",
                options=new Options{adhan=true,iqama=true,jumua=true}};
            var start=DateTimeOffset.Parse("2026-12-18T00:00:00+14:00");
            var friday=PrayerPlan.TimesForDay(city,start.Date,zone);
            var noon=DateTimeOffset.FromUnixTimeMilliseconds(friday[2]);
            Ensure(TimeZoneInfo.ConvertTime(noon,zone).Date==start.Date,"local Friday across date line");
            var plan=PrayerPlan.Build(new[]{city},start,zone);
            Ensure(plan[friday[1]+7200000].Key=="jumua"&&plan[friday[2]].Key=="dhuhr"&&
                !plan.ContainsKey(friday[2]+1200000),"Friday schedule on requested civil day");
            var widget=WidgetClock.Next(city,zone,noon.AddSeconds(-1));
            Ensure(widget.Friday&&widget.Prayer==friday[2]&&widget.Iqama==0,"widget uses same civil day");
            var calendar=new System.Globalization.UmAlQuraCalendar();
            var ramadan=calendar.ToDateTime(1446,9,1,0,0,0,0);
            var first=PrayerPlan.TimesForDay(city,ramadan,zone);
            Ensure(first[5]-first[4]==120*60000L,"Ramadan interval uses civil day, not UTC anchor");
            Console.WriteLine("International date line: local Friday, widget and first Ramadan Isha passed.");
        }
        static void CheckPlans(TimeZoneInfo zone, DateTimeOffset start) {
            CheckDateLine();
            var rule=Rule();
            const long minute=60000;
            var keys=new[]{"fajr","dhuhr","asr","maghrib","isha"};
            var names=new[]{"الفجر","الظهر","العصر","المغرب","العشاء"};
            var t=PrayerPlan.Times(rule,start.Date).Where((v,i)=>i!=1).ToArray();
            Ensure(t[1]==Time("2026-12-16T11:37:00+03:00")&& t[2]==Time("2026-12-16T14:31:00+03:00")&&t[3]==Time("2026-12-16T16:50:00+03:00"),"Jubail");
            Ensure(PrayerPlan.Lead(rule)==1,"one minute default");
            var extras=Rule();
            extras.selected=new[]{"asr"}; // Dedicated dawn reminder still applies.
            extras.options=new Options{dawn=true,duha=true,jumua=true,kahf=true,white=true,night=true,varied=true};
            var reminders=PrayerPlan.Build(new[]{extras},start,zone);
            var friday=start.Date.AddDays(2);
            var ft=PrayerPlan.Times(extras,friday);
            var sat=PrayerPlan.Times(extras,friday.AddDays(1));
            Ensure(reminders[ft[0]-20*minute].Key=="dawn","dawn time");
            Ensure(reminders[ft[1]+30*minute].Key=="duha","duha time");
            var combined=reminders[ft[1]+120*minute].Text;
            Ensure(combined.Contains("سنن الجمعة")&&combined.Contains("سبحان الله"),"combined Friday and dhikr");
            Ensure(reminders[ft[1]+180*minute].Key=="kahf","Friday Kahf");
            Ensure(reminders[ft[4]+(sat[0]-ft[4])*2/3].Key=="night","night fraction");
            var cal=new System.Globalization.UmAlQuraCalendar();
            var white=reminders.Values.Where(x=>x.Key=="white").ToList();
            Ensure(white.Count>=3,"white days scheduled");
            foreach(var notice in white){
                var day=TimeZoneInfo.ConvertTime(DateTimeOffset.FromUnixTimeMilliseconds(notice.At),zone).Date;
                var hd=cal.GetDayOfMonth(day);
                Ensure(hd>=13&&hd<=15&&cal.GetMonth(day)!=9&&notice.At==PrayerPlan.Times(extras,day)[0]-60*minute,"white day validity");
            }
            Console.WriteLine("Dawn, duha, Friday, Kahf, combined adhkar, night and Hijri fasting reminders passed.");
            var widgetBefore=WidgetClock.Next(rule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[2]-1000));
            var at=WidgetClock.Next(rule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[2]));
            var end=WidgetClock.Next(rule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[2]+20*minute));
            Ensure(widgetBefore.Name=="العصر"&&!widgetBefore.Waiting&&widgetBefore.Target==t[2],"desktop adhan");
            Ensure(at.Waiting&&at.Target==t[2]+20*minute,"desktop iqama");
            Ensure(widgetBefore.Caption=="كم باقي على الأذان" && at.Caption=="كم باقي على الإقامة" && end.Caption==widgetBefore.Caption,"phase labels");
            Ensure(at.Fraction(t[2])==1 && at.Fraction(t[2]+10*minute)==0.5f && at.Fraction(t[2]+20*minute)==0,"iqama ring");
            Ensure(end.Fraction(t[2]+20*minute)==1,"next prayer ring");
            Ensure(WidgetClock.Hijri(new DateTime(2026,12,30)).Contains("رجب"),"local Hijri date");
            Ensure(!end.Waiting&&end.Target==t[3],"desktop next");
            var fri=PrayerPlan.Times(rule,start.Date.AddDays(2));
            var jumuah=WidgetClock.Next(rule,zone,DateTimeOffset.FromUnixTimeMilliseconds(fri[2]));
            Ensure(!jumuah.Waiting&&jumuah.Target==fri[3],"Friday skips timed iqama");
            var last=WidgetClock.Next(rule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[4]+30*minute));
            Ensure(last.Name=="الفجر"&&last.Target==PrayerPlan.Times(rule,start.Date.AddDays(1))[0],"next day");
            var beforeFriday=WidgetClock.Next(rule,zone,DateTimeOffset.FromUnixTimeMilliseconds(fri[2]-1));
            Ensure(beforeFriday.Friday&&beforeFriday.Iqama==0,"Friday iqama follows sermon");
            Ensure(WidgetClock.Countdown(1,0)=="00:00:01"&&WidgetClock.Countdown(60000,0)=="00:01:00"
                &&WidgetClock.Countdown(90000000,0)=="25:00:00"&&WidgetClock.Countdown(1,2)=="00:00:00","countdown boundaries");
            var widgetRule=Rule();
            widgetRule.minutes=new System.Collections.Generic.Dictionary<string,int>{{"asr",7}};
            var beforeEnd=WidgetClock.Next(widgetRule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[2]+7*minute-1));
            var afterEnd=WidgetClock.Next(widgetRule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[2]+7*minute));
            Ensure(beforeEnd.Waiting&&beforeEnd.Target==t[2]+7*minute&&afterEnd.Target==t[3],"custom iqama exact boundary");
            widgetRule.minutes["fajr"]=90;
            if(t[0]+90*minute>=PrayerPlan.Times(rule,start.Date)[1]){
                var skip=WidgetClock.Next(widgetRule,zone,DateTimeOffset.FromUnixTimeMilliseconds(t[0]));
                Ensure(!skip.Waiting&&skip.Target==t[1],"never show an iqama beyond sunrise");
            }
            Console.WriteLine("Widget timeline: adhan, iqama, next prayer, Friday and overnight passed.");
            string logo="file:///C:/Program%20Files/Sakinah%20%26%20Co/logo.png";
            for(int n=1;n<=15;n++) {
                rule.options.lead=n;
                string span=n==1?"دقيقة":n==2?"دقيقتان":n+(n<11?" دقائق":" دقيقة");
                var plan=PrayerPlan.Build(new[]{rule},start,zone);
                Ensure(plan.Count==900, "90 days of 2 x 5 prayers");
                for(int i=0;i<5;i++){
                    Ensure(plan[t[i]-n*minute].Text=="باقي "+span+" على صلاة "+names[i], "lead Arabic "+n);
                    Ensure(plan[t[i]].Text=="حان الآن وقت صلاة "+names[i],"prayer Arabic");
                    Ensure(plan[t[i]].Detail==plan[t[i]-n*minute].Detail&&plan[t[i]].Detail.Contains("الجبيل"),"location/scheduled time");
                    Ensure(plan[t[i]].Key==keys[i],"identities");
                }
            }
            rule.options.lead=5;
            rule.sound="adhan";
            rule.beforeSound="silent";
            rule.byPrayer=new System.Collections.Generic.Dictionary<string,PrayerAlert>{
                {"fajr",new PrayerAlert{lead=15,sound="silent",beforeSound="system"}},
                {"dhuhr",new PrayerAlert{lead=0,sound="voice"}},
                {"maghrib",new PrayerAlert{lead=1,sound="system"}},
                {"isha",new PrayerAlert{lead=16,sound="unexpected"}}
            };
            var separate=PrayerPlan.Build(new[]{rule},start,zone);
            Ensure(separate.Count==810,"one prayer opts out of lead");
            Ensure(separate[t[0]].Mode=="silent" && separate[t[0]-15*minute].Mode=="windows","fajr overrides");
            Ensure(separate[t[1]].Mode=="voice" && !separate.ContainsKey(t[1]-5*minute),"dhuhr no reminder");
            Ensure(separate[t[2]].Mode=="adhan" && separate[t[2]-5*minute].Mode=="silent","asr inherits");
            Ensure(separate[t[3]].Mode=="windows" && separate[t[3]-minute].Mode=="silent","maghrib partial override");
            Ensure(separate[t[4]].Mode=="adhan" && separate[t[4]-5*minute].Mode=="silent","invalid values inherit");
            rule.options.beforePrayer=false;
            Ensure(PrayerPlan.Build(new[]{rule},start,zone).Count==450,"master switch wins");
            Console.WriteLine("Windows per-prayer leads, opt-out, sounds, master switches and invalid fallback passed.");
            rule=Rule();
            rule.options.lead=-1;
            Ensure(PrayerPlan.Lead(rule)==1,"clamped low");
            rule.options.lead=99;
            Ensure(PrayerPlan.Lead(rule)==1,"unsupported lead returns to default");
            rule.options.lead=1;
            foreach(string key in keys) {
                rule.selected=new[]{key};rule.preview=key;
                foreach (string mode in new[]{"windows","silent","voice","adhan"}){
                    rule.sound=mode;
                    rule.beforeSound="silent";
                    var rows=PrayerPlan.Build(new[]{rule},start,zone).Values.ToArray();
                    Ensure(rows.Length==180 && rows.All(x=>x.Key==key),"independent toggles");
                    Ensure(rows[0].Mode=="silent"&&rows[1].Mode==mode,"sound mode");
                    Ensure(rows[1].IsMedia==(mode=="voice"||mode=="adhan"), "media flag");
                    Ensure(PrayerPlan.Example(rule,start,false).Key==key && PrayerPlan.Example(rule,start,true).Text.Contains("باقي دقيقة"),"test example");
                    var xml=XElement.Parse(Schedule.Markup(rows[1],logo));
                    Ensure(xml.Descendants("image").Single().Attribute("src").Value==logo,"logo");
                    Ensure(xml.Descendants("text").First().Value=="سَكِينة","app name");
                    Ensure(xml.Descendants("text").Last().Value==rows[1].Detail,"clock + city");
                    var audio=xml.Element("audio");
                    Ensure(mode=="windows"?(string)audio.Attribute("src")=="ms-winsoundevent:Notification.Default":(string)audio.Attribute("silent")=="true","no second sound");
                    Ensure(xml.Descendants("text").All(x=>x.Attribute("lang").Value=="ar-SA"),"Arabic locale");
                }
            }
            rule.selected=new string[0];
            Ensure(PrayerPlan.Build(new[]{rule},start,zone).Count==0,"empty filter");
            rule.selected=null;
            rule.options.beforePrayer=false;
            var first=PrayerPlan.Build(new[]{rule},start,zone);
            Ensure(first.Count==450 && first[t[2]].Detail.Contains("2:31 م"),"no advance / 12 h");
            rule.hourCycle="24";
            var second=PrayerPlan.Build(new[]{rule},start.AddDays(1),zone);
            Ensure(second.Count==450 && second.Keys.Intersect(first.Keys).Count()==445,"rolling horizon");
            Ensure(PrayerPlan.Build(new[]{rule},start,zone)[t[2]].Detail.Contains("14:31"),"24 h");
            Ensure(PrayerPlan.Build(new[]{rule},start.AddDays(400),zone).Count==450,"beyond 400 days");
            var merged=PrayerPlan.Build(new[]{rule, new Entry{title="أذكار المساء",time="16:50"}},start,zone);
            Ensure(merged[t[3]].Text.Contains("أذكار المساء") && merged[t[3]].Mode=="adhan","merged, prayer wins");
            var later=PrayerPlan.Build(new[]{rule},DateTimeOffset.FromUnixTimeMilliseconds(t[3]),zone);
            Ensure(later.Keys.First()==t[4],"skip delivered");
            rule.options.adhan=false; rule.options.beforePrayer=true;
            var before=PrayerPlan.Build(new[]{rule},start,zone);
            Ensure(before.Count==450 && before.Values.All(x=>!x.IsMedia),"lead only");
            rule.options.beforePrayer=false;rule.options.iqama=true;
            rule.custom=true;
            rule.minutes=new System.Collections.Generic.Dictionary<string,int>{{"dhuhr",17}};
            var iqama=PrayerPlan.Build(new[]{rule},start,zone);
            Ensure(iqama[t[1]+17*minute].Text.Contains("حسب إعداداتك"),"custom iqama");
            Ensure(!iqama.ContainsKey(PrayerPlan.Times(rule,start.Date.AddDays(2))[2]+17*minute),"Friday excluded");
            var ledger=new LocalAlarms {Audio=first.Values.ToArray()};
            Ensure(ledger.Claim(t[0]-5000)==null,"too early");
            Ensure(ledger.Claim(t[0]).Key=="fajr","claim once");
            Ensure(ledger.Claim(t[0]+2100)==null && ledger.Claim(t[0]+25*1000)==null,"retry dedup");
            Ensure(ledger.Claim(t[1]+120000)==null,"too late");
            ledger.Test=new Notice{At=t[2]-minute,Key="test",Mode="voice"};
            Ensure(ledger.Claim(t[2]-minute+100).Key=="test"&&ledger.Claim(t[2]-minute+101)==null,"independent preview");
            Ensure(ledger.Claim(t[2]).Key=="asr","subsequent alarm");
            Console.WriteLine("Windows logic: 15 lead intervals, 5 individual filters, 20 prayer/sound combinations, 12/24 h, merged reminders, rollovers, XML and audio dedup passed.");
        }
        static void CheckJobs() {
            const string sid="S-1-5-21-101-102-103-1001", exe=@"C:\سَكِينة A & B\Sakinah.Reminders.exe";
            var start=new DateTime(2026,12,16,12,0,0);
            long when=Time("2026-12-16T11:37:00+03:00");
            XNamespace ns="http://schemas.microsoft.com/windows/2004/02/mit/task";
            var tasks=new[]{Jobs.Renew,Jobs.Play};
            // Microsoft Task Scheduler 1.3 schema, published as an XSD on Microsoft Learn.
            // Without a local copy the order assertions below still protect the trigger sequence.
            string schemaPath=Environment.GetEnvironmentVariable("SAKINAH_TASK_XSD");
            var schemas=new XmlSchemaSet{XmlResolver=null};
            if(!String.IsNullOrWhiteSpace(schemaPath)){
                schemas.Add(ns.NamespaceName,schemaPath);
                schemas.Compile();
            }
            foreach(var job in tasks) {
                var xml=XElement.Parse(Jobs.Definition(job,sid,exe,new[]{when+60000,when,when},start));
                string audit=Inspection.TaskSummary(xml.ToString(),job,exe);
                Ensure(audit.Contains(job==Jobs.Renew?"تسجيل الدخول نعم، يوميًا نعم":"المسجّلة 2"),"inspect native task XML");
                Ensure(Inspection.TaskSummary(xml.ToString(),job,exe+"x").Contains("مطابقة"),"reject unrelated task");
                Ensure(Inspection.TaskSummary(xml.ToString().Replace("<RunOnlyIfNetworkAvailable>false","<RunOnlyIfNetworkAvailable>true"),job,exe)
                    .Contains("بالشبكة"),"flag network dependency");
                if(schemas.Count>0){
                    new XDocument(xml).Validate(schemas,null);
                    Console.WriteLine(job+" validated against Microsoft Task Scheduler 1.3 XSD.");
                }
                foreach(var trigger in xml.Element(ns+"Triggers").Elements()){
                    Ensure(trigger.Elements().First().Name==ns+"Enabled","Enabled must precede the trigger boundary");
                    if(trigger.Name!=ns+"LogonTrigger")
                        Ensure(trigger.Elements().ElementAt(1).Name==ns+"StartBoundary","trigger boundary");
                }
                Func<string,string> val=(s)=>xml.Descendants(ns+s).First().Value;
                Ensure(val("LogonType")=="InteractiveToken" && val("RunLevel")=="LeastPrivilege","user session");
                Ensure(val("Command")==exe && val("UserId")==sid,"path encoded");
                Ensure(val("StartWhenAvailable")=="true" && val("RunOnlyIfNetworkAvailable")=="false","offline");
                Ensure(val("DisallowStartIfOnBatteries")=="false" && val("StopIfGoingOnBatteries")=="false","battery");
                if(job==Jobs.Renew){
                    Ensure(xml.Descendants(ns+"LogonTrigger").Count()==1&& val("DaysInterval")=="1","renew at logon + daily");
                    Ensure(val("StartBoundary")=="2026-12-16T00:02:00"&&val("Arguments")=="--renew","daily boundary");
                }else{
                    Ensure(xml.Descendants(ns+"TimeTrigger").Count()==2&&val("Arguments")=="--audio","distinct audio triggers");
                    Ensure(val("StartBoundary")=="2026-12-16T08:37:00Z","UTC onset");
                }
            }
            Console.WriteLine("Task definitions: login, local day, UTC audio triggers, dedup, permissions, battery and offline XML passed.");
        }
        static void CheckRecordings(string root){
            foreach(var name in new[]{"regular","fajr"}){
                string path=Path.Combine(root,"windows","native","audio",name+".wav");
                Ensure(Recording.Ready(path),"Bundled PCM "+name);
                var wav=File.ReadAllBytes(path);
                var playback=new Notice{Mode="adhan",Key=name};
                int data=System.Text.Encoding.ASCII.GetString(wav,0,128).IndexOf("data",StringComparison.Ordinal)+8;
                int seconds=name=="fajr"?15:14;
                int rate=BitConverter.ToInt32(wav,28);
                var clip=Recording.ForPlayback((byte[])wav.Clone(),playback);
                Recording.Validate(clip);
                Ensure(clip.Length==data+rate*seconds && BitConverter.ToInt32(clip,data-4)==rate*seconds &&
                    BitConverter.ToInt32(clip,4)==clip.Length-8,"exact short duration + PCM layout");
                Ensure(clip.Skip(data).Take(rate*(seconds-1)).SequenceEqual(wav.Skip(data).Take(rate*(seconds-1))),
                    "short version preserves samples before fade");
                Ensure(BitConverter.ToInt16(clip,clip.Length-2)==0,"fade ends at zero");
                playback.ShortAdhan=false;
                Ensure(Recording.ForPlayback((byte[])wav.Clone(),playback).SequenceEqual(wav),"lossless full recording");
                playback.Volume=50;
                var half=Recording.ForPlayback((byte[])wav.Clone(),playback);
                Recording.Validate(half);
                Ensure(half.Length==wav.Length && half.Take(data).SequenceEqual(wav.Take(data)),"gain preserves header");
                for(int i=data;i<wav.Length;i+=2)
                    Ensure(Math.Abs(BitConverter.ToInt16(half,i)*2-BitConverter.ToInt16(wav,i))<=1,"half-gain PCM");
                playback.Volume=0;
                playback.ShortAdhan=true;
                Ensure(Recording.ForPlayback((byte[])wav.Clone(),playback).Skip(data).All(b=>b==0),"mute");
                var voice=new Notice{Mode="voice",ShortAdhan=true,Volume=100};
                Ensure(Recording.ForPlayback((byte[])wav.Clone(),voice).SequenceEqual(wav),"never trim personal audio");
                Console.WriteLine(name+" PCM playback: "+seconds+"s ending at zero, full length "+((wav.Length-data)/rate)+"s, 50% gain and mute passed.");
                var truncated=wav.Take(70).ToArray();
                foreach(var invalid in new[]{truncated,new byte[64],new byte[Recording.MaxBytes+1]}){
                    bool rejected=false;
                    try{Recording.Validate(invalid);}catch(InvalidDataException){rejected=true;}
                    Ensure(rejected,"invalid wav");
                }
                wav[20]=3;
                bool badFormat=false;
                try{Recording.Validate(wav);}catch(InvalidDataException){badFormat=true;}
                Ensure(badFormat,"reject non-PCM WAV");
                wav[20]=1;
                wav[28]=0;
                bool badRate=false;
                try{Recording.Validate(wav);}catch(InvalidDataException){badRate=true;}
                Ensure(badRate,"reject incorrect audio byte rate");
            }
            Console.WriteLine("PCM: both offline recordings passed. Truncated, non-PCM, wrong byte rate, invalid and oversized files rejected.");
        }
        static void Main(string[] args){
            var leadXml=XElement.Parse(Schedule.Markup(new Notice{Priority=8,Mode="windows",Text="lead"},null));
            Ensure((string)leadXml.Attribute("duration")=="long" && (string)leadXml.Element("audio").Attribute("src")=="ms-winsoundevent:Notification.Default","Long lead with Windows tone");
            Ensure(XElement.Parse(Schedule.Markup("ordinary")).Attribute("duration")==null,"Ordinary toast unchanged");
            Ensure((string)XElement.Parse(Schedule.Markup(new Notice{Priority=8,Mode="silent",Text="silent"},null)).Element("audio").Attribute("silent")=="true","Respect silent leads");
            var rest=TimeZoneInfo.FindSystemTimeZoneById("Asia/Riyadh");
            var start=DateTimeOffset.Parse("2026-12-16T00:00:00+03:00");
            CheckPlans(rest,start);CheckJobs();CheckRecordings(args[1]);
            var events=new[]{
                new Entry{title="ظهر الجبيل",at=Time("2026-12-16T11:37:00+03:00")},
                new Entry{title="الأذكار",time="06:30"},
                new Entry{title="صباحي",time="06:30"},
                new Entry{title="منتهي",at=1},
                new Entry{title="خطأ",time="42:79"},
            };
            var slots=Schedule.Expand(events,start,rest);
            Ensure(slots.Count==91,"90 days + one prayer");
            Ensure(slots.First().Key==Time("2026-12-16T03:30:00Z"),"Riyadh time");
            Ensure(slots.First().Value=="الأذكار · صباحي","coalesce");
            Ensure(slots.ElementAt(1).Key==Time("2026-12-16T08:37:00Z"),"prayer in UTC");
            Ensure(slots.Last().Key==Time("2027-03-15T03:30:00Z"),"last daily");
            var ny=TimeZoneInfo.FindSystemTimeZoneById("America/New_York");
            var dst=Schedule.Expand(new[]{new Entry{title="ورد",time="08:15"}},DateTimeOffset.Parse("2027-03-13T00:00:00Z"),ny);
            Ensure(dst.First().Key==Time("2027-03-13T13:15:00Z") && dst.ElementAt(1).Key==Time("2027-03-14T12:15:00Z"),"DST");
            var xml=XElement.Parse(Schedule.Markup("سلام < & \""));
            Ensure(xml.Element("audio").Attribute("src").Value=="ms-winsoundevent:Notification.Default","default Windows sound");
            Ensure(xml.Descendants("text").Last().Value=="سلام < & \"","XML escaping");
            Ensure(Schedule.Key(slots.First().Key).Length<=16,"Windows tag length");
            Ensure(Inspection.Title(xml.ToString())=="سلام < & \"","history summary");
            Ensure(Inspection.ScheduledAt(Schedule.Key(slots.First().Key))==slots.First().Key,"scheduled time lookup");
            Ensure(Inspection.ScheduledAt(null)==0&&Inspection.ScheduledAt("sample")==0,"skip non-schedule tags");
            Console.WriteLine("Optional read-only checker: action, network requirement, daily/login triggers, time tags and Arabic titles passed.");
        }
    }
}
