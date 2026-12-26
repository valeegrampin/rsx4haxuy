$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ProjectName = 'HAXUY_Real_Soccer_X4'
$InstallDir = Join-Path $PSScriptRoot $ProjectName
$TempDir = Join-Path $env:TEMP ('HAXUY_RS_' + [guid]::NewGuid().ToString('N'))
$Archive = Join-Path $TempDir 'source.zip'
$SourceUrl = 'https://codeload.github.com/jakjus/jjrs/zip/refs/heads/master'

function Save-Text([string]$Path, [string]$Text) {
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $encoding)
}

function Replace-Once([string]$Text, [string]$Pattern, [string]$Replacement, [string]$Label) {
    $rx = [regex]::new($Pattern)
    if (-not $rx.IsMatch($Text)) { throw "No pude aplicar el ajuste '$Label'. El código descargado cambió; no voy a dejar una instalación incompleta." }
    return $rx.Replace($Text, $Replacement, 1)
}


function Add-HaxuyLogoToStadium([string]$Path) {
    $stadiumText = [System.IO.File]::ReadAllText($Path)
    $stadium = $stadiumText | ConvertFrom-Json

    if ($null -eq $stadium.vertexes -or $null -eq $stadium.segments -or $null -eq $stadium.ballPhysics) {
        throw 'El estadio principal no tiene la estructura esperada; no se aplicó el logotipo.'
    }

    $vertexList = New-Object System.Collections.ArrayList
    foreach ($vertex in @($stadium.vertexes)) { [void]$vertexList.Add($vertex) }

    $segmentList = New-Object System.Collections.ArrayList
    foreach ($segment in @($stadium.segments)) { [void]$segmentList.Add($segment) }

    # Letras de trazo diseñadas para quedar dentro del círculo central.
    # Cada punto y cada segmento tiene máscara de colisión vacía: son decoración.
    $logoPaths = @(
        '-96,-22;-96,22',
        '-68,-22;-68,22',
        '-96,0;-68,0',
        '-55,22;-41,-22;-27,22',
        '-50,5;-32,5',
        '-14,-22;14,22',
        '14,-22;-14,22',
        '27,-22;27,10;32,22;50,22;55,10;55,-22',
        '68,-22;82,-2;96,-22',
        '82,-2;82,22'
    )

    foreach ($pathText in $logoPaths) {
        $pointIndices = @()
        foreach ($pointText in $pathText.Split(';')) {
            $xy = $pointText.Split(',')
            $x = [double]::Parse($xy[0], [System.Globalization.CultureInfo]::InvariantCulture)
            $y = [double]::Parse($xy[1], [System.Globalization.CultureInfo]::InvariantCulture)
            $vertex = [pscustomobject]@{
                x = $x
                y = $y
                cMask = @()
                cGroup = @('wall')
            }
            [void]$vertexList.Add($vertex)
            $pointIndices += ($vertexList.Count - 1)
        }

        for ($i = 0; $i -lt ($pointIndices.Count - 1); $i++) {
            $segment = [pscustomobject]@{
                v0 = [int]$pointIndices[$i]
                v1 = [int]$pointIndices[$i + 1]
                vis = $true
                color = 'B7CDAF'
                bCoef = 0
                bias = 4
                cMask = @()
                cGroup = @('wall')
            }
            [void]$segmentList.Add($segment)
        }
    }

    $stadium.name = 'HAXUY | Campo X4'
    $stadium.ballPhysics.radius = 9.8
    if ($stadium.bg) { $stadium.bg.color = '477D45' }
    $stadium.vertexes = $vertexList.ToArray()
    $stadium.segments = $segmentList.ToArray()

    $updatedJson = ConvertTo-Json -InputObject $stadium -Depth 100
    Save-Text $Path $updatedJson
}

