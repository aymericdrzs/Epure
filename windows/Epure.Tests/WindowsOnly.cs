using System.Buffers.Binary;

namespace Epure.Tests;

/// <summary>Ce qui n'existe que sous Windows, ou s'y comporte autrement.</summary>
internal static class WindowsOnly
{
    public static void Run(string dir)
    {
        // Emplacements interdits
        string Folder(Environment.SpecialFolder f) => Environment.GetFolderPath(f);
        var home = Folder(Environment.SpecialFolder.UserProfile);
        foreach (var p in new[] { Path.GetPathRoot(Folder(Environment.SpecialFolder.Windows))!, Folder(Environment.SpecialFolder.Windows), Folder(Environment.SpecialFolder.System), Folder(Environment.SpecialFolder.ProgramFiles), Folder(Environment.SpecialFolder.ProgramFilesX86),
                                  Folder(Environment.SpecialFolder.CommonApplicationData), home, Path.GetDirectoryName(home)!, Folder(Environment.SpecialFolder.LocalApplicationData), home.ToUpperInvariant(), Path.Combine(dir, "absent") })
            T.Check(!Sorter.CanSort(p), "rangement refusé : " + p.Replace(home, "~", StringComparison.OrdinalIgnoreCase).Replace(dir, "", StringComparison.OrdinalIgnoreCase));
        var ok = Path.Combine(home, "epure-test-" + Guid.NewGuid().ToString("N")); Directory.CreateDirectory(ok);
        var link = Path.Combine(dir, "vers Windows"); Directory.CreateDirectory(dir); T.Command("cmd", "/c", "mklink", "/J", link, Folder(Environment.SpecialFolder.Windows));
        T.Check(Sorter.CanSort(ok), "dossier ordinaire accepté"); Directory.Delete(ok);

        // L'app lancée depuis le dossier qu'elle range, comme après un téléchargement
        string self = Environment.ProcessPath!, appDir = Path.GetDirectoryName(self)!, copy = Path.Combine(appDir, "AAA copie.exe");
        var listed = Sorter.Read(appDir, Profile.Builtin("epure")).ConvertAll(e => e.Name);
        T.Check(listed.Contains("Epure.Tests.dll") && !listed.Contains(Path.GetFileName(self)), "l'app en cours ne se range pas elle-même");
        T.Check(!Sorter.Read(Path.GetDirectoryName(appDir)!, Profile.Builtin("epure")).Exists(e => e.Name == Path.GetFileName(appDir)), "ni le dossier qui la contient");
        File.Copy(self, copy, true);
        try
        {
            var twins = new DiskScan(appDir, 1000); twins.Scan(); var d = twins.Duplicates()!.FindAll(x => x.Path == copy || x.Path == self);
            T.Check(d is [{ } x] && x.Path == copy && x.Twin == self, "sa copie est un doublon, jamais elle");
        }
        finally { File.Delete(copy); }
        T.Check(Directory.Exists(link) && !Sorter.CanSort(link), "lien vers Windows refusé");

        // Liens : ni rangés, ni suivis
        var mine = Profile.Builtin("epure"); var links = Path.Combine(dir, "liens"); T.Put(links, "Vrai/a.pdf"); T.Put(dir, "ailleurs/b.pdf");
        T.Command("cmd", "/c", "mklink", "/J", Path.Combine(links, "Jonction"), Path.Combine(dir, "ailleurs"));
        T.Check(T.Plan(links, mine).Keys.SequenceEqual(["Vrai"]) && new DiskScan(links).Scan()!.Files == 1, "jonction ignorée");
        Directory.Delete(Path.Combine(links, "Jonction"));

        // Fichier ouvert dans un autre programme, fichier en lecture seule
        var busy = Path.Combine(dir, "ouvert"); T.Put(busy, "a.pdf"); T.Put(busy, "b.pdf"); File.SetAttributes(T.Put(busy, "c.pdf"), FileAttributes.ReadOnly);
        using (new FileStream(Path.Combine(busy, "a.pdf"), FileMode.Open, FileAccess.ReadWrite, FileShare.None))
        {
            var (j, errors) = Sorter.Run(Sorter.Plan(Sorter.Read(busy, mine), mine), busy, _ => { });
            T.Check(File.Exists(Path.Combine(busy, "a.pdf")) && j.Steps.Count == 2 && errors is ["a.pdf : ouvert dans un autre programme"], $"fichier ouvert gardé en place, les autres rangés ({string.Join(" ; ", errors)})");
            T.Check(Sorter.Undo(j).Count == 0 && T.Tree(busy).SequenceEqual(["a.pdf", "b.pdf", "c.pdf"]) && new FileInfo(Path.Combine(busy, "c.pdf")).IsReadOnly, "annulation, lecture seule conservée");
        }
        File.SetAttributes(Path.Combine(busy, "c.pdf"), FileAttributes.Normal);

        // Majuscules : « memes » et « Memes » sont le même dossier
        var upper = Path.Combine(dir, "casse"); T.Put(upper, "memes/ancien.jpg"); T.Put(upper, "drôle meme.jpg"); T.Put(upper, "IMAGES/x.png");
        var moves = T.Plan(upper, mine);
        T.Check(moves.Keys.SequenceEqual(["drôle meme.jpg"]), "dossiers déjà rangés reconnus malgré les majuscules");
        Sorter.Run(Sorter.Plan(Sorter.Read(upper, mine), mine), upper, _ => { });
        T.Check(Directory.GetDirectories(upper).Length == 2 && File.Exists(Path.Combine(upper, "memes", "drôle meme.jpg")), "pas de dossier en double");

        // Chemins de plus de 260 caractères
        var deep = Path.Combine(dir, "long"); var name = string.Concat(Enumerable.Repeat("dossier au nom interminable ", 5)).Trim();
        T.Put(deep, $"Projet/{name}/{name}/{name}/plan.indd"); T.Put(deep, name + " facture.pdf");
        var (far, trouble) = Sorter.Run(Sorter.Plan(Sorter.Read(deep, mine), mine), deep, _ => { });
        T.Check(trouble.Count == 0 && File.Exists(Path.Combine(deep, "Créations", "Projet", name, name, name, "plan.indd")), $"chemins très longs {string.Join(" ; ", trouble)}");
        T.Check(Sorter.Undo(far).Count == 0 && File.Exists(Path.Combine(deep, "Projet", name, name, name, "plan.indd")), "chemins très longs, annulation");

        // Noms réservés ou interdits
        T.Check(Names.Safe("CON") == "_CON" && Names.Safe("a:b?") == "a-b-" && Names.Safe("fin. ") == "fin" && Names.Safe("com1.txt") == "_com1.txt" && Names.Safe("Console") == "Console", "noms refusés par Windows adaptés");

        // Images : dimensions et appareil photo
        var pics = Path.Combine(dir, "images"); Directory.CreateDirectory(pics);
        File.WriteAllBytes(Path.Combine(pics, "paysage.png"), Png(3840, 2160)); File.WriteAllBytes(Path.Combine(pics, "petite.png"), Png(800, 600)); File.WriteAllBytes(Path.Combine(pics, "carrée.png"), Png(4000, 4000));
        File.WriteAllBytes(Path.Combine(pics, "fond.jpg"), Jpeg(2560, 1440, false)); File.WriteAllBytes(Path.Combine(pics, "boitier.jpg"), Jpeg(6000, 3376, true));
        var seen = T.Plan(pics, mine);
        T.Check(seen["paysage.png"] == "Fonds d’écran" && seen["fond.jpg"] == "Fonds d’écran" && seen["petite.png"] == "Images" && seen["carrée.png"] == "Images" && seen["boitier.jpg"] == "Images", "fonds d'écran reconnus, photos d'appareil écartées : " + string.Join(", ", seen));

        // D'un disque à l'autre
        var here = Path.Combine(dir, "depart"); var there = Path.Combine(dir, "arrivee"); Directory.CreateDirectory(there);
        T.Put(here, "Projet/x.indd", 5000, date: "2024-05-06"); T.Put(here, "Projet/vide/garde.txt"); Directory.CreateDirectory(Path.Combine(here, "Projet", "dossier vide")); T.Put(here, "facture.pdf", 700, date: "2023-01-02");
        File.SetAttributes(Path.Combine(here, "Projet", "vide", "garde.txt"), FileAttributes.ReadOnly);
        var letter = "PQRSTUVW".Select(c => c + ":").First(c => !Directory.Exists(c + "\\"));
        T.Check(T.Command("subst", letter, there) == 0 && Directory.Exists(letter + "\\"), "second disque simulé");
        try
        {
            var start = T.Tree(here); var (j, errors) = Sorter.Run(Sorter.Plan(Sorter.Read(here, mine), mine), letter + "\\", _ => { });
            T.Check(errors.Count == 0 && T.Tree(here).Count == 0 && File.GetLastWriteTime(Path.Combine(there, "Créations", "Projet", "x.indd")) == T.Day("2024-05-06") && Directory.Exists(Path.Combine(there, "Créations", "Projet", "dossier vide")), $"copie vérifiée vers l'autre disque, dates et dossiers vides compris {string.Join(" ; ", errors)}");
            T.Check(!T.Tree(there).Exists(p => p.Contains("epure-en-cours")), "aucune copie provisoire oubliée");
            T.Check(Sorter.Undo(j).Count == 0, "retour depuis l'autre disque"); T.Same(T.Tree(here), start, "retour à l'identique");
            using (new FileStream(Path.Combine(here, "Projet", "x.indd"), FileMode.Open, FileAccess.ReadWrite, FileShare.None))
            {
                var (k, why) = Sorter.Run(Sorter.Plan(Sorter.Read(here, mine), mine), letter + "\\", _ => { });
                T.Check(File.Exists(Path.Combine(here, "Projet", "vide", "garde.txt")) && !T.Tree(there).Exists(p => p.Contains("Projet")) && why.Count == 1, $"copie impossible : l'original reste entier, rien de partiel ({string.Join(" ; ", why)})");
                Sorter.Undo(k);
            }
        }
        finally { T.Command("subst", letter, "/D"); File.SetAttributes(Path.Combine(here, "Projet", "vide", "garde.txt"), FileAttributes.Normal); }
        Directory.Delete(link);
    }

    private static byte[] Png(int w, int h)
    {
        var b = new byte[64]; new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52 }.CopyTo(b, 0);
        BinaryPrimitives.WriteInt32BigEndian(b.AsSpan(16), w); BinaryPrimitives.WriteInt32BigEndian(b.AsSpan(20), h); return b;
    }

    private static byte[] Jpeg(int w, int h, bool camera)
    {
        var b = new List<byte> { 0xFF, 0xD8 };
        if (camera)
        {
            byte[] exif = [.. "Exif\0\0"u8, .. "MM"u8, 0, 42, 0, 0, 0, 8, 0, 1, 0x01, 0x10, 0, 2, 0, 0, 0, 4, (byte)'D', (byte)'8', (byte)'0', 0, 0, 0, 0, 0];
            b.AddRange([0xFF, 0xE1, (byte)((exif.Length + 2) >> 8), (byte)(exif.Length + 2)]); b.AddRange(exif);
        }
        b.AddRange([0xFF, 0xC0, 0, 17, 8, (byte)(h >> 8), (byte)h, (byte)(w >> 8), (byte)w, 3]); b.AddRange(new byte[40]); return [.. b];
    }
}
