Function Find-MsBuild([int] $MaxVersion = 2026)
{   
	$communityPath18 = "${Env:programfiles}\Microsoft Visual Studio\18\Community\Msbuild\Current\Bin\MSBuild.exe"
    $devPath18 = "${Env:programfiles(x86)}\Microsoft Visual Studio\18\Enterprise\MSBuild\Current\Bin\MSBuild.exe"
    $proPath18 = "${Env:programfiles(x86)}\Microsoft Visual Studio\18\Professional\MSBuild\Current\Bin\MSBuild.exe"
    $communityPath2022 = "${Env:programfiles}\Microsoft Visual Studio\2022\Community\Msbuild\Current\Bin\MSBuild.exe"
    $devPath2022 = "${Env:programfiles(x86)}\Microsoft Visual Studio\2022\Enterprise\MSBuild\Current\Bin\MSBuild.exe"
    $proPath2022 = "${Env:programfiles(x86)}\Microsoft Visual Studio\2022\Professional\MSBuild\Current\Bin\MSBuild.exe"
    $agentPath2019 = "${Env:programfiles(x86)}\Microsoft Visual Studio\2019\BuildTools\MSBuild\Current\Bin\MSBuild.exe"
    $devPath2019 = "${Env:programfiles(x86)}\Microsoft Visual Studio\2019\Enterprise\MSBuild\Current\Bin\MSBuild.exe"
    $proPath2019 = "${Env:programfiles(x86)}\Microsoft Visual Studio\2019\Professional\MSBuild\Current\Bin\MSBuild.exe"
    $communityPath2019 = "${Env:programfiles(x86)}\Microsoft Visual Studio\2019\Community\MSBuild\Current\Bin\MSBuild.exe"
    $agentPath = "${Env:programfiles(x86)}\Microsoft Visual Studio\2017\BuildTools\MSBuild\15.0\Bin\msbuild.exe"
    $devPath = "${Env:programfiles(x86)}\Microsoft Visual Studio\2017\Enterprise\MSBuild\15.0\Bin\msbuild.exe"
    $proPath = "${Env:programfiles(x86)}\Microsoft Visual Studio\2017\Professional\MSBuild\15.0\Bin\msbuild.exe"
    $communityPath = "${Env:programfiles(x86)}\Microsoft Visual Studio\2017\Community\MSBuild\15.0\Bin\msbuild.exe"
    $fallback2015Path = "${Env:ProgramFiles(x86)}\MSBuild\14.0\Bin\MSBuild.exe"
    $fallback2013Path = "${Env:ProgramFiles(x86)}\MSBuild\12.0\Bin\MSBuild.exe"
    $fallbackPath = "C:\Windows\Microsoft.NET\Framework\v4.0.30319"

    If ((2026 -le $MaxVersion) -And (Test-Path $communityPath18)) { return $communityPath18 }
    If ((2026 -le $MaxVersion) -And (Test-Path $devPath18)) { return $devPath18 }
    If ((2026 -le $MaxVersion) -And (Test-Path $proPath18)) { return $proPath18 }
	
    If ((2022 -le $MaxVersion) -And (Test-Path $communityPath2022)) { return $communityPath2022 }
    If ((2022 -le $MaxVersion) -And (Test-Path $devPath2022)) { return $devPath2022 }
    If ((2022 -le $MaxVersion) -And (Test-Path $proPath2022)) { return $proPath2022 }
    If ((2019 -le $MaxVersion) -And (Test-Path $agentPath2019)) { return $agentPath2019 }
    If ((2019 -le $MaxVersion) -And (Test-Path $devPath2019)) { return $devPath2019 }
    If ((2019 -le $MaxVersion) -And (Test-Path $proPath2019)) { return $proPath2019 }
    If ((2019 -le $MaxVersion) -And (Test-Path $communityPath2019)) { return $communityPath2019 }
    If ((2017 -le $MaxVersion) -And (Test-Path $agentPath)) { return $agentPath } 
    If ((2017 -le $MaxVersion) -And (Test-Path $devPath)) { return $devPath } 
    If ((2017 -le $MaxVersion) -And (Test-Path $proPath)) { return $proPath } 
    If ((2017 -le $MaxVersion) -And (Test-Path $communityPath)) { return $communityPath } 
    If ((2015 -le $MaxVersion) -And (Test-Path $fallback2015Path)) { return $fallback2015Path } 
    If ((2013 -le $MaxVersion) -And (Test-Path $fallback2013Path)) { return $fallback2013Path } 
    If (Test-Path $fallbackPath) { return $fallbackPath } 
        
    throw "Yikes - Unable to find msbuild"
}

