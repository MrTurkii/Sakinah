using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using Batoulapps.Adhan;
using Batoulapps.Adhan.Internal;

namespace Sakinah {
    public sealed class PrayerAlert {
        public int? lead {get;set;}
        public string sound {get;set;}
        public string beforeSound {get;set;}
    }
    public sealed partial class Entry {
        public Dictionary<string,PrayerAlert> byPrayer {get;set;}
        public string type {get;set;}
        public string city {get;set;}
        public string zone {get;set;}
        public string systemZone {get;set;}
        public string method {get;set;}
        public double lat {get;set;}
        public double lon {get;set;}
        public bool hanafi {get;set;}
        public bool custom {get;set;}
        public string[] selected {get;set;}
        public Dictionary<string,int> minutes {get;set;}
        public Options options {get;set;}
        public string hourCycle {get;set;}
        public string sound {get;set;}
        public string beforeSound {get;set;}
        public string preview {get;set;}
        public bool shortAdhan {get;set;} = true;
        public int volume {get;set;} = 100;
    }
    public sealed class Options {
        public bool adhan {get;set;}
        public bool iqama {get;set;}
        public bool beforePrayer {get;set;}
        public int lead {get;set;} = 1;
        public bool dawn {get;set;}
        public bool duha {get;set;}
        public bool jumua {get;set;}
        public bool kahf {get;set;}
        public bool night {get;set;}
        public bool white {get;set;}
        public bool varied {get;set;}
    }
    public sealed class Notice {
        public long At {get;set;}
        public string Text {get;set;}
        public string Detail {get;set;}
        public string Mode {get;set;}
        public string Key {get;set;}
        public long TestLeadAt {get;set;}
        public int Priority {get;set;}
        public bool ShortAdhan {get;set;} = true;
        public int Volume {get;set;} = 100;
        public bool IsMedia => Mode=="voice"||Mode=="adhan";
    }
    internal static class PrayerPlan {
        internal static readonly string[] Keys={"fajr","sunrise","dhuhr","asr","maghrib","isha"};
        internal static readonly string[] Names={"الفجر","الشروق","الظهر","العصر","المغرب","العشاء"};
        private static readonly int[] Delays={25,0,20,20,10,20};
        private const long Minute=60000L;
        private static readonly Dictionary<string,string> Zones=new Dictionary<string,string> {
            {"Asia/Riyadh","Arab Standard Time"},{"Asia/Kuwait","Arab Standard Time"},
            {"Asia/Qatar","Arab Standard Time"},{"Asia/Bahrain","Arab Standard Time"},
            {"Asia/Dubai","Arabian Standard Time"},{"Asia/Muscat","Arabian Standard Time"},
            {"Africa/Cairo","Egypt Standard Time"},{"Europe/Istanbul","Turkey Standard Time"},
            {"Asia/Amman","Jordan Standard Time"},{"Asia/Baghdad","Arabic Standard Time"},
            {"Asia/Damascus","Syria Standard Time"},{"Asia/Jerusalem","Israel Standard Time"},
            {"Asia/Aden","Arab Standard Time"},{"Africa/Casablanca","Morocco Standard Time"},
            {"Africa/Tunis","W. Central Africa Standard Time"},{"Africa/Algiers","W. Central Africa Standard Time"}
        };
        // Windows 10 1903+ includes the ICU IANA-to-Windows zone mapping.
        [System.Runtime.InteropServices.DllImport("icu.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode,
            ExactSpelling=true,CallingConvention=System.Runtime.InteropServices.CallingConvention.Cdecl)]
        static extern int ucal_getWindowsTimeZoneID(string name,int nameLength,System.Text.StringBuilder buffer,int capacity,ref int error);
        internal static TimeZoneInfo Zone(Entry e,TimeZoneInfo fallback) {
            if(String.IsNullOrEmpty(e.zone))return fallback;
            string windows;
            if(Zones.TryGetValue(e.zone,out windows)) {
                try {return TimeZoneInfo.FindSystemTimeZoneById(windows);}catch(TimeZoneNotFoundException){}
            }
            try{return TimeZoneInfo.FindSystemTimeZoneById(e.zone);}
            catch(TimeZoneNotFoundException){
                if(e.zone=="Asia/Riyadh")return TimeZoneInfo.CreateCustomTimeZone("SA",TimeSpan.FromHours(3),"الرياض","الرياض");
                if(Environment.OSVersion.Platform==PlatformID.Win32NT){
                    var b=new System.Text.StringBuilder(160);
                    int code=0;
                    try{
                        if(ucal_getWindowsTimeZoneID(e.zone,e.zone.Length,b,b.Capacity,ref code)>0&&code<=0)
                            return TimeZoneInfo.FindSystemTimeZoneById(b.ToString());
                    }catch(DllNotFoundException){}catch(EntryPointNotFoundException){}
                    throw new TimeZoneNotFoundException(e.zone);
                }
                return fallback;
            }
        }
        private static CalculationMethod Method(string name){
            switch (name) {
                case "MuslimWorldLeague": case "Turkey":return CalculationMethod.MUSLIM_WORLD_LEAGUE;
                case "Egyptian":return CalculationMethod.EGYPTIAN;
                case "Dubai":return CalculationMethod.DUBAI;
                case "Kuwait":return CalculationMethod.KUWAIT;
                case "Qatar":return CalculationMethod.QATAR;
                case "Karachi":return CalculationMethod.KARACHI;
                case "NorthAmerica":return CalculationMethod.NORTH_AMERICA;
                default:return CalculationMethod.UMM_AL_QURA;
            }
        }

