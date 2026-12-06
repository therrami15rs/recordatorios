# Arquitectura y contrato técnico · Recordatorios 1.1.5

## Componentes y canales

```mermaid
flowchart LR
  U[Usuario] -->|crear, completar, editar, eliminar| UI[Interfaz Flutter]
  UI -->|métodos y observación de estado| C[Controlador]
  C --> M[Modelo y combinación de registros]
  C -->|lectura y escritura JSON| L[(Copia privada de cada equipo)]
  C -->|autorización| A[AuthGoogle]
  F[Servicio Android en segundo plano] -->|autorización silenciosa| A
  A -->|HTTPS OAuth 2.0| G[Google OAuth]
  C --> S[DriveSync]
  F --> S
  S <-->|HTTPS API Drive v3: listar, descargar, crear, subir| D[(Recordatorios App/recordatorios.json)]
  F -->|leer y guardar| L
  F -->|JSON reducido con próximos avisos| W[Widget Kotlin Android]
  C --> N[Notificaciones Android o Windows]
  F --> N
  T[Bandeja de Windows] -->|mantiene el proceso Dart activo| C
```

Cada dispositivo ejecuta su propia copia de las clases de Flutter. Los dispositivos se comunican de forma indirecta por el archivo de Google Drive. El proceso de Android lee sus preferencias sin la caché de la pantalla Flutter.

| Origen | Destino | Mecanismo y datos |
|---|---|---|
| Pantallas | Controlador | Llamadas Dart, ChangeNotifier y ListenableBuilder. |
| Controlador y servicio | AlmacenLocal | JSON en la carpeta de soporte de cada instalación. Un temporal se renombra al destino. |
| Windows | Google OAuth | Navegador, OAuth 2.0 con PKCE y callback de loopback. El cliente renueva el token y guarda credenciales con flutter_secure_storage. |
| Android | Google Play Services | Selector solo al conectar por acción del usuario. Se registra el correo que autoriza la app. El servicio intenta obtener acceso para esa cuenta sin abrir el selector. |
| DriveSync | Google Drive | Drive API v3 sobre HTTPS con bearer token y permiso drive.file. Busca carpeta y archivo por nombre y, tras combinar, guarda el JSON. |
| Flutter Android | Proveedor Kotlin | home_widget y preferencias privadas del widget. Envía título, fecha, repetición y marca de actualización. Kotlin calcula las próximas ocurrencias que muestra. |
| Flutter | Sistema de avisos | Android agenda alarmas mediante flutter_local_notifications. Windows comprueba cada 30 s los avisos vencidos del intervalo y muestra un aviso nativo. |

## Flujo del celular a Windows

1. El usuario guarda el recordatorio en Android. El controlador persiste en local, reprograma los avisos y solicita la sincronización.
2. Si puede obtener acceso a Drive, el cliente descarga el JSON disponible, combina por identificador y sube la lista resultante.
3. Windows sincroniza al iniciar el proceso y aproximadamente cada dos minutos. Cuando está en la bandeja, cerrar la ventana con la X mantiene el proceso. La opción **Iniciar con Windows** lo inicia al comenzar la sesión.
4. Windows combina y guarda su copia. El controlador actualiza las vistas existentes y el temporizador revisa los avisos.

## Flujo de Windows al widget Android

1. La edición en Windows se escribe en local y solicita sincronización.
2. Android intenta sincronizar aproximadamente cada dos minutos mientras el servicio esté activo. Guarda lo recibido y actualiza la información del widget. También reprograma los avisos.
3. Si hay fallos continuos durante diez minutos, el servicio hace un intento adicional sin abrir Google. Si falla también, emite un aviso y sigue reintentando. Si Drive rechaza un token por credenciales inválidas, intenta descartar el token almacenado por Google para que el siguiente ciclo solicite otro. Una revocación de consentimiento exige reconectar.
4. Android administra el servicio y muestra su indicador. Batería, red, permisos y **Forzar detención** condicionan cuándo puede ejecutarse.

## Contrato JSON

```json
{
  "version": 1,
  "recordatorios": [
    {
      "id": "c907e904-64d6-4ea0-a9fe-55496fdf081b",
      "titulo": "Pagar internet",
      "nota": "Ejemplo de desarrollo",
      "fecha": "2030-01-15T18:00:00.000",
      "repeticion": "ninguna",
      "completado": false,
      "borrado": false,
      "actualizado": "2030-01-10T21:00:00.000Z"
    }
  ]
}
```

La lista usa UUID, fecha como hora local y marca de modificación en UTC. Repeticiones admitidas: `ninguna`, `diaria` y `semanal`. La versión con `actualizado` más reciente gana por ID. Marcar como hecho y eliminar son operaciones distintas. Eliminar marca `borrado: true`, la interfaz y el widget excluyen la entrada y **Deshacer** crea una modificación que la restaura. El borrado se sincroniza igual que una edición.

## Límites y mantenimiento

- Dos clientes pueden escribir simultáneamente después de leer historiales distintos. La combinación no implementa una transacción ni un control de versiones del archivo en Drive.
- Las marcas eliminadas se purgan a los 60 días y una copia muy antigua puede reintroducir un elemento. Los relojes de los equipos influyen en la resolución de conflictos.
- El JSON local contiene títulos y notas en texto claro en la carpeta privada de soporte. El campo de fecha no conserva una zona horaria explícita. Para avisos, Android detecta la zona del dispositivo y usa la configurada como respaldo.
- Android intenta alarmas exactas si están permitidas y dispone de alarmas inexactas como alternativa. Windows requiere la sesión en ejecución para revisar los avisos. Algunos recordatorios creados muy cerca de su vencimiento pueden sincronizar después de la hora prevista.
- La compilación de Windows produce una carpeta completa. Para distribuir el APK, controla la firma y el cliente OAuth asociados. Mantén los tokens y las llaves fuera del repositorio.
- Para ampliar a macOS, Linux e iOS, primero define dependencias y autenticación por plataforma, modelo de hora/zonas, estrategia de entrega en segundo plano, y pruebas de cada plataforma. No hay proyectos nativos para ellas en este paquete.

## Pruebas operativas

| Prueba | Resultado esperado |
|---|---|
| Celular → Windows | Un recordatorio futuro aparece en Windows sin pulsar Sincronizar, con Windows activo en bandeja. |
| Windows → Android | El widget muestra el cambio sin abrir la pantalla, con el servicio activo y permisos concedidos. |
| Eliminar y deshacer | La fila desaparece de la interfaz y Deshacer la restaura. El otro equipo recibe las modificaciones al sincronizar. |
| Sin red | Se puede editar localmente. Tras restablecer la conexión se reconcilian los cambios. |
| OAuth revocado | Windows ofrece Conectar. Android reintenta sin abrir el selector y avisa si el fallo persiste. |
| Avisos | Programar con margen y comprobar la hora real, permisos, ajustes del sistema y comportamiento tras un reinicio. |

## Fuentes oficiales

- [Preparar Windows para Flutter](https://docs.flutter.dev/platform-integration/windows/setup)
- [OAuth para aplicaciones instaladas](https://developers.google.com/identity/protocols/oauth2/native-app)
- [Renovación de tokens y modo de prueba](https://developers.google.com/identity/protocols/oauth2)
- [Permisos de la API de Drive](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)
- [Configuración de Google Sign-In en Android](https://pub.dev/packages/google_sign_in_android)
- [Detención forzada y widgets en Android](https://developer.android.com/about/versions/15/behavior-changes-all)
