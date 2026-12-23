#requires -Version 5.1

# =====================================================================
#  B R E A K E R
#  Minecraft jar dosyasini Maven / Gradle kaynak kod klasorune cevirir.
#  Kullanim: cmd icinde "breaker" yaz.
# =====================================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:LaunchDir = (Get-Location).Path
if ($PSScriptRoot) { $script:RootDir = $PSScriptRoot } else { $script:RootDir = $script:LaunchDir }
$script:ToolsDir  = Join-Path $script:RootDir 'tools'

$script:VineflowerVersion = '1.12.0'
$script:VineflowerJar     = Join-Path $script:ToolsDir ('vineflower-' + $script:VineflowerVersion + '.jar')
$script:VineflowerUrl     = 'https://repo1.maven.org/maven2/org/vineflower/vineflower/' + $script:VineflowerVersion + '/vineflower-' + $script:VineflowerVersion + '.jar'

$script:SpigotVersion = '1.21.1-R0.1-SNAPSHOT'

# ---------------------------------------------------------------------
#  Ekran ve menu
# ---------------------------------------------------------------------

function Clear-Screen {
    try { Clear-Host } catch { }
}

function Write-Header {
    param([string]$Subtitle)

    Write-Host ''
    Write-Host '   B R E A K E R' -ForegroundColor Cyan
    Write-Host '   Minecraft jar -> Maven / Gradle kaynak kodu' -ForegroundColor DarkGray
    Write-Host ('   ' + ('-' * 58)) -ForegroundColor DarkCyan
    if ($Subtitle) { Write-Host ('   ' + $Subtitle) -ForegroundColor White }
    Write-Host ('   Klasor: ' + $script:LaunchDir) -ForegroundColor DarkGray
    Write-Host ('   ' + ('-' * 58)) -ForegroundColor DarkCyan
}

function Show-Menu {
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string[]]$Items,
        [string]$Hint = 'Yon tuslari: secim   Enter: onayla   Esc: geri'
    )

    $index = 0
    $oldCursor = $true
    try { $oldCursor = [Console]::CursorVisible; [Console]::CursorVisible = $false } catch { }

    try {
        while ($true) {
            $visible = 15
            try { $visible = [Math]::Max(4, [Console]::WindowHeight - 10) } catch { }
            if ($visible -gt $Items.Count) { $visible = $Items.Count }

            $start = 0
            if ($index -ge $visible) { $start = $index - $visible + 1 }
            if (($start + $visible) -gt $Items.Count) { $start = [Math]::Max(0, $Items.Count - $visible) }

            Clear-Screen
            Write-Header -Subtitle $Title
            Write-Host ''

            if ($start -gt 0) { Write-Host ('        ... (' + $start + ' ustte)') -ForegroundColor DarkGray }

            for ($i = $start; $i -lt ($start + $visible); $i++) {
                if ($i -eq $index) {
                    Write-Host ('    > ' + $Items[$i]) -ForegroundColor Black -BackgroundColor Cyan
                }
                else {
                    Write-Host ('      ' + $Items[$i])
                }
            }

            if (($start + $visible) -lt $Items.Count) {
                Write-Host ('        ... (' + ($Items.Count - $start - $visible) + ' altta)') -ForegroundColor DarkGray
            }

            Write-Host ''
            Write-Host ('   ' + $Hint) -ForegroundColor DarkGray

            $key = [Console]::ReadKey($true)
            switch ($key.Key) {
                'UpArrow'   { $index = ($index - 1 + $Items.Count) % $Items.Count }
                'DownArrow' { $index = ($index + 1) % $Items.Count }
                'Enter'     { return $index }
                'Escape'    { return -1 }
                'LeftArrow' { return -1 }
            }
        }
    }
    finally {
        try { [Console]::CursorVisible = $oldCursor } catch { }
    }
}

function Pause-Message {
    param([string]$Text = 'Devam etmek icin bir tusa basin...')

    Write-Host ''
    Write-Host ('   ' + $Text) -ForegroundColor DarkGray
    try { [void][Console]::ReadKey($true) } catch { Read-Host | Out-Null }
}

# ---------------------------------------------------------------------
#  Yardimcilar
# ---------------------------------------------------------------------

