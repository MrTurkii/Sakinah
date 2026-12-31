using System;
using System.IO;
using System.Reflection;
using Windows.UI.Notifications;
[assembly:AssemblyTitle("تنبيهات سَكِينة")]
[assembly:AssemblyVersion("1.6.6.0")]
namespace Sakinah {
    internal static class Helper {
        [STAThread] static int Main(string[] args) {
            if(args.Length==2 && args[0]=="--ipc")return Bridge.Run(args[1]);
            if(args.Length==1 && args[0]=="--widget")return Desk.Run();
            if(args.Length>0 && args[0]=="--preview")return Audio.RunPreview(args);
            if (args.Length!=1 || (args[0]!="--unregister" && !File.Exists(LocalAlarms.FileName)))return 1;
            Registration.SetCurrentProcessExplicitAppUserModelID(Registration.Id);
            if(args[0]=="--unregister"){Bridge.Execute("unregister",new Request());return 0;}
            try {
                if (args[0]=="--renew") {
                    var result=Notifications.Execute("renew",Array.Empty<Entry>());
                    return result.allowed && result.renewal?0:2;
                }
                if(args[0]!="--audio")return 1;
                var item=LocalAlarms.Locked(()=>{
                    var settings=LocalAlarms.Read();
                    if(Notifications.Notifier().Setting!=NotificationSetting.Enabled)return null;
                    var due=settings.Claim(DateTimeOffset.Now.ToUnixTimeMilliseconds());
                    if(due!=null)settings.Write();
                    return due;
                });
                if (item!=null){
                    bool finished=Audio.Play(item);
                    LocalAlarms.Locked(()=>{
                        var data=LocalAlarms.Read();
                        if(!Array.Exists(data.Played,t=>t==item.At))return 0; // Cleared during playback.
                        if(finished)data.CompletedSound=item.At;
                        else data.InterruptedSound=item.At;
                        data.Write();
                        return 0;
                    });
                }
                return 0;
            } catch(Exception) {
                try{LocalAlarms.Locked(()=>{
                    var data=LocalAlarms.Read();
                    data.Error=args[0]=="--audio"?"فشل تشغيل آخر تنبيه صوتي.":"فشل آخر تجديد تلقائي للجدول.";
                    data.Write();
                    return 0;
                });}catch(Exception){}
                return 3;
            }
        }
    }
}
