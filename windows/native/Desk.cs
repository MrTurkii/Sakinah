using Microsoft.Win32;
using System;
using System.IO;
using System.Drawing;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Windows.Forms;
using System.Runtime.InteropServices;
using System.Threading;
using Timer = System.Windows.Forms.Timer;

namespace Sakinah {
    internal sealed class Desk : Form {
        const string RunKey=@"Software\Microsoft\Windows\CurrentVersion\Run";
        const string Instance=Registration.PrivateMutex+".Widget";
        static readonly string Config=Path.Combine(Registration.BasePath,"Widget.json");
        static readonly string Position=Path.Combine(Registration.BasePath,"Position.txt");
        static readonly string Exe=System.Reflection.Assembly.GetExecutingAssembly().Location;

        static bool TryEnterMutex(Mutex gate,int timeout){
            try{return gate.WaitOne(timeout);}catch(AbandonedMutexException){return true;}
        }
        static bool Running(){
            using(var guard=new Mutex(false,Instance)){
                if(!TryEnterMutex(guard,0))return true;
                guard.ReleaseMutex();
                return false;
            }
        }
        static EventWaitHandle Signal(string name){
            return new EventWaitHandle(false,EventResetMode.AutoReset,Instance+"."+name);
        }
        static void WriteAtomic(string path,string value){
            var temp=path+".new";
            File.WriteAllText(temp,value);
            if(File.Exists(path))File.Replace(temp,path,null);else File.Move(temp,path);
        }
        internal static object Configure(Request r){
            // Serialize enable/disable without blocking the notification/audio mutex.
            using(var gate=new Mutex(false,Instance+".Configure")){
                if(!TryEnterMutex(gate,12000))throw new TimeoutException();
                try{return ConfigureLocked(r);}
                finally{gate.ReleaseMutex();}
            }
        }
        static object ConfigureLocked(Request r){
            if(r.showWidget){
                var source=r.rules?.FirstOrDefault(e=>e?.type=="rules");
                if(source==null)throw new ArgumentException();
                // The desktop clock needs no notification filters, sound settings or daily alarms.
                r=new Request{
                    showWidget=true,alwaysOnTop=r.alwaysOnTop,opacity=r.opacity,showWird=r.showWird,
                    wird=r.showWird?r.wird:null,
                    rules=new[]{new Entry{type="rules",city=source.city,lat=source.lat,lon=source.lon,
                        zone=source.zone,method=source.method,hanafi=source.hanafi,
                        hourCycle=source.hourCycle,minutes=source.minutes,custom=source.custom}}
                };
            }else r=new Request();
            if(r.showWidget||File.Exists(Config))WriteAtomic(Config,Bridge.Json.Serialize(r));
            using(var key=Registry.CurrentUser.CreateSubKey(RunKey)){
                if(r.showWidget)key.SetValue(Registration.Id,"\""+Exe+"\" --widget");
                else key.DeleteValue(Registration.Id,false);
            }
            using(var reload=Signal("Reload"))
            using(var ready=Signal("Ready")){
                ready.Reset();
                reload.Set();
                if(!r.showWidget){
                    for(int n=0;n<60 && Running();n++)Thread.Sleep(50);
                    return new {saved=!Running()};
                }
                // Starting the process alone is not evidence that its window was displayed.
                // Only the single active window acknowledges a reload, after applying it.
                bool launched=false;
                var timer=Stopwatch.StartNew();
                while(timer.ElapsedMilliseconds<9000){
                    if(!Running()&&!launched){
                        using(var child=Process.Start(new ProcessStartInfo(Exe,"--widget"){
                            WorkingDirectory=Registration.ProgramFolder,UseShellExecute=true,
                            WindowStyle=ProcessWindowStyle.Normal
                        })){if(child==null)throw new InvalidOperationException();}
                        launched=true;
                    }
                    if(ready.WaitOne(150))return new {saved=true};
                }
                return new {saved=false};
            }
        }
        internal static int Run(){
            using(var guard=new Mutex(false,Instance)){
                if(!TryEnterMutex(guard,0))return 0;
                try{
                    if(!File.Exists(Config)||Bridge.Json.Deserialize<Request>(File.ReadAllText(Config))?.showWidget!=true)return 0;
                    Registration.SetCurrentProcessExplicitAppUserModelID(Registration.Id);
                    Application.EnableVisualStyles();
                    using(var window=new Desk())Application.Run(window);
                }catch(Exception){return 2;}
                finally{guard.ReleaseMutex();}
            }
            return 0;
        }

