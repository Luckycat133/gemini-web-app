# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**Usa tu suscripción de Gemini Web dentro de Codex, Claude Code, OpenCode, Zed y Grok Build — en local sobre `127.0.0.1` y sin facturación de API oficial.**

**Gemini Web Studio** (`gemini-web-app`) es un centro de control nativo macOS 14+ Universal (Apple Silicon + Intel) en SwiftUI con aplicación de barra de menús, diseñado siguiendo la estética de `Gemini.app`. En una sola ventana ligera gestiona tu puerta de enlace local compatible con Anthropic y OpenAI / Responses (`gemini-web-gateway`), el servidor MCP (`gemini-web-mcp`) y el aprobador automático nativo — con configuración en 1 clic, telemetría de TTFT y cola en vivo, caché de sesión fija, uso compartido en LAN, actualización de cookies de Chrome en 1 clic, guía de permisos en dos pasos, barra de 6 idiomas y actualizaciones verificadas con SHA-256.

> [!NOTE]
> **Aviso no oficial y 100 % local:** Este ecosistema interactúa con la interfaz web de consumo de Gemini mediante tu propia sesión iniciada en `127.0.0.1`, sin telemetría. Es un proyecto comunitario no oficial sin afiliación con Google y puede estar sujeto a los Términos de Servicio de Google o a cambios aguas arriba; utiliza la API oficial de Gemini o Vertex AI para cargas de producción o que requieran cumplimiento de ToS.

### Recorrido de 26 segundos (Configuración en 1 clic · Streaming TTFT en vivo · Cola y barra de menús)

<p align="center">
  <img alt="Demo de Gemini Web Studio — Configuración en 1 clic para Codex/Claude Code/OpenCode/Zed, streaming TTFT en vivo, cola y barra de menús" src="docs/assets/demo.webp" width="840">
</p>

<p align="center">
</p>

| Modo Claro (Gemini.app Monocromo) | Modo Oscuro (GM3v13 Obsidiana + Aurora) | Conexión en 1 Clic (Codex · Claude · OpenCode · Zed) | Barra de menús |
| :---: | :---: | :---: | :---: |
</p>

| Modo Claro (Gemini.app Monocromo) | Modo Oscuro (GM3v13 Obsidiana + Aurora) | Conexión en 1 Clic (Codex · Claude · OpenCode · Zed) | Barra de menús |
| :---: | :---: | :---: | :---: |
| ![Modo Claro](docs/assets/studio-light.png) | ![Modo Oscuro](docs/assets/studio-dark.png) | ![Conexión en 1 Clic](docs/assets/studio-connect-dark.png) | <img alt="Menú nativo en barra superior (Oscuro)" src="docs/assets/studio-menubar-dark.png" width="210"> |

## ¿Por qué Gemini Web Studio?

| Capacidad | Gemini Web Studio (`v0.5.3`) | Scripts proxy sin procesar | API oficial de pago por uso |
| --- | :---: | :---: | :---: |
| **Facturación API** | **$0 (usa tu plan Gemini Web actual)** | $0 | Por token |
| **Configuración IDE en 1 clic (`.bak`)** | **Codex · Claude Code · OpenCode · Zed** | Edición manual JSON/TOML | Claves API manuales |
| **Protocolos compatibles** | **OpenAI `/v1/responses`, `/v1/chat/completions`, Anthropic `/v1/messages`, MCP** | Suele ser un solo endpoint | Específico del proveedor |
| **UI de TTFT, cola y caché en vivo** | **macOS SwiftUI nativo + barra de menús** | Solo logs de terminal | Consola en la nube |
| **Autorrecuperación (rechazo / herramientas)** | **Recuperación estructurada + reintentos** | Falla ante deriva de formato | Nativo |
| **Arquitectura macOS** | **Universal (Apple Silicon + Intel)** | Solo CLI | N/A |

## Instala o actualiza (macOS 14+ Universal: Apple Silicon e Intel)

Instala con **Homebrew Cask**:

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

