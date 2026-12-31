using System;
using System.IO;
using System.Diagnostics;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;
namespace Sakinah {
    public class Request {
        public Entry[] rules {get;set;}=Array.Empty<Entry>();
        public bool showWidget {get;set;}
        public bool showWird {get;set;}
        public bool alwaysOnTop {get;set;}
        public double opacity {get;set;}=0.9;
        public string wird {get;set;}
        public bool immediate {get;set;}
        public bool pair {get;set;}
        public string prayer {get;set;}
        public string sound {get;set;}
    }
    internal static class Bridge {
        internal static readonly JavaScriptSerializer Json=new JavaScriptSerializer();
        [System.Runtime.InteropServices.DllImport("kernel32.dll")]
        static extern IntPtr GetStdHandle(int kind);
        [System.Runtime.InteropServices.DllImport("kernel32.dll",SetLastError=true)]
        static extern bool SetHandleInformation(IntPtr handle,uint mask,uint flags);
        internal static void IsolatePipes(){
            // A long-running preview or widget must not keep the caller's
            // redirected streams open after this short-lived bridge exits.
            foreach(int kind in new[]{-10,-11,-12}){
                var h=GetStdHandle(kind);
                if(h!=IntPtr.Zero && h!=new IntPtr(-1))SetHandleInformation(h,1,0);
            }
        }
        internal static int Run(string method){
            object reply;
            try {
                IsolatePipes();
                Registration.SetCurrentProcessExplicitAppUserModelID(Registration.Id);
                using(var input=new StreamReader(Console.OpenStandardInput(),Encoding.UTF8)){
                    // Flutter sends exactly one compact JSON line per request.
                    // Keep the legacy multi-line/EOF protocol for other callers.
                    bool framed=method=="widgetLine";
                    if(framed)method="widget";
                    var read=framed?input.ReadLineAsync():input.ReadToEndAsync();
                    if(!read.Wait(TimeSpan.FromSeconds(15)))throw new TimeoutException();
                    reply=Execute(method,Json.Deserialize<Request>(read.Result));
                }
            } catch(Exception ex){
                reply=new {saved=false,allowed=false,message="تعذّر تنفيذ طلب ويندوز. "+ex.GetType().Name};
            }
            using(var output=new StreamWriter(Console.OpenStandardOutput(),new UTF8Encoding(false)))
                output.WriteLine(Json.Serialize(reply));
            return 0;
        }
        internal static object Execute(string method,Request args){
            string old=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Sakinah.Daily","Reminders.json");
            Entry[] legacy=Array.Empty<Entry>();
            if(File.Exists(old)) {
                try {legacy=Json.Deserialize<LocalAlarms>(File.ReadAllText(old)).Items??Array.Empty<Entry>();}
                catch(Exception) {if(method=="legacy")throw;}
            }
            if(method=="legacy")return legacy.Length==0?(object)new {}:new {Items=legacy};
            Directory.CreateDirectory(Registration.BasePath);
            if(method=="widget")return Desk.Configure(args);
            if(method=="stopSound")return LocalAlarms.Locked(()=>{
                Audio.Stop();
                return new {saved=true,message="أُرسل طلب إيقاف الصوت."};
            });
            if(method=="previewAudio")return LocalAlarms.Locked(()=>{
                var e=args.rules.First(x=>x.type=="rules");
                var item=new Notice{Mode=args.sound,Key=args.prayer,ShortAdhan=e.shortAdhan,Volume=e.volume};
                if(!item.IsMedia)throw new ArgumentException();
                if(item.Mode=="voice" && !Audio.PrepareVoice())
                    return new {saved=false,message="أضف صوتًا عربيًا في ويندوز أو اختر تسجيل WAV."};
                Audio.Preview(item);
                return new {saved=true,message=item.Volume==0?"المستوى مضبوط على الصفر.":"طُلب تشغيل المعاينة."};
            });
            if(method=="notificationSettings"){Process.Start("ms-settings:notifications");return new {saved=true};}
            if(method=="resetVoice"){Audio.Reset();return new {saved=true};}
            if(method=="chooseVoice"){
                using(var dlg=new OpenFileDialog{Filter="WAV|*.wav",CheckFileExists=true}){
                    if(dlg.ShowDialog()!=DialogResult.OK)return new {saved=false};
                    Audio.Import(dlg.FileName);
                    return new {saved=true};
                }
            }
            if(method=="unregister"){
                Desk.Configure(new Request());
                LocalAlarms.Locked(()=>{Notifications.Clear();return true;});
                Registration.Unregister();
                return new {saved=true};
            }
            if(method!="status"&&method!="schedule"&&method!="test")throw new ArgumentException();
            if(method!="status")Registration.Install(false);
            string action=method=="schedule"?"alarms":"status";
            if(method=="test"){
                var e=args.rules.FirstOrDefault(x=>x.type=="rules")??new Entry{type="rules",lat=26.99921,lon=49.67047,zone="Asia/Riyadh",city="الجبيل"};
                e.sound=args.sound??e.sound;
                e.preview=args.pair?"asr":args.prayer;
                args.rules=new[]{e};
                action=args.immediate?"previewSound":args.pair?"pair":"testAlarm";
            }
            var result=Notifications.Execute(action,args.rules);
            result.legacyActive=legacy.Length>0 && Notifications.LegacyActive();
            if(result.legacyActive)result.message+=" قد تتكرر الإشعارات إذا بقيت تنبيهات الإصدار القديم مفعّلة.";
            return result;
        }
    }
}