Function Find-SignTool()
{
    # 1. Already on PATH (e.g. Developer PowerShell / CI agent)
    $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
    If ($cmd) { return $cmd.Source }

    # 2. Windows 10/11 SDK: <KitsRoot10>\bin\<version>\<arch>\signtool.exe (pick newest version)
    $roots = @()
    $kitsKey = Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows Kits\Installed Roots" -ErrorAction SilentlyContinue
    If ($kitsKey -and $kitsKey.KitsRoot10) { $roots += $kitsKey.KitsRoot10 }
    $roots += "${Env:ProgramFiles(x86)}\Windows Kits\10\"

    foreach ($root in ($roots | Select-Object -Unique)) {
        $binDir = Join-Path $root "bin"
        If (!(Test-Path $binDir)) { continue }

        $versionDirs = Get-ChildItem -Path $binDir -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d+(\.\d+){3}$' } |
            Sort-Object { [System.Version]$_.Name } -Descending

        foreach ($dir in $versionDirs) {
            foreach ($arch in @("x64", "x86")) {
                $candidate = Join-Path $dir.FullName "$arch\signtool.exe"
                If (Test-Path $candidate) { return $candidate }
            }
        }

        # Older SDK layout without version folders
        foreach ($arch in @("x64", "x86")) {
            $candidate = Join-Path $binDir "$arch\signtool.exe"
            If (Test-Path $candidate) { return $candidate }
        }
    }

    # 3. Windows 8 SDK
    $win8Key = Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Microsoft SDKs\Windows\v8.0" -ErrorAction SilentlyContinue
    If ($win8Key -and $win8Key.InstallationFolder) {
        $candidate = Join-Path $win8Key.InstallationFolder "bin\x86\signtool.exe"
        If (Test-Path $candidate) { return $candidate }
    }

    return ''
}

$configuration = "Release"
if($Env:CONFIGURATION -eq "Debug") {
    $configuration = "Debug"
}

$msbuildPath = Find-MsBuild
$signtoolPath = Find-SignTool
If ([string]::IsNullOrEmpty($signtoolPath)) {
    throw "Unable to find signtool.exe. Install the Windows SDK (Signing Tools for Desktop Apps) or add signtool to PATH."
}
echo "Using signtool: $signtoolPath"
$currentLocation = Get-Location

$cleanBuild = "Clean,Build"

$builds = @(
    @("AnyCPU", "InstallGuard\InstallGuard.csproj", $cleanBuild),
    @("AnyCPU", "InstallerCheckPackageCache\InstallerCheckPackageCache.csproj", $cleanBuild),
    @("x86", "InstallerCustomActions\InstallerCustomActions.csproj", $cleanBuild),
    @("x64", "InstallerCustomActions\InstallerCustomActions.csproj", $cleanBuild),
    @("AnyCPU", "InstallerCustomActions\InstallerCustomActions.csproj", $cleanBuild),
    @("x86", "FilterAgent.Windows\FilterAgent.Windows.csproj", $cleanBuild),
    @("x64", "FilterAgent.Windows\FilterAgent.Windows.csproj", $cleanBuild),
    @("AnyCPU", "FilterAgent.Windows\FilterAgent.Windows.csproj", $cleanBuild),
    @("x64", "CloudVeilService\CloudVeilService.csproj", $cleanBuild),
    @("x86", "CloudVeilService\CloudVeilService.csproj", $cleanBuild),
    @("ARM64", "CloudVeilService\CloudVeilService.csproj", $cleanBuild),
    @("x64", "CloudVeilGUI\CloudVeilGUI.csproj", "Build"),
    @("x86", "CloudVeilGUI\CloudVeilGUI.csproj", "Build"),
    @("ARM64", "CloudVeilGUI\CloudVeilGUI.csproj", "Build"),
    @("AnyCPU", "CloudVeilInstallerUI\CloudVeilInstallerUI.csproj", $cleanBuild)
)

$logFile = Join-Path $currentLocation "build.log"
if(Test-Path $logFile) {
    del $logFile
}

foreach($build in $builds) {
    $projPath = Join-Path $currentLocation $build[1]
    echo ("Cleaning" + $build[1] + " " + $build[0])

    $platform = $build[0]
    
    if($platform -eq "Any CPU") {
        & $msbuildPath /Verbosity:minimal /p:Configuration=$configuration $projPath /t:Clean 
    } else {
        & $msbuildPath /Verbosity:minimal /p:Configuration=$configuration /p:Platform=$platform $projPath /t:Clean 
    }
}

foreach ($build in $builds) {
    $projPath = Join-Path $currentLocation $build[1]
    echo ("Building " + $build[1] + " " + $build[0])

    $platform = $build[0]
    $target = $build[2]

    & $msbuildPath /Verbosity:minimal /p:Configuration=$configuration $projPath /t:Restore 

    if ($platform -eq "Any CPU") {
        & $msbuildPath /Verbosity:minimal /p:Configuration=$configuration $projPath /t:Build 
    } else {
        & $msbuildPath /Verbosity:minimal /p:Configuration=$configuration /p:Platform=$platform $projPath /t:Build 
    }

    if($LastExitCode -ne 0) {
        echo "ERRORS OCCURRED WHILE BUILDING!"
        echo "See build.log for more info."
        exit
    }
}

$bundleProject = "CloudVeilInstaller\CloudVeilInstaller.wixproj"

