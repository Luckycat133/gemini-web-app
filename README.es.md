# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**Usa tu suscripción de Gemini Web dentro de Codex, Claude Code, OpenCode, Zed y Grok Build — en local sobre `127.0.0.1` y sin facturación de API oficial.**

**Gemini Web Studio** (`gemini-web-app`) es un centro de control nativo macOS 14+ Universal (Apple Silicon + Intel) en SwiftUI con aplicación de barra de menús, diseñado siguiendo la estética de `Gemini.app` (GM3v13 Claro y Oscuro). En una sola ventana ligera gestiona tu puerta de enlace local compatible con Anthropic y OpenAI / Responses (`gemini-web-gateway`), el servidor MCP (`gemini-web-mcp`) y el aprobador automático nativo — con configuración en 1 clic, métricas de TTFT y cola en vivo, caché de sesión fija, uso compartido en LAN, actualización de cookies de Chrome en 1 clic, guía de permisos en dos pasos, 6 idiomas y actualizaciones verificadas con SHA-256.

> [!NOTE]
> **Aviso no oficial y 100 % local:** Este ecosistema interactúa con la interfaz web de consumo de Gemini mediante tu propia sesión iniciada en `127.0.0.1`, sin telemetría. Es un proyecto comunitario no oficial sin afiliación con Google y puede estar sujeto a los Términos de Servicio de Google o a cambios aguas arriba; utiliza la API oficial de Gemini o Vertex AI para cargas de producción o que requieran cumplimiento de ToS.

<p align="center">
  <img alt="Gemini Web Studio Demo de 26 segundos" src="docs/assets/demo.webp" width="840">
</p>

| Modo Claro (Gemini.app Monocromo) | Modo Oscuro (GM3v13 Obsidiana + Aurora) | Conexión en 1 Clic (Codex · Claude · OpenCode · Zed) | Barra de menús |
| :---: | :---: | :---: | :---: |
| ![Modo Claro](docs/assets/studio-light.png) | ![Modo Oscuro](docs/assets/studio-dark.png) | ![Conexión en 1 Clic](docs/assets/studio-connect-dark.png) | <img alt="Menú nativo en barra superior (Oscuro)" src="docs/assets/studio-menubar-dark.png" width="210"> |

## Instala o actualiza en un solo comando (macOS 14+ Universal: Apple Silicon e Intel)

Instala con **Homebrew Cask**:

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

O descarga desde [**GitHub Releases (`.dmg` / `.zip` + `SHA256SUMS.txt`)**](https://github.com/Luckycat133/gemini-web-app/releases/latest), o instala/actualiza con verificación SHA-256 en un comando:

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

Tras instalarla, utiliza las **actualizaciones en caliente verificadas con SHA-256** desde **Ajustes y actualizaciones**.

## Conecta Claude Code / Codex / OpenCode en 10 segundos

Con `gemini-web-gateway` en ejecución desde Studio en `http://127.0.0.1:18090`:

```bash
# Apunta Claude Code a tu puerta de enlace local compatible con Anthropic
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude
```

También puedes conectar cualquier cliente compatible con OpenAI (Codex, OpenCode, Grok Build, Zed, Devin Desktop, Open WebUI) a `http://127.0.0.1:18090/v1`, o registrar `gemini-web-mcp` desde **Módulos** para usar Deep Research, generación/edición de imágenes Nano Banana 3 y búsqueda web directamente en tu IDE.

## Funciones principales

| Área | Qué ofrece |
| --- | --- |
| **Resumen y barra de menús** | Salud en vivo, prueba de conectividad en 1 clic, cuota, tasa de aciertos de caché fija, estimación de tokens y telemetría por modelo para **Gemini 4** (`Auto`, `Helium`, `Neon`, `Carbon`). |
| **Cola y concurrencia en vivo** | Ajuste sin reinicio mediante `PATCH /v1/gateway/config` para `max_concurrency` (`1..16`), `max_queue` y `queue_timeout_seconds`. |
| **Solicitudes y registros separados** | Vista dedicada de **Solicitudes** (solo metadatos) y **Registros** (`Puerta de enlace` / `Aprobador`) sin almacenar prompts ni cookies. |
| **Ciclo de vida modular (`api` / `mcp` / `approve`)** | Instalación y actualización con `uv tool`, inicio/parada, registro MCP y modo nativo alojado por Studio (`--run-approver`). |
| **Guía de permisos macOS en 2 pasos** | Barra acoplada bajo Ajustes del Sistema con seguimiento en vivo por `AXUIElement` para habilitar actualización silenciosa de cookies (`--once`). |
| **Diseño nativo y 6 idiomas** | Paletas GM3v13 Claro/Oscuro, idioma automático del sistema (`English`, `简体中文`, `繁體中文`, `日本語`, `한국어`, `Español`), inicio al iniciar sesión y actualizaciones SHA-256. |

## Compilar y probar desde el código fuente

Requisitos: macOS 14.0+ y Swift 6.0+.

```bash
swift test
./scripts/bundle_app.sh --install
```

## Privacidad y seguridad

- **Solo local:** Se comunica únicamente con tu puerta de enlace local (`127.0.0.1:18090`) y archivos locales de servicio.
- **Cero telemetría:** Sin analíticas, reportes de fallos ni rastreadores externos.
- **Sin registro de prompts ni cookies:** Nunca guarda ni muestra el contenido de prompts, respuestas ni valores brutos de cookies.

## Hoja de ruta y contribución

- **Hoja de ruta:** Consulta [`ROADMAP.md`](ROADMAP.md) para ver lo entregado en `v0.4.x` y los próximos hitos.
- **Contribuir:** Lee [`CONTRIBUTING.md`](CONTRIBUTING.md) antes de abrir un Pull Request.
- **Seguridad:** Nunca pegues cookies ni tokens `__Secure-*PSID` en issues; consulta [`SECURITY.md`](SECURITY.md) para reportes privados.
- **Preguntas y comunidad:** Únete a [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions).

## Licencia

Distribuido bajo GNU Affero General Public License v3.0 only ([`AGPL-3.0-only`](LICENSE)).