        internal static long[] Times(Entry e,DateTime day) {
            return Calculate(e,day,day);
        }
        // Solar transit is anchored in UTC. Across the date line it can fall
        // on another local date; keep Ramadan and Friday tied to the civil day.
        internal static long[] TimesForDay(Entry e,DateTime day,TimeZoneInfo zone) {
            var times=Times(e,day);
            if(times[2]==0)return times;
            var local=TimeZoneInfo.ConvertTime(DateTimeOffset.FromUnixTimeMilliseconds(times[2]),zone).Date;
            if(local==day.Date)return times;
            times=Calculate(e,day.AddDays((day.Date-local).Days),day);
            if(times[2]!=0 && TimeZoneInfo.ConvertTime(DateTimeOffset.FromUnixTimeMilliseconds(times[2]),zone).Date!=day.Date)
                return new long[6]; // A skipped civil day has no local prayer times.
            return times;
        }
        static long[] Calculate(Entry e,DateTime day,DateTime civilDay) {
            if(Math.Abs(e.lat)>90 || Math.Abs(e.lon)>180 || double.IsNaN(e.lat) || double.IsNaN(e.lon))throw new ArgumentException("Coordinates");
            var parameters=Method(e.method).GetParameters();
            if(e.method=="Turkey")parameters.MethodAdjustments=new PrayerAdjustments(0,-7,5,4,7,0);
            if(e.hanafi)parameters.Madhab=Madhab.HANAFI;
            if(parameters.Method==CalculationMethod.UMM_AL_QURA && new UmAlQuraCalendar().GetMonth(civilDay)==9)
                parameters.IshaInterval=120;
            try{
                var t=new PrayerTimes(new Coordinates(e.lat,e.lon),new DateComponents(day.Year,day.Month,day.Day),parameters);
                return new[]{t.Fajr,t.Sunrise,t.Dhuhr,t.Asr,t.Maghrib,t.Isha}.Select(x=>x==DateTime.MinValue?0L:
                    new DateTimeOffset(DateTime.SpecifyKind(x,DateTimeKind.Utc)).ToUnixTimeMilliseconds()).ToArray();
            } catch(InvalidOperationException) {return new long[6];} // No sunrise in some polar locations.
        }
        internal static int Lead(Entry e) {
            int n=e.options?.lead??1;
            return n>=1&&n<=15?n:1;
        }
        static PrayerAlert Custom(Entry e,int index){
            PrayerAlert result;
            return e.byPrayer!=null&&e.byPrayer.TryGetValue(Keys[index],out result)?result:null;
        }
        internal static int Lead(Entry e,int index){
            int n=Custom(e,index)?.lead??-1;
            return n>=0&&n<=15?n:Lead(e);
        }
        internal static string LeadText(int n) {
            if(n==1)return "دقيقة";
            if(n==2)return "دقيقتان";
            return n.ToString(CultureInfo.InvariantCulture)+(n<=10?" دقائق":" دقيقة");
        }
        internal static string Clock(Entry e,TimeZoneInfo zone,long at) {
            var d=TimeZoneInfo.ConvertTime(DateTimeOffset.FromUnixTimeMilliseconds(at),zone);
            return e.hourCycle=="12" ? d.ToString("h:mm",CultureInfo.InvariantCulture)+(d.Hour>=12?" م":" ص") :
                  d.ToString("HH:mm",CultureInfo.InvariantCulture);
        }
        private static string Mode(string sound,bool early=false){
            if(sound=="silent")return "silent";
            if(!early && (sound=="voice" || sound=="adhan"))return sound;
            return "windows";
        }
        internal static Notice Prayer(Entry e,TimeZoneInfo zone,int index,long prayer,bool early){
            var name=Names[index];
            var choice=Custom(e,index);
            var audio=early?choice?.beforeSound:choice?.sound;
            if(audio!="system"&&audio!="silent"&&(early||(audio!="voice"&&audio!="adhan")))
                audio=early?e.beforeSound:e.sound;
            var lead=Lead(e,index);
            if(e.volume<=0 && (audio=="voice"||audio=="adhan"))audio="silent";
            return new Notice{
                At=prayer-(early?lead*Minute:0),Key=Keys[index],
                Text=early?"باقي "+LeadText(lead)+" على صلاة "+name:"حان الآن وقت صلاة "+name,
                Detail="صلاة "+name+" "+Clock(e,zone,prayer)+"  •  "+e.city,
                Mode=Mode(audio,early),Priority=early?8:10,
                Volume=e.volume,ShortAdhan=e.shortAdhan
            };
        }
        internal static Notice Example(Entry e,DateTimeOffset now,bool early){
            var zone=Zone(e,TimeZoneInfo.Local);
            int i=Array.IndexOf(Keys,e.preview);
            if(i<0||i==1)i=3;
            long prayer=TimesForDay(e,TimeZoneInfo.ConvertTime(now,zone).Date,zone)[i];
            if(prayer<=0)throw new InvalidOperationException("No valid local prayer example");
            var result=Prayer(e,zone,i,prayer,early);
            result.Text="تجربة • "+result.Text;
            return result;
        }

