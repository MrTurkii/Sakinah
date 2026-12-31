using System;
using System.IO;

namespace Sakinah {
    // SoundPlayer.Load only buffers the file. Check the PCM layout before replacing a working recording.
    internal static class Recording {
        internal const int MaxBytes=16*1024*1024;
        private struct Layout {
            internal int Start, Length, Width, Rate, Frame;
        }
        internal static TimeSpan PlaybackDuration(byte[] bytes){
            var pcm=ReadLayout(bytes);
            return TimeSpan.FromSeconds((double)pcm.Length/pcm.Frame/pcm.Rate);
        }
        internal static void Validate(byte[] bytes){ReadLayout(bytes);}
        private static Layout ReadLayout(byte[] bytes){
            if(bytes==null||bytes.Length<44||bytes.Length>MaxBytes||
                BitConverter.ToUInt32(bytes,0)!=0x46464952||BitConverter.ToUInt32(bytes,8)!=0x45564157)
                throw new InvalidDataException();
            long end=BitConverter.ToUInt32(bytes,4)+8L;
            if(end>bytes.Length||end<44)throw new InvalidDataException();
            int step=0, width=0, hz=0;
            for(int i=12;i<=end-8;){
                uint tag=BitConverter.ToUInt32(bytes,i);
                long length=BitConverter.ToUInt32(bytes,i+4);
                int start=i+8;
                if(start+length>end)throw new InvalidDataException();
                if(tag==0x20746d66){ // "fmt "
                    if(length<16||BitConverter.ToUInt16(bytes,start)!=1)throw new InvalidDataException();
                    int channels=BitConverter.ToUInt16(bytes,start+2);
                    long rate=BitConverter.ToUInt32(bytes,start+4);
                    int bits=BitConverter.ToUInt16(bytes,start+14);
                    if(channels<1||channels>2||rate<8000||rate>192000||
                        (bits!=8&&bits!=16&&bits!=24&&bits!=32))throw new InvalidDataException();
                    width=bits/8;
                    hz=(int)rate;
                    step=channels*width;
                    if(step!=BitConverter.ToUInt16(bytes,start+12)||rate*step!=BitConverter.ToUInt32(bytes,start+8))
                        throw new InvalidDataException();
                }
                if(tag==0x61746164){ // "data"
                    if(step==0||length==0||length%step!=0)throw new InvalidDataException();
                    return new Layout {Start=start, Length=(int)length, Width=width, Rate=hz, Frame=step};
                }
                i=(int)(start+length+(length&1));
            }
            throw new InvalidDataException();
        }
        // Operate on a fresh in-memory copy only. Never modify a user's WAV, the
        // bundled files, the system volume, or the mixer settings of another app.
        internal static byte[] ForPlayback(byte[] wav, Notice item){
            var layout=ReadLayout(wav);
            int volume=Math.Max(0,Math.Min(100,item.Volume));
            int frames=layout.Length/layout.Frame;
            int fade=0;
            if(item.Mode=="adhan" && item.ShortAdhan){
                // End in the first sustained pause in the respective recordings.
                frames=Math.Min(frames,layout.Rate*(item.Key=="fajr"?15:14));
                fade=Math.Min(frames,layout.Rate/2);
                int length=frames*layout.Frame;
                int end=layout.Start+length;
                Array.Resize(ref wav,end+(length&1));
                BitConverter.GetBytes(wav.Length-8).CopyTo(wav,4);
                BitConverter.GetBytes(length).CopyTo(wav,layout.Start-4);
            }
            if(volume==100 && fade==0)return wav;
            int width=layout.Width;
            for(int f=volume==100?frames-fade:0;f<frames;f++){
                double gain=volume/100.0;
                if(f>=frames-fade)gain*=(frames-1-f)/(double)fade;
                int frame=layout.Start+f*layout.Frame;
                for(int i=frame;i<frame+layout.Frame;i+=width){
                    // PCM8 is unsigned, PCM16/24/32 are signed little-endian.
                    int sample=width==1?wav[i]-128:unchecked((sbyte)wav[i+width-1]);
                    for(int j=width-2;j>=0;j--)sample=(sample<<8)|wav[i+j];
                    sample=(int)Math.Round(sample*gain);
                    if(width==1)sample+=128;
                    for(int j=0;j<width;j++)wav[i+j]=unchecked((byte)(sample>>(8*j)));
                }
            }
            return wav;
        }
        internal static bool Ready(string path){
            try {
                if(!File.Exists(path)||new FileInfo(path).Length>MaxBytes)return false;
                Validate(File.ReadAllBytes(path));
                return true;
            } catch(IOException){return false;}
              catch(InvalidDataException){return false;}
              catch(UnauthorizedAccessException){return false;}
        }
    }
}
