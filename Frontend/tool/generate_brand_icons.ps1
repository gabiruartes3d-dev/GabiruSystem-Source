Add-Type -AssemblyName System.Drawing

$projectRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $projectRoot 'assets\brand_logo.png'
$webRoot = Join-Path $projectRoot 'web'
$iconsRoot = Join-Path $webRoot 'icons'

function New-RoundedRectanglePath {
    param(
        [float]$Size,
        [float]$Radius
    )

    $diameter = $Radius * 2
    $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $path.AddArc(0, 0, $diameter, $diameter, 180, 90)
    $path.AddArc($Size - $diameter, 0, $diameter, $diameter, 270, 90)
    $path.AddArc($Size - $diameter, $Size - $diameter, $diameter, $diameter, 0, 90)
    $path.AddArc(0, $Size - $diameter, $diameter, $diameter, 90, 90)
    $path.CloseFigure()
    return $path
}

function Set-HighQualityRendering {
    param([System.Drawing.Graphics]$Graphics)

    $Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $Graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $Graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $Graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
}

function Export-RoundedIcon {
    param(
        [System.Drawing.Image]$Source,
        [int]$Size,
        [string]$Destination,
        [double]$RadiusFactor = 0.22
    )

    $bitmap = [System.Drawing.Bitmap]::new(
        $Size,
        $Size,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    Set-HighQualityRendering -Graphics $graphics
    $graphics.Clear([System.Drawing.Color]::Transparent)
    $clip = New-RoundedRectanglePath -Size $Size -Radius ($Size * $RadiusFactor)
    $graphics.SetClip($clip)
    $graphics.DrawImage($Source, 0, 0, $Size, $Size)
    $graphics.ResetClip()
    $bitmap.Save($Destination, [System.Drawing.Imaging.ImageFormat]::Png)
    $clip.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
}

function Export-MaskableIcon {
    param(
        [System.Drawing.Image]$Source,
        [int]$Size,
        [string]$Destination
    )

    $bitmap = [System.Drawing.Bitmap]::new(
        $Size,
        $Size,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    Set-HighQualityRendering -Graphics $graphics
    $graphics.Clear([System.Drawing.ColorTranslator]::FromHtml('#07172D'))

    $inset = [int]($Size * 0.09)
    $contentSize = $Size - ($inset * 2)
    $clip = New-RoundedRectanglePath -Size $contentSize -Radius ($contentSize * 0.16)
    $matrix = [System.Drawing.Drawing2D.Matrix]::new()
    $matrix.Translate($inset, $inset)
    $clip.Transform($matrix)
    $graphics.SetClip($clip)
    $graphics.DrawImage($Source, $inset, $inset, $contentSize, $contentSize)
    $graphics.ResetClip()
    $bitmap.Save($Destination, [System.Drawing.Imaging.ImageFormat]::Png)

    $matrix.Dispose()
    $clip.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
}

$source = [System.Drawing.Image]::FromFile($sourcePath)
$cleanSourcePath = Join-Path $projectRoot 'assets\brand_logo.cleaned.png'
try {
    Export-RoundedIcon -Source $source -Size $source.Width -Destination $cleanSourcePath
}
finally {
    $source.Dispose()
}

Move-Item -LiteralPath $cleanSourcePath -Destination $sourcePath -Force

$source = [System.Drawing.Image]::FromFile($sourcePath)
try {
    Export-RoundedIcon -Source $source -Size 64 -Destination (Join-Path $webRoot 'favicon.png')
    Export-RoundedIcon -Source $source -Size 192 -Destination (Join-Path $iconsRoot 'Icon-192.png')
    Export-RoundedIcon -Source $source -Size 512 -Destination (Join-Path $iconsRoot 'Icon-512.png')
    Export-MaskableIcon -Source $source -Size 192 -Destination (Join-Path $iconsRoot 'Icon-maskable-192.png')
    Export-MaskableIcon -Source $source -Size 512 -Destination (Join-Path $iconsRoot 'Icon-maskable-512.png')
}
finally {
    $source.Dispose()
}
