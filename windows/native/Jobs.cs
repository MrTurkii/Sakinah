using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security;
using System.Security.Principal;

namespace Sakinah {
    // Per-user interactive tasks: no password, no elevation, no continuously running UI.
    internal static class Jobs {
        internal const string Renew="Daily";
        internal const string Play="Audio";
        private static string Sid => WindowsIdentity.GetCurrent().User.Value;
        private static string Name(string kind) {return "Sakinah.Flutter."+kind+"."+Sid;}
        private static dynamic Folder() {
            dynamic service = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service",true));
            service.Connect();
            return service.GetFolder("\\");
        }
        internal static bool Exists(string kind) {
            try {dynamic job=Folder().GetTask(Name(kind)); return (bool)job.Enabled;}
            catch(Exception) {return false;}
        }
        // Per-user Task Scheduler names used by the previous 1.5 service.
        // Access failures are not proof that the old scheduler is inactive.
        internal static bool LegacyActive() {
            foreach(var kind in new[]{Renew,Play}) {
                try {
                    dynamic job=Folder().GetTask("Sakinah."+kind+"."+Sid);
                    if((bool)job.Enabled)return true;
                } catch(Exception e) when ((uint)e.HResult==0x80070002 || (uint)e.HResult==0x8004130F) {}
                catch(Exception) { return true; }
            }
            return false;
        }
        internal static void Delete(string kind) {
            try {Folder().DeleteTask(Name(kind),0);}
            catch (Exception e) when ((uint)e.HResult==0x80070002 || (uint)e.HResult==0x8004130F) {}
        }
        internal static string Definition(string kind,string sid,string exe,IEnumerable<long> times,DateTime current) {
            string triggers;
            var invariant=CultureInfo.InvariantCulture;
            // In Task Scheduler schema 1.3, Enabled precedes StartBoundary in every trigger.
            if (kind==Renew) {
                var start=current.Date.AddMinutes(2).ToString("yyyy-MM-dd'T'HH:mm:ss",invariant);
                triggers="<LogonTrigger><Enabled>true</Enabled><UserId>"+sid+"</UserId></LogonTrigger>"+
                         "<CalendarTrigger><Enabled>true</Enabled><StartBoundary>"+start+"</StartBoundary>"+
                         "<ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay></CalendarTrigger>";
            } else {
                triggers=String.Concat(times.Distinct().OrderBy(t=>t).Take(32).Select(ms=> {
                    var dt=DateTimeOffset.FromUnixTimeMilliseconds(ms).UtcDateTime;
                    return "<TimeTrigger><Enabled>true</Enabled><StartBoundary>"+dt.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'",invariant)+
                           "</StartBoundary></TimeTrigger>";
                }));
            }
            return "<Task version=\"1.3\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">"+
                "<RegistrationInfo><Description>سَكِينة • "+(kind==Renew?"تجديد التنبيهات المحلية":"صوت دخول وقت الصلاة")+
                "</Description></RegistrationInfo><Triggers>"+triggers+"</Triggers>"+
                "<Principals><Principal id=\"User\"><UserId>"+sid+"</UserId><LogonType>InteractiveToken</LogonType>"+
                "<RunLevel>LeastPrivilege</RunLevel></Principal></Principals>"+
                "<Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>"+
                "<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>"+
                "<StartWhenAvailable>true</StartWhenAvailable><RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>"+
                "<Enabled>true</Enabled><WakeToRun>false</WakeToRun><ExecutionTimeLimit>PT10M</ExecutionTimeLimit><Priority>5</Priority></Settings>"+
                "<Actions Context=\"User\"><Exec><Command>"+SecurityElement.Escape(exe)+"</Command><Arguments>"+
                (kind==Renew?"--renew":"--audio")+"</Arguments></Exec></Actions></Task>";
        }
        internal static void Register(string kind,IEnumerable<long> moments) {
            string exe=Path.Combine(Registration.ProgramFolder,"Sakinah.Reminders.exe");
            if(!File.Exists(exe))throw new FileNotFoundException();
            var xml=Definition(kind,Sid,exe,moments,DateTime.Now);
            dynamic created=Folder().RegisterTask(Name(kind),xml,6,Sid,null,3);
            if(!(bool)created.Enabled)throw new InvalidOperationException("Disabled task");
        }
        internal static void UpdateAudio(IEnumerable<Notice> notices,Notice test) {
            long now=DateTimeOffset.Now.ToUnixTimeMilliseconds();
            var slots=notices.Where(x=>x.IsMedia&&x.At>now).Take(30).Select(x=>x.At).ToList();
            if(test!=null && test.IsMedia && test.At>now)slots.Add(test.At);
            if(slots.Count>0)Register(Play,slots);
            else if(Exists(Play))Delete(Play);
        }
    }
}
