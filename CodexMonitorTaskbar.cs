using System;
using System.Runtime.InteropServices;

// Explorer uses the same explicit ID on the running process and its Start menu shortcut.
public static class CodexMonitorTaskbar {
    public const string AppId = "CodexIPhoneNotifier.Desktop";
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    public static extern void SetCurrentProcessExplicitAppUserModelID(string appId);

    [StructLayout(LayoutKind.Sequential)]
    private struct PropertyKey {
        public Guid Format;
        public uint Id;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PropVariant {
        public ushort Type, Reserved1, Reserved2, Reserved3;
        public IntPtr Data, Extra;
    }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IPropertyStore {
        void GetCount(out uint count);
        void GetAt(uint index, out PropertyKey key);
        void GetValue(ref PropertyKey key, out PropVariant value);
        void SetValue(ref PropertyKey key, ref PropVariant value);
        void Commit();
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void SHGetPropertyStoreFromParsingName(string path, IntPtr context, uint flags,
        ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(ref PropVariant value);

    public static void SetShortcutId(string shortcut) {
        var iid = typeof(IPropertyStore).GUID;
        var key = new PropertyKey { Format = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), Id = 5 };
        IPropertyStore store;
        SHGetPropertyStoreFromParsingName(shortcut, IntPtr.Zero, 2, ref iid, out store);
        try {
            PropVariant saved;
            store.GetValue(ref key, out saved);
            try {
                if (saved.Type == 31 && Marshal.PtrToStringUni(saved.Data) == AppId) return;
            } finally { PropVariantClear(ref saved); }

            var value = new PropVariant { Type = 31, Data = Marshal.StringToCoTaskMemUni(AppId) };
            try {
                store.SetValue(ref key, ref value);
                store.Commit();
            } finally { PropVariantClear(ref value); }
        } finally { Marshal.ReleaseComObject(store); }
    }
}