        internal static void Merge(SortedDictionary<long,Notice> plan,Notice notice) {
            Notice old;
            if (!plan.TryGetValue(notice.At,out old)) {plan.Add(notice.At,notice);return;}
            if (old.Text==notice.Text)return;
            var first=notice.Priority>old.Priority?notice:old;
            var second=notice.Priority>old.Priority?old:notice;
            if(first.Text.Length<185)first.Text+=" · "+second.Text;
            plan[notice.At]=first;
        }

        internal static SortedDictionary<long,Notice> Build(Entry[] all,DateTimeOffset now,TimeZoneInfo local) {
            var result=new SortedDictionary<long,Notice>();
            var current=now.ToUnixTimeMilliseconds()+1200;
            foreach(var pair in Schedule.Expand(all.Where(x=>x!=null && x.type!="rules"),now,local))
                Merge(result,new Notice{At=pair.Key,Text=pair.Value,Mode="windows",Key="daily",Priority=1});
            var e=all.FirstOrDefault(x=>x?.type=="rules");
            if(e?.options==null)return result;
            var o=e.options;
            var zone=Zone(e,local);
            var start=TimeZoneInfo.ConvertTime(now,zone).Date;
            var hijri=new UmAlQuraCalendar();
            var active=new HashSet<string>(e.selected??Keys);
            Action<string,string,long> minor=(key,title,when)=>{
                if(when>current)Merge(result,new Notice {At=when,Text=title,Key=key,Priority=2,Mode="windows"});
            };
            var times=TimesForDay(e,start.AddDays(-1),zone);
            for(int day=-1;day<Schedule.Days;day++){
                var d=start.AddDays(day);
                bool friday=d.DayOfWeek==DayOfWeek.Friday;
                int m=hijri.GetMonth(d),hd=hijri.GetDayOfMonth(d);
                var next=TimesForDay(e,d.AddDays(1),zone);
                for(int i=0;i<6;i++) {
                    var at=times[i];
                    if(i==1||at==0||!active.Contains(Keys[i]))continue;
                    if(o.adhan&&at>current)Merge(result,Prayer(e,zone,i,at,false));
                    int lead=Lead(e,i);
                    if(o.beforePrayer && lead>0 && at-lead*Minute>current)
                        Merge(result,Prayer(e,zone,i,at,true));
                    if(o.iqama && !(i==2 && friday)) {
                        int extra;
                        if (e.minutes==null||!e.minutes.TryGetValue(Keys[i],out extra))extra=Delays[i];
                        var iq=at+Math.Max(1,Math.Min(90,extra))*Minute;
                        long limit=i==5?next[0]:times[i+1];
                        if(limit==0||iq<limit)minor("iqama-"+Keys[i],"وقت إقامة "+Names[i]+(e.custom?" حسب إعداداتك":" التقديري"),iq);
                    }
                }
                // The dedicated dawn switch is independent of the adhan, lead and iqama filters.
                if(times[0]>0 && o.dawn)minor("dawn","تنبيه قبل الفجر بعشرين دقيقة",times[0]-20*Minute);
                if(o.white && hd>=13 && hd<=15 && m!=9 && !(m==12 && hd==13) && times[0]>0)
                    minor("white","صيام الأيام البيض",times[0]-60*Minute);
                if(o.night && times[4]>0 && next[0]>0)
                    minor("night","الثلث الأخير من الليل",times[4]+(next[0]-times[4])*2/3);
                if(times[1]>0){
                    if(friday && o.kahf)minor("kahf","قراءة سورة الكهف يوم الجمعة",times[1]+180*Minute);
                    if(friday && o.jumua)minor("jumua","سنن الجمعة",times[1]+120*Minute);
                    if(o.duha)minor("duha","صلاة الضحى",times[1]+30*Minute);
                    if(o.varied){
                        string[] labels={"سبحان الله","الحمد لله","الله أكبر"};
                        for(int k=0;k<3;k++)minor("varied",labels[k],times[1]+(2+4*k)*60*Minute);
                    }
                }
                times=next;
            }
            foreach(var k in result.Keys.Skip(Schedule.Limit).ToArray())result.Remove(k);
            return result;
        }
    }
}
