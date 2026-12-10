// Lancador que transforma um instalador .bat (polyglot .bat + PowerShell) em .exe.
// Usado por build/gerar-instaladores.ps1, que embute o .bat como recurso "instalador.bat".
// Extrai o .bat para uma pasta temporaria, executa a parte PowerShell dele do
// mesmo jeito que o proprio .bat faz e apaga tudo no fim. O app.manifest pede
// administrador (UAC) ao abrir, entao o .bat nao precisa se reabrir elevado.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;

[assembly: AssemblyTitle("Instalador HexaDesk")]
[assembly: AssemblyProduct("HexaDesk")]
[assembly: AssemblyCompany("Hexainfo")]
[assembly: AssemblyDescription("Instala, atualiza, repara ou desinstala o HexaDesk")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Lancador
{
    delegate bool HandlerCtrl(int tipo);
    [DllImport("kernel32.dll")] static extern bool SetConsoleCtrlHandler(HandlerCtrl h, bool add);

    static string pasta;
    static HandlerCtrl manter; // evita coleta do delegate

    static void Limpar()
    {
        try { if (pasta != null && Directory.Exists(pasta)) Directory.Delete(pasta, true); } catch { }
    }

    static int Main(string[] args)
    {
        pasta = Path.Combine(Path.GetTempPath(), "HexaDesk-instalador-" + Guid.NewGuid().ToString("N"));
        // Janela fechada / Ctrl+C: apaga a pasta temporaria antes de sair.
        manter = delegate(int tipo) { Limpar(); return false; };
        SetConsoleCtrlHandler(manter, true);
        try
        {
            Directory.CreateDirectory(pasta);
            string bat = Path.Combine(pasta, "instalar-hexadesk.bat");
            using (Stream r = Assembly.GetExecutingAssembly().GetManifestResourceStream("instalador.bat"))
            using (FileStream f = File.Create(bat)) { r.CopyTo(f); }

            StringBuilder a = new StringBuilder();
            foreach (string s in args)
            {
                if (a.Length > 0) a.Append(' ');
                a.Append(s.IndexOf(' ') >= 0 ? "\"" + s + "\"" : s);
            }

            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            ProcessStartInfo psi = new ProcessStartInfo(ps,
                "-NoProfile -ExecutionPolicy Bypass -Command \"iex ([IO.File]::ReadAllText($env:HX_SELF))\"");
            psi.UseShellExecute = false;
            psi.EnvironmentVariables["HX_SELF"] = bat;
            psi.EnvironmentVariables["HX_ARGS"] = a.ToString();
            using (Process p = Process.Start(psi))
            {
                p.WaitForExit();
                return p.ExitCode;
            }
        }
        catch (Exception e)
        {
            Console.Error.WriteLine("[ERRO] " + e.Message);
            Console.Error.WriteLine("Pressione ENTER para fechar");
            try { Console.ReadLine(); } catch { }
            return 1;
        }
        finally { Limpar(); }
    }
}
