using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace Sakinah {
    public sealed partial class LocalAlarms {
        internal static string FileName => Path.Combine(Registration.BasePath,"Reminders.json");
        internal static T Locked<T>(Func<T> action) {
            using (var mutex=new Mutex(false,Registration.PrivateMutex+".Reminders")) {
                bool locked;
                try {locked=mutex.WaitOne(TimeSpan.FromSeconds(35));}
                catch (AbandonedMutexException){locked=true;}
                if(!locked)throw new TimeoutException();
                try{return action();}finally{mutex.ReleaseMutex();}
            }
        }
        internal static LocalAlarms Read() {
            return File.Exists(FileName)?new JavaScriptSerializer().Deserialize<LocalAlarms>(File.ReadAllText(FileName,Encoding.UTF8)):new LocalAlarms();
        }
        internal void Write(){
            Directory.CreateDirectory(Registration.BasePath);
            string tmp=FileName+"."+Guid.NewGuid().ToString("N");
            File.WriteAllText(tmp,new JavaScriptSerializer().Serialize(this),new UTF8Encoding(false));
            if(File.Exists(FileName))File.Replace(tmp,FileName,null);else File.Move(tmp,FileName);
        }
    }
}