O descarga directamente desde [**GitHub Releases (`.dmg` / `.zip` + `SHA256SUMS.txt`)**](https://github.com/Luckycat133/gemini-web-app/releases/latest), o instala/actualiza con verificación SHA-256 en un comando:

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

Tras instalarla, utiliza las **actualizaciones en caliente verificadas con SHA-256** desde **Ajustes y actualizaciones**.

## Conecta Codex / Claude Code / OpenCode / Zed en 10 segundos

Abre **Conectar apps** en Gemini Web Studio y haz clic en **Configurar en un clic** (respalda automáticamente en `.bak` y crea un proveedor aislado sin sobrescribir tus valores de GPT o API oficial).

También puedes conectar manualmente con variables de entorno:

```bash
# Claude Code (Anthropic Messages API)
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude

# Cualquier app compatible con OpenAI / Responses (Codex, OpenCode, Zed, Grok Build, Devin Desktop, Open WebUI)
# Base URL: http://127.0.0.1:18090/v1  |  API Key: local
```

## Funciones principales

| Área | Qué ofrece |
| --- | --- |
| **Resumen y barra de menús** | Estado en vivo, acceso directo a **Conectar apps**, autocomprobación (RTT + modelos listos), cuotas localizadas, tasa de aciertos de caché fija, estimación de tokens y telemetría **TTFT y latencia** por modelo para **Gemini 4** (`Auto`, `Helium`, `Neon`, `Carbon`). |
| **Conexión en 1 clic y LAN** | Autodetección y configuración de **Codex**, **Claude Code**, **OpenCode** y **Zed** (con `.bak`); filtros por plan (`Free` / `Plus` / `Pro` / `Ultra`); **Uso compartido en LAN** (`0.0.0.0` + clave API hex de 32 caracteres, clave opcional). |
| **Cola y concurrencia en vivo** | Ajuste sin reinicio mediante `PATCH /v1/gateway/config` para `max_concurrency` (`1..16`), `max_queue` y `queue_timeout_seconds`. |
| **Solicitudes y registros separados** | Vista dedicada de **Solicitudes** (**TTFT** en vivo, aciertos, herramientas, filtro de errores) y **Registros** (`Puerta de enlace` / `Aprobador`) con **Copiar diagnóstico** (sin secretos). |
| **Ciclo de vida modular (`api` / `mcp` / `approve`)** | Instalación y actualización con `uv tool`, inicio/parada, registro MCP selectivo por cliente (`Claude Code`, `Claude Desktop`, `Antigravity`, `Grok Build`, `Devin Desktop`) y aprobador nativo (`--run-approver`). |
| **Guía de permisos macOS en 2 pasos** | Barra acoplada `NSVisualEffectView` con seguimiento en vivo por `AXUIElement` para Privacidad y seguridad → Acceso total al disco y actualización silenciosa de cookies (`--once`). |
| **Diseño nativo y 6 idiomas** | Rediseño macOS sobrio y paletas GM3v13 Claro/Oscuro, barra de 6 idiomas (`System` / `EN` / `简体中文` / `繁體中文` / `日本語` / `한국어` / `Español`), reglas unificadas de autoaprobación Mac + Web, inicio al arrancar (`SMAppService`) y actualizaciones SHA-256. |

## Arquitectura del ecosistema

```text
                        +------------------------------------------+
                        |            gemini-web-core               |
                        |   Autenticación, transporte y cliente web |
                        +--------------------+---------------------+
                                             |
           +---------------------------------+---------------------------------+
           |                                 |                                 |
           v                                 v                                 v
+---------------------+         +-------------------------+        +-----------------------+
|  gemini-web-gateway |         |     gemini-web-mcp      |        | gemini-auto-approver  |
|  API HTTP local +   |         |   Servidor MCP para     |        |  Asistente de         |
|  Control Plane v1   |         |   IDEs y agentes        |        |  aprobación Mac/Web   |
|  (127.0.0.1:18090)  |         +-------------------------+        +-----------------------+
+----------+----------+
           |
           | API HTTP abierta del plano de control (docs/CONTROL_PLANE_SPEC.md)
           +------------------------------+------------------------------+
           |                              |                              |
           v                              v                              v
+---------------------+         +-------------------+          +-------------------+
|   gemini-web-app    |         | Clientes Windows  |          | Clientes Web /    |
| Gemini Web Studio   |         |  de la comunidad  |          |   TUI comunitarios|
| (macOS SwiftUI App) |         +-------------------+          +-------------------+
+---------------------+
```

- **`GeminiWebCoreKit`** (`Sources/GeminiWebCoreKit/`): Biblioteca Foundation pura (sin importaciones de SwiftUI).
- **`GeminiWebStudio`** (`Sources/GeminiWebStudio/`): App nativa macOS 14+ SwiftUI (`MenuBarExtra` + `WindowGroup` + modo `--once`).
- **Especificación abierta del plano de control** (`docs/CONTROL_PLANE_SPEC.md`): Contrato HTTP/JSON para `gemini-web-gateway` (`>= 0.1.9`).

## Inicio rápido

### Requisitos

- macOS 14.0 (Sonoma) o posterior
- Toolchain Swift 6.0+ (Xcode 16+ o Command Line Tools)
- `gemini-web-gateway` (`>= 0.1.9`) en `http://127.0.0.1:18090` (opcional para pruebas offline)

### Ejecutar pruebas unitarias

```bash
swift test
```

### Compilar e instalar el paquete `.app`

```bash
./scripts/bundle_app.sh --install
```

### Actualización de cookies sin interfaz (`--once`)

```bash
"$HOME/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio" --once
```

## Privacidad y seguridad

- **Solo local:** Se comunica únicamente con tu puerta de enlace local (`127.0.0.1:18090`) y archivos locales.
- **Cero telemetría:** Sin analíticas, reportes de fallos ni rastreadores externos.
- **Sin registro de prompts ni cookies:** Nunca guarda ni muestra prompts, respuestas ni cookies sin procesar.

## Hoja de ruta y contribución

- **Hoja de ruta:** [`ROADMAP.md`](ROADMAP.md).
- **Contribuir:** [`CONTRIBUTING.md`](CONTRIBUTING.md).
- **Seguridad:** [`SECURITY.md`](SECURITY.md).
- **Comunidad:** [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions).

## Preguntas frecuentes (FAQ)

- **¿Cómo conectar Claude Code, Codex, OpenCode o Zed?** Instala con Homebrew (`brew install --cask luckycat133/tap/gemini-web-studio`), abre **Conectar apps** y haz clic en **Configurar en un clic**.
- **¿Soporta Macs Intel?** Sí, desde `v0.4.5` incluye binario Universal (`arm64` + `x86_64`).
- **¿Qué planes de Gemini admite?** Detecta `Free`, `Plus`, `Pro` y `Ultra` vía `/health`.
- **¿Puedo compartir por LAN?** Activa **Uso compartido en LAN** en **Conectar apps** (`0.0.0.0` + clave API hex de 32 caracteres).
- **¿Está afiliado a Google?** No, es un proyecto comunitario no oficial.

## Licencia

GNU Affero General Public License v3.0 only ([`AGPL-3.0-only`](LICENSE)).