function Save-TextFile {
    param([string]$Path, [string]$Content)

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function Get-JavaPath {
    $cmd = Get-Command java -ErrorAction SilentlyContinue
    if (-not $cmd) { return $null }
    return $cmd.Path
}

function Get-Decompiler {
    if (Test-Path -LiteralPath $script:VineflowerJar) { return $script:VineflowerJar }

    if (-not (Test-Path -LiteralPath $script:ToolsDir)) {
        New-Item -ItemType Directory -Path $script:ToolsDir -Force | Out-Null
    }

    Write-Host ''
    Write-Host '   Decompiler (Vineflower) ilk kullanim icin indiriliyor...' -ForegroundColor Yellow
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $temp = $script:VineflowerJar + '.part'
    try {
        Invoke-WebRequest -Uri $script:VineflowerUrl -OutFile $temp -UseBasicParsing
    }
    catch {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        throw 'Decompiler indirilemedi. Internet baglantisini kontrol edin.'
    }

    Move-Item -LiteralPath $temp -Destination $script:VineflowerJar -Force
    Write-Host '   Decompiler hazir.' -ForegroundColor Green
    return $script:VineflowerJar
}

function Get-JarInfo {
    param([string]$Jar)

    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $zip = $null
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($Jar)
    }
    catch {
        throw ('Bu dosya gecerli bir jar/zip degil: ' + (Split-Path -Leaf $Jar))
    }

    try {
        $classCount = 0
        $javaVersion = 0
        foreach ($entry in $zip.Entries) {
            if (-not $entry.FullName.EndsWith('.class')) { continue }
            $classCount++
            if ($javaVersion -eq 0) {
                $stream = $entry.Open()
                try {
                    $buffer = New-Object byte[] 8
                    $read = $stream.Read($buffer, 0, 8)
                    if ($read -eq 8) {
                        $major = ([int]$buffer[6] * 256) + [int]$buffer[7]
                        if ($major -ge 45) { $javaVersion = $major - 44 }
                    }
                }
                finally { $stream.Dispose() }
            }
        }
        return [pscustomobject]@{ ClassCount = $classCount; JavaVersion = $javaVersion }
    }
    finally { $zip.Dispose() }
}

function Expand-JarResources {
    param([string]$Jar, [string]$DestDir)

    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $count = 0
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Jar)
    try {
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            if ($name.EndsWith('/')) { continue }
            if ($name.EndsWith('.class')) { continue }
            if ($name.StartsWith('META-INF/')) { continue }
            if ($name -match '(^|/)\.\.(/|$)') { continue }

            $target = Join-Path $DestDir ($name -replace '/', '\')
            $parent = Split-Path -Parent $target
            if ($parent -and -not (Test-Path -LiteralPath $parent)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }

            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
            $count++
        }
    }
    finally { $zip.Dispose() }

    return $count
}

function New-PackageDirectories {
    param([string]$Jar, [string]$Root)

    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $zip = [System.IO.Compression.ZipFile]::OpenRead($Jar)
    try {
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName
            if (-not $name.EndsWith('.class')) { continue }
            if ($name.StartsWith('META-INF/')) { continue }

            $dir = Split-Path -Parent ($name -replace '/', '\')
            if (-not $dir) { continue }

            $full = Join-Path $Root $dir
            if (-not (Test-Path -LiteralPath $full)) {
                New-Item -ItemType Directory -Path $full -Force | Out-Null
            }
        }
    }
    finally { $zip.Dispose() }
}

function Get-ArtifactId {
    param([string]$Name)

    $id = $Name.ToLowerInvariant() -replace '[^a-z0-9._-]', '-'
    $id = $id.Trim('-', '.', '_')
    if ([string]::IsNullOrWhiteSpace($id)) { $id = 'project' }
    if ($id -notmatch '^[a-z]') { $id = 'p-' + $id }
    return $id
}

# ---------------------------------------------------------------------
#  Build dosyalari
# ---------------------------------------------------------------------

