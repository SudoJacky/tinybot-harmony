# Validate the same payload before distribution and after signing.
function Read-TinybotSourceApp($projectRoot, $StudioRoot) {
    $nodePath = Join-Path $StudioRoot 'tools/node/node.exe'
    $json5Path = Join-Path $StudioRoot 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/json5'
    $sourceJson = & $nodePath -e 'const fs=require(''fs'');const j=require(process.argv[1]);process.stdout.write(JSON.stringify(j.parse(fs.readFileSync(process.argv[2],''utf8''))));' $json5Path (Join-Path $projectRoot 'AppScope/app.json5')
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read source app configuration.' }
    return ($sourceJson | ConvertFrom-Json).app
}

function Read-TinybotArchiveText($Archive, [string]$Name) {
    $entry = $Archive.GetEntry($Name)
    if ($null -eq $entry) { throw "Missing archive entry: $Name" }
    $reader = New-Object System.IO.StreamReader($entry.Open())
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Read-TinybotReleaseHap($Archive) {
    $manifest = (Read-TinybotArchiveText $Archive 'module.json') | ConvertFrom-Json
    if ($manifest.app.buildMode -ne 'release' -or $manifest.app.debug -ne $false) {
        throw 'Expected a release package with debugging disabled.'
    }
    if (-not $manifest.module.compressNativeLibs) { throw 'Native library compression is disabled.' }

    $nativeLibraries = @($Archive.Entries | Where-Object { $_.FullName -match '^libs/.+\.so$' })
    foreach ($library in $nativeLibraries) {
        if (-not $library.FullName.StartsWith('libs/arm64-v8a/')) {
            throw "Unexpected release architecture: $($library.FullName)"
        }
        if ($library.CompressedLength -ge $library.Length) {
            throw "Native library was not compressed: $($library.FullName)"
        }
    }
    foreach ($required in @('libs/arm64-v8a/libtinybot_sandbox.so', 'libs/arm64-v8a/libc++_shared.so',
        'libs/arm64-v8a/libqemu-system-aarch64-tci.so', 'resources/rawfile/linux/kernel',
        'resources/rawfile/linux/root-v12-inputs.qcow2', 'resources/rawfile/linux/wheel-target.json',
        'resources/rawfile/linux/react-starter.tar.gz', 'resources/rawfile/linux-console/index.html',
        'ets/modules.abc', 'resources/rawfile/THIRD_PARTY_NOTICES.txt',
        'resources/rawfile/mermaid/mermaid.min.js.gz', 'resources/rawfile/interactive-web/three.bundle.js.gz',
        'resources/rawfile/interactive-web/charts.js.gz', 'resources/rawfile/interactive-web/inter-latin.woff2')) {
        $entry = $Archive.GetEntry($required)
        if (-not $entry -or $entry.Length -eq 0) { throw "Missing release content: $required" }
    }
    $legacyNames = @('background.png', 'foreground.png', 'layered_image.json', 'startIcon.png',
        'team_employee_portraits.png', 'team_employee_portraits.webp')
    foreach ($entry in $Archive.Entries) {
        if ($entry.FullName -like 'resources/rawfile/linux/*.qcow2' -and $entry.Name -ne 'root-v12-inputs.qcow2') {
            throw "Unexpected Linux guest image: $($entry.FullName)"
        }
        if ($entry.FullName -match '(?i)(\.(p12|p7b|pem|key|keystore)$|(^|/)(\.env|build-profile\.json5)$)') { throw "Unexpected sensitive file in HAP: $($entry.FullName)" }
        if ($entry.FullName -match '(?i)source.?maps?\.(map|json)$' -or
            $entry.FullName -match '^resources/rawfile/interactive-web/example(-2d)?\.json$' -or
            $entry.FullName -match '^resources/rawfile/(mermaid/mermaid\.min|interactive-web/(chartjs|echarts|charts|three\.bundle))\.js$' -or
            ($entry.FullName.StartsWith('resources/') -and $legacyNames -contains $entry.Name)) {
            throw "Unexpected debug or legacy content: $($entry.FullName)"
        }
    }
    return [pscustomobject]@{ Manifest = $manifest; NativeLibraries = $nativeLibraries }
}

function Read-TinybotReleaseApp($AppPath, $Expected) {
    $archive = [IO.Compression.ZipFile]::OpenRead($AppPath)
    try {
        $names = @('entry-default.hap', 'pack.info', 'pac.json')
        $actual = @($archive.Entries | ForEach-Object FullName)
        if ($actual.Count -ne $names.Count -or (Compare-Object $names $actual -CaseSensitive)) {
            throw 'Expected an APP with only the entry module, pack.info, and pac.json.'
        }
        $metadata = @{}
        foreach ($name in @('pack.info', 'pac.json')) {
            $metadata[$name] = Read-TinybotArchiveText $archive $name
        }
        $pack = $metadata['pack.info'] | ConvertFrom-Json
        $app = $pack.summary.app
        if ($app.bundleName -ne $Expected.bundleName -or $app.version.name -ne $Expected.versionName -or
            $app.version.code -ne $Expected.versionCode) { throw 'APP metadata does not match the target project.' }
        if ($pack.summary.modules[0].apiVersion.releaseType -ne 'Release') { throw 'Expected a Release SDK package.' }

        # Read the embedded HAP once. Its pack.info can differ from the standalone module build.
        $entry = $archive.GetEntry('entry-default.hap')
        $bytes = [byte[]]::new($entry.Length)
        $buffer = [IO.MemoryStream]::new($bytes)
        try {
            $stream = $entry.Open()
            try { $stream.CopyTo($buffer) } finally { $stream.Dispose() }
            if ($buffer.Position -ne $entry.Length) { throw 'Incomplete embedded HAP.' }
            $buffer.Position = 0
            $hap = [IO.Compression.ZipArchive]::new($buffer, [IO.Compression.ZipArchiveMode]::Read, $true)
            try {
                $manifest = (Read-TinybotReleaseHap $hap).Manifest
                if ($manifest.module.name -ne 'entry' -or $manifest.module.type -ne 'entry') { throw 'Expected an entry HAP.' }
                if ($manifest.app.bundleName -ne $Expected.bundleName -or $manifest.app.versionName -ne $Expected.versionName -or
                    $manifest.app.versionCode -ne $Expected.versionCode) { throw 'Embedded HAP does not match the target project.' }
                $sandbox = $hap.GetEntry('libs/arm64-v8a/libtinybot_sandbox.so').Open()
                try { $hash = (Get-FileHash -InputStream $sandbox -Algorithm SHA256).Hash.ToLowerInvariant() }
                finally { $sandbox.Dispose() }
            } finally { $hap.Dispose() }
        } finally { $buffer.Dispose() }
        return [pscustomobject]@{ Metadata = $metadata; Pack = $pack; Manifest = $manifest; HapBytes = $bytes; SandboxHash = $hash }
    } finally { $archive.Dispose() }
}