        readonly EventWaitHandle reload=Signal("Reload"),ready=Signal("Ready");
        readonly Timer tick=new Timer{Interval=1000};
        readonly System.Drawing.Text.PrivateFontCollection fonts=new System.Drawing.Text.PrivateFontCollection();
        readonly Label clock,remaining,foot,caption,date,city;
        string prayerName="—";
        Font prayerFont;
        WidgetClock phase;
        float arc;
        readonly Color gold=Color.FromArgb(245,210,151);
        Image mark;
        protected override void OnPaint(PaintEventArgs e){
            base.OnPaint(e);
            var g=e.Graphics;
            g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            if(prayerFont!=null){
                using(var sf=new StringFormat(StringFormatFlags.DirectionRightToLeft|StringFormatFlags.NoWrap))
                using(var brush=new SolidBrush(gold)){
                    sf.Alignment=sf.LineAlignment=StringAlignment.Center;
                    g.TextRenderingHint=System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                    g.DrawString(prayerName,prayerFont,brush,new RectangleF(217,52,118,102),sf);
                }
            }
            if(mark!=null)g.DrawImage(mark,316,9,31,31);
            using(var track=new Pen(Color.FromArgb(81,69,49),4))
            using(var pen=new Pen(gold,4)){
                g.DrawEllipse(track,220,48,112,112);
                if(arc>0)g.DrawArc(pen,220,48,112,112,-90,arc*360);
            }
        }
        DateTime modified,day;
        long due,previous;
        TimeZoneInfo zone;
        Request config;
        Entry entry;
        Point? dragOrigin;
        bool checkScreen=true;
        const int ToolWindow=0x80;
        protected override CreateParams CreateParams {
            get{var p=base.CreateParams;p.ExStyle|=ToolWindow;return p;}
        }
        protected override bool ShowWithoutActivation {get{return true;}}
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr order,int x,int y,int width,int height,uint flags);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
        protected override void WndProc(ref Message m){
            // Revalidate restored bounds after monitor, work area or DPI changes.
            if(m.Msg==0x7e||m.Msg==0x1a||m.Msg==0x2e0)checkScreen=true;
            base.WndProc(ref m);
        }
        void EnsureOnScreen(){
            var area=Screen.FromRectangle(Bounds).WorkingArea;
            Location=new Point(Math.Max(area.Left,Math.Min(Left,area.Right-Width)),
                               Math.Max(area.Top,Math.Min(Top,area.Bottom-Height)));
            checkScreen=false;
        }
        void AttachDrag(Control control){
            control.Cursor=Cursors.SizeAll;
            control.MouseDown+=(s,e)=>{
                if(e.Button!=MouseButtons.Left)return;
                dragOrigin=PointToClient(control.PointToScreen(e.Location));
                control.Capture=true;
            };
            control.MouseMove+=(s,e)=>{
                if(!dragOrigin.HasValue||!control.Capture)return;
                var cursor=control.PointToScreen(e.Location);
                Location=new Point(cursor.X-dragOrigin.Value.X,cursor.Y-dragOrigin.Value.Y);
            };
            control.MouseUp+=(s,e)=>{if(e.Button==MouseButtons.Left)EndDrag();};
            control.MouseCaptureChanged+=(s,e)=>{if(!control.Capture)EndDrag();};
            control.DoubleClick+=(s,e)=>OpenApp();
        }
        void OpenApp(){
            try{using(Process.Start(Registration.Exe)){}}
            catch(System.ComponentModel.Win32Exception){/* Installer may be replacing the app. */}
        }
        void EndDrag(){
            if(!dragOrigin.HasValue)return;
            dragOrigin=null;
            EnsureOnScreen();
            try{WriteAtomic(Position,string.Format(CultureInfo.InvariantCulture,"{0},{1}",Left,Top));}
            catch(IOException){}catch(UnauthorizedAccessException){}
        }
        Label Line(int y,int height,float font,Color color){
            var t=new Label{Bounds=new Rectangle(8,y,344,height),Font=new Font("Segoe UI",font,FontStyle.Bold,GraphicsUnit.Pixel),ForeColor=color,
                TextAlign=ContentAlignment.MiddleCenter,RightToLeft=RightToLeft.Yes,AutoEllipsis=true};
            AttachDrag(t);
            Controls.Add(t);
            return t;
        }
        Desk(){
            Text="Sakinah.Desktop.Widget";
            FormBorderStyle=FormBorderStyle.None; ShowInTaskbar=false;
            StartPosition=FormStartPosition.Manual;
            AutoScaleMode=AutoScaleMode.None;
            Size=new Size(360,210);BackColor=Color.FromArgb(16,14,12);
            DoubleBuffered=true;
            using(var shape=new System.Drawing.Drawing2D.GraphicsPath()){
                shape.AddArc(0,0,34,34,180,90);shape.AddArc(326,0,34,34,270,90);
                shape.AddArc(326,176,34,34,0,90);shape.AddArc(0,176,34,34,90,90);
                shape.CloseFigure();Region=new Region(shape);
            }
            try{using(var img=Image.FromFile(Path.Combine(Registration.ProgramFolder,"Sakinah.png")))mark=new Bitmap(img);}catch(Exception){}
            var area=Screen.PrimaryScreen.WorkingArea;
            Location=new Point(area.Right-Width-16,area.Top+16);
            try{
                var p=File.ReadAllText(Position).Split(',');
                int x,y;
                if(p.Length==2&&int.TryParse(p[0],out x)&&int.TryParse(p[1],out y)&&
                    Screen.AllScreens.Any(a=>a.WorkingArea.IntersectsWith(new Rectangle(x,y,Width,Height))))
                    Location=new Point(x,y);
            }catch(IOException){}catch(UnauthorizedAccessException){}
            AttachDrag(this);
            clock=Line(8,31,15,Color.WhiteSmoke);
            clock.Bounds=new Rectangle(8,8,95,31);
            city=Line(8,31,14,gold);city.Bounds=new Rectangle(108,8,201,31);
            city.TextAlign=ContentAlignment.MiddleLeft;
            
            try{
                fonts.AddFontFile(Path.Combine(Registration.ProgramFolder,"data","flutter_assets","assets","fonts","thuluth.ttf"));
                prayerFont=new Font(fonts.Families[0],26,FontStyle.Regular,GraphicsUnit.Pixel);
            }catch(Exception){ prayerFont=new Font("Segoe UI",19,FontStyle.Bold,GraphicsUnit.Pixel); }
            caption=Line(53,27,15,gold);caption.Bounds=new Rectangle(7,53,204,27);
            remaining=Line(79,44,31,Color.White);remaining.Bounds=new Rectangle(7,79,204,44);
            remaining.RightToLeft=RightToLeft.No;
            foot=Line(123,34,12,Color.WhiteSmoke);foot.Bounds=new Rectangle(3,123,212,34);
            date=Line(169,33,15,gold);
            var menu=new ContextMenuStrip();
            menu.Items.Add("فتح سَكِينة",null,(s,e)=>OpenApp());
            menu.Items.Add("إخفاء لهذه الجلسة",null,(s,e)=>Close());
            ContextMenuStrip=menu;
            Shown+=(s,e)=>UpdateTime();
            tick.Tick+=(s,e)=>UpdateTime();tick.Start();
            FormClosed+=(s,e)=>{prayerFont.Dispose();if(mark!=null)mark.Dispose();tick.Dispose();reload.Dispose();ready.Dispose();menu.Dispose();fonts.Dispose();};
        }
        void UpdateTime(){
            bool refresh=reload.WaitOne(0);
            try{
                var stamp=File.GetLastWriteTimeUtc(Config);
                if(refresh||stamp!=modified||config==null){
                    Request next;
                    using(var file=new FileStream(Config,FileMode.Open,FileAccess.Read,FileShare.Read|FileShare.Delete))
                    using(var reader=new StreamReader(file))next=Bridge.Json.Deserialize<Request>(reader.ReadToEnd());
                    if(!next.showWidget){Close();return;}
                    var rule=next.rules.First(x=>x.type=="rules");
                    zone=PrayerPlan.Zone(rule,TimeZoneInfo.Local);
                    config=next;entry=rule;
                    TopMost=config.alwaysOnTop;
                    Opacity=Math.Max(0.35,Math.Min(1,config.opacity));
                    modified=stamp;due=0;
                }
                if(WindowState==FormWindowState.Minimized){WindowState=FormWindowState.Normal;checkScreen=true;}
                if((checkScreen||refresh)&&!dragOrigin.HasValue)EnsureOnScreen();
                if(refresh||!Visible){
                    // Show without stealing focus. HWND_TOP does not force always-on-top.
                    SetWindowPos(Handle,IntPtr.Zero,0,0,0,0,0x53);
                }
                var now=DateTimeOffset.Now;
                long ms=now.ToUnixTimeMilliseconds();
                var local=TimeZoneInfo.ConvertTime(now,zone);
                city.Text=entry.city;clock.Text=PrayerPlan.Clock(entry,zone,ms);
                if(ms>=due||day!=local.Date||ms<previous){
                    day=local.Date;
                    var current=WidgetClock.Next(entry,zone,now);
                    phase=current;due=current.Target;
                    date.Text=WidgetClock.Hijri(day);
                    caption.Text=due>0?current.Caption:"لا يوجد موعد متاح";
                    if(due>0){
                        prayerName=current.Name;
                        foot.Text="الأذان "+PrayerPlan.Clock(entry,zone,current.Prayer)+"   •   الإقامة "+
                            (current.Iqama>0?PrayerPlan.Clock(entry,zone,current.Iqama):current.Friday?"بعد الخطبة":"—");
                    }
                    if(due==0){prayerName="—";foot.Text="";}
                }
                previous=ms;
                arc=phase==null?0:phase.Fraction(ms);Invalidate(new Rectangle(215,43,123,123));
                remaining.Text=due==0?"—":WidgetClock.Countdown(due,ms);
                if(refresh&&IsWindowVisible(Handle)&&WindowState==FormWindowState.Normal&&
                    Screen.FromRectangle(Bounds).WorkingArea.IntersectsWith(Bounds))ready.Set();
            }catch(Exception){
                if(refresh&&!IsDisposed)reload.Set();
                caption.Text="تعذّر تحديث المواقيت";prayerName=remaining.Text=foot.Text="";due=0;arc=0;Invalidate();
            }
        }
    }
}
