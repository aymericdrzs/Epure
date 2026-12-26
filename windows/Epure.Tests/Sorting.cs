namespace Epure.Tests;

internal static class Sorting
{
    public static void Run(string dir)
    {
        foreach (var f in new[] { "film.MKV", "Facture EDF.pdf", "cours.pdf", "funny meme.jpg", "moi-même.jpg", "Capture d’écran 2026.png", "cool wallpaper.png", "a.otf", "x.zip", "inconnu.zzz", "sans extension",
                                  "encours.crdownload", ".cache", "cvs.txt", "photo.jpg", "source.jpg", "Super Font.zip", "logo.icns", "raccourci.lnk", "cache.pdf" }) T.Put(dir, f);
        T.Put(dir, "Typo Libre/a.otf"); T.Put(dir, "Typo Libre/exemple.jpg", 9000); T.Put(dir, "Série/e1.mkv", 9000); T.Put(dir, "Série/lisez.txt");
        T.Put(dir, "Projet/Fonts/a.otf"); T.Put(dir, "Projet/x.indd"); T.Put(dir, "Mélange/a.jpg"); T.Put(dir, "Mélange/b.pdf");
        T.Put(dir, "Typographies/ancienne.otf"); T.Put(dir, "Typographies/a.otf", 5);
        File.SetAttributes(Path.Combine(dir, "cache.pdf"), FileAttributes.Hidden);
        File.WriteAllText(Path.Combine(dir, "source.jpg") + ":Zone.Identifier", "[ZoneTransfer]\r\nZoneId=3\r\nReferrerUrl=https://www.reddit.com/r/x\r\nHostUrl=https://i.redd.it/x.jpg\r\n");

        var mine = Profile.Builtin("epure"); var to = T.Plan(dir, mine);
        foreach (var (n, f) in new (string, string)[]
                 {
                     ("film.MKV", "Films et vidéos"), ("Facture EDF.pdf", "Important"), ("cours.pdf", "Documents/PDF"), ("funny meme.jpg", "Memes"), ("moi-même.jpg", "Images"), ("Capture d’écran 2026.png", "Images/Captures d’écran"),
                     ("cool wallpaper.png", "Fonds d’écran"), ("a.otf", "Typographies"), ("x.zip", "Archives"), ("inconnu.zzz", "Autres"), ("sans extension", "Autres"), ("cvs.txt", "Documents"), ("photo.jpg", "Images"),
                     ("source.jpg", "Memes"), ("Typo Libre", "Typographies"), ("Série", "Films et vidéos"), ("Mélange", "Dossiers"), ("Projet", "Créations"), ("Super Font.zip", "Typographies/À décompresser"), ("logo.icns", "Images/Icônes"),
                 }) T.Check(to.GetValueOrDefault(n) == f, $"{n} → {to.GetValueOrDefault(n) ?? "rien"}");
        T.Check(new[] { "encours.crdownload", ".cache", "Typographies", "raccourci.lnk", "cache.pdf" }.All(n => !to.ContainsKey(n)), "téléchargement en cours, fichiers cachés, raccourci et dossier déjà rangé ignorés");
        var monthly = Profile.Builtin("epure"); monthly.Dates = DateMode.Month;
        T.Check(T.Plan(dir, monthly)["x.zip"] == $"Archives/{DateTime.Now:yyyy}/{DateTime.Now:yyyy-MM}", "sous-dossiers par mois");

        var before = T.Tree(dir); var saved = 0; Journal? first = null;
        var (j, errors) = Sorter.Run(Sorter.Plan(Sorter.Read(dir, mine), mine), dir, x => { saved++; first ??= new Journal { Steps = [.. x.Steps], Created = [.. x.Created] }; });
        T.Check(errors.Count == 0 && File.Exists(Path.Combine(dir, "Typographies", "a 2.otf")) && new FileInfo(Path.Combine(dir, "Typographies", "a.otf")).Length == 5, $"homonyme numéroté, jamais remplacé {string.Join(" ; ", errors)}");
        T.Check(File.Exists(Path.Combine(dir, "Films et vidéos", "Série", "e1.mkv")), "dossier déplacé entier");
        T.Check(File.Exists(Path.Combine(dir, "Memes", "source.jpg") + ":Zone.Identifier"), "l'origine du téléchargement suit le fichier");
        T.Check(saved == 2 && first!.Steps.Count == j.Steps.Count, "journal complet écrit avant le premier déplacement");
        T.Check(Sorter.Read(dir, mine).Count == 0, "un second rangement ne trouve plus rien");
        T.Check(Sorter.Undo(first!).Count == 0, "annulation sans erreur");
        T.Same(T.Tree(dir), before, "annulation : tout revient à l'identique");
        T.Check(Shelf.Clean("../x") == null && Shelf.Clean("/a/b") == "a/b" && Shelf.Clean(" ") == null && Shelf.Clean(".x") == null && Shelf.Clean(@"a\b") == "a/b", "noms de dossiers sûrs");
    }
}
