# ProntoFix Android (Flutter)

Versión móvil nativa de **ProntoFix** para Android, 100% compatible con el servidor de señalización (`prontofix/server/index.js`) y la aplicación de escritorio (Windows / Linux / Web).

Desarrollada por [makotech.ch](https://makotech.ch)

---

## Características

- **Modo Visor (Controlar un PC desde Android):**
  - Conexión WebRTC P2P cifrada vía señalización Socket.IO (`https://prontofix.onrender.com` o servidor propio).
  - Control remoto táctil optimizado: toque = clic izquierdo, doble toque = doble clic, pulsación larga = clic derecho, arrastrar = mover/arrastrar, modo **Zoom/Pan** (hasta 4.5x), botón de **Clic derecho**, y **teclado virtual** con barra de teclas rápidas (`Esc`, `Tab`, `Ctrl`, `Alt`, `Win`, flechas, `Del`, `Enter`, scroll).
- **Modo Host (Compartir pantalla de Android):**
  - Captura de pantalla nativa (`MediaProjection`) con `ForegroundService` (`foregroundServiceType="mediaProjection"`, compatible con Android 10–15) para seguir transmitiendo al cambiar de aplicación.
  - Aprobación manual del operador (*Aceptar y compartir / Rechazar*).
  - **Control remoto táctil del Android (opcional):** servicio nativo `ProntoFixAccessibilityService` que permite al operador remoto hacer tap, arrastrar, hacer scroll y navegar (Atrás/Inicio/Recientes) si el usuario lo habilita en Ajustes de Accesibilidad.
- **Identidad Permanente Criptográfica (Android Keystore):**
  - Clave ECDSA P-256 generada y almacenada en `AndroidKeyStore`, firma `SHA256withECDSA` convertida a IEEE-P1363 (64 bytes) compatible con el reto *challenge-response* del servidor.
- **Chat Seguro y Transferencia de Archivos P2P:**
  - Comunicación directa por WebRTC DataChannel (archivos hasta 50 MB), guardado directo en `Downloads/ProntoFix/` y botón para compartir.
- **Libreta de Contactos (Compatible JSON v2 con Escritorio):**
  - Pestañas **Todos**, **Favoritos**, **Recientes** y **Papelera**, estado en línea, etiquetas, OS, búsqueda, importar y exportar JSON v2.
- **Integración TicketsFix (Deep Linking):**
  - Manejo de enlaces `prontofix://connect/<id>?ticket=<ref>` para rellenar automáticamente el ID del equipo y mostrar la referencia del ticket vinculado.
- **Multilingüe:** Español, English, Deutsch e Italiano (automático o manual).

---

## Estructura de carpetas

```text
/home/mako/code/ProntoFix/
├── prontofix/           # Versión escritorio (Electron) + Web + Servidor (Render)
└── ProntoFix_android/   # Versión Android (Flutter + Kotlin nativo)
```

---

## Comandos de compilación y pruebas

```bash
cd /home/mako/code/ProntoFix/ProntoFix_android

# Instalar dependencias
flutter pub get

# Análisis estático y pruebas unitarias
flutter analyze
flutter test

# Ejecutar en dispositivo o emulador Android conectado
flutter run

# Compilar APK debug / release
flutter build apk --debug
flutter build apk --release
```

El APK compilado queda en `build/app/outputs/flutter-apk/`.
