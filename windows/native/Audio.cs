using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Media;
using System.Threading;
using Windows.Foundation;
using Windows.Storage.Streams;
using Windows.Media.SpeechSynthesis;

namespace Sakinah {
    internal static class Audio {
        internal static string Personal => Path.Combine(Registration.BasePath,"PersonalVoice.wav");
        private static string Local => Path.Combine(Registration.BasePath,"ArabicCue-v1.wav");
        private const string StopName=@"Local\Sakinah.Flutter.Sound.Stop.1";
        private static T Result<T>(IAsyncOperation<T> task) {
            using(var done=new ManualResetEventSlim()){
                task.Completed=(op,status)=>done.Set();
                if(!done.Wait(TimeSpan.FromSeconds(15))) {task.Cancel(); throw new TimeoutException();}
                return task.GetResults();
            }
        }
        // Only this opt-in spoken notification uses the offline Arabic Windows voice.
        // No prayer recitation, dua or Quran audio is synthesized.
        internal static bool PrepareVoice(bool installedOnly=false) {
            if((!installedOnly && Recording.Ready(Personal))||Recording.Ready(Local))return true;
            try {
                var voice=SpeechSynthesizer.AllVoices.Where(v=>v.Language.StartsWith("ar-",StringComparison.OrdinalIgnoreCase))
                    .OrderByDescending(v=>v.Language=="ar-SA").FirstOrDefault();
                if(voice==null)throw new InvalidOperationException();
                using(var speaker=new SpeechSynthesizer()) {
                    speaker.Voice=voice;
                    using(var speech=Result(speaker.SynthesizeTextToStreamAsync("حَانَ وَقْتُ الصَّلَاةِ")))
                    using(var reader=new DataReader(speech.GetInputStreamAt(0))) {
                        if(speech.Size>16*1024*1024UL||speech.Size<=44)return false;
                        var bytes=new byte[(int)speech.Size];
                        if(Result(reader.LoadAsync((uint)bytes.Length))!=bytes.Length)return false;
                        reader.ReadBytes(bytes);
                        StoreVoice(bytes,Local);
                    }
                }
                return true;
            } catch(Exception) {
                // Older desktop voices may be present in SAPI instead of OneCore.
                try{
                    using(var engine=new System.Speech.Synthesis.SpeechSynthesizer())
                    using(var ms=new MemoryStream()){
                        var v=engine.GetInstalledVoices().FirstOrDefault(x=>x.Enabled&&x.VoiceInfo.Culture.TwoLetterISOLanguageName=="ar");
                        if(v==null)return false;
                        engine.SelectVoice(v.VoiceInfo.Name);
                        engine.SetOutputToWaveStream(ms);
                        engine.Speak("حان وقت الصلاة");
                        engine.SetOutputToNull();
                        StoreVoice(ms.ToArray(),Local);
                    }
                    return true;
                }catch(Exception){return false;}
            }
        }
        private static void StoreVoice(byte[] bytes,string path) {
            Recording.Validate(bytes);
            using(var ms=new MemoryStream(bytes))
            using(var player=new SoundPlayer(ms))player.Load();
            string tmp=path+"."+Guid.NewGuid().ToString("N");
            File.WriteAllBytes(tmp,bytes);
            if(File.Exists(path))File.Replace(tmp,path,null);else File.Move(tmp,path);
        }
        internal static void Import(string source) {
            if(new FileInfo(source).Length>Recording.MaxBytes)throw new InvalidDataException();
            StoreVoice(File.ReadAllBytes(source),Personal);
        }
        internal static void Reset(){
            if(File.Exists(Personal))File.Delete(Personal);
        }
        internal static void Stop(){
            try{using(var ev=EventWaitHandle.OpenExisting(StopName))ev.Set();}
            catch(WaitHandleCannotBeOpenedException){}
        }
        internal static string Source(Notice notice){
            if(notice.Mode=="voice")return Recording.Ready(Personal)?Personal:Local;
            if(notice.Mode=="adhan")return Path.Combine(Registration.ProgramFolder,"audio",notice.Key=="fajr"?"fajr.wav":"regular.wav");
            throw new ArgumentException();
        }
        // Preview is hosted separately so Flutter never waits through a full adhan.
        // Wait for the child to own the playback mutex before accepting another
        // preview or stop. A quick second click cannot start a delayed first clip.
        internal static void Preview(Notice item){
            Stop();
            if(!item.IsMedia || item.Volume==0)return;
            string token=Guid.NewGuid().ToString("N");
            string audio=item.Mode=="voice"?"voice":item.Key=="fajr"?"fajr":"regular";
            var info=new ProcessStartInfo(System.Reflection.Assembly.GetExecutingAssembly().Location,
                "--preview "+audio+" "+(item.ShortAdhan?"short":"full")+" "+
                item.Volume.ToString(CultureInfo.InvariantCulture)+" "+token) {
                UseShellExecute=false,CreateNoWindow=true
            };
            using(var ready=new EventWaitHandle(false,EventResetMode.AutoReset,StopName+"."+token))
            using(var child=Process.Start(info)){
                if(!ready.WaitOne(TimeSpan.FromSeconds(5))){
                    Stop();
                    throw new TimeoutException("Preview unavailable");
                }
            }
        }
        internal static int RunPreview(string[] args){
            int volume;
            Guid token;
            if(args.Length!=5||!Guid.TryParseExact(args[4],"N",out token)||
                !int.TryParse(args[3],NumberStyles.None,CultureInfo.InvariantCulture,out volume)||
                volume<1||volume>100)return 1;
            try{
                using(var ready=EventWaitHandle.OpenExisting(StopName+"."+token.ToString("N"))){
                    Play(new Notice{Mode=args[1]=="voice"?"voice":"adhan",Key=args[1],
                        ShortAdhan=args[2]=="short",Volume=volume}, ready);
                }
                return 0;
            }catch(Exception){return 3;}
        }
        internal static bool PlayPreview(byte[] bytes,SoundPlayer player,EventWaitHandle ready,WaitHandle stop){
            // PlaySync can block Stop on Windows. Keep the stream and player alive
            // while waiting for cancellation or the validated PCM duration.
            var duration=Recording.PlaybackDuration(bytes);
            if(stop.WaitOne(0))return false;
            player.Play();
            try{
                ready?.Set();
                return !stop.WaitOne(duration+TimeSpan.FromMilliseconds(250));
            }finally{player.Stop();}
        }
        internal static bool Play(Notice notice,EventWaitHandle ready=null) {
            if(!notice.IsMedia||notice.Volume<=0)return false;
            // A due prayer supersedes an unfinished settings preview.
            if(ready==null)Stop();
            using(var stop=new EventWaitHandle(false,EventResetMode.ManualReset,StopName))
            using(var mutex=new Mutex(false,Registration.PrivateMutex+".Media")){
                bool locked;
                try{locked=mutex.WaitOne(TimeSpan.FromSeconds(3));}
                catch(AbandonedMutexException){locked=true;}
                if(!locked)return false;
                try {
                    stop.Reset();
                    var bytes=Recording.ForPlayback(File.ReadAllBytes(Source(notice)),notice);
                    using(var stream=new MemoryStream(bytes,false))
                    using(var player=new SoundPlayer(stream)) {
                        player.Load();
                        return PlayPreview(bytes,player,ready,stop);
                    }
                } finally {mutex.ReleaseMutex();}
            }
        }
    }
}
