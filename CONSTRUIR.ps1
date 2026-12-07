# =====================================================================
#  CONSTRUIR.ps1 - Compilador universal para apps Flutter
#  Genera: APK de Android + instalador .exe de Windows
#
#  USO: copia CONSTRUIR.bat y CONSTRUIR.ps1 a la carpeta principal de tu
#       proyecto Flutter (donde esta pubspec.yaml) y da doble clic en
#       CONSTRUIR.bat. No lo ejecutes como administrador.
#
#  Resultado: Escritorio\<NombreApp>_para_compartir\
# =====================================================================
$ErrorActionPreference = 'Stop'
$proyecto = $PSScriptRoot

function Paso($texto) { Write-Host ""; Write-Host ">> $texto" -ForegroundColor Cyan }
function Revisar($que) { if ($LASTEXITCODE -ne 0) { throw "Fallo: $que (revisa los mensajes de arriba)" } }

function Buscar-Iscc {
  $raices = @("${env:ProgramFiles(x86)}", "$env:ProgramFiles", "$env:LOCALAPPDATA\Programs")
  foreach ($r in $raices) {
    if ($r -and (Test-Path $r)) {
      $e = Get-ChildItem -Path $r -Directory -Filter 'Inno Setup*' -ErrorAction SilentlyContinue |
           Sort-Object Name -Descending |
           ForEach-Object { Join-Path $_.FullName 'ISCC.exe' } |
           Where-Object { Test-Path $_ } | Select-Object -First 1
      if ($e) { return $e }
    }
  }
  $claves = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
  foreach ($c in $claves) {
    $app = Get-ItemProperty $c -ErrorAction SilentlyContinue |
           Where-Object { $_.DisplayName -like 'Inno Setup*' -and $_.InstallLocation } | Select-Object -First 1
    if ($app) { $e = Join-Path $app.InstallLocation 'ISCC.exe'; if (Test-Path $e) { return $e } }
  }
  $cmd = Get-Command ISCC.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  return $null
}

# Convierte "mi_app_juegos" en "Mi App Juegos"
function Nombre-Bonito($s) {
  (($s -split '_') | ForEach-Object { if ($_.Length) { $_.Substring(0,1).ToUpper() + $_.Substring(1) } }) -join ' '
}

# GUID fijo a partir del nombre (para que las actualizaciones reemplacen
# la version anterior en lugar de instalarse dos veces)
function Guid-De($texto) {
  $md5 = [System.Security.Cryptography.MD5]::Create()
  $b = $md5.ComputeHash([Text.Encoding]::UTF8.GetBytes("flutter-app-$texto"))
  return ([Guid]::new($b)).ToString().ToUpper()
}

