using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    private static int Main(string[] args)
    {
        string folder = AppDomain.CurrentDomain.BaseDirectory;
        bool checkOnly = args.Length == 1 && args[0] == "--check";
        try
        {
            string script = Path.Combine(folder, "CodexMonitorGui.ps1");
            if (!File.Exists(script))
                throw new FileNotFoundException("Extract the entire ZIP before opening Codex Monitor.", script);

            var start = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"" + script + "\"" +
                    (checkOnly ? " -CheckOnly" : ""),
                WorkingDirectory = folder,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using (Process child = Process.Start(start))
            {
                if (!checkOnly) return 0;
                child.WaitForExit();
                return child.ExitCode;
            }
        }
        catch (Exception error)
        {
            if (!checkOnly) MessageBox.Show(error.Message, "Codex Monitor", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
