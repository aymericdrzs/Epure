# Redessine les images de l'installateur : l'anneau d'Épure, comme sur l'accueil. À relancer seulement si le dessin change.
Add-Type -AssemblyName System.Drawing
function New-Ring([int]$w, [int]$h, [double]$part, [string]$fond, [string]$nom) {
    $b = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format24bppRgb); $g = [Drawing.Graphics]::FromImage($b)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.Clear([Drawing.ColorTranslator]::FromHtml($fond))
    $d = [Math]::Min($w, $h) * $part; $e = $d * 0.08; $t = $d - $e; $x = ($w - $t) / 2; $y = ($h - $t) / 2
    $vert = [Drawing.ColorTranslator]::FromHtml('#12A874'); $piste = [Drawing.ColorTranslator]::FromHtml('#DDEFE7')
    $p = New-Object Drawing.Pen $piste, $e; $g.DrawEllipse($p, [single]$x, [single]$y, [single]$t, [single]$t)
    $p = New-Object Drawing.Pen $vert, $e; $p.StartCap = 'Round'; $p.EndCap = 'Round'; $g.DrawArc($p, [single]$x, [single]$y, [single]$t, [single]$t, -90, -273.6)
    $a = -46.8 * [Math]::PI / 180; $g.FillEllipse((New-Object Drawing.SolidBrush $vert), [single]($w / 2 + $t / 2 * [Math]::Cos($a) - $e / 2), [single]($h / 2 + $t / 2 * [Math]::Sin($a) - $e / 2), [single]$e, [single]$e)
    $b.Save("$PSScriptRoot\$nom.bmp", [Drawing.Imaging.ImageFormat]::Bmp); $g.Dispose(); $b.Dispose()
}
foreach ($z in 100, 150, 200) {
    New-Ring (164 * $z / 100) (314 * $z / 100) 0.66 '#F4F7F5' "anneau-$z"
    New-Ring (55 * $z / 100) (55 * $z / 100) 0.8 '#FFFFFF' "petit-$z"
}