try {
    Write-Host ''
    Write-Host '=============================================' -ForegroundColor DarkGreen
    Write-Host '       HAXUY | REAL SOCCER X4' -ForegroundColor Green
    Write-Host '=============================================' -ForegroundColor DarkGreen
    Write-Host ''

    if (Test-Path $InstallDir) {
        throw "Ya existe '$InstallDir'. Renombrá o mové esa carpeta antes de instalar para no sobreescribir tu trabajo."
    }

    $node = Get-Command node -ErrorAction SilentlyContinue
    $npm = Get-Command npm -ErrorAction SilentlyContinue
    if (-not $node -or -not $npm) {
        throw 'No encuentro Node.js y npm. Instalá Node.js (versión 16 o superior; se recomienda Node 18 LTS), reiniciá Windows y ejecutá este instalador otra vez.'
    }

    $nodeVersion = (& node --version).Trim()
    Write-Host "Node detectado: $nodeVersion" -ForegroundColor Gray

    $token = Read-Host 'Pegá tu token de HaxBall Headless (Enter para usar captcha)'
    $tokenLiteral = ConvertTo-Json -InputObject $token -Compress

    New-Item -ItemType Directory -Path $TempDir | Out-Null
    Write-Host 'Descargando la base técnica de Real Soccer...' -ForegroundColor Cyan
    Invoke-WebRequest -Uri $SourceUrl -OutFile $Archive -UseBasicParsing
    Expand-Archive -LiteralPath $Archive -DestinationPath $TempDir -Force

    $sourceFolder = Get-ChildItem -Path $TempDir -Directory | Where-Object { $_.Name -like 'jjrs-*' } | Select-Object -First 1
    if (-not $sourceFolder) { throw 'No pude localizar el código descargado.' }
    New-Item -ItemType Directory -Path $InstallDir | Out-Null
    Copy-Item -Path (Join-Path $sourceFolder.FullName '*') -Destination $InstallDir -Recurse -Force

    # Configuración propia de HAXUY.
    $configText = @"
export default {
  roomName: 'HAXUY | REAL SOCCER X4',
  public: true,
  maxPlayers: 16,
  token: $tokenLiteral,
};
"@
    Save-Text (Join-Path $InstallDir 'config.ts') $configText

    # X4 y pelota grande: sincroniza la física del estadio con la configuración del árbitro.
    $settingsPath = Join-Path $InstallDir 'src/settings.ts'
    $settingsText = [System.IO.File]::ReadAllText($settingsPath)
    $settingsText = Replace-Once $settingsText 'teamSize\s*=\s*6' 'teamSize = 4' 'equipos 4v4'
    $settingsText = Replace-Once $settingsText 'ballRadius\s*:\s*7\.6' 'ballRadius: 9.8' 'radio de pelota'
    Save-Text $settingsPath $settingsText

    # Se conserva la geometría de Real Soccer, incluidas las barreras especiales de saque.
    # Esas barreras separan a los equipos durante el saque inicial y se desactivan cuando la pelota entra en juego.
    $mapsDir = Join-Path $InstallDir 'maps'
    foreach ($mapFile in (Get-ChildItem -Path $mapsDir -Filter '*.hbs' -File -Recurse)) {
        $mapText = [System.IO.File]::ReadAllText($mapFile.FullName)
        if ($mapFile.Name -eq 'rs5.hbs') {
            Add-HaxuyLogoToStadium $mapFile.FullName
        } elseif ($mapFile.Name -match 'draft') {
            $mapText = [regex]::Replace($mapText, '"name"\s*:\s*"[^"]+"', '"name": "HAXUY | Selección X4"', 1)
            Save-Text $mapFile.FullName $mapText
        }
    }

    # Mensaje de bienvenida HAXUY. Se conserva la lógica de registro y autenticación original.
    $welcomePath = Join-Path $InstallDir 'src/welcome.ts'
    $welcomeText = [System.IO.File]::ReadAllText($welcomePath)
    $welcomePattern = '(?s)export const welcomePlayer = .*?(?=export const initPlayer)'
    $welcomeReplacement = @'
export const welcomePlayer = (room: RoomObject, p: PlayerObject) => {
  sendMessage("HAXUY | REAL SOCCER X4\n¡Bienvenido! Escribí !ayuda para ver los comandos.", p);
  sendMessage("Mantené X brevemente para barrerte. Mantené X más tiempo para acelerar. Los pases entre compañeros potencian los remates.", p);
};
'@
    $welcomeRx = [regex]::new($welcomePattern)
    if (-not $welcomeRx.IsMatch($welcomeText)) { throw 'No pude personalizar el mensaje de bienvenida.' }
    $welcomeText = $welcomeRx.Replace($welcomeText, $welcomeReplacement, 1)
    Save-Text $welcomePath $welcomeText

    # Quita enlaces y referencias de otras salas de los comandos visibles.
    $commandPath = Join-Path $InstallDir 'src/command.ts'
    $commandText = [System.IO.File]::ReadAllText($commandPath)
    $nl = [Environment]::NewLine
    $commandText = $commandText.Replace('help: (p) => showHelp(p),', ('help: (p) => showHelp(p),' + $nl + '  ayuda: (p) => showHelp(p),'))
    $commandText = $commandText.Replace('afk: (p) => setAfk(p),', ('afk: (p) => setAfk(p),' + $nl + '  ausente: (p) => setAfk(p),'))
    $commandText = $commandText.Replace('back: (p) => setBack(p),', ('back: (p) => setBack(p),' + $nl + '  volver: (p) => setBack(p),'))
    $commandText = $commandText.Replace('draft: (p) => draft(p),', ('draft: (p) => draft(p),' + $nl + '  sorteo: (p) => draft(p),'))
    $commandText = $commandText.Replace('rs: (p) => rs(p),', ('rs: (p) => rs(p),' + $nl + '  cancha: (p) => rs(p),'))
    $commandText = $commandText.Replace('version: (p) => showVersion(p),', ('version: (p) => showVersion(p),' + $nl + '  versiones: (p) => showVersion(p),'))
    $commandText = $commandText.Replace('admin: (p, args) => adminLogin(p, args),', ('admin: (p, args) => adminLogin(p, args),' + $nl + '  administrador: (p, args) => adminLogin(p, args),'))
    $commandText = $commandText.Replace('Command not found.', 'No se encontró ese comando.')
    $commandText = $commandText.Replace('Usage: !admin your_admin_pass', 'Uso: !admin TU_CONTRASEÑA')
    $commandText = $commandText.Replace('Login successful.', 'Sesión de administración iniciada.')
    $commandText = $commandText.Replace('Wrong password.', 'La contraseña es incorrecta.')
    $commandText = $commandText.Replace('❌ ADMIN only command. If you''re an admin, log in with !admin', '❌ Comando exclusivo de administración. Iniciá sesión con !admin.')
    $commandText = $commandText.Replace('You are now AFK.', 'Ahora estás ausente.')
    $commandText = $commandText.Replace('You are ALREADY back.', 'Ya estás de vuelta.')
    $commandText = $commandText.Replace('You are BACK.', 'Volviste al partido.')
    $commandText = $commandText.Replace('has changed map to jakjus Draft', 'inició la selección de equipos HAXUY')
    $commandText = $commandText.Replace('has changed map to JJRS', 'cargó el campo HAXUY')
    $commandText = [regex]::Replace($commandText, '(?s)const showHelp = .*?(?=const showDiscord)', @'
const showHelp = (p: PlayerAugmented) => {
  sendMessage("Comandos HAXUY: !ayuda, !ausente, !volver, !sorteo, !cancha, !admin, !administrador y !versiones.", p);
};

'@)
    $commandText = [regex]::Replace($commandText, '(?m)^\s*discord:\s*\(p\)\s*=>\s*showDiscord\(p\),?\r?\n', '')
    $commandText = [regex]::Replace($commandText, '(?m)^\s*dc:\s*\(p\)\s*=>\s*showDiscord\(p\),?\r?\n', '')
    $commandText = [regex]::Replace($commandText, '(?s)const bb = .*?(?=const script)', @'
const bb = (p: PlayerAugmented) => {
  room.kickPlayer(p.id, "Saliste de HAXUY.", false);
};
'@)
    $commandText = [regex]::Replace($commandText, '(?s)const script = .*?(?=const showVersion)', @'
const script = (p: PlayerAugmented) => {
  sendMessage("HAXUY X4: sala personalizada de Real Soccer 4 contra 4.", p);
};

'@)
    $commandText = [regex]::Replace($commandText, '(?s)const showVersion = .*$', @'
const showVersion = (p: PlayerAugmented) => {
  sendMessage(`HAXUY X4 | Versión ${version}.`, p);
};
'@)
    $commandText = [regex]::Replace($commandText, '(?m)^\s*discord:\s*\(p\)\s*=>\s*showDiscord\(p\),?\r?\n', '')
    $commandText = [regex]::Replace($commandText, '(?m)^\s*dc:\s*\(p\)\s*=>\s*showDiscord\(p\),?\r?\n', '')
    $commandText = $commandText.Replace('You have changed map to jakjus Draft', 'Iniciaste la selección de equipos HAXUY')
    $commandText = $commandText.Replace('has changed map to jakjus Draft', 'inició el Draft HAXUY')
    $commandText = $commandText.Replace('has changed map to JJRS', 'cargó el campo HAXUY')
    $commandText = $commandText.Replace('JJRS is Open Source. Full Script: github.com/jakjus/jjrs', 'HAXUY | Real Soccer X4.')
    $commandText = $commandText.Replace('JJRS v${version}. Full Script: github.com/jakjus/jjrs', 'HAXUY X4 | Motor ${version}.')
    $commandText = $commandText.Replace('Join our Discord:', 'Gracias por jugar en HAXUY.')
    $commandText = $commandText.Replace('Bye!\nGracias por jugar en HAXUY.\n', 'Saliste de HAXUY.')
    $commandText = [regex]::Replace($commandText, 'discord\.gg/[A-Za-z0-9]+', '')
    Save-Text $commandPath $commandText

    # Identidad visual en los mensajes globales/privados del bot.
    $indexPath = Join-Path $InstallDir 'index.ts'
    $indexText = [System.IO.File]::ReadAllText($indexPath)
    $indexText = $indexText.Replace('Your auth key is invalid. Change at haxball.com/playerauth', 'Tu clave de jugador no es válida. Configurala en haxball.com/playerauth.')
    $indexText = $indexText.Replace('You are already on the server.', 'Ya estás conectado a esta sala.')
    $indexText = $indexText.Replace('Error:', 'Error:')
    $indexText = $indexText.Replace('Room link:', 'Enlace de la sala:')
    $indexText = $indexText.Replace('Admin Password:', 'Contraseña de administración:')
    Save-Text $indexPath $indexText

    $messagePath = Join-Path $InstallDir 'src/message.ts'
    $messageText = [System.IO.File]::ReadAllText($messagePath)
    $messageText = @'
import { room, PlayerAugmented } from "../index";
import { blendColorsInt } from "./utils";

const porcentaje = (elo: number) => 1 / (1 + Math.E ** -((elo - 1200) / 100));

const traducirMensaje = (mensaje: string): string => {
  const reglas: Array<[RegExp, string]> = [
    [/^Command not found\.$/, "No se encontró ese comando."],
    [/^Usage: !admin your_admin_pass$/, "Uso: !admin TU_CONTRASEÑA"],
    [/^Login successful\.$/, "Sesión de administración iniciada."],
    [/^Wrong password\.$/, "La contraseña es incorrecta."],
    [/^❌ ADMIN only command\. If you're an admin, log in with !admin$/, "❌ Comando exclusivo de administración. Iniciá sesión con !admin."],
    [/^Only 2 players left\. Cancelling ranked game\.$/, "Quedan solo 2 jugadores. Se cancela el partido clasificatorio."],
    [/^Ball was not touched for 35 seconds, therefore it is moved automatically\.$/, "La pelota no se tocó durante 35 segundos y se mueve automáticamente."],
    [/^Break time: 10 seconds\.$/, "Descanso de 10 segundos."],
    [/^Ranked game\.$/, "Partido clasificatorio."],
    [/^Unranked game\.$/, "Partido amistoso."],
    [/^Draft has started\. Captains choose players by KICKING \(X\)\.$/, "Comenzó la selección. Los capitanes eligen a sus compañeros tocándolos con X."],
    [/^BLUE enter the draft area \(20s\)\.$/, "AZUL: ingresen al área de selección (20 s)."],
    [/^PICK YOUR TEAMMATE by KICKING him!$/, "Elegí a tu compañero tocándolo con X."],
    [/^Pick 2 players by KICKING them\.$/, "Elegí a 2 jugadores tocándolos con X."],
    [/^Red picker left\. Changing red picker\.\.\.$/, "El capitán rojo salió. Se elegirá otro capitán rojo."],
    [/^Blue picker left\. Changing blue picker\.\.\.$/, "El capitán azul salió. Se elegirá otro capitán azul."],
    [/^Timeout\. Changing red picker\.\.\.$/, "Se acabó el tiempo. Cambiando al capitán rojo."],
    [/^Timeout\. Changing blue picker\.\.\.$/, "Se acabó el tiempo. Cambiando al capitán azul."],
    [/^Draft cancelled\.$/, "Se canceló la selección de equipos."],
    [/^Draft finished\.$/, "Terminó la selección de equipos."],
    [/^Move! You will be AFK in 5 seconds\.\.\.$/, "¡Movete! Pasarás a ausente en 5 segundos."],
    [/^You are AFK\. Write "!back" to come back\.$/, "Estás ausente. Escribí !volver para regresar al partido."],
    [/^You are now AFK\.$/, "Ahora estás ausente."],
    [/^You are ALREADY back\.$/, "Ya estás de vuelta."],
    [/^You are BACK\.$/, "Volviste al partido."],
    [/^Flagrant foul by (.+)\.$/, "Falta grave de $1."],
    [/^You have been fouled\. You can call foul by holding X in the next 4 seconds\.$/, "Te cometieron una falta. Podés reclamarla manteniendo X durante los próximos 4 segundos."],
    [/^(.+) has called foul\.$/, "$1 reclamó una falta."],
    [/^🟨 Yellow card for (.+)$/, "🟨 Tarjeta amarilla para $1"],
    [/^🟥 Red card for (.+)$/, "🟥 Tarjeta roja para $1"],
    [/^Cooldown: (.+)$/, "Tiempo de espera: $1"],
    [/^❌🚩 NO OFFSIDE with 6 players or below\.$/, "❌🚩 No se cobra fuera de juego con 6 jugadores o menos."],
    [/^🚩 Offside\.$/, "🚩 Fuera de juego."],
    [/^Your ELO: (.+)$/, "Tu ELO: $1"],
    [/^(.+) picks teammate\.\.\.$/, "$1 está eligiendo a un compañero..."],
    [/^(.+) has changed map to jakjus Draft$/, "$1 inició la selección de equipos HAXUY."],
    [/^(.+) has changed map to JJRS$/, "$1 cargó el campo HAXUY."],
    [/^Goal! Player (.+) scored! 🥅$/, "¡Gol de $1! ⚽"],
    [/^Assist by (.+)! 🎯$/, "¡Asistencia de $1! 🎯"],
    [/^Own goal by (.+)! 😱$/, "¡Gol en contra de $1! 😱"],
  ];

  let resultado = mensaje;
  for (const [patron, traduccion] of reglas) resultado = resultado.replace(patron, traduccion);
  return resultado;
};

export const sendMessage = (
  msg: string,
  p?: PlayerAugmented | PlayerObject | null,
) => {
  const texto = traducirMensaje(msg);
  if (p) {
    room.sendAnnouncement(`[HAXUY] ${texto}`, p.id, 0xd6cedb, "small", 2);
  } else {
    room.sendAnnouncement(`[HAXUY] ${texto}`, undefined, 0xd6cedb, "small", 0);
  }
};

export const playerMessage = async (p: PlayerAugmented, msg: string) => {
  if (p.afk) {
    sendMessage(`Estás ausente. Escribí "!volver" para regresar al partido.`, p);
  }
  const tarjeta = p.cardsAnnounced < 1 ? `` : p.cardsAnnounced < 2 ? `🟨 ` : `🟥 `;
  room.sendAnnouncement(
    `[${p.elo}] ${tarjeta}${p.name}: ${msg}`,
    undefined,
    blendColorsInt(0x636363, 0xfff7f2, porcentaje(p.elo) * 100),
    "normal",
    1,
  );
};
'@
    Save-Text $messagePath $messageText

    # Limpia menciones de marca en el código ejecutable, no toca la licencia legal.
    foreach ($file in (Get-ChildItem -Path $InstallDir -Recurse -File | Where-Object { $_.Extension -eq '.ts' })) {
        $text = [System.IO.File]::ReadAllText($file.FullName)
        $updated = $text.Replace('JJRS', 'HAXUY').Replace('Jakjus', 'HAXUY').Replace('jakjus Draft', 'HAXUY Draft')
        if ($updated -ne $text) { Save-Text $file.FullName $updated }
    }

    # Nombres de paquete; los metadatos de autoría y LICENSE se mantienen.
    $packagePath = Join-Path $InstallDir 'package.json'
    $packageText = [System.IO.File]::ReadAllText($packagePath)
    $packageText = $packageText.Replace('"name": "jjrs"', '"name": "haxuy-real-soccer-x4"')
    $packageText = $packageText.Replace('Haxball Room Script for Jakjus Real Soccer (JJRS)', 'HAXUY Real Soccer X4 for HaxBall')
    $packageText = $packageText.Replace('Haxball Room Script for Jakjus Real Soccer', 'HAXUY Real Soccer X4 for HaxBall')
    Save-Text $packagePath $packageText

    $lockPath = Join-Path $InstallDir 'package-lock.json'
    if (Test-Path $lockPath) {
        $lockText = [System.IO.File]::ReadAllText($lockPath)
        $lockText = $lockText.Replace('"name": "jjrs"', '"name": "haxuy-real-soccer-x4"')
        Save-Text $lockPath $lockText
    }

    $readme = @'
HAXUY | REAL SOCCER X4
======================

Sala de Real Soccer 4 contra 4 con identidad visual, mensajes y configuración HAXUY.

FUNCIONES
---------
- Laterales, saques de arco y córners automáticos.
- Faltas, tarjetas amarillas y rojas, tiros libres y penales.
- Fuera de juego.
- Barridas y aceleración con la tecla X.
- Pases entre compañeros y remates potenciados.
- Selección de equipos, suplentes y control de ausencias.
- Clasificación ELO, estadísticas y base de datos.

PERSONALIZACIÓN
---------------
- 4 jugadores por equipo.
- Sala configurada para 16 participantes.
- Pelota grande: radio 9,8.
- Estadio: HAXUY | Campo X4.
- Logotipo HAXUY dibujado dentro del círculo central con trazos decorativos sin colisión.
- Barreras especiales de saque conservadas.
- Bienvenida, avisos, faltas, tarjetas, selección de equipos y comandos en español.

INICIO
------
1. Ejecutá INICIAR_HAXUY_X4.bat.
2. La primera vez se instalarán las dependencias necesarias.
3. La contraseña de administración aparece en la consola al crear la sala.
4. En el chat escribí: !admin TU_CONTRASEÑA
5. Los jugadores deben configurar su clave de jugador en haxball.com/playerauth.

COMANDOS
--------
!ayuda, !ausente, !volver, !sorteo, !cancha, !admin y !version.
También se mantienen algunos comandos originales para no romper la compatibilidad.

IDIOMA
------
Los mensajes y avisos que reciben los jugadores están traducidos al español. Los nombres
propios de jugadores y los mensajes que escriban los usuarios se muestran tal cual.

LICENCIA
--------
La base técnica se descarga durante la instalación. El archivo LICENSE y la atribución
requerida por su licencia se conservan dentro de la carpeta del proyecto.
'@
    Save-Text (Join-Path $InstallDir 'LEEME_HAXUY.txt') $readme
    Save-Text (Join-Path $InstallDir 'README.md') $readme

    $startBat = @'
@echo off
chcp 65001 >nul
title HAXUY - REAL SOCCER X4
cd /d "%~dp0"
if not exist node_modules (
  echo Instalando dependencias de HAXUY...
  npm install
  if errorlevel 1 pause & exit /b 1
)
npm start
pause
'@
    Save-Text (Join-Path $InstallDir 'INICIAR_HAXUY_X4.bat') $startBat

    $notice = @'
BASE TÉCNICA Y LICENCIA
=======================
Este proyecto adapta HaxBall Room Script for Jakjus Real Soccer (JJRS), publicado en:
https://github.com/jakjus/jjrs

El proyecto fuente declara licencia MIT. Se conserva sin modificaciones el archivo LICENSE
incluido en el repositorio descargado, con su aviso de copyright y permiso requeridos.
La personalización cambia la configuración, la interfaz visible, los mensajes, el estadio
mostrado y el tamaño de equipos; no se presenta el código base como escrito íntegramente
por HAXUY. Esta nota y LICENSE son documentación del proyecto y no se muestran en la sala.
'@
    Save-Text (Join-Path $InstallDir 'ORIGEN_Y_LICENCIA.txt') $notice

    Write-Host ''
    Write-Host 'Instalando los componentes necesarios...' -ForegroundColor Cyan
    Push-Location $InstallDir
    try {
        & npm install --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw 'npm install terminó con error. Revisá Node/npm y volvé a ejecutar INICIAR_HAXUY_X4.bat.' }
    } finally { Pop-Location }

    Write-Host ''
    Write-Host 'HAXUY X4 se instaló correctamente.' -ForegroundColor Green
    Write-Host "Carpeta: $InstallDir" -ForegroundColor Gray
    Write-Host 'Abrí INICIAR_HAXUY_X4.bat para crear la sala.' -ForegroundColor Green
    Write-Host 'La licencia original quedó guardada en el archivo LICENSE.' -ForegroundColor Gray
}
catch {
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host 'No se borró la carpeta de trabajo del usuario.' -ForegroundColor Yellow
}
finally {
    if (Test-Path $TempDir) { Remove-Item $TempDir -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host ''
    Read-Host 'Presioná Enter para cerrar'
}