function Write-MavenProject {
    param(
        [string]$Dir,
        [string]$ProjectName,
        [string]$Kind,
        [int]$JavaVersion
    )

    $artifactId = Get-ArtifactId -Name $ProjectName
    $release = [Math]::Max(8, $JavaVersion)

    if ($Kind -eq 'Plugin') {
        $repos = @'
    <repositories>
        <repository>
            <id>spigot-repo</id>
            <url>https://hub.spigotmc.org/nexus/content/repositories/snapshots/</url>
        </repository>
    </repositories>

'@
        $deps = @'
    <dependencies>
        <!-- Sunucu surumune gore spigot-api surumunu degistirin -->
        <dependency>
            <groupId>org.spigotmc</groupId>
            <artifactId>spigot-api</artifactId>
            <version>{{SPIGOT}}</version>
            <scope>provided</scope>
        </dependency>
    </dependencies>

'@
    }
    else {
        $repos = ''
        $deps = @'
    <dependencies>
        <!-- Mod icin Forge / Fabric bagimliliklarini buraya ekleyin -->
    </dependencies>

'@
    }

    $pom = @'
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 http://maven.apache.org/xsd/maven-4.0.0.xsd">
    <modelVersion>4.0.0</modelVersion>

    <groupId>com.example</groupId>
    <artifactId>{{ARTIFACT}}</artifactId>
    <version>1.0.0</version>
    <packaging>jar</packaging>
    <name>{{NAME}}</name>

    <properties>
        <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
        <maven.compiler.release>{{JAVA}}</maven.compiler.release>
    </properties>

{{REPOS}}{{DEPS}}
    <build>
        <finalName>${project.name}</finalName>
        <plugins>
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-compiler-plugin</artifactId>
                <version>3.13.0</version>
            </plugin>
        </plugins>
    </build>
</project>
'@

    $pom = $pom.Replace('{{ARTIFACT}}', $artifactId)
    $pom = $pom.Replace('{{NAME}}', $ProjectName)
    $pom = $pom.Replace('{{JAVA}}', [string]$release)
    $pom = $pom.Replace('{{REPOS}}', $repos)
    $pom = $pom.Replace('{{DEPS}}', $deps)
    $pom = $pom.Replace('{{SPIGOT}}', $script:SpigotVersion)

    Save-TextFile -Path (Join-Path $Dir 'pom.xml') -Content $pom
}

function Write-GradleProject {
    param(
        [string]$Dir,
        [string]$ProjectName,
        [string]$Kind,
        [int]$JavaVersion
    )

    $javaRelease = [Math]::Max(8, $JavaVersion)

    if ($Kind -eq 'Plugin') {
        $repos = "    maven { url = uri('https://hub.spigotmc.org/nexus/content/repositories/snapshots/') }`r`n"
        $deps = "    // Sunucu surumune gore spigot-api surumunu degistirin`r`n    compileOnly 'org.spigotmc:spigot-api:" + $script:SpigotVersion + "'`r`n"
    }
    else {
        $repos = ''
        $deps = "    // Mod icin Forge / Fabric bagimliliklarini buraya ekleyin`r`n"
    }

    $build = @'
plugins {
    id 'java'
}

group = 'com.example'
version = '1.0.0'

tasks.withType(JavaCompile).configureEach {
    options.encoding = 'UTF-8'
    options.release = {{JAVA}}
}

repositories {
    mavenCentral()
{{REPOS}}}

dependencies {
{{DEPS}}}

jar {
    archiveBaseName = '{{NAME}}'
    archiveVersion = ''
}
'@

    $build = $build.Replace('{{JAVA}}', [string]$javaRelease)
    $build = $build.Replace('{{NAME}}', $ProjectName)
    $build = $build.Replace('{{REPOS}}', $repos)
    $build = $build.Replace('{{DEPS}}', $deps)

    Save-TextFile -Path (Join-Path $Dir 'build.gradle') -Content $build
    Save-TextFile -Path (Join-Path $Dir 'settings.gradle') -Content ("rootProject.name = '" + $ProjectName + "'`r`n")
}

# ---------------------------------------------------------------------
#  Donusum
# ---------------------------------------------------------------------

function New-OutputFolder {
    param([string]$JarName, [string]$Build)

    $name = $JarName + '-' + $Build.ToLowerInvariant()
    $path = Join-Path $script:LaunchDir $name

    if (-not (Test-Path -LiteralPath $path)) { return $path }

    $choice = Show-Menu -Title ('Klasor zaten var: ' + $name) -Items @(
        'Uzerine yaz',
        'Yeni isimle olustur',
        'Iptal'
    ) -Hint 'Yon tuslari: secim   Enter: onayla   Esc: iptal'

    switch ($choice) {
        0 {
            Remove-Item -LiteralPath $path -Recurse -Force
            return $path
        }
        1 {
            $counter = 2
            while (Test-Path -LiteralPath ($path = (Join-Path $script:LaunchDir ($name + '-' + $counter)))) { $counter++ }
            return $path
        }
        default { return $null }
    }
}

