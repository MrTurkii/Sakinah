using System;
using System.Linq;

namespace Sakinah {
    public sealed partial class LocalAlarms {
        public Entry[] Items {get;set;} = Array.Empty<Entry>();
        public Notice[] Audio {get;set;} = Array.Empty<Notice>();
        public Notice Test {get;set;}
        public long Updated {get;set;}
        public long CompletedSound {get;set;}
        public long InterruptedSound {get;set;}
        public long[] Played {get;set;} = Array.Empty<long>();
        public string Error {get;set;} = "";
        internal Notice Claim(long now) {
            var set=Audio.Concat(Test==null?new Notice[0]:new[]{Test});
            // At most one media launch per timestamp, even after a duplicated, late or resumed trigger.
            var due=set.Where(x=>x.IsMedia && x.At<=now+1000 && x.At>now-120000 && !Played.Contains(x.At))
                       .OrderByDescending(x=>x.At).ThenByDescending(x=>x.Priority).FirstOrDefault();
            if(due==null)return null;
            Played=Played.Where(t=>t>now-3*86400000L).Concat(new[]{due.At}).Distinct().ToArray();
            return due;
        }
    }
}
