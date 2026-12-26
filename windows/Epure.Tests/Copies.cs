using System.Text;

namespace Epure.Tests;

internal static class Copies
{
    public static void Run(string dir)
    {
        void Put(string rel, byte v, int n = 200_000, int? odd = null) => T.Put(dir, rel, n, v, odd: odd);
        Put("Vidéos/film.mp4", 1); Put("a supprimer/film.mp4", 1); Put("Projet/montage.prproj", 2, 100); Put("Projet/rush.mov", 3); Put("vrac/rush.mov", 3);
        Put("Cartes/DCIM/100NCD80/a.nef", 4); Put("Photos/a.nef", 4); Put("Fournée 1/b.nef", 5); Put("Fournée 2/b.nef", 5);
        Put("x/c.bin", 6); Put("y/c.bin", 6, odd: 60_000);                                  // même taille, un octet différent hors des extraits
        Put("Mots de passe.csv", 7, 10); Put("_À vérifier/film.mp4", 1); Put("petit/1.txt", 8, 10); Put("petit2/1.txt", 8, 10);
        Put("lié/original.bin", 9); T.Command("cmd", "/c", "mklink", "/H", Path.Combine(dir, "lié", "autre nom.bin"), Path.Combine(dir, "lié", "original.bin"));
        var before = T.Tree(dir); var s = new DiskScan(dir, 100_000); var r = s.Scan();
        T.Check(r is { Files: 16, Denied: 0 } && r.Sensitive.Select(Path.GetFileName).SequenceEqual(["Mots de passe.csv"]), $"disque : {r?.Files} fichiers, nom sensible repéré, « _À vérifier » ignoré");
        T.Check(r!.Kinds[0].Name.Length > 0 && r.Kinds.Sum(k => k.Size) == r.Total && r.Biggest.Count > 0 && r.Folders.Exists(f => f.Path.EndsWith("Projet", StringComparison.Ordinal)), "répartition par type et par dossier");
        var d = s.Duplicates() ?? []; string Rel(string p) => p[(dir.Length + 1)..].Replace('\\', '/');
        T.Same(d.Select(x => Rel(x.Path)).Order(StringComparer.Ordinal), ["Photos/a.nef", "a supprimer/film.mp4", "vrac/rush.mov"], "doublons : ni projet, ni carte photo, ni octet différent, ni lien physique");
        T.Check(d.Exists(x => Rel(x.Path) == "vrac/rush.mov" && Rel(x.Twin) == "Projet/rush.mov"), "l'exemplaire du projet est gardé");

        Put("Vidéos/film.mp4", 9);                                                          // l'exemplaire gardé change après l'analyse
        var (n, e) = s.SetAside(d);
        T.Check(n == 2 && e.Count == 1 && File.Exists(Path.Combine(dir, "a supprimer", "film.mp4")), $"jumeau modifié : la copie reste en place ({n} déplacés, {string.Join(" ; ", e)})");
        T.Check(File.Exists(Path.Combine(dir, "_À vérifier", "Doublons", "vrac", "rush.mov")) && DiskScan.CanUndo(dir), "doublons mis de côté");
        T.Check(!File.ReadAllText(Path.Combine(dir, "_À vérifier", "journal-epure.json")).Contains('\\'), "journal lisible aussi sur Mac");
        T.Check(DiskScan.Undo(dir).Count == 0 && !DiskScan.CanUndo(dir), "remise en place");
        T.Same(T.Tree(dir), before, "disque identique après annulation");
        s.Progress.Cancel = true; T.Check(s.Scan() != null, "nouvelle analyse possible après une annulation");

        // Un fichier ouvert ailleurs reste où il est
        s.Scan(); d = s.Duplicates() ?? [];
        using (new FileStream(Path.Combine(dir, "vrac", "rush.mov"), FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            var (m, errors) = s.SetAside(d);
            T.Check(File.Exists(Path.Combine(dir, "vrac", "rush.mov")) && errors.Exists(x => x.Contains("ouvert dans un autre programme")), $"fichier ouvert ailleurs gardé ({m} déplacés, {string.Join(" ; ", errors)})");
        }
        T.Check(DiskScan.Undo(dir).Count == 0, "annulation après un déplacement partiel");

        // Journal trafiqué sur un disque externe
        var trap = Path.Combine(dir, "Piège"); T.Put(trap, "_À vérifier/Doublons/a.txt"); T.Put(trap, "document.txt");
        File.WriteAllText(Path.Combine(trap, "_À vérifier", "journal-epure.json"), "{\"steps\":[{\"from\":\"../dehors.txt\",\"to\":\"_À vérifier/Doublons/a.txt\"},{\"from\":\"C:/dehors.txt\",\"to\":\"_À vérifier/Doublons/a.txt\"},{\"from\":\"b.txt\",\"to\":\"document.txt\"}],\"created\":[]}");
        T.Check(DiskScan.Undo(trap).Count == 3 && File.Exists(Path.Combine(trap, "document.txt")) && !File.Exists(Path.Combine(dir, "dehors.txt")), "journal trafiqué : rien ne sort du disque");

        // Disque préparé sur un Mac : accents écrits autrement
        var mac = Path.Combine(dir, "Mac"); var q = "_À vérifier".Normalize(NormalizationForm.FormD);
        T.Put(mac, q + "/Doublons/" + "été".Normalize(NormalizationForm.FormD) + "/a.bin");
        File.WriteAllText(Path.Combine(mac, q, "journal-epure.json"), "{\"created\":[],\"steps\":[{\"from\":\"été/a.bin\",\"to\":\"_À vérifier/Doublons/été/a.bin\"}]}");
        T.Check(DiskScan.CanUndo(mac) && DiskScan.Undo(mac).Count == 0 && File.Exists(Path.Combine(mac, "été", "a.bin")), "journal écrit sur un Mac annulé sous Windows");
    }
}