$payload86 = Join-Path $currentLocation "Installers\SetupPayload86\SetupPayload86.wixproj"
$setup86 = Join-Path $currentLocation "Installers\SetupProjects\Setup x86.wixproj"
$product86 = Join-Path $currentLocation "Installers\SetupProjects\Product-x86.wxs"
$output86 = Join-Path $currentLocation "Installers\SetupProjects\$configuration\Setup x86.msi"
$bundle86 = Join-Path $currentLocation "CloudVeilInstaller\bin\$configuration\CloudVeilInstaller-x86.exe"

$payload64 = Join-Path $currentLocation "Installers\SetupPayload64\SetupPayload64.wixproj"
$setup64 = Join-Path $currentLocation "Installers\SetupProjects\Setup x64.wixproj"
$product64 = Join-Path $currentLocation "Installers\SetupProjects\Product-x64.wxs"
$output64 = Join-Path $currentLocation "Installers\SetupProjects\$configuration\Setup x64.msi"
$bundle64 = Join-Path $currentLocation "CloudVeilInstaller\bin\$configuration\CloudVeilInstaller-x64.exe"

$payloadArm64 = Join-Path $currentLocation "Installers\SetupPayloadArm64\SetupPayloadArm64.wixproj"
$setupArm64 = Join-Path $currentLocation "Installers\SetupProjects\Setup Arm64.wixproj"
$productArm64 = Join-Path $currentLocation "Installers\SetupProjects\Product-Arm64.wxs"
$outputArm64 = Join-Path $currentLocation "Installers\SetupProjects\$configuration\Setup Arm64.msi"
$bundleArm64 = Join-Path $currentLocation "CloudVeilInstaller\bin\$configuration\CloudVeilInstaller-Arm64.exe"


<# Sign executable files x64 #>
echo "Signing x64 executables"
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x64\CloudVeil.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x64\FilterServiceProvider.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x64\FilterAgent.Windows.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x64\Warden.exe"
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x64\Sentinel.exe"
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}

echo "Building MSI x64"

& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $payload64 /t:Clean,Build 
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $setup64 /t:Clean,Build,SignMsi 



<# Sign executable files arm64 #>
echo "Signing arm64 executables"
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration arm64\CloudVeil.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration arm64\FilterServiceProvider.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration arm64\FilterAgent.Windows.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration arm64\Warden.exe"
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration arm64\Sentinel.exe"
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}

echo "Building MSI arm64"

& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $payloadArm64 /t:Clean,Build 
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $setupArm64 /t:Clean,Build,SignMsi 


<# Sign executable files x86 #>
echo "Signing x86 executables" 
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x86\CloudVeil.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x86\FilterServiceProvider.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x86\FilterAgent.Windows.exe" 
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x86\Warden.exe"
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
& $signtoolPath sign /td SHA256 /fd SHA512 /tr http://timestamp.digicert.com /n "CloudVeil Technology, Inc." /a "CloudVeilGUI\bin\$configuration x86\Sentinel.exe"
if ($LASTEXITCODE -ne 0) {
	echo "ERROR executing signtool"
	Exit
}
echo "Building MSI x86"
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $payload86 /t:Clean,Build 
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $setup86 /t:Clean,Build,SignMsi 


[xml]$xmlElm = Get-Content $product64
$versionString = $xmlElm.Wix.Package.Version
$versionObj = [System.Version]::Parse($versionString)
$version = $versionObj.ToString(3)

echo "Building installer bundle x86"
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $bundleProject /p:Platform=x86 /p:MsiPlatform=x86 /t:Clean,Build,SignBundleEngine,SignBundle 

$finalBundle86 = Join-Path $currentLocation "Installers\CloudVeilInstaller-$version-cv4w-x86.exe"
$final86 = Join-Path $currentLocation "Installers\CloudVeil-$version-winx86.msi"
Copy-Item $bundle86 -Destination $finalBundle86
Copy-Item $output86 -Destination $final86

echo "Building installer bundle x64"
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $bundleProject /p:Platform=x86 /p:MsiPlatform=x64 /t:Clean,Build,SignBundleEngine,SignBundle 

$finalBundle64 = Join-Path $currentLocation "Installers\CloudVeilInstaller-$version-cv4w-x64.exe"
$final64 = Join-Path $currentLocation "Installers\CloudVeil-$version-winx64.msi"
Copy-Item $bundle64 -Destination $finalBundle64
Copy-Item $output64 -Destination $final64


echo "Building installer bundle arm64"
& $msbuildPath /p:Configuration=$configuration /p:SolutionDir=$currentLocation $bundleProject /p:Platform=x86 /p:MsiPlatform=arm64 /t:Clean,Build,SignBundleEngine,SignBundle 

$finalBundleArm64 = Join-Path $currentLocation "Installers\CloudVeilInstaller-$version-cv4w-arm64.exe"
$finalArm64 = Join-Path $currentLocation "Installers\CloudVeil-$version-winArm64.msi"
Copy-Item $bundleArm64 -Destination $finalBundleArm64
Copy-Item $outputArm64 -Destination $finalArm64