try {
  Set-Location $proyecto
  if (-not (Test-Path 'pubspec.yaml')) {
    throw "Aqui no hay pubspec.yaml. Copia CONSTRUIR.bat y CONSTRUIR.ps1 a la carpeta principal de tu proyecto Flutter."
  }
  if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw 'No encuentro Flutter. Revisa que este instalado y en el PATH.' }

  # Llaves de Google: no van en GitHub. Si faltan, se copian del proyecto original.
  $config = Join-Path $proyecto 'lib\config\google_config.dart'
  if (-not (Test-Path $config)) {
    $original = Join-Path $env:USERPROFILE 'AndroidStudioProjects\recordatorios\lib\config\google_config.dart'
    if (Test-Path $original) {
      Copy-Item $original $config
      Write-Host "Copie tus llaves de Google desde: $original" -ForegroundColor Yellow
    } else {
      throw "Falta lib\config\google_config.dart (tus llaves de Google). Copialo aqui desde tu proyecto original, o crea uno a partir de google_config.example.dart."
    }
  }

  # ------------------------------------------------ Datos de la app
  $pubspec   = Get-Content 'pubspec.yaml' -Raw
  $nombrePkg = ([regex]::Match($pubspec, '(?m)^name:\s*([A-Za-z0-9_]+)')).Groups[1].Value
  $version   = ([regex]::Match($pubspec, '(?m)^version:\s*([0-9.]+)')).Groups[1].Value
  if (-not $version) { $version = '1.0.0' }
  $nombreApp = Nombre-Bonito $nombrePkg

  $tieneAndroid = Test-Path 'android'
  $tieneWindows = Test-Path 'windows'

  # Nombre real del .exe (viene de windows\CMakeLists.txt)
  $exe = "$nombrePkg.exe"
  if ($tieneWindows -and (Test-Path 'windows\CMakeLists.txt')) {
    $m = [regex]::Match((Get-Content 'windows\CMakeLists.txt' -Raw), 'set\(BINARY_NAME\s+"([^"]+)"\)')
    if ($m.Success) { $exe = "$($m.Groups[1].Value).exe" }
  }

  $salida = Join-Path ([Environment]::GetFolderPath('Desktop')) "$($nombreApp -replace ' ','_')_para_compartir"

  Write-Host "=============================================" -ForegroundColor Green
  Write-Host " App:      $nombreApp  (version $version)"
  Write-Host " Android:  $(if ($tieneAndroid) {'si'} else {'no (no hay carpeta android)'})"
  Write-Host " Windows:  $(if ($tieneWindows) {'si'} else {'no (no hay carpeta windows)'})"
  Write-Host " Salida:   $salida"
  Write-Host "=============================================" -ForegroundColor Green
  if (-not $tieneAndroid -and -not $tieneWindows) { throw 'El proyecto no tiene carpeta android ni windows.' }

  New-Item -ItemType Directory -Force $salida | Out-Null

  Paso 'Descargando paquetes (flutter pub get)...'
  flutter pub get; Revisar 'flutter pub get'

  # ------------------------------------------------ Android
  if ($tieneAndroid) {
    Paso 'Compilando el APK de Android (3 a 8 minutos la primera vez)...'
    flutter build apk --release; Revisar 'flutter build apk'
    Copy-Item 'build\app\outputs\flutter-apk\app-release.apk' "$salida\$($nombreApp -replace ' ','_').apk" -Force
    Write-Host "APK listo." -ForegroundColor Green
  }

  # ------------------------------------------------ Windows
  if ($tieneWindows) {
    Paso 'Compilando la app de Windows (2 a 5 minutos la primera vez)...'
    Get-Process ($exe -replace '\.exe$','') -ErrorAction SilentlyContinue | Stop-Process -Force
    flutter build windows --release; Revisar 'flutter build windows'

    $release = Join-Path $proyecto 'build\windows\x64\runner\Release'
    # Librerias de Visual C++ dentro de la app: funciona en cualquier PC.
    foreach ($dll in 'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll') {
      $ruta = Join-Path "$env:WINDIR\System32" $dll
      if (Test-Path $ruta) { Copy-Item $ruta $release -Force }
    }

    Paso 'Creando el instalador de Windows (Inno Setup)...'
    $iscc = Buscar-Iscc
    if (-not $iscc) {
      Start-Process 'https://jrsoftware.org/isdl.php'
      throw 'No encontre Inno Setup. Se abrio la pagina oficial: instalalo (Install for me only) y vuelve a correr CONSTRUIR.bat.'
    }
    Write-Host "Usando: $iscc"

    # Icono: el de la app de Windows si existe
    $icono = Join-Path $proyecto 'windows\runner\resources\app_icon.ico'
    $lineaIcono = if (Test-Path $icono) { "SetupIconFile=$icono" } else { '' }

    # Si el proyecto ya trae su propio instalador (instalador\*.iss), se usa ese.
    $issPropio = Get-ChildItem -Path (Join-Path $proyecto 'instalador') -Filter '*.iss' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($issPropio) {
      Write-Host "Usando el instalador propio del proyecto: $($issPropio.Name)"
      $iss = $issPropio.FullName
      $carpetaSalidaIss = Join-Path $issPropio.DirectoryName 'salida'
    } else {
      $carpetaSalidaIss = Join-Path $proyecto 'build\instalador'
      New-Item -ItemType Directory -Force $carpetaSalidaIss | Out-Null
      $iss = Join-Path $carpetaSalidaIss 'instalador_generado.iss'
      $guid = Guid-De $nombrePkg
      $contenido = @"
; Generado automaticamente por CONSTRUIR.ps1
[Setup]
AppId={{$guid}
AppName=$nombreApp
AppVersion=$version
AppPublisher=Ramiro Rojas
DefaultDirName={localappdata}\Programs\$nombreApp
DefaultGroupName=$nombreApp
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=$carpetaSalidaIss
OutputBaseFilename=Instalar_$($nombreApp -replace ' ','_')
$lineaIcono
UninstallDisplayIcon={app}\$exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "escritorio"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Accesos directos:"
Name: "arranque"; Description: "Abrir $nombreApp al prender la computadora"; GroupDescription: "Inicio automático:"; Flags: unchecked

[Files]
Source: "$release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\$nombreApp"; Filename: "{app}\$exe"
Name: "{userdesktop}\$nombreApp"; Filename: "{app}\$exe"; Tasks: escritorio

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "$nombreApp"; ValueData: """{app}\$exe"""; Flags: uninsdeletevalue; Tasks: arranque

[Run]
Filename: "{app}\$exe"; Description: "Abrir $nombreApp"; Flags: postinstall nowait skipifsilent

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM $exe"; Flags: runhidden; RunOnceId: "CerrarApp"
"@
      [IO.File]::WriteAllText($iss, $contenido, (New-Object Text.UTF8Encoding $true))
    }

    & $iscc $iss; Revisar 'Inno Setup'
    $instalador = Get-ChildItem $carpetaSalidaIss -Filter '*.exe' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    Copy-Item $instalador.FullName $salida -Force
    Write-Host "Instalador listo." -ForegroundColor Green
  }

  Write-Host ""
  Write-Host "LISTO. Tus archivos estan en: $salida" -ForegroundColor Green
  Get-ChildItem $salida | ForEach-Object { Write-Host "  - $($_.Name)  ($([math]::Round($_.Length/1MB,1)) MB)" }
  Start-Process explorer.exe $salida
}
catch {
  Write-Host ""; Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Toma captura de esta ventana y mandasela a Claude." -ForegroundColor Yellow
}
Read-Host "Presiona Enter para cerrar"
