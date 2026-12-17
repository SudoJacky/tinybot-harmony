[CmdletBinding()]
param(
    [string]$StudioRoot = $env:DEVECO_STUDIO_HOME,
    [string]$OutputDirectory,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not $StudioRoot) {
    $StudioRoot = Join-Path $env:ProgramFiles 'Huawei\DevEco Studio'
}
$projectRoot = Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.IO.Compression.FileSystem

. (Join-Path $PSScriptRoot 'release-hap.ps1')

function Read-NativeBuildId([string]$ReadElf, [string]$Path) {
    $notes = & $ReadElf -n $Path
    if ($LASTEXITCODE -ne 0) { throw "Cannot read native build ID: $Path" }
    $match = [regex]::Match(($notes -join "`n"), 'Build ID:\s*([0-9a-fA-F]+)')
    if (-not $match.Success) { throw "Native build ID missing: $Path" }
    return $match.Groups[1].Value.ToLowerInvariant()
}

Push-Location $projectRoot
try {
    $sourceApp = Read-TinybotSourceApp $projectRoot $StudioRoot
    if ($sourceApp.bundleName -ne 'com.sudojacky.tinybot') { throw 'Bundle name mismatch.' }
    $baseName = "Tinybot-$($sourceApp.versionName)-$($sourceApp.versionCode)-release-UNSIGNED"
    if (-not $OutputDirectory) {
        $OutputDirectory = Join-Path $projectRoot "artifacts/distribution/Tinybot-$($sourceApp.versionName)-$($sourceApp.versionCode)-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    }
    $OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
    $zipPath = "$OutputDirectory.zip"
    if ((Test-Path -LiteralPath $OutputDirectory) -or (Test-Path -LiteralPath $zipPath)) {
        throw 'Output already exists. Choose a new -OutputDirectory; existing deliveries are never overwritten.'
    }

    if (-not $SkipBuild) {
        # This project uses direct connections, as requested by its owner.
        Remove-Item Env:HTTP_PROXY, Env:HTTPS_PROXY, Env:ALL_PROXY -ErrorAction SilentlyContinue
        # The repository may also contain standalone experiments under docs/local.
        $sources = @(Get-ChildItem -LiteralPath 'entry/src' -Recurse -File -Filter '*.ets' |
            ForEach-Object { [IO.Path]::GetRelativePath($projectRoot, $_.FullName) })
        if (!$sources.Count) { throw 'No ArkTS sources found under entry/src.' }
        # Keep each invocation below the Windows command line limit.
        for ($start = 0; $start -lt $sources.Count; $start += 125) {
            $batch = $sources[$start..([Math]::Min($sources.Count - 1, $start + 124))]
            & devecocli check arkts @batch
            if ($LASTEXITCODE -ne 0) { throw 'ArkTS check failed.' }
        }
        & devecocli build --product default --build-mode release
        if ($LASTEXITCODE -ne 0) { throw 'Release build failed.' }
    }

    # Hvigor names the APP after the checkout directory, which differs in a worktree.
    $appOutputs = @(Get-ChildItem -LiteralPath (Join-Path $projectRoot 'build/outputs/default') -Filter '*-default-unsigned.app' -File)
    if ($appOutputs.Count -ne 1) { throw 'Expected exactly one unsigned APP output. Check the current build outputs before packaging.' }
    $appPath = $appOutputs[0].FullName
    $symbolsPath = Join-Path $projectRoot 'build/outputs/default/symbol/release/app-symbol.zip'
    if (-not (Test-Path -LiteralPath $symbolsPath)) {
        $symbolsPath = Join-Path $projectRoot 'build/outputs/default/symbol/app-symbol.zip'
    }
    foreach ($required in @($appPath, $symbolsPath)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Missing build output: $required" }
    }
    $release = Read-TinybotReleaseApp $appPath $sourceApp
    $pack = $release.Pack
    $manifest = $release.Manifest
    $abi = 'arm64-v8a'
    $nativeHash = $release.SandboxHash
    $readElf = Join-Path $StudioRoot 'sdk/default/openharmony/native/llvm/bin/llvm-readelf.exe'
    $strippedPath = Join-Path $projectRoot "entry/build/default/intermediates/stripped_native_libs/default/$abi/libtinybot_sandbox.so"
    $symbolPath = Join-Path $projectRoot "entry/build/default/intermediates/cmake/default/obj/$abi/libtinybot_sandbox.so"
    if ((Get-FileHash -LiteralPath $strippedPath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $nativeHash) {
        throw "Packaged native library is stale: $abi"
    }
    $buildId = Read-NativeBuildId $readElf $strippedPath
    if ((Read-NativeBuildId $readElf $symbolPath) -ne $buildId) { throw "Native symbols do not match HAP: $abi" }
    $sections = & $readElf -S $symbolPath
    if ($LASTEXITCODE -ne 0 -or ($sections -join "`n") -notmatch '\.debug_info\s') { throw "Native debug symbols missing: $abi" }
    $nativeLibraries = @([ordered]@{ abi = $abi; path = "libs/$abi/libtinybot_sandbox.so"; sha256 = $nativeHash; buildId = $buildId })

    foreach ($folder in @('packages', 'symbols', 'assets', 'screenshots', 'licenses', 'policies')) {
        New-Item -ItemType Directory -Path (Join-Path $OutputDirectory $folder) -Force | Out-Null
    }
    Copy-Item -LiteralPath $appPath -Destination (Join-Path $OutputDirectory "packages/$baseName.app")
    [IO.File]::WriteAllBytes((Join-Path $OutputDirectory "packages/$baseName.hap"), $release.HapBytes)
    $release = $null
    Copy-Item -LiteralPath $symbolsPath -Destination (Join-Path $OutputDirectory 'symbols/app-symbol.zip')
    $nativeDestination = Join-Path $OutputDirectory "symbols/native/$abi"
    New-Item -ItemType Directory -Path $nativeDestination -Force | Out-Null
    Copy-Item -LiteralPath $symbolPath -Destination $nativeDestination
    Copy-Item -LiteralPath 'AppScope/resources/base/media/tinybot_icon.png' -Destination (Join-Path $OutputDirectory 'assets/tinybot-icon.png')
    Copy-Item -Path 'docs/distribution/*.txt' -Destination $OutputDirectory
    Copy-Item -LiteralPath 'LICENSE' -Destination (Join-Path $OutputDirectory 'licenses/APACHE-2.0.txt')
    Copy-Item -LiteralPath 'entry/src/main/resources/rawfile/THIRD_PARTY_NOTICES.txt' -Destination (Join-Path $OutputDirectory 'licenses')
    Copy-Item -LiteralPath 'entry/src/main/cpp/third_party/quickjs/LICENSE' -Destination (Join-Path $OutputDirectory 'licenses/QuickJS-MIT.txt')
    Copy-Item -Path 'entry/src/main/resources/rawfile/licenses/*.txt' -Destination (Join-Path $OutputDirectory 'licenses')
    Copy-Item -LiteralPath 'entry/src/main/resources/rawfile/interactive-web/THREE-LICENSE.txt' -Destination (Join-Path $OutputDirectory 'licenses/Threejs-MIT.txt')
    foreach ($document in @('user-agreement.md')) {
        Copy-Item -LiteralPath (Join-Path 'entry/src/main/resources/rawfile' $document) -Destination (Join-Path $OutputDirectory 'policies')
    }
    if (Test-Path -LiteralPath 'artifacts/store-screenshots') {
        Get-ChildItem -LiteralPath 'artifacts/store-screenshots' -File | Where-Object { $_.Extension -in @('.png', '.txt') } | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $OutputDirectory 'screenshots')
        }
    }

    $sdk = Get-Content -LiteralPath (Join-Path $StudioRoot 'sdk/default/sdk-pkg.json') -Raw | ConvertFrom-Json
    $files = @(Get-ChildItem -LiteralPath $OutputDirectory -Recurse -File | ForEach-Object {
        [ordered]@{ path = $_.FullName.Substring($OutputDirectory.Length + 1).Replace('\', '/'); bytes = $_.Length; sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
    })
    $info = [ordered]@{
        preparedAt = (Get-Date).ToString('o')
        bundleName = $manifest.app.bundleName
        developerType = 'individual'
        developerName = '顾志豪'
        contactEmail = 'zhihao_gu@foxmail.com'
        privacyPolicyUrl = ($manifest.module.metadata | Where-Object { $_.name -eq 'appgallery_privacy_link_privacy_statement' } | Select-Object -First 1).value
        versionName = $manifest.app.versionName
        versionCode = $manifest.app.versionCode
        buildMode = 'release'
        debug = $manifest.app.debug
        minimumApi = $pack.summary.modules[0].apiVersion.compatible
        targetApi = $pack.summary.modules[0].apiVersion.target
        sdkVersion = $sdk.data.version
        deviceTypes = $manifest.module.deviceTypes
        nativeLibraries = $nativeLibraries
        signing = 'unsigned; cloud-managed release signing required before upload/install'
        uploadedToAGC = $false
        rebuiltThisRun = (-not $SkipBuild.IsPresent)
        originalBuildAppPath = 'build/outputs/default/' + $appOutputs[0].Name
        pending = @('Release signing and platform upload', 'Verify platform identity, contact and policy URL', 'Current store screenshots and listing fields', 'ARM64 device and cloud tests; review model access')
        files = $files
    }
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $OutputDirectory 'package-info.json'), ($info | ConvertTo-Json -Depth 12), $utf8)
    $checksums = @(Get-ChildItem -LiteralPath $OutputDirectory -Recurse -File | Sort-Object FullName | ForEach-Object {
        $relativePath = $_.FullName.Substring($OutputDirectory.Length + 1).Replace('\', '/')
        "$( (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() )  $relativePath"
    })
    [IO.File]::WriteAllLines((Join-Path $OutputDirectory 'SHA256SUMS.txt'), $checksums, $utf8)
    [IO.Compression.ZipFile]::CreateFromDirectory($OutputDirectory, $zipPath)
    & (Join-Path $projectRoot 'prepare-upload.ps1') -DistributionDirectory $OutputDirectory -StudioRoot $StudioRoot
    Write-Output "Prepared: $OutputDirectory"
    Write-Output "Delivery ZIP: $zipPath"
    Write-Output 'Unsigned release input only. Use DevEco Studio Upload Product for cloud signing.'
} finally { Pop-Location }
