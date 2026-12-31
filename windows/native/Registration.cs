using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using Microsoft.Win32;

namespace Sakinah {
    internal static class Registration {
        internal const string Id = "Sakinah.Flutter.Desktop";
        internal const string Name = "سَكِينة Flutter";
        internal const string PrivateMutex = @"Local\Sakinah.Flutter.Desktop.1";
        internal static readonly string BasePath=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Sakinah.Flutter");
        internal static readonly string ProgramFolder=AppDomain.CurrentDomain.BaseDirectory;
        internal static readonly string Exe=Path.Combine(ProgramFolder,"sakinah.exe");
        internal static readonly string StartLink=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs),Name+".lnk");
        private static readonly string AltLink=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs),Name+" (Sakinah.Flutter).lnk");
        internal static readonly string DesktopLink=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),Name+".lnk");
        private const string Settings=@"Software\Classes\AppUserModelId\"+Id;
        private const string Scheme=@"Software\Classes\sakinah-flutter";
        private const string IconFile="Sakinah.ico";

        [DllImport("shell32.dll", CharSet=CharSet.Unicode)]
        internal static extern int SetCurrentProcessExplicitAppUserModelID(string id);

        [ComImport, Guid("00021401-0000-0000-C000-000000000046")]
        private class ShellLink {}
        [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IShellLink {
            void GetPath(IntPtr path,int length,IntPtr data,uint flags);
            void GetIDList(out IntPtr id);
            void SetIDList(IntPtr id);
            void GetDescription(IntPtr text,int length);
            void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string text);
            void GetWorkingDirectory(IntPtr text,int length);
            void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string path);
            void GetArguments(IntPtr text,int length);
            void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string args);
            void GetHotkey(out short value);
            void SetHotkey(short value);
            void GetShowCmd(out int value);
            void SetShowCmd(int value);
            void GetIconLocation(IntPtr path,int length,out int index);
            void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string path,int index);
            void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string path,uint reserve);
            void Resolve(IntPtr owner,uint flags);
            void SetPath([MarshalAs(UnmanagedType.LPWStr)] string path);
        }
        [StructLayout(LayoutKind.Sequential,Pack=4)]
        private struct PropertyKey { public Guid Format; public uint Id; }
        [StructLayout(LayoutKind.Explicit,Size=24)]
        private struct PropVariant {
            [FieldOffset(0)] public ushort type;
            [FieldOffset(8)] public IntPtr value;
        }
        [ComImport,Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IPropertyStore {
            void GetCount(out uint count);
            void GetAt(uint index,out PropertyKey key);
            void GetValue(ref PropertyKey key,out PropVariant value);
            void SetValue(ref PropertyKey key,ref PropVariant value);
            void Commit();
        }
        private static void Shortcut(string path) {
            var link=(IShellLink)new ShellLink();
            try {
                link.SetPath(Exe);
                link.SetWorkingDirectory(ProgramFolder);
                link.SetDescription(Name+" • الأذكار والصلاة والمصحف");
                link.SetIconLocation(Exe,0);
                // Supply a stable AUMID for unpackaged desktop notifications.
                var store=(IPropertyStore)link;
                var key=new PropertyKey {Format=new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"),Id=5};
                var variant=new PropVariant {type=31,value=Marshal.StringToCoTaskMemUni(Id)};
                try {store.SetValue(ref key,ref variant);}
                finally {Marshal.FreeCoTaskMem(variant.value);}
                // Unpackaged non-COM notifications use protocol activation. The stub enables persistence.
                key.Id=26;
                variant=new PropVariant {type=72,value=Marshal.AllocCoTaskMem(16)};
                try {
                    Marshal.StructureToPtr(new Guid("ab4cfe10-7047-47bb-bdda-13270ff54569"),variant.value,false);
                    store.SetValue(ref key,ref variant);
                } finally {Marshal.FreeCoTaskMem(variant.value);}
                store.Commit();
                ((IPersistFile)link).Save(path,true);
            } finally {Marshal.FinalReleaseComObject(link);}
        }
        private static string Quote(string value) {return "\""+value+"\"";}
        internal static void Install(bool desktop) {
            using (var k=Registry.CurrentUser.CreateSubKey(Settings)) {
                k.SetValue("DisplayName",Name);
                k.SetValue("CustomActivator","{AB4CFE10-7047-47BB-BDDA-13270FF54569}");
                k.SetValue("IconUri",Path.Combine(ProgramFolder,IconFile));
            }
            using (var k=Registry.CurrentUser.CreateSubKey(Scheme)) {
                k.SetValue("","URL: "+Name);
                k.SetValue("URL Protocol","");
                using(var command=k.CreateSubKey(@"shell\open\command"))
                    command.SetValue("",Quote(Exe)+" --reminders");
            }
            Directory.CreateDirectory(Path.GetDirectoryName(StartLink));
            string link=File.Exists(StartLink)&&!OwnShortcut(StartLink)?AltLink:StartLink;
            if(File.Exists(link)&&!OwnShortcut(link))throw new IOException("Start link unavailable");
            Shortcut(link);
            if (desktop && Directory.Exists(Path.GetDirectoryName(DesktopLink)) && (!File.Exists(DesktopLink)||OwnShortcut(DesktopLink))) Shortcut(DesktopLink);
        }
        private static bool OwnShortcut(string path) {
            if (!File.Exists(path))return false;
            var link=(IShellLink)new ShellLink();
            IntPtr buffer=Marshal.AllocHGlobal(8192);
            try {
                ((IPersistFile)link).Load(path,0);
                link.GetPath(buffer,4096,IntPtr.Zero,0);
                return string.Equals(Marshal.PtrToStringUni(buffer),Exe,StringComparison.OrdinalIgnoreCase);
            } catch(COMException) {return false;}
            finally {Marshal.FreeHGlobal(buffer);Marshal.FinalReleaseComObject(link);}
        }
        internal static void Unregister() {
            foreach (string path in new[]{StartLink,DesktopLink,AltLink}) {
                if (OwnShortcut(path)) File.Delete(path);
            }
            foreach (string path in new[]{Settings,Scheme})
                Registry.CurrentUser.DeleteSubKeyTree(path,false);
        }
    }
}
