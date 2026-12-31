using System;
using System.Globalization;
using System.IO;
using System.Xml;

namespace Sakinah {
    // Parse the XML that the scheduler returned. No task is registered by this code.
    internal static class Inspection {
        private static XmlDocument Read(string xml) {
            var doc=new XmlDocument{XmlResolver=null};
            using(var reader=XmlReader.Create(new StringReader(xml),new XmlReaderSettings{
                XmlResolver=null,DtdProcessing=DtdProcessing.Prohibit,MaxCharactersInDocument=300000
            }))doc.Load(reader);
            return doc;
        }
        private static string Text(XmlNode root,string path,XmlNamespaceManager ns){
            return root.SelectSingleNode(path,ns)?.InnerText??"";
        }
        private static bool Off(string value){return value=="false"||value=="0";}
        private static bool On(string value){return value=="true"||value=="1";}
        internal static string TaskSummary(string xml,string kind,string exe){
            XmlDocument doc=Read(xml);
            var ns=new XmlNamespaceManager(doc.NameTable);
            ns.AddNamespace("t","http://schemas.microsoft.com/windows/2004/02/mit/task");
            var root=doc.DocumentElement;
            string cmd=Text(root,"t:Actions/t:Exec/t:Command",ns);
            string args=Text(root,"t:Actions/t:Exec/t:Arguments",ns);
            if(!String.Equals(cmd,exe,StringComparison.OrdinalIgnoreCase)||args!=(kind==Jobs.Play?"--audio":"--renew")||
                root.SelectNodes("t:Actions/*",ns).Count!=1) return "تعذّر مطابقة أمر التشغيل";
            if(Off(Text(root,"t:Settings/t:Enabled",ns)))return "معطّلة";
            if(On(Text(root,"t:Settings/t:RunOnlyIfNetworkAvailable",ns)))return "تتطلب اتصالًا بالشبكة";
            string warning=On(Text(root,"t:Settings/t:DisallowStartIfOnBatteries",ns))?
                " • متوقفة عند استخدام البطارية":"";
            bool login=false,daily=false;
            int timed=0;
            foreach(XmlNode t in root.SelectNodes("t:Triggers/*",ns)){
                if(Off(Text(t,"t:Enabled",ns)))continue;
                if(t.LocalName=="LogonTrigger")login=true;
                if(t.LocalName=="CalendarTrigger" && Text(t,"t:ScheduleByDay/t:DaysInterval",ns)=="1")daily=true;
                if(t.LocalName=="TimeTrigger" && Text(t,"t:StartBoundary",ns)!="")timed++;
            }
            if(kind==Jobs.Renew)return "عند تسجيل الدخول "+(login?"نعم":"لا")+"، يوميًا "+(daily?"نعم":"لا")+warning;
            return (timed==0?"لم أجد أوقات تشغيل":"عدد أوقات التشغيل المسجّلة "+timed)+warning;
        }
        // The tag stores the intended time, not an OS receipt or a wall-clock observation.
        internal static long ScheduledAt(string tag){
            long at;
            return long.TryParse(tag,NumberStyles.HexNumber,CultureInfo.InvariantCulture,out at) &&
                at>0 && at<253402214400000L && tag==Schedule.Key(at)?at:0L;
        }
        internal static string Title(string xml){
            try{
                var body=Read(xml).SelectSingleNode("/toast/visual/binding/text[2]")?.InnerText;
                if(string.IsNullOrWhiteSpace(body))return "تنبيه من سَكِينة";
                return body.Replace('\n',' ').Replace('\r',' ').Trim();
            }catch(XmlException){return "تنبيه من سَكِينة";}
        }
    }
}