function Convert-JarToProject {
    param(
        [string]$Jar,
        [string]$Kind,
        [string]$Build
    )

    $jarName = [System.IO.Path]::GetFileNameWithoutExtension($Jar)
    $outDir = New-OutputFolder -JarName $jarName -Build $Build
    if (-not $outDir) { return }

    $info = Get-JarInfo -Jar $Jar
    if ($info.ClassCount -eq 0) {
        throw 'Secilen jar dosyasinda hic .class dosyasi yok.'
    }

    $javaExe = Get-JavaPath
    if (-not $javaExe) {
        throw 'java bulunamadi. Java (JDK) kurulu ve PATH icinde olmali.'
    }

    $decompiler = Get-Decompiler

    $srcJava = Join-Path $outDir 'src\main\java'
    $srcRes  = Join-Path $outDir 'src\main\resources'
    New-Item -ItemType Directory -Path $srcJava -Force | Out-Null
    New-Item -ItemType Directory -Path $srcRes -Force | Out-Null

    Clear-Screen
    Write-Header -Subtitle ('Kaynak kod cikariliyor: ' + (Split-Path -Leaf $Jar))
    Write-Host ''
    Write-Host ('   Hedef klasor : ' + $outDir) -ForegroundColor DarkGray
    Write-Host ('   Klas sayisi  : ' + $info.ClassCount) -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '   Vineflower calisiyor, buyuk jar dosyalarinda bu islem uzun surebilir...' -ForegroundColor Yellow
    Write-Host ''

    New-PackageDirectories -Jar $Jar -Root $srcJava

    # Decompiler ciktisi konsolu doldurmasin: tamami log dosyasina yazilir.
    $logPath    = Join-Path $outDir 'decompile.log'
    $logErrPath = Join-Path $outDir 'decompile.err.log'
    if (Test-Path -LiteralPath $logPath) { Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $logErrPath) { Remove-Item -LiteralPath $logErrPath -Force -ErrorAction SilentlyContinue }

    $javaArgs = '-jar "' + $decompiler + '" --skip-extra-files "' + $Jar + '" "' + $srcJava + '"'
    $proc = Start-Process -FilePath $javaExe -ArgumentList $javaArgs -WorkingDirectory $script:LaunchDir `
        -RedirectStandardOutput $logPath -RedirectStandardError $logErrPath -NoNewWindow -PassThru

    $lastCount = -1
    while (-not $proc.HasExited) {
        Start-Sleep -Milliseconds 500
        $count = @(Get-ChildItem -LiteralPath $srcJava -Recurse -Filter '*.java' -File -ErrorAction SilentlyContinue).Count
        if ($count -ne $lastCount) {
            Write-Host ("`r   Kaynak dosyalar yaziliyor... " + $count + ' / ' + $info.ClassCount + ' sinif   ') -NoNewline -ForegroundColor Gray
            $lastCount = $count
        }
    }
    $proc.WaitForExit()
    $exitCode = $proc.ExitCode

    $logText = ''
    if (Test-Path -LiteralPath $logPath) { $logText = [System.IO.File]::ReadAllText($logPath) }
    if (Test-Path -LiteralPath $logErrPath) {
        $logText += [System.IO.File]::ReadAllText($logErrPath)
        Remove-Item -LiteralPath $logErrPath -Force -ErrorAction SilentlyContinue
    }
    if ($logText) { [System.IO.File]::WriteAllText($logPath, $logText, (New-Object System.Text.UTF8Encoding($false))) }

    Write-Host ''

    $sourceFiles = @(Get-ChildItem -LiteralPath $srcJava -Recurse -Filter '*.java' -File -ErrorAction SilentlyContinue)
    if ($sourceFiles.Count -eq 0) {
        throw ('Kaynak kod olusturulamadi (decompiler cikis kodu: ' + $exitCode + '). Ayrinti: ' + $logPath)
    }

    $failed = 0
    if ($logText) { $failed = ([regex]::Matches($logText, "couldn't be decompiled")).Count }

    Write-Host '   Resource dosyalari kopyalaniyor...' -ForegroundColor DarkGray
    $resourceCount = Expand-JarResources -Jar $Jar -DestDir $srcRes

    $javaVersion = $info.JavaVersion
    if ($javaVersion -le 0) { $javaVersion = 8 }

    if ($Build -eq 'Maven') {
        Write-MavenProject -Dir $outDir -ProjectName $jarName -Kind $Kind -JavaVersion $javaVersion
    }
    else {
        Write-GradleProject -Dir $outDir -ProjectName $jarName -Kind $Kind -JavaVersion $javaVersion
    }

    Clear-Screen
    Write-Header -Subtitle 'Tamamlandi'
    Write-Host ''
    Write-Host '   Proje hazir.' -ForegroundColor Green
    Write-Host ''
    Write-Host ('   Klasor       : ' + $outDir) -ForegroundColor White
    Write-Host ('   Tur / Build  : ' + $Kind + ' / ' + $Build)
    Write-Host ('   Java surumu  : ' + $javaVersion)
    Write-Host ('   Kaynak dosya : ' + $sourceFiles.Count + ' .java')
    Write-Host ('   Resource     : ' + $resourceCount + ' dosya')
    if ($Build -eq 'Maven') { Write-Host '   Build        : pom.xml' } else { Write-Host '   Build        : build.gradle' }
    if ($failed -gt 0) {
        Write-Host ('   Uyari        : ' + $failed + ' method decompile edilemedi (gövdesi bytecode yorumu olarak yazildi).') -ForegroundColor Yellow
        Write-Host ('   Log          : ' + $logPath) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host '   src\main\java altindaki kod decompile edilmis halidir;' -ForegroundColor DarkGray
    Write-Host '   derleme hatalari icin kutuphane bagimliliklarini ekleyin.' -ForegroundColor DarkGray

    Pause-Message
}

