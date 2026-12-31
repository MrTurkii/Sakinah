using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Security;

namespace Sakinah {
    public sealed partial class Entry {
        public string id { get; set; }
        public string title { get; set; }
        public string time { get; set; }
        public long at { get; set; }
    }

    // UTC for prayers at the selected location, local wall time for recurring adhkar.
    internal static class Schedule {
        internal const string Group = "Sakinah14";
        internal const string Tests = "SakinahTest";
        internal const int Days = 90;
        internal const int Limit = 3900;
        internal static string Key(long at) {
            return at.ToString("x", CultureInfo.InvariantCulture);
        }
        internal static SortedDictionary<long,string> Expand(IEnumerable<Entry> entries, DateTimeOffset now, TimeZoneInfo zone) {
            var plan = new SortedDictionary<long,string>();
            DateTime today = TimeZoneInfo.ConvertTime(now, zone).Date;
            long min = now.ToUnixTimeMilliseconds() + 1200;
            long max = now.AddDays(Days+2).ToUnixTimeMilliseconds();
            Action<long,string> insert = (at,title) => {
                if (at < min || at > max) return;
                string value;
                if (plan.TryGetValue(at,out value)) {
                    if (value == title || value.Length > 180) return;
                    plan[at] = value + " · " + title;
                } else plan.Add(at,title);
            };
            foreach (var item in entries.Take(4000)) {
                if (item == null || string.IsNullOrWhiteSpace(item.title)) continue;
                string title = new string(item.title.Trim().Where(c => !char.IsControl(c)).Take(150).ToArray());
                if (item.at > 0) { insert(item.at, title); continue; }
                TimeSpan clock;
                if (!TimeSpan.TryParseExact(item.time,@"hh\:mm",CultureInfo.InvariantCulture,out clock)) continue;
                for (int i=0; i<Days; i++) {
                    var day = DateTime.SpecifyKind(today.AddDays(i).Add(clock),DateTimeKind.Unspecified);
                    if (zone.IsInvalidTime(day)) day = day.AddHours(1);
                    var offset = zone.IsAmbiguousTime(day) ? zone.GetAmbiguousTimeOffsets(day).Max() : zone.GetUtcOffset(day);
                    insert(new DateTimeOffset(day,offset).ToUnixTimeMilliseconds(),title);
                }
            }
            if (plan.Count > Limit) {
                foreach (var key in plan.Keys.Skip(Limit).ToArray()) plan.Remove(key);
            }
            return plan;
        }
        internal static string Markup(string text) {
            return Markup(new Notice{Text=text,Mode="windows"},null);
        }
        internal static string Markup(Notice item,string logo){
            string image=String.IsNullOrEmpty(logo)?"":"<image placement=\"appLogoOverride\" src=\""+SecurityElement.Escape(logo)+"\"/>";
            string detail=String.IsNullOrEmpty(item.Detail)?"":"<text lang=\"ar-SA\">"+SecurityElement.Escape(item.Detail)+"</text>";
            string audio=item.Mode=="windows"?"<audio src=\"ms-winsoundevent:Notification.Default\"/>":"<audio silent=\"true\"/>";
            // Keep the first reminder visible longer without looping or repeating its sound.
            string duration=item.Priority==8?" duration=\"long\"":"";
            return "<toast"+duration+" activationType=\"protocol\" launch=\"sakinah-flutter://reminders\">"+
                   "<visual><binding template=\"ToastGeneric\">"+image+"<text lang=\"ar-SA\">سَكِينة</text>"+
                   "<text lang=\"ar-SA\">"+SecurityElement.Escape(item.Text)+"</text>"+detail+
                   "</binding></visual>"+audio+"</toast>";
        }
    }
}
