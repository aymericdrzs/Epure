namespace Epure.Tests;

/// <summary>Désinstallation, avec de faux logiciels et une fausse corbeille.</summary>
internal static class Uninstalling
{
    private sealed class FakeBin : IBin
    {
        public readonly List<string> Sent = [];
        public (long, long) Measure() => (0, 0);
        public void Empty() => throw new InvalidOperationException("la corbeille ne doit pas être vidée");
        public bool Send(string p) { Sent.Add(Path.GetFileName(p)); Directory.Delete(p, true); return true; }
    }

    public static void Run(string dir)
    {
        // Classement
        ProgramKind Kind(string name, string command = "", string folder = "") => Programs.KindOf(new Listed("x", name, "", folder, command));
        foreach (var n in new[] { "Microsoft Visual C++ 2013 Redistributable (x64) - 12.0.40664", "Microsoft .NET SDK 10.0.405 (x64)", "Microsoft Windows Desktop Runtime - 6.0.36 (x64)", "Universal Audio Volt Driver v6.16.0", "Texas Instruments TUSB3410 drivers.", "Bonjour", "Npcap", "Microsoft Edge", "UXP WebView Support", "Xbox Service" })
            T.Check(Kind(n) == ProgramKind.Shared, "composant partagé : " + n);
        foreach (var n in new[] { "Discord", "Brave", "Adobe Photoshop 2027", "Git", "Microsoft 365 - fr-fr", "UA Connect 1.11.1", "TouchDesigner 2025.33550" }) T.Check(Kind(n) == ProgramKind.App, "application : " + n);
        T.Check(Kind("Hades", "\"C:\\Steam\\steam.exe\" steam://uninstall/1145360") == ProgramKind.Game && Kind("VALORANT", "\"C:\\R.exe\" --uninstall-product=valorant") == ProgramKind.Game && Kind("Riot Client", "\"C:\\R.exe\" --uninstall-product=Riot_Client") == ProgramKind.App
            && Kind("The Witcher 3", "", @"C:\Software Files\GOG Galaxy\Games\The Witcher 3") == ProgramKind.Game && Kind("GOG GALAXY", "", @"C:\Software Files\GOG Galaxy") == ProgramKind.App, "jeux reconnus, leurs lanceurs non");

        // Commandes
        const string spaced = @"C:\Software Files\Mon App\unins.exe"; bool There(string p) => p == spaced;
        T.Check(Programs.Split($"\"{spaced}\" /S  /x", There) == (spaced, "/S  /x"), "commande entre guillemets");
        T.Check(Programs.Split(spaced + " /S", There) == (spaced, "/S") && Programs.Split(spaced, There) == (spaced, ""), "commande sans guillemets, avec des espaces");
        var msi = Path.Combine(Environment.SystemDirectory, "msiexec.exe");
        T.Check(Programs.Split("MsiExec.exe /I{AB-1}", There) == (msi, "/X{AB-1}") && Programs.Split("MsiExec.exe /X{AB-1}", There) == (msi, "/X{AB-1}"), "MSI : désinstaller, pas réparer");
        T.Check(Programs.Split(@"C:\absent.exe /S", There) == null && Programs.Split("inconnu.exe /S", There) == null && Programs.Split(@"..\msiexec.exe /X{A}", There) == null && Programs.Split("\"", There) == null && Programs.Split("", There) == null, "désinstalleur absent ou douteux refusé");

        // Dossiers et tailles
        string files = Path.Combine(dir, "Programmes"), local = Path.Combine(dir, "Local"), roaming = Path.Combine(dir, "Roaming"), home = Path.Combine(dir, "Moi"), docs = Path.Combine(home, "Documents"), low = Path.Combine(dir, "LocalLow");
        T.Put(files, "Adobe/Photoshop/a.exe", 900); T.Put(files, "Derivative/TouchDesigner/a.exe", 700);
        var shop = new Listed("shop", "Adobe Photoshop 2027", "Adobe Inc.", Path.Combine(files, "Adobe"), "x", "", 5000); var ai = new Listed("ai", "Adobe Illustrator 2027", "Adobe Inc.", Path.Combine(files, "Adobe"), "x", "", 9000);
        var touch = new Listed("touch", "TouchDesigner 2025.33550", "Derivative Inc.", Path.Combine(files, "Derivative", "TouchDesigner"), "x", Path.Combine(files, @"Derivative\TouchDesigner\bin\TouchDesigner.exe"));
        var list = Programs.List([touch, shop, ai]);
        T.Same(list.Select(p => $"{p.Listed.Id} {p.Size} {p.Folder != null}"), ["ai 9000 False", "shop 5000 False", "touch 700 True"], "du plus lourd au plus léger, dossier commun jamais attribué");

        // Restes
        var chat = new Listed("chat", "Causette", "Causette Inc.", Path.Combine(local, "Causette"), "x"); var code = new Listed("code", "Microsoft Visual Studio Code (User)", "Microsoft Corporation", Path.Combine(local, "Programs", "Microsoft VS Code"), "x", @"C:\x\Code.exe");
        var hub = new Listed("hub", "GitHub CLI", "GitHub, Inc."); var pilot = new Listed("pilot", "GitHub Copilot CLI", "GitHub, Inc."); var game = new Listed("game", "Hadès", "Studio Jeu", "", "steam://uninstall/1"); var vague = new Listed("vague", "Player", "Microsoft Corporation"); var ua = new Listed("ua", "UA Connect 1.11.1", "Universal Audio, Inc."); var volt = new Listed("volt", "Universal Audio Volt Driver v6.16.0", "Universal Audio");
        var present = new List<Listed> { chat, code, hub, pilot, game, vague, shop, ai, touch, ua, volt };
        foreach (var f in new[] { "Causette/app.dll", "Derivative/TouchDesigner099/a", "Adobe/Photoshop/a", "Adobe/Illustrator/a", "GitHub CLI/a", "Microsoft/Player/a", "Player/a", "Universal Audio/UA Connect/a", "Universal Audio/Commun/a", "Programs/Microsoft VS Code/a", "Autre/a" }) T.Put(local, f, 1000);
        foreach (var f in new[] { "causette/réglages.json", "Code/a", "Adobe/Adobe Photoshop 2027/a", "Adobe/Adobe Photoshop 2026/a", "Hadès/partie.dat", "Microsoft/a" }) T.Put(roaming, f, 500);
        T.Put(low, "Causette/Saves/1.dat"); T.Put(docs, "Causette/lettre.docx"); T.Put(home, ".causette/a"); T.Put(home, "Saved Games/Hadès/1.sav"); T.Put(files, "Causette/a");
        T.Put(local, "Lien/a"); T.Command("cmd", "/c", "mklink", "/J", Path.Combine(local, "Lien", "vers"), docs); var linked = new Listed("lien", "Lien", "X");
        var bin = new FakeBin(); var l = new Leftovers(local, roaming, home, docs, [files], bin, () => present); var before = T.Tree(dir);
        List<string> Gone(Listed e) { present.Remove(e); var r = l.Find(e); present.Add(e); return r.ConvertAll(f => (f.Note == null ? "" : f.Note == Leftover.Admin ? "admin " : f.Note == Leftover.Saves ? "perso " : "doute ") + f.Path.Replace(dir + "\\", "")); }
        void Finds(Listed e, string what, params string[] want) => T.Same(Gone(e).Order(StringComparer.Ordinal), want.Order(StringComparer.Ordinal), what);
        Finds(chat, "restes d'une app, dossiers personnels et administrateur signalés", @"Local\Causette", @"Roaming\causette", @"perso LocalLow\Causette", @"perso Moi\Documents\Causette", @"perso Moi\.causette", @"admin Programmes\Causette");
        Finds(shop, "Photoshop part sans Illustrator ni le dossier Adobe", @"Local\Adobe\Photoshop", @"Roaming\Adobe\Adobe Photoshop 2027", @"Roaming\Adobe\Adobe Photoshop 2026", @"admin Programmes\Adobe\Photoshop");
        var older = new Listed("shop26", "Adobe Photoshop 2026", "Adobe Inc."); present.Add(older);
        Finds(shop, "une autre version de Photoshop garde ses réglages et ceux en commun", @"Roaming\Adobe\Adobe Photoshop 2027"); present.Remove(older);
        Finds(touch, "dossier d'un éditeur dont c'était le seul logiciel", @"Local\Derivative", @"admin Programmes\Derivative");
        Finds(ua, "le dossier d'un éditeur encore présent reste", @"Local\Universal Audio\UA Connect");
        Finds(code, "Visual Studio Code, jamais Microsoft", @"Local\Programs\Microsoft VS Code", @"Roaming\Code");
        Finds(hub, "GitHub CLI", @"Local\GitHub CLI"); Finds(vague, "nom trop répandu : rien"); Finds(game, "jeu : tout est signalé, rien n'est proposé", @"perso Roaming\Hadès", @"perso Moi\Saved Games\Hadès"); Finds(linked, "un dossier qui contient un lien est signalé", @"doute Local\Lien");
        var guest = new Listed("invité", "Invité", "Y", Path.Combine(files, "Causette", "Jeux", "Invité")); present.Add(guest); var tool = new Listed("outil", "Outil", "Z", "", $"\"{Path.Combine(local, "Causette").Replace('\\', '/')}/unins.exe\" /S"); present.Add(tool);
        Finds(chat, "un dossier où se trouve un autre logiciel n'est jamais montré", @"Roaming\causette", @"perso LocalLow\Causette", @"perso Moi\Documents\Causette", @"perso Moi\.causette"); present.Remove(guest); present.Remove(tool);
        T.Check(T.Tree(dir).SequenceEqual(before), "la recherche ne modifie rien");

        // Garde-fou
        foreach (var p in new[] { local, Path.Combine(local, "Adobe"), Path.Combine(local, "Microsoft"), Path.Combine(roaming, "Microsoft"), docs, Path.Combine(docs, "Causette"), Path.Combine(files, "Causette"), Path.Combine(local, @"Autre\..\Causette"), Path.Combine(local, "Lien", "vers", "Causette"), Path.Combine(local, "Programs"), Path.Combine(local, "absent") })
            T.Check(!l.Allowed(p), "retrait refusé : " + p.Replace(dir, ""));

        // Retrait
        string[] want = [Path.Combine(local, "Causette"), Path.Combine(roaming, "causette"), Path.Combine(docs, "Causette"), Path.Combine(local, "Autre")];
        T.Check(!l.IsGone(chat) && l.Remove(chat, want) is { Freed: 0, Left.Count: 1 } && T.Tree(dir).SequenceEqual(before), "logiciel encore installé, ou réinstallé : rien ne part");
        present.Remove(chat);
        using (new FileStream(Path.Combine(roaming, "causette", "réglages.json"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            var r = l.Remove(chat, want);
            T.Check(r.Freed == 1000 && bin.Sent is ["Causette"] && r.Left.Count == 3 && r.Left[0].Contains("encore ouvert") && File.Exists(Path.Combine(docs, "Causette", "lettre.docx")) && Directory.Exists(Path.Combine(local, "Autre")), $"seulement les restes sûrs et fermés, à la corbeille ({string.Join(" ; ", r.Left)})");
        }

        // De bout en bout : un faux logiciel déclaré à Windows, dont le désinstalleur retire la déclaration
        var id = "Epure-factice-" + Guid.NewGuid().ToString("N"); var key = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\" + id;
        try
        {
            using (var k = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(key)) { k.SetValue("DisplayName", "Factice d'Épure"); k.SetValue("UninstallString", $"\"{Path.Combine(Environment.SystemDirectory, "reg.exe")}\" delete \"HKCU\\{key}\" /f"); k.SetValue("EstimatedSize", 2048); }
            var fake = Programs.Installed().Find(e => e.Id == "U\\" + id); T.Check(fake is { Name: "Factice d'Épure", Size: 2048 * 1024 }, "faux logiciel lu dans la liste de Windows");
            var trouble = Programs.Start(fake!); var real = new Leftovers(local, roaming, home, docs, [], bin, Programs.Installed); var end = DateTime.Now.AddSeconds(15);
            while (!real.IsGone(fake!) && DateTime.Now < end) Thread.Sleep(100);
            T.Check(trouble == null && real.IsGone(fake!), "désinstalleur lancé, disparition constatée " + trouble);
        }
        finally { Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(key, false); }
        // Épure installée ne se propose pas elle-même. Une vraie installation n'est jamais touchée.
        var self = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + Programs.Self; bool real0; using (var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(self)) real0 = k != null;
        try
        {
            if (!real0) using (var k = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(self)) { k.SetValue("DisplayName", "Épure"); k.SetValue("UninstallString", "unins000.exe"); }
            T.Check(!Programs.Installed().Exists(e => e.Id.EndsWith(Programs.Self)), "Épure absente de sa propre liste");
        }
        finally { if (!real0) Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(self, false); }
    }
}