# ---------------------------------------------------------------------
#  Akis
# ---------------------------------------------------------------------

function Read-JarFromFolder {
    param([string]$Folder)

    $jars = @(Get-ChildItem -LiteralPath $Folder -Filter '*.jar' -File -ErrorAction SilentlyContinue | Sort-Object Name)

    if ($jars.Count -eq 0) {
        Clear-Screen
        Write-Header -Subtitle 'Jar bulunamadi'
        Write-Host ''
        Write-Host ('   Bu klasorde jar dosyasi yok: ' + $Folder) -ForegroundColor Yellow
        Pause-Message
        return $null
    }

    $names = @($jars | ForEach-Object { $_.Name })
    $choice = Show-Menu -Title ('Jar secin (' + $jars.Count + ' dosya)') -Items $names
    if ($choice -lt 0) { return $null }

    return $jars[$choice].FullName
}

function Read-JarFromPath {
    while ($true) {
        Clear-Screen
        Write-Header -Subtitle 'Dosya yolu yaz'
        Write-Host ''
        Write-Host '   Jar dosyasinin ya da jar dosyalarini iceren klasorun yolunu yazin.' -ForegroundColor DarkGray
        Write-Host '   Ornek: C:\server\plugins\MyPlugin.jar' -ForegroundColor DarkGray
        Write-Host '   Bos birakip Enter: geri' -ForegroundColor DarkGray
        Write-Host ''

        $raw = Read-Host '   Yol'
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }

        $path = $raw.Trim().Trim('"')
        if (-not [System.IO.Path]::IsPathRooted($path)) {
            $path = Join-Path $script:LaunchDir $path
        }

        if (Test-Path -LiteralPath $path -PathType Container) {
            $jar = Read-JarFromFolder -Folder (Resolve-Path -LiteralPath $path).Path
            if ($jar) { return $jar }
            continue
        }

        if (Test-Path -LiteralPath $path -PathType Leaf) {
            if ($path.ToLowerInvariant().EndsWith('.jar')) {
                return (Resolve-Path -LiteralPath $path).Path
            }
            Write-Host ''
            Write-Host '   Bu dosya jar degil.' -ForegroundColor Yellow
            Pause-Message
            continue
        }

        Write-Host ''
        Write-Host ('   Yol bulunamadi: ' + $path) -ForegroundColor Yellow
        Pause-Message
    }
}

function Start-Flow {
    param([string]$Kind)

    $buildIndex = Show-Menu -Title ($Kind + ' icin build sistemi') -Items @('Maven', 'Gradle')
    if ($buildIndex -lt 0) { return }

    $build = @('Maven', 'Gradle')[$buildIndex]

    $sourceIndex = Show-Menu -Title ($Kind + ' / ' + $build + ' - jar kaynagi') -Items @('Bu klasor', 'Dosya yolu yaz')
    if ($sourceIndex -lt 0) { return }

    if ($sourceIndex -eq 0) {
        $jar = Read-JarFromFolder -Folder $script:LaunchDir
    }
    else {
        $jar = Read-JarFromPath
    }
    if (-not $jar) { return }

    Convert-JarToProject -Jar $jar -Kind $Kind -Build $build
}

function Start-Breaker {
    while ($true) {
        $choice = Show-Menu -Title 'Tur secin' -Items @('Mod', 'Plugin', 'Cikis')
        if ($choice -lt 0 -or $choice -eq 2) { return }

        $kind = @('Mod', 'Plugin')[$choice]

        try {
            Start-Flow -Kind $kind
        }
        catch {
            Clear-Screen
            Write-Header -Subtitle 'Hata'
            Write-Host ''
            Write-Host ('   ' + $_.Exception.Message) -ForegroundColor Red
            Pause-Message
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Start-Breaker
}
