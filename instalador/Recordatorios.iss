; =====================================================================
;  Instalador de Recordatorios para Windows (Inno Setup)
;  Abrir este archivo con Inno Setup despues de compilar Windows.
;  Resultado: instalador\salida\Instalar_Recordatorios.exe
; =====================================================================

#define MiApp       "Recordatorios"
#define MiVersion   "1.2.1"
#define MiExe       "recordatorios.exe"
#define CarpetaBuild "..\build\windows\x64\runner\Release"

[Setup]
AppId={{6F1C2B7A-5E3D-4B8A-9C21-7E3A1D5B9F04}
AppName={#MiApp}
AppVersion={#MiVersion}
AppPublisher=Ramiro Rojas
DefaultDirName={localappdata}\Programs\{#MiApp}
DefaultGroupName={#MiApp}
DisableProgramGroupPage=yes
DisableDirPage=yes
; Se instala solo para el usuario: NO pide contrasena de administrador.
PrivilegesRequired=lowest
OutputDir=salida
OutputBaseFilename=Instalar_Recordatorios
SetupIconFile=..\assets\icono.ico
UninstallDisplayIcon={app}\{#MiExe}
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
Name: "arranque";   Description: "Iniciar Recordatorios en la bandeja al entrar en Windows"; GroupDescription: "Inicio automático:"

[Files]
; Toda la carpeta de la app compilada (exe, dlls de Flutter, data\ y
; dependencias distribuidas con la compilación).
Source: "{#CarpetaBuild}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MiApp}";       Filename: "{app}\{#MiExe}"
Name: "{userdesktop}\{#MiApp}"; Filename: "{app}\{#MiExe}"; Tasks: escritorio

[Registry]
; Inicio automatico (el mismo valor que usa la app desde su menu).
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#MiApp}"; ValueData: """{app}\{#MiExe}"" --minimizado"; Flags: uninsdeletevalue; Tasks: arranque

[Run]
; Al terminar abre la app con el correo que escribio la persona; la app
; continua con el asistente (conectar Google, permisos, listo).
Filename: "{app}\{#MiExe}"; Parameters: """--correo={code:ObtenerCorreo}"""; Description: "Abrir Recordatorios y conectar mi Google ahora"; Flags: postinstall nowait skipifsilent

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM {#MiExe}"; Flags: runhidden; RunOnceId: "CerrarApp"

[Code]
var
  PaginaCorreo: TInputQueryWizardPage;
  PaginaGoogle: TOutputMsgMemoWizardPage;

procedure InitializeWizard;
begin
  { --- Pagina 1: el correo --- }
  PaginaCorreo := CreateInputQueryPage(wpWelcome,
    'Tu cuenta de Google',
    'Tus recordatorios se guardan en TU propio Google Drive.',
    'Escribe el correo de Google (Gmail) que usar'#225's. Usa el MISMO en tu celular ' +
    'para ver los mismos recordatorios en ambos.'#13#10#13#10 +
    'Recordatorios utiliza los archivos autorizados para esta app.');
  PaginaCorreo.Add('Correo de Google:', False);

  { --- Pagina 2: que va a pasar con Google --- }
  PaginaGoogle := CreateOutputMsgMemoPage(PaginaCorreo.ID,
    'Qu'#233' pasar'#225' al terminar',
    'Al final se abrir'#225' Recordatorios y te guiar'#225' para conectar tu Google.',
    'Lee estos pasos (tambi'#233'n te los mostrar'#225' la app):',
    '1. En Recordatorios toca "Conectar con Google".' + #13#10 +
    '2. Se abre tu navegador: elige tu cuenta de Google.' + #13#10 +
    '3. Autoriza el acceso de la app a Google Drive.' + #13#10 +
    '4. Toca "Continuar" / "Permitir". La app solo ve los archivos' + #13#10 +
    '      que ella misma crea en tu Drive.' + #13#10 +
    '5. Cuando el navegador diga que ya puedes cerrarlo, regresa' + #13#10 +
    '      a Recordatorios.' + #13#10 + #13#10 +
    'Si aparece "Acceso bloqueado": p'#237'dele a quien te comparti'#243' la app' + #13#10 +
    'que autorice tu correo y vuelve a intentarlo.');
end;

function CorreoValido(C: String): Boolean;
var
  Arroba, Punto: Integer;
begin
  C := Trim(C);
  Arroba := Pos('@', C);
  Punto := Pos('.', Copy(C, Arroba + 1, Length(C)));
  Result := (Arroba > 1) and (Punto > 1) and (Pos(' ', C) = 0)
            and (C[Length(C)] <> '.');
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = PaginaCorreo.ID then
  begin
    if not CorreoValido(PaginaCorreo.Values[0]) then
    begin
      MsgBox('Escribe un correo v'#225'lido, por ejemplo: nombre@gmail.com', mbError, MB_OK);
      Result := False;
    end;
  end;
end;

function ObtenerCorreo(Param: String): String;
begin
  Result := Trim(PaginaCorreo.Values[0]);
end;

{ Si la app esta abierta (por ejemplo al actualizar), la cerramos antes. }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Codigo: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#MiExe}', '',
       SW_HIDE, ewWaitUntilTerminated, Codigo);
  Result := '';
end;
