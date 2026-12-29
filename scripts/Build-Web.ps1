$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..\apps\client')
try {
    New-Item -ItemType Directory -Path 'build/site' -Force | Out-Null
    dart compile js -O2 --no-source-maps -o build/site/voxtower.js lib/web_ui.dart
    if ($LASTEXITCODE -ne 0) { throw 'Web compilation failed' }
    # Flutter's dev server uses its bootstrap. Release builds start Dart directly.
    $html = Get-Content -Raw -Encoding UTF8 -LiteralPath web/index.html
    if (!$html.Contains('src="flutter_bootstrap.js"')) { throw 'Missing web entry' }
    # Keep V10 server/NGINX static routes. The model is unpacked only when requested.
    $stream = [IO.MemoryStream]::new()
    $gzip = [IO.Compression.GZipStream]::new($stream,[IO.Compression.CompressionLevel]::Optimal,$true)
    $wasm = [IO.File]::ReadAllBytes("$PWD/native/wasm/rnnoise.wasm")
    $gzip.Write($wasm,0,$wasm.Length)
    $gzip.Dispose()
    $payload = [Convert]::ToBase64String($stream.ToArray())
    $stream.Dispose()
    $license = Get-Content -Raw -Encoding UTF8 native/rnnoise/COPYING
    [IO.File]::AppendAllText("$PWD/build/site/voxtower.js", "`n/* RNNoise`n$license */`nwindow.voxModel='$payload';`n",[Text.UTF8Encoding]::new($false))
    $version = (Get-FileHash -Algorithm SHA256 -LiteralPath build/site/voxtower.js).Hash.Substring(0,12).ToLowerInvariant()
    $release = $html.Replace('src="flutter_bootstrap.js"', ('src="voxtower.js?v=' + $version + '"'))
    [IO.File]::WriteAllText((Join-Path $PWD 'build/site/index.html'), $release, [Text.UTF8Encoding]::new($false))
} finally { Pop-Location }
