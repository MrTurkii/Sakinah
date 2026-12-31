using System;

namespace Sakinah {
    // Pure model, independent of the Windows display and alarm settings.
    internal sealed class WidgetClock {
        internal long Start, Target, Prayer, Iqama;
        internal string Name;
        internal bool Waiting,Friday;
        internal string Caption { get { return Waiting ? "كم باقي على الإقامة" : "كم باقي على الأذان"; } }
        internal float Fraction(long ms){
            if(Target<=Start || Start<=0)return 0;
            return (float)Math.Max(0,Math.Min(1,(Target-ms)/(double)(Target-Start)));
        }
        internal static string Hijri(DateTime local){
            var cal=new System.Globalization.UmAlQuraCalendar();
            var weekday=new[]{"الأحد","الاثنين","الثلاثاء","الأربعاء","الخميس","الجمعة","السبت"}[(int)local.DayOfWeek];
            if(local<cal.MinSupportedDateTime || local>cal.MaxSupportedDateTime)return weekday;
            var month=new[]{"محرم","صفر","ربيع الأول","ربيع الآخر","جمادى الأولى","جمادى الآخرة","رجب","شعبان","رمضان","شوال","ذو القعدة","ذو الحجة"}[cal.GetMonth(local)-1];
            var value=string.Format(System.Globalization.CultureInfo.InvariantCulture,"{0}   •   {1} {2} {3} هـ",weekday,cal.GetDayOfMonth(local),month,cal.GetYear(local));
            for(int n=0;n<10;n++)value=value.Replace((char)('0'+n),(char)('٠'+n));
            return value;
        }
        internal static string Countdown(long target,long now){
            // Ceiling keeps the full final second visible. TimeSpan.Hours wraps at midnight.
            long seconds=(Math.Max(0,target-now)+999)/1000;
            return string.Format(System.Globalization.CultureInfo.InvariantCulture,
                "{0:00}:{1:00}:{2:00}",seconds/3600,(seconds/60)%60,seconds%60);
        }
        internal static WidgetClock Next(Entry e,TimeZoneInfo zone,DateTimeOffset instant){
            var day=TimeZoneInfo.ConvertTime(instant,zone).Date;
            long ms=instant.ToUnixTimeMilliseconds();
            var result=new WidgetClock();
            var times=PrayerPlan.TimesForDay(e,day.AddDays(-1),zone);
            for(int k=-1;k<3;k++){
                var d=day.AddDays(k);
                var tomorrow=PrayerPlan.TimesForDay(e,d.AddDays(1),zone);
                for(int i=0;i<6;i++){
                    var at=times[i];
                    if(at<=0||i==1)continue;
                    int delay;
                    if(e.minutes==null||!e.minutes.TryGetValue(PrayerPlan.Keys[i],out delay))delay=new[]{25,0,20,20,10,20}[i];
                    var iq=at+60000L*Math.Max(1,Math.Min(90,delay));
                    long limit=i==5?tomorrow[0]:times[i+1];
                    bool friday=i==2&&d.DayOfWeek==DayOfWeek.Friday;
                    if(friday||(limit>0&&iq>=limit))iq=0;
                    if(at<=ms)result.Start=Math.Max(result.Start,at);
                    if(iq<=ms)result.Start=Math.Max(result.Start,iq);
                    long target=ms>=at?iq:at;
                    if(ms>=target||(result.Target>0&&result.Target<=target))continue;
                    result.Target=target;
                    result.Name=PrayerPlan.Names[i];
                    result.Prayer=at;
                    result.Iqama=iq;
                    result.Friday=friday;
                    result.Waiting=ms>=at;
                }
                times=tomorrow;
            }
            return result;
        }
    }
}
