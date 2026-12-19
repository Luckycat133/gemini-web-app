import Foundation

/// Full 6-language localization catalog for Gemini Web Studio (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`).
/// English (`en`) and Simplified Chinese (`zh-Hans`) are supplied directly at call sites; this catalog
/// supplies idiomatic Traditional Chinese (`zh-Hant`), Japanese (`ja`), Korean (`ko`), and Spanish (`es`)
/// for both static strings and interpolated runtime templates.
public enum StudioLocalizationCatalog {
    public struct Entry: Sendable, Equatable {
        public let zhHant: String
        public let ja: String
        public let ko: String
        public let es: String

        public init(zhHant: String, ja: String, ko: String, es: String) {
            self.zhHant = zhHant
            self.ja = ja
            self.ko = ko
            self.es = es
        }

        public func value(for language: ResolvedStudioLanguage) -> String? {
            switch language {
            case .zhHant: return zhHant
            case .ja: return ja
            case .ko: return ko
            case .es: return es
            case .en, .zhHans: return nil
            }
        }
    }

    public struct PatternEntry: Sendable {
        public let regex: String
        public let zhHant: String
        public let ja: String
        public let ko: String
        public let es: String

        public init(_ regex: String, zhHant: String, ja: String, ko: String, es: String) {
            self.regex = regex
            self.zhHant = zhHant
            self.ja = ja
            self.ko = ko
            self.es = es
        }

        public func template(for language: ResolvedStudioLanguage) -> String? {
            switch language {
            case .zhHant: return zhHant
            case .ja: return ja
            case .ko: return ko
            case .es: return es
            case .en, .zhHans: return nil
            }
        }
    }

    public static func translate(_ english: String, to language: ResolvedStudioLanguage) -> String {
        guard language != .en, language != .zhHans else { return english }
        if let entry = exactTranslations[english], let localized = entry.value(for: language) {
            return localized
        }
        let fullRange = NSRange(english.startIndex..., in: english)
        for compiled in compiledPatterns {
            guard let template = compiled.entry.template(for: language),
                  compiled.regex.firstMatch(in: english, range: fullRange) != nil
            else { continue }
            return compiled.regex.stringByReplacingMatches(
                in: english,
                range: fullRange,
                withTemplate: template
            )
        }
        return english
    }

    private struct CompiledPattern: @unchecked Sendable {
        let regex: NSRegularExpression
        let entry: PatternEntry
    }

    private static let compiledPatterns: [CompiledPattern] = patternTranslations.compactMap { entry in
        guard let regex = try? NSRegularExpression(pattern: entry.regex) else { return nil }
        return CompiledPattern(regex: regex, entry: entry)
    }

    public static let exactTranslations: [String: Entry] = [
        "/v1/messages (retry)": Entry(
            zhHant: "/v1/messages（重試）",
            ja: "/v1/messages（再試行）",
            ko: "/v1/messages (재시도)",
            es: "/v1/messages (reintento)"
        ),
        "0 = unlimited wait": Entry(
            zhHant: "0 = 不限等待時間",
            ja: "0 = 無制限に待機",
            ko: "0 = 무제한 대기",
            es: "0 = espera ilimitada"
        ),
        "1. Persistent Code Signing": Entry(
            zhHant: "1. 持久化程式碼簽章",
            ja: "1. 永続コード署名",
            ko: "1. 영구 코드 서명",
            es: "1. Firma de código persistente"
        ),
        "100% local, zero telemetry — session cookies and requests stay on 127.0.0.1.": Entry(
            zhHant: "100% 本機執行、零遙測上傳 —— 工作階段 Cookie 與請求僅留在 127.0.0.1 本機。",
            ja: "100% ローカル動作・テレメトリなし — セッション Cookie とリクエストは 127.0.0.1 内に留まります。",
            ko: "100% 로컬 실행, 원격 측정 없음 — 세션 쿠키와 요청은 127.0.0.1에만 유지됩니다.",
            es: "100 % local y sin telemetría: las cookies de sesión y las solicitudes permanecen en 127.0.0.1."
        ),
        "2. Accessibility (System & App Protection)": Entry(
            zhHant: "2. 輔助使用（系統與 App 保護覆蓋）",
            ja: "2. アクセシビリティ（システムとアプリの保護）",
            ko: "2. 손쉬운 사용(시스템 및 앱 보호)",
            es: "2. Accesibilidad (protección del sistema y apps)"
        ),
        "3. Full Disk Access": Entry(
            zhHant: "3. 完全磁碟取用權",
            ja: "3. フルディスクアクセス",
            ko: "3. 전체 디스크 접근 권한",
            es: "3. Acceso total al disco"
        ),
        "4. Auto-Approver Host Mode": Entry(
            zhHant: "4. 自動核准託管模式",
            ja: "4. 自動承認ホストモード",
            ko: "4. 자동 승인 호스트 모드",
            es: "4. Modo de host del aprobador automático"
        ),
        "5. Gemini.app Process": Entry(
            zhHant: "5. Gemini.app 執行狀態",
            ja: "5. Gemini.app プロセス",
            ko: "5. Gemini.app 프로세스",
            es: "5. Proceso de Gemini.app"
        ),
        "5h Window": Entry(
            zhHant: "5 小時視窗",
            ja: "5時間枠",
            ko: "5시간 구간",
            es: "Ventana de 5 h"
        ),
        "AI Credits": Entry(
            zhHant: "AI 點數",
            ja: "AI クレジット",
            ko: "AI 크레딧",
            es: "Créditos de IA"
        ),
        "API Gateway": Entry(
            zhHant: "API 閘道",
            ja: "API ゲートウェイ",
            ko: "API 게이트웨이",
            es: "Puerta de enlace API"
        ),
        "API Key": Entry(
            zhHant: "API 金鑰",
            ja: "API キー",
            ko: "API 키",
            es: "Clave de API"
        ),
        "Accessibility Backend": Entry(
            zhHant: "輔助使用後端",
            ja: "アクセシビリティバックエンド",
            ko: "손쉬운 사용 백엔드",
            es: "Motor de Accesibilidad"
        ),
        "Accessibility granted — auto-approver switched to Native Studio Host (no cua-driver needed).": Entry(
            zhHant: "輔助使用已授權 — 後台自動核准已自動切換為 Studio 原生託管模式（無需 cua-driver）。",
            ja: "アクセシビリティが許可されました — 自動承認をネイティブ Studio ホストへ切り替えました（cua-driver 不要）。",
            ko: "손쉬운 사용 권한이 허용되었습니다 — 자동 승인기가 네이티브 Studio 호스트로 전환되었습니다(cua-driver 불필요).",
            es: "Accesibilidad concedida: el aprobador automático cambió al host nativo de Studio (sin cua-driver)."
        ),
        "Account Quota": Entry(
            zhHant: "帳號配額",
            ja: "アカウントクォータ",
            ko: "계정 할당량",
            es: "Cuota de la cuenta"
        ),
        "Active": Entry(
            zhHant: "執行中",
            ja: "稼働中",
            ko: "활성",
            es: "Activo"
        ),
        "Active Model Cooldowns": Entry(
            zhHant: "模型冷卻中",
            ja: "モデルクールダウン中",
            ko: "활성 모델 쿨다운",
            es: "Enfriamientos activos de modelos"
        ),
        "Ad-hoc Signed (Permissions Reset on Update)": Entry(
            zhHant: "臨時簽章（更新後權限會重設）",
            ja: "アドホック署名（更新時に権限がリセットされます）",
            ko: "임시 서명(업데이트 시 권한 초기화)",
            es: "Firma ad-hoc (los permisos se restablecen al actualizar)"
        ),
        "Ad-hoc signed — configure a local persistent certificate in Settings & Updates.": Entry(
            zhHant: "目前為臨時簽章 — 請前往「設定與更新」設定本機持久化憑證。",
            ja: "アドホック署名です —「設定とアップデート」でローカル永続証明書を設定してください。",
            ko: "임시 서명 상태입니다 — 설정 및 업데이트에서 로컬 영구 인증서를 구성하세요.",
            es: "Firmado ad-hoc: configura un certificado local persistente en Ajustes y actualizaciones."
        ),
        "Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, or Cursor):": Entry(
            zhHant: "將以下片段加入您的 MCP 用戶端設定中（Claude Code、Claude Desktop、Antigravity 或 Cursor）：",
            ja: "以下のブロックを MCP クライアント設定（Claude Code、Claude Desktop、Antigravity、Cursor）に追加してください：",
            ko: "다음 블록을 MCP 클라이언트 설정(Claude Code, Claude Desktop, Antigravity 또는 Cursor)에 추가하세요:",
            es: "Añade este bloque a la configuración de tu cliente MCP (Claude Code, Claude Desktop, Antigravity o Cursor):"
        ),
        "All Granted": Entry(
            zhHant: "權限已就緒",
            ja: "すべて許可済み",
            ko: "모두 허용됨",
            es: "Todo concedido"
        ),
        "All Levels": Entry(
            zhHant: "全部層級",
            ja: "すべて",
            ko: "전체 수준",
            es: "Todos los niveles"
        ),
        "All Models": Entry(
            zhHant: "全部模型",
            ja: "全モデル",
            ko: "모든 모델",
            es: "Todos los modelos"
        ),
        "All Status": Entry(
            zhHant: "全部狀態",
            ja: "全ステータス",
            ko: "모든 상태",
            es: "Todos los estados"
        ),
        "Allow Cards Inside Delete-Labeled Groups": Entry(
            zhHant: "允許刪除類分組中的卡片",
            ja: "削除ラベル付きグループ内のカードを許可",
            ko: "삭제 레이블 그룹 내 카드 허용",
            es: "Permitir tarjetas en grupos con etiqueta de eliminación"
        ),
        "Anthropic & OpenAI local gateway with real-time queue control, module orchestration, and one-click hot updates.": Entry(
            zhHant: "本機 Anthropic 與 OpenAI 相容閘道，支援即時佇列排程、模組編排與一鍵熱更新。",
            ja: "リアルタイムキュー制御・モジュール管理・ワンクリックホット更新を備えたローカル Anthropic / OpenAI 互換ゲートウェイ。",
            ko: "실시간 큐 제어, 모듈 관리 및 원클릭 핫 업데이트를 지원하는 로컬 Anthropic/OpenAI 호환 게이트웨이.",
            es: "Puerta de enlace local compatible con Anthropic y OpenAI con control de cola en tiempo real, módulos y actualizaciones en caliente."
        ),
        "Appearance & Language": Entry(
            zhHant: "外觀與語言",
            ja: "外観と言語",
            ko: "화면 모양 및 언어",
            es: "Apariencia e idioma"
        ),
        "Appearance and language, gateway control-plane connection, GitHub Releases hot updates, and login startup.": Entry(
            zhHant: "外觀與介面語言、閘道控制平面連線、GitHub Releases 熱更新與開機啟動。",
            ja: "外観と言語、ゲートウェイ接続、GitHub Releases ホット更新、ログイン時起動の設定。",
            ko: "화면 모양 및 언어, 게이트웨이 제어 평면 연결, GitHub Releases 핫 업데이트, 로그인 시 시작.",
            es: "Apariencia e idioma, conexión del plano de control, actualizaciones desde GitHub Releases e inicio de sesión."
        ),
        "Applies across sidebar, menu bar popover, and permission guide": Entry(
            zhHant: "套用於側邊欄、選單列彈出面板與權限引導提示",
            ja: "サイドバー、メニューバー、権限ガイド全体に適用されます",
            ko: "사이드바, 메뉴 막대 팝오버 및 권한 가이드에 적용됩니다",
            es: "Se aplica a la barra lateral, al menú superior y a la guía de permisos"
        ),
        "Apply Live": Entry(
            zhHant: "即時套用",
            ja: "即時適用",
            ko: "실시간 적용",
            es: "Aplicar en vivo"
        ),
        "Applying action…": Entry(
            zhHant: "正在執行操作…",
            ja: "処理を実行中…",
            ko: "작업 적용 중…",
            es: "Aplicando acción…"
        ),
        "Approve All Confirmation Buttons (Multilingual)": Entry(
            zhHant: "核准所有確認按鈕（多語言）",
            ja: "すべての確認ボタンを承認（多言語対応）",
            ko: "모든 확인 버튼 승인(다국어)",
            es: "Aprobar todos los botones de confirmación (multilingüe)"
        ),
        "Approve macOS permissions for native auto-approval & cookie refresh": Entry(
            zhHant: "完成 macOS 權限授權以啟用原生自動核准與無感 Cookie 重新整理",
            ja: "ネイティブ自動承認と Cookie 更新のために macOS 権限を許可してください",
            ko: "네이티브 자동 승인 및 쿠키 새로고침을 위해 macOS 권한을 허용하세요",
            es: "Concede permisos de macOS para la aprobación automática nativa y la actualización de cookies"
        ),
        "Approver": Entry(
            zhHant: "核准器日誌",
            ja: "承認ログ",
            ko: "승인기",
            es: "Aprobador"
        ),
        "Auth & Access": Entry(
            zhHant: "授權與憑證",
            ja: "認証とアクセス",
            ko: "인증 및 권한",
            es: "Acceso y permisos"
        ),
        "Auto": Entry(
            zhHant: "自動",
            ja: "自動",
            ko: "자동",
            es: "Automático"
        ),
        "Auto (Native when trusted, else cua-driver)": Entry(
            zhHant: "自動（已授權時使用原生，否則使用 cua-driver）",
            ja: "自動（許可時はネイティブ、未許可時は cua-driver）",
            ko: "자동(신뢰 시 네이티브, 그 외 cua-driver)",
            es: "Automático (nativo si está autorizado; si no, cua-driver)"
        ),
        "Auto-Approver": Entry(
            zhHant: "自動核准器",
            ja: "自動承認",
            ko: "자동 승인기",
            es: "Aprobador automático"
        ),
        "Auto-Approver switched to native Studio host mode (backend=native, no cua-driver required).": Entry(
            zhHant: "自動核准器已切換至 Studio 原生託管模式（backend=native，無需 cua-driver）。",
            ja: "自動承認を Studio ネイティブホストモードに切り替えました（backend=native、cua-driver 不要）。",
            ko: "자동 승인기가 Studio 네이티브 호스트 모드로 전환되었습니다(backend=native, cua-driver 불필요).",
            es: "El aprobador automático cambió al modo de host nativo de Studio (backend=native, sin cua-driver)."
        ),
        "Auto-approves browser/sandbox Task confirmation cards on gemini.google.com while isolating Mac-attached chats.": Entry(
            zhHant: "自動核准 gemini.google.com 瀏覽器/沙箱任務確認卡片，同時隔離綁定至 Mac 的對話。",
            ja: "Mac 接続チャットを分離しつつ、gemini.google.com のブラウザ／サンドボックス確認カードを自動承認します。",
            ko: "Mac 연결 대화를 격리하면서 gemini.google.com의 브라우저/샌드박스 작업 확인 카드를 자동 승인합니다.",
            es: "Aprueba automáticamente las tarjetas de confirmación de tareas web/sandbox en gemini.google.com aislando los chats vinculados al Mac."
        ),
        "Automatic retries briefly paused after upstream rate limits": Entry(
            zhHant: "觸發上游限流後已短暫暫停自動重試",
            ja: "上流のレート制限により自動再試行を一時停止中",
            ko: "업스트림 속도 제한으로 자동 재시도가 잠시 일시 중지됨",
            es: "Reintentos automáticos en pausa breve tras límites de frecuencia"
        ),
        "Available": Entry(
            zhHant: "可用",
            ja: "利用可能",
            ko: "사용 가능",
            es: "Disponible"
        ),
        "Avg Latency": Entry(
            zhHant: "平均延遲",
            ja: "平均レイテンシ",
            ko: "평균 지연",
            es: "Latencia media"
        ),
        "Back to Gemini Web Studio": Entry(
            zhHant: "返回 Gemini Web Studio",
            ja: "Gemini Web Studio に戻る",
            ko: "Gemini Web Studio로 돌아가기",
            es: "Volver a Gemini Web Studio"
        ),
        "Background confirmation card watcher for Gemini.app": Entry(
            zhHant: "背景監聽 Gemini.app 任務確認卡片",
            ja: "Gemini.app の確認カードをバックグラウンド監視",
            ko: "Gemini.app 확인 카드 백그라운드 감시",
            es: "Monitor en segundo plano de tarjetas de confirmación de Gemini.app"
        ),
        "Before You Start (Shown Once)": Entry(
            zhHant: "使用前須知（僅顯示一次）",
            ja: "ご利用前のご案内（初回のみ表示）",
            ko: "시작 전 안내(1회만 표시)",
            es: "Antes de empezar (se muestra una vez)"
        ),
        "Binary not found in ~/.local/bin": Entry(
            zhHant: "未在 ~/.local/bin 中找到執行檔",
            ja: "~/.local/bin にバイナリが見つかりません",
            ko: "~/.local/bin에서 실행 파일을 찾을 수 없음",
            es: "No se encontró el binario en ~/.local/bin"
        ),
        "Binary ready — click Install Service to enable background LaunchAgent": Entry(
            zhHant: "執行檔已就緒 — 點擊「安裝服務」啟用背景 LaunchAgent",
            ja: "バイナリ準備完了 —「サービスをインストール」でバックグラウンド LaunchAgent を有効化できます",
            ko: "실행 파일 준비됨 — 서비스 설치를 클릭하여 백그라운드 LaunchAgent를 활성화하세요",
            es: "Binario listo: haz clic en Instalar servicio para activar el LaunchAgent en segundo plano"
        ),
        "Browser cookies refreshed (cache freshness could not be verified).": Entry(
            zhHant: "瀏覽器 Cookie 已重新整理（無法驗證快取更新時間戳記）。",
            ja: "ブラウザ Cookie を更新しました（キャッシュの鮮度は検証できませんでした）。",
            ko: "브라우저 쿠키를 새로고침했습니다(캐시 최신 상태는 확인하지 못함).",
            es: "Cookies del navegador actualizadas (no se pudo verificar la vigencia de la caché)."
        ),
        "Browser cookies refreshed and verified.": Entry(
            zhHant: "瀏覽器 Cookie 已重新整理並驗證通過。",
            ja: "ブラウザ Cookie を更新して検証しました。",
            ko: "브라우저 쿠키를 새로고침하고 검증했습니다.",
            es: "Cookies del navegador actualizadas y verificadas."
        ),
        "Cancel": Entry(
            zhHant: "取消",
            ja: "キャンセル",
            ko: "취소",
            es: "Cancelar"
        ),
        "Changes apply live without dropping active streams.": Entry(
            zhHant: "變更立即生效，不會中斷進行中的串流請求。",
            ja: "アクティブなストリームを切断せずに即時適用されます。",
            ko: "활성 스트림을 끊지 않고 변경 사항이 즉시 적용됩니다.",
            es: "Los cambios se aplican al instante sin interrumpir los flujos activos."
        ),
        "Check Updates": Entry(
            zhHant: "檢查更新",
            ja: "更新を確認",
            ko: "업데이트 확인",
            es: "Buscar actualizaciones"
        ),
        "Check for Updates…": Entry(
            zhHant: "檢查更新…",
            ja: "アップデートを確認…",
            ko: "업데이트 확인…",
            es: "Buscar actualizaciones…"
        ),
        "Checks GitHub Releases first and falls back to source rebuilds when no release binary is published yet.": Entry(
            zhHant: "優先檢查 GitHub Releases，若尚未發佈預編譯版本則改回從原始碼重建。",
            ja: "まず GitHub Releases を確認し、リリースバイナリがない場合はソースからの再ビルドにフォールバックします。",
            ko: "먼저 GitHub Releases를 확인하고 배포 바이너리가 없으면 소스 재빌드로 대체합니다.",
            es: "Comprueba primero GitHub Releases y recurre a compilar desde el código si aún no hay binario publicado."
        ),
        "Chrome Default/Cookies is directly readable via Keychain Safe Storage.": Entry(
            zhHant: "可透過鑰匙圈安全儲存直接讀取 Chrome Default/Cookies。",
            ja: "キーチェーン経由で Chrome Default/Cookies を直接読み取れます。",
            ko: "키체인 안전 저장소를 통해 Chrome Default/Cookies를 직접 읽을 수 있습니다.",
            es: "Se puede leer directamente Chrome Default/Cookies mediante Keychain Safe Storage."
        ),
        "Chrome Profile Read Access": Entry(
            zhHant: "Chrome 設定檔讀取權限",
            ja: "Chrome プロファイル読み取り権限",
            ko: "Chrome 프로필 읽기 권한",
            es: "Acceso de lectura al perfil de Chrome"
        ),
        "Chrome Session Cookies": Entry(
            zhHant: "Chrome 工作階段 Cookie 憑證",
            ja: "Chrome セッション Cookie",
            ko: "Chrome 세션 쿠키",
            es: "Cookies de sesión de Chrome"
        ),
        "Clear search": Entry(
            zhHant: "清除搜尋內容",
            ja: "検索をクリア",
            ko: "검색 지우기",
            es: "Borrar búsqueda"
        ),
        "Client Uninitialized": Entry(
            zhHant: "上游用戶端未初始化",
            ja: "クライアント未初期化",
            ko: "클라이언트 초기화 안 됨",
            es: "Cliente sin inicializar"
        ),
        "Close": Entry(
            zhHant: "關閉",
            ja: "閉じる",
            ko: "닫기",
            es: "Cerrar"
        ),
        "Code": Entry(
            zhHant: "錯誤碼",
            ja: "コード",
            ko: "코드",
            es: "Código"
        ),
        "Concurrency": Entry(
            zhHant: "並行與佇列",
            ja: "同時実行",
            ko: "동시성",
            es: "Concurrencia"
        ),
        "Concurrency & Queue Policy": Entry(
            zhHant: "並行與佇列原則",
            ja: "同時実行とキューポリシー",
            ko: "동시성 및 큐 정책",
            es: "Política de concurrencia y cola"
        ),
        "Configure Gemini Web Studio to launch automatically when you sign in.": Entry(
            zhHant: "設定 Gemini Web Studio 在登入 macOS 時自動啟動。",
            ja: "macOS ログイン時に Gemini Web Studio を自動起動するよう設定します。",
            ko: "macOS 로그인 시 Gemini Web Studio가 자동으로 시작되도록 설정합니다.",
            es: "Configura Gemini Web Studio para que se inicie automáticamente al iniciar sesión."
        ),
        "Configure Rules": Entry(
            zhHant: "設定規則",
            ja: "ルールを設定",
            ko: "규칙 구성",
            es: "Configurar reglas"
        ),
        "Connect Studio to the local 127.0.0.1 gateway or a remote reverse-proxied instance.": Entry(
            zhHant: "連線至本機 127.0.0.1 閘道或遠端反向代理實例。",
            ja: "ローカル 127.0.0.1 ゲートウェイまたはリモートの逆プロキシに接続します。",
            ko: "로컬 127.0.0.1 게이트웨이 또는 원격 리버스 프록시 인스턴스에 연결합니다.",
            es: "Conecta Studio a la puerta de enlace local 127.0.0.1 o a una instancia remota tras proxy inverso."
        ),
        "Connected": Entry(
            zhHant: "已連線",
            ja: "接続済み",
            ko: "연결됨",
            es: "Conectado"
        ),
        "Control Plane & API Endpoint": Entry(
            zhHant: "控制平面與 API 端點",
            ja: "コントロールプレーン & API エンドポイント",
            ko: "제어 평면 및 API 엔드포인트",
            es: "Plano de control y endpoint API"
        ),
        "Cookies": Entry(
            zhHant: "重新整理 Cookie",
            ja: "Cookie 更新",
            ko: "쿠키 새로고침",
            es: "Cookies"
        ),
        "Copied": Entry(
            zhHant: "已複製",
            ja: "コピー済み",
            ko: "복사됨",
            es: "Copiado"
        ),
        "Copied Command": Entry(
            zhHant: "已複製指令",
            ja: "コマンドをコピー済み",
            ko: "명령 복사됨",
            es: "Comando copiado"
        ),
        "Copy": Entry(
            zhHant: "複製",
            ja: "コピー",
            ko: "복사",
            es: "Copiar"
        ),
        "Copy JSON": Entry(
            zhHant: "複製 JSON",
            ja: "JSON をコピー",
            ko: "JSON 복사",
            es: "Copiar JSON"
        ),
        "Copy Signing Setup Command": Entry(
            zhHant: "複製簽章設定指令",
            ja: "署名設定コマンドをコピー",
            ko: "서명 설정 명령 복사",
            es: "Copiar comando de firma"
        ),
        "Copy URL": Entry(
            zhHant: "複製網址",
            ja: "URL をコピー",
            ko: "URL 복사",
            es: "Copiar URL"
        ),
        "Copy raw log line": Entry(
            zhHant: "複製原始日誌列",
            ja: "元のログ行をコピー",
            ko: "원본 로그 줄 복사",
            es: "Copiar línea de registro"
        ),
        "DEBUG": Entry(
            zhHant: "除錯",
            ja: "デバッグ",
            ko: "디버그",
            es: "DEPURACIÓN"
        ),
        "Dark": Entry(
            zhHant: "深色",
            ja: "ダーク",
            ko: "다크",
            es: "Oscuro"
        ),
        "Degraded": Entry(
            zhHant: "閘道降級",
            ja: "低下",
            ko: "저하됨",
            es: "Degradado"
        ),
        "Detected": Entry(
            zhHant: "已偵測",
            ja: "検出済み",
            ko: "감지됨",
            es: "Detectado"
        ),
        "Downloads signed GitHub Releases (SHA-256 verified) and swaps the app in seconds — no Xcode build required.": Entry(
            zhHant: "從 GitHub Releases 下載已簽章版本（SHA-256 驗證）並秒級熱替換，無需重新編譯。",
            ja: "署名済み GitHub Releases（SHA-256 検証済み）をダウンロードして数秒で入れ替えます（Xcode ビルド不要）。",
            ko: "서명된 GitHub Releases(SHA-256 검증)를 다운로드하여 Xcode 빌드 없이 몇 초 만에 교체합니다.",
            es: "Descarga versiones firmadas de GitHub Releases (verificadas con SHA-256) y actualiza en segundos sin Xcode."
        ),
        "Drag up into list": Entry(
            zhHant: "向上拖入清單",
            ja: "上のリストへドラッグ",
            ko: "위 목록으로 드래그",
            es: "Arrastra arriba a la lista"
        ),
        "ERR": Entry(
            zhHant: "錯誤",
            ja: "エラー",
            ko: "오류",
            es: "ERR"
        ),
        "ERROR": Entry(
            zhHant: "錯誤",
            ja: "エラー",
            ko: "오류",
            es: "ERROR"
        ),
        "Enable Web Task Auto-Approval": Entry(
            zhHant: "啟用網頁任務自動核准",
            ja: "Web タスク自動承認を有効化",
            ko: "웹 작업 자동 승인 활성화",
            es: "Activar aprobación automática de tareas web"
        ),
        "Enabled (Idle)": Entry(
            zhHant: "已啟用（閒置）",
            ja: "有効（待機中）",
            ko: "활성화됨(유휴)",
            es: "Activado (inactivo)"
        ),
        "Enter a valid number between 0 and 3600": Entry(
            zhHant: "請輸入 0 到 3600 之間的有效數字",
            ja: "0〜3600 の有効な数値を入力してください",
            ko: "0에서 3600 사이의 유효한 숫자를 입력하세요",
            es: "Introduce un número válido entre 0 y 3600"
        ),
        "Error": Entry(
            zhHant: "錯誤",
            ja: "エラー",
            ko: "오류",
            es: "Error"
        ),
        "External CLI / cua-driver fallback — switch to Native Studio Host after granting Accessibility.": Entry(
            zhHant: "外部 CLI / cua-driver 回退模式 — 授權輔助使用後即可切換至 Studio 原生託管。",
            ja: "外部 CLI / cua-driver フォールバック — アクセシビリティ許可後に Studio ネイティブホストへ切り替えできます。",
            ko: "외부 CLI / cua-driver 대체 모드 — 손쉬운 사용 허용 후 네이티브 Studio 호스트로 전환할 수 있습니다.",
            es: "Modo CLI externo / cua-driver: cambia al host nativo de Studio tras conceder Accesibilidad."
        ),
        "Filter to failed or refused requests": Entry(
            zhHant: "僅篩選失敗或遭拒的請求",
            ja: "失敗または拒否されたリクエストのみ表示",
            ko: "실패하거나 거부된 요청만 필터링",
            es: "Filtrar solo solicitudes fallidas o rechazadas"
        ),
        "Filter to warnings, refusal retries, and errors": Entry(
            zhHant: "僅篩選警告、拒絕重試與錯誤日誌",
            ja: "警告・拒否再試行・エラーログのみ表示",
            ko: "경고, 거부 재시도 및 오류 로그만 필터링",
            es: "Filtrar solo advertencias, reintentos por rechazo y errores"
        ),
        "Follow System": Entry(
            zhHant: "跟隨系統",
            ja: "システムに従う",
            ko: "시스템 설정 따름",
            es: "Seguir al sistema"
        ),
        "Follows macOS system appearance by default": Entry(
            zhHant: "預設跟隨 macOS 系統外觀",
            ja: "デフォルトで macOS の外観設定に従います",
            ko: "기본적으로 macOS 시스템 화면 모양을 따릅니다",
            es: "Sigue la apariencia del sistema macOS por defecto"
        ),
        "Full Disk Access granted — background Chrome cookie refresh is ready.": Entry(
            zhHant: "完全磁碟取用權已授權 — 背景 Chrome Cookie 重新整理已就緒。",
            ja: "フルディスクアクセスが許可されました — バックグラウンドでの Chrome Cookie 更新が可能です。",
            ko: "전체 디스크 접근 권한이 허용되었습니다 — 백그라운드 Chrome 쿠키 새로고침이 준비되었습니다.",
            es: "Acceso total al disco concedido: la actualización en segundo plano de cookies de Chrome está lista."
        ),
        "Gateway": Entry(
            zhHant: "閘道日誌",
            ja: "ゲートウェイ",
            ko: "게이트웨이",
            es: "Puerta de enlace"
        ),
        "Gateway Connection": Entry(
            zhHant: "閘道連線",
            ja: "ゲートウェイ接続",
            ko: "게이트웨이 연결",
            es: "Conexión de puerta de enlace"
        ),
        "Gateway Health Attention": Entry(
            zhHant: "閘道健康警示",
            ja: "ゲートウェイ状態に注意",
            ko: "게이트웨이 상태 주의",
            es: "Atención en la salud de la puerta de enlace"
        ),
        "Gateway Needs Attention": Entry(
            zhHant: "閘道需要關注",
            ja: "ゲートウェイの確認が必要",
            ko: "게이트웨이 확인 필요",
            es: "La puerta de enlace requiere atención"
        ),
        "Gateway Offline": Entry(
            zhHant: "閘道離線",
            ja: "ゲートウェイ オフライン",
            ko: "게이트웨이 오프라인",
            es: "Puerta de enlace desconectada"
        ),
        "Gateway URL": Entry(
            zhHant: "閘道網址",
            ja: "ゲートウェイ URL",
            ko: "게이트웨이 URL",
            es: "URL de puerta de enlace"
        ),
        "Gateway degraded": Entry(
            zhHant: "閘道狀態降級",
            ja: "ゲートウェイ低下",
            ko: "게이트웨이 저하",
            es: "Puerta de enlace degradada"
        ),
        "Gateway reported degraded health": Entry(
            zhHant: "閘道回報健康狀態降級",
            ja: "ゲートウェイが低下状態を報告しました",
            ko: "게이트웨이가 성능 저하 상태를 보고했습니다",
            es: "La puerta de enlace informó un estado degradado"
        ),
        "Gateway requires GEMINI_GATEWAY_API_KEY (HTTP 401). Set API Key in Settings & Updates.": Entry(
            zhHant: "閘道需要 GEMINI_GATEWAY_API_KEY（HTTP 401）。請在「設定與更新」中設定 API 金鑰。",
            ja: "ゲートウェイには GEMINI_GATEWAY_API_KEY（HTTP 401）が必要です。「設定とアップデート」で API キーを設定してください。",
            ko: "게이트웨이에 GEMINI_GATEWAY_API_KEY(HTTP 401)가 필요합니다. 설정 및 업데이트에서 API 키를 입력하세요.",
            es: "La puerta de enlace requiere GEMINI_GATEWAY_API_KEY (HTTP 401). Configura la clave en Ajustes y actualizaciones."
        ),
        "Gateway unreachable": Entry(
            zhHant: "無法連線至閘道",
            ja: "ゲートウェイに接続できません",
            ko: "게이트웨이에 연결할 수 없음",
            es: "Puerta de enlace inaccesible"
        ),
        "Gemini Web Studio.app could not be located. Ensure it is installed in ~/Applications.": Entry(
            zhHant: "找不到 Gemini Web Studio.app，請確認已安裝至 ~/Applications。",
            ja: "Gemini Web Studio.app が見つかりません。~/Applications にインストールされているか確認してください。",
            ko: "Gemini Web Studio.app을 찾을 수 없습니다. ~/Applications에 설치되어 있는지 확인하세요.",
            es: "No se encontró Gemini Web Studio.app. Asegúrate de que esté instalada en ~/Applications."
        ),
        "Got it": Entry(
            zhHant: "知道了",
            ja: "了解しました",
            ko: "확인",
            es: "Entendido"
        ),
        "Grant Accessibility": Entry(
            zhHant: "授權輔助使用",
            ja: "アクセシビリティを許可",
            ko: "손쉬운 사용 허용",
            es: "Conceder Accesibilidad"
        ),
        "Grant Accessibility for native auto-approval": Entry(
            zhHant: "授權輔助使用以啟用原生自動核准",
            ja: "ネイティブ自動承認のためアクセシビリティを許可",
            ko: "네이티브 자동 승인을 위해 손쉬운 사용 허용",
            es: "Concede Accesibilidad para la aprobación automática nativa"
        ),
        "Grant Full Disk Access": Entry(
            zhHant: "授權完全磁碟取用權",
            ja: "フルディスクアクセスを許可",
            ko: "전체 디스크 접근 허용",
            es: "Conceder Acceso total al disco"
        ),
        "Grant Full Disk Access for zero-prompt background cookie refresh": Entry(
            zhHant: "授權完全磁碟取用權以啟用背景無感 Cookie 重新整理",
            ja: "プロンプトなしの自動 Cookie 更新のためフルディスクアクセスを許可",
            ko: "무인 백그라운드 쿠키 새로고침을 위해 전체 디스크 접근 허용",
            es: "Concede Acceso total al disco para actualizar cookies en segundo plano sin avisos"
        ),
        "Granted — background Chrome cookie refresh is unblocked.": Entry(
            zhHant: "已授權 — 背景無感 Chrome Cookie 重新整理已暢通。",
            ja: "許可済み — バックグラウンドでの Chrome Cookie 更新が利用可能です。",
            ko: "허용됨 — 백그라운드 Chrome 쿠키 새로고침이 활성화되었습니다.",
            es: "Concedido: la actualización en segundo plano de cookies de Chrome está desbloqueada."
        ),
        "Hide Sidebar": Entry(
            zhHant: "收合側邊欄",
            ja: "サイドバーを隠す",
            ko: "사이드바 숨기기",
            es: "Ocultar barra lateral"
        ),
        "High Queue Wait": Entry(
            zhHant: "請求排隊等待過長",
            ja: "キュー待機時間が長い",
            ko: "큐 대기 시간 증가",
            es: "Espera alta en cola"
        ),
        "Host: API Gateway": Entry(
            zhHant: "宿主：API 閘道",
            ja: "ホスト: API ゲートウェイ",
            ko: "호스트: API 게이트웨이",
            es: "Host: Puerta de enlace API"
        ),
        "INFO": Entry(
            zhHant: "資訊",
            ja: "情報",
            ko: "정보",
            es: "INFO"
        ),
        "In-memory session counters with zero prompt or cookie logging": Entry(
            zhHant: "僅在記憶體中統計工作階段指標，不記錄提示詞或 Cookie",
            ja: "メモリ内のみで集計（プロンプトや Cookie は記録しません）",
            ko: "프롬프트나 쿠키 기록 없이 메모리 내 세션 지표만 집계",
            es: "Contadores en memoria sin registrar prompts ni cookies"
        ),
        "Incoming requests wait cleanly in FIFO order with zero 429 overload rejections.": Entry(
            zhHant: "新請求依 FIFO 順序平滑排隊等待，避免發生 429 過載拒絕。",
            ja: "受信リクエストは 429 エラーを出さず FIFO 順で待機します。",
            ko: "들어오는 요청은 429 과부하 거부 없이 FIFO 순서로 대기합니다.",
            es: "Las solicitudes entrantes esperan en orden FIFO sin rechazos 429 por sobrecarga."
        ),
        "Info+": Entry(
            zhHant: "資訊+",
            ja: "情報+",
            ko: "정보+",
            es: "Info+"
        ),
        "Install": Entry(
            zhHant: "安裝",
            ja: "インストール",
            ko: "설치",
            es: "Instalar"
        ),
        "Install Service": Entry(
            zhHant: "安裝服務",
            ja: "サービスをインストール",
            ko: "서비스 설치",
            es: "Instalar servicio"
        ),
        "Install gemini-web-mcp CLI into ~/.local/bin first": Entry(
            zhHant: "請先將 gemini-web-mcp CLI 安裝至 ~/.local/bin",
            ja: "先に gemini-web-mcp CLI を ~/.local/bin にインストールしてください",
            ko: "먼저 gemini-web-mcp CLI를 ~/.local/bin에 설치하세요",
            es: "Instala primero la CLI gemini-web-mcp en ~/.local/bin"
        ),
        "Install, start, stop, or configure API, MCP, and Auto-Approver independently while keeping logs and config safe.": Entry(
            zhHant: "獨立安裝、啟停或設定 API、MCP 與自動核准器，同時保留日誌與設定安全。",
            ja: "ログと設定を保持したまま、API・MCP・自動承認を個別にインストール・起動・停止・設定できます。",
            ko: "로그와 설정을 안전하게 유지하면서 API, MCP 및 자동 승인기를 개별 설치·실행·중지·구성합니다.",
            es: "Instala, inicia, detiene o configura API, MCP y el aprobador automático de forma independiente preservando registros y ajustes."
        ),
        "Interface Language": Entry(
            zhHant: "介面語言",
            ja: "表示言語",
            ko: "인터페이스 언어",
            es: "Idioma de la interfaz"
        ),
        "Just now": Entry(
            zhHant: "剛剛",
            ja: "たった今",
            ko: "방금",
            es: "Ahora mismo"
        ),
        "Keep Gemini.app running when using native Mac confirmation scanning.": Entry(
            zhHant: "使用原生 Mac 確認掃描時請保持 Gemini.app 執行中。",
            ja: "ネイティブ Mac 確認スキャンを使用する場合は Gemini.app を起動したままにしてください。",
            ko: "네이티브 Mac 확인 스캔 사용 시 Gemini.app을 실행 상태로 유지하세요.",
            es: "Mantén Gemini.app abierto cuando uses el escaneo nativo de confirmaciones en Mac."
        ),
        "Keeps Studio ready in the menu bar after reboot for gateway and module monitoring.": Entry(
            zhHant: "重新啟動後自動在選單列就緒，持續監控本機閘道與模組狀態。",
            ja: "再起動後もメニューバーに常駐し、ゲートウェイとモジュールを監視します。",
            ko: "재부팅 후 메뉴 막대에 자동 준비되어 게이트웨이와 모듈 모니터링을 유지합니다.",
            es: "Mantiene Studio listo en la barra de menús tras reiniciar para supervisar la puerta de enlace y los módulos."
        ),
        "Last Refresh Receipt": Entry(
            zhHant: "最近一次重新整理回執",
            ja: "最終更新レシート",
            ko: "최근 새로고침 기록",
            es: "Último recibo de actualización"
        ),
        "Launch Studio at Login": Entry(
            zhHant: "登入時自動啟動 Studio",
            ja: "ログイン時に Studio を自動起動",
            ko: "로그인 시 Studio 자동 시작",
            es: "Iniciar Studio al iniciar sesión"
        ),
        "Launch at Login disabled.": Entry(
            zhHant: "已關閉開機自動啟動。",
            ja: "ログイン時起動を無効にしました。",
            ko: "로그인 시 자동 시작이 비활성화되었습니다.",
            es: "Inicio automático al iniciar sesión desactivado."
        ),
        "Launch at Login enabled (Studio will start in the menu bar after reboot).": Entry(
            zhHant: "已啟用開機自動啟動（登入時將在選單列就緒）。",
            ja: "ログイン時起動を有効にしました（再起動後にメニューバーで起動します）。",
            ko: "로그인 시 자동 시작이 활성화되었습니다(재부팅 후 메뉴 막대에서 시작됨).",
            es: "Inicio al iniciar sesión activado (Studio arrancará en la barra de menús tras reiniciar)."
        ),
        "LaunchAgent installed but currently stopped": Entry(
            zhHant: "LaunchAgent 已安裝，目前為停止狀態",
            ja: "LaunchAgent はインストール済みですが停止中です",
            ko: "LaunchAgent가 설치되었으나 현재 중지됨",
            es: "LaunchAgent instalado pero detenido actualmente"
        ),
        "LaunchAgent not installed": Entry(
            zhHant: "LaunchAgent 未安裝",
            ja: "LaunchAgent 未インストール",
            ko: "LaunchAgent 미설치",
            es: "LaunchAgent no instalado"
        ),
        "Light": Entry(
            zhHant: "淺色",
            ja: "ライト",
            ko: "라이트",
            es: "Claro"
        ),
        "Live Request Queue": Entry(
            zhHant: "即時請求佇列",
            ja: "リアルタイムリクエストキュー",
            ko: "실시간 요청 큐",
            es: "Cola de solicitudes en vivo"
        ),
        "Live concurrency lanes and FIFO scheduling updated via PATCH /v1/gateway/config without restarting.": Entry(
            zhHant: "透過 PATCH /v1/gateway/config 即時調整並行通道與 FIFO 排程，無需重啟服務。",
            ja: "再起動不要で PATCH /v1/gateway/config により同時実行レーンと FIFO スケジュールを即時調整します。",
            ko: "재시작 없이 PATCH /v1/gateway/config로 동시성 레인과 FIFO 스케줄링을 실시간 조정합니다.",
            es: "Carriles de concurrencia y cola FIFO actualizados en vivo mediante PATCH /v1/gateway/config sin reiniciar."
        ),
        "Live in foreground · low-power in background": Entry(
            zhHant: "前景即時重新整理 · 背景自動降頻",
            ja: "フォアグラウンドで即時更新・バックグラウンドで省電力",
            ko: "포그라운드 실시간 · 백그라운드 저전력",
            es: "En vivo en primer plano · bajo consumo en segundo plano"
        ),
        "Local Gateway Offline": Entry(
            zhHant: "本機閘道已離線",
            ja: "ローカルゲートウェイ オフライン",
            ko: "로컬 게이트웨이 오프라인",
            es: "Puerta de enlace local desconectada"
        ),
        "Local gateway is offline or unreachable — start the service or inspect Service Logs.": Entry(
            zhHant: "本機閘道目前未執行或無法連線，可一鍵啟動服務或檢視執行日誌排查。",
            ja: "ローカルゲートウェイが停止しているか接続できません。サービスを起動するかログを確認してください。",
            ko: "로컬 게이트웨이가 오프라인이거나 연결할 수 없습니다. 서비스를 시작하거나 서비스 로그를 확인하세요.",
            es: "La puerta de enlace local está desconectada o inaccesible: inicia el servicio o revisa los registros."
        ),
        "Local gateway offline": Entry(
            zhHant: "本機閘道已離線",
            ja: "ローカルゲートウェイ オフライン",
            ko: "로컬 게이트웨이 오프라인",
            es: "Puerta de enlace local desconectada"
        ),
        "Local gateway stopped": Entry(
            zhHant: "本機閘道未執行",
            ja: "ローカルゲートウェイ停止中",
            ko: "로컬 게이트웨이 중지됨",
            es: "Puerta de enlace local detenida"
        ),
        "Logs": Entry(
            zhHant: "執行日誌",
            ja: "ログ",
            ko: "로그",
            es: "Registros"
        ),
        "MCP Client Configuration": Entry(
            zhHant: "MCP 用戶端設定",
            ja: "MCP クライアント設定",
            ko: "MCP 클라이언트 구성",
            es: "Configuración de cliente MCP"
        ),
        "MCP Server": Entry(
            zhHant: "MCP 服務",
            ja: "MCP サーバー",
            ko: "MCP 서버",
            es: "Servidor MCP"
        ),
        "Mac Auto-Approver": Entry(
            zhHant: "Mac 自動核准器",
            ja: "Mac 自動承認",
            ko: "Mac 자동 승인기",
            es: "Aprobador automático Mac"
        ),
        "Mac Auto-Approver Configuration": Entry(
            zhHant: "Mac 自動核准器設定",
            ja: "Mac 自動承認設定",
            ko: "Mac 자동 승인기 설정",
            es: "Configuración del aprobador automático Mac"
        ),
        "Managed by launchd (KeepAlive)": Entry(
            zhHant: "由 launchd 託管（KeepAlive 自動保活）",
            ja: "launchd により管理中（KeepAlive）",
            ko: "launchd로 관리됨(KeepAlive)",
            es: "Gestionado por launchd (KeepAlive)"
        ),
        "Max Concurrency": Entry(
            zhHant: "最大並行數",
            ja: "最大同時実行数",
            ko: "최대 동시성",
            es: "Concurrencia máxima"
        ),
        "Max Queue Size": Entry(
            zhHant: "最大佇列長度",
            ja: "最大キュー長",
            ko: "최대 큐 크기",
            es: "Tamaño máx. de cola"
        ),
        "Missing Session Auth": Entry(
            zhHant: "缺少工作階段憑證",
            ja: "セッション認証なし",
            ko: "세션 인증 누락",
            es: "Falta autenticación de sesión"
        ),
        "Model Context Protocol server & CLI tools": Entry(
            zhHant: "Model Context Protocol 服務與 CLI 工具",
            ja: "Model Context Protocol サーバーおよび CLI ツール",
            ko: "Model Context Protocol 서버 및 CLI 도구",
            es: "Servidor Model Context Protocol y herramientas CLI"
        ),
        "Model Telemetry & Latency": Entry(
            zhHant: "模型遙測與延遲",
            ja: "モデルテレメトリとレイテンシ",
            ko: "모델 원격 측정 및 지연 시간",
            es: "Telemetría y latencia por modelo"
        ),
        "Modules": Entry(
            zhHant: "服務模組",
            ja: "モジュール",
            ko: "모듈",
            es: "Módulos"
        ),
        "Native Studio Host (--run-approver) — inherits Studio Accessibility directly, no cua-driver required.": Entry(
            zhHant: "Studio 原生託管（--run-approver）— 直接繼承本應用程式輔助使用權限，無需 cua-driver。",
            ja: "Studio ネイティブホスト（--run-approver）— Studio のアクセシビリティ権限を直接継承（cua-driver 不要）。",
            ko: "네이티브 Studio 호스트(--run-approver) — Studio 손쉬운 사용 권한을 직접 상속하며 cua-driver가 필요 없습니다.",
            es: "Host nativo de Studio (--run-approver): hereda Accesibilidad directamente, sin cua-driver."
        ),
        "Native macOS AX (fastest, <1s)": Entry(
            zhHant: "原生 macOS AX（最快，<1s）",
            ja: "ネイティブ macOS AX（最速・1秒未満）",
            ko: "네이티브 macOS AX(가장 빠름, <1초)",
            es: "macOS AX nativo (el más rápido, <1 s)"
        ),
        "Never": Entry(
            zhHant: "從未",
            ja: "なし",
            ko: "없음",
            es: "Nunca"
        ),
        "No Matching Log Entries": Entry(
            zhHant: "沒有符合的日誌項目",
            ja: "一致するログ項目がありません",
            ko: "일치하는 로그 항목 없음",
            es: "No hay entradas de registro coincidentes"
        ),
        "No Matching Requests": Entry(
            zhHant: "沒有符合的請求",
            ja: "一致するリクエストがありません",
            ko: "일치하는 요청 없음",
            es: "No hay solicitudes coincidentes"
        ),
        "No cached browser session found yet.": Entry(
            zhHant: "尚未發現快取的瀏覽器工作階段。",
            ja: "キャッシュ済みのブラウザセッションはまだありません。",
            ko: "캐시된 브라우저 세션이 아직 없습니다.",
            es: "Aún no se encontró ninguna sesión de navegador en caché."
        ),
        "No completed requests recorded yet in this gateway session.": Entry(
            zhHant: "本次閘道工作階段尚無已完成的請求記錄。",
            ja: "このゲートウェイセッションで完了したリクエストはまだありません。",
            ko: "이 게이트웨이 세션에 아직 완료된 요청이 없습니다.",
            es: "Aún no se registraron solicitudes completadas en esta sesión."
        ),
        "No persistent process-session models": Entry(
            zhHant: "未啟用常駐處理序工作階段模型",
            ja: "常駐プロセスセッションモデルなし",
            ko: "상주 프로세스 세션 모델 없음",
            es: "Sin modelos de sesión persistente"
        ),
        "No requests are currently running or waiting in the FIFO queue.": Entry(
            zhHant: "目前沒有正在執行或在 FIFO 佇列中等待的請求。",
            ja: "現在実行中または FIFO キューで待機中のリクエストはありません。",
            ko: "현재 실행 중이거나 FIFO 큐에서 대기 중인 요청이 없습니다.",
            es: "No hay solicitudes ejecutándose ni esperando en la cola FIFO."
        ),
        "No stats yet": Entry(
            zhHant: "暫無統計資料",
            ja: "統計なし",
            ko: "통계 없음",
            es: "Sin estadísticas aún"
        ),
        "Not Installed": Entry(
            zhHant: "未安裝",
            ja: "未インストール",
            ko: "미설치",
            es: "No instalado"
        ),
        "Not connected": Entry(
            zhHant: "未連線",
            ja: "未接続",
            ko: "연결 안 됨",
            es: "Desconectado"
        ),
        "Not found": Entry(
            zhHant: "找不到",
            ja: "未検出",
            ko: "찾을 수 없음",
            es: "No encontrado"
        ),
        "Not granted yet — click Grant Accessibility to open the docked drag bar and drag straight up.": Entry(
            zhHant: "尚未授權 — 點擊「授權輔助使用」開啟底部拖曳條，直接向上拖入清單即可。",
            ja: "未許可 —「アクセシビリティを許可」をクリックして下部のガイドバーから上へドラッグしてください。",
            ko: "아직 허용되지 않음 — 손쉬운 사용 허용을 눌러 하단 드래그 바에서 위로 드래그하세요.",
            es: "Aún sin conceder: haz clic en Conceder Accesibilidad y arrastra el icono hacia arriba a la lista."
        ),
        "Not granted yet — click Grant Full Disk Access, enter the sub-list, then drag the icon up.": Entry(
            zhHant: "尚未授權 — 點擊「授權完全磁碟取用權」，進入子清單後再將圖示向上拖入。",
            ja: "未許可 —「フルディスクアクセスを許可」をクリックし、サブリストを開いてからアイコンを上へドラッグしてください。",
            ko: "아직 허용되지 않음 — 전체 디스크 접근 허용을 눌러 하위 목록으로 들어간 뒤 아이콘을 위로 드래그하세요.",
            es: "Aún sin conceder: haz clic en Conceder Acceso total al disco, entra en la lista y arrastra el icono arriba."
        ),
        "Not installed": Entry(
            zhHant: "未安裝",
            ja: "未インストール",
            ko: "미설치",
            es: "No instalado"
        ),
        "OK": Entry(
            zhHant: "成功",
            ja: "正常",
            ko: "성공",
            es: "OK"
        ),
        "Offline": Entry(
            zhHant: "離線",
            ja: "オフライン",
            ko: "오프라인",
            es: "Sin conexión"
        ),
        "Online": Entry(
            zhHant: "閘道線上",
            ja: "オンライン",
            ko: "온라인",
            es: "En línea"
        ),
        "Open Accessibility": Entry(
            zhHant: "開啟輔助使用設定",
            ja: "アクセシビリティ設定を開く",
            ko: "손쉬운 사용 열기",
            es: "Abrir Accesibilidad"
        ),
        "Open Modules": Entry(
            zhHant: "前往服務模組",
            ja: "モジュールを開く",
            ko: "모듈 열기",
            es: "Abrir Módulos"
        ),
        "Open Privacy & Security": Entry(
            zhHant: "開啟隱私權與安全性設定",
            ja: "プライバシーとセキュリティを開く",
            ko: "개인정보 보호 및 보안 열기",
            es: "Abrir Privacidad y seguridad"
        ),
        "Open Settings": Entry(
            zhHant: "前往設定",
            ja: "設定を開く",
            ko: "설정 열기",
            es: "Abrir Ajustes"
        ),
        "Open Studio": Entry(
            zhHant: "開啟 Studio",
            ja: "Studio を開く",
            ko: "Studio 열기",
            es: "Abrir Studio"
        ),
        "Open list first": Entry(
            zhHant: "先點進清單再拖入",
            ja: "先にリストを開く",
            ko: "목록을 먼저 열기",
            es: "Abre primero la lista"
        ),
        "Opens System Settings with a docked guide bar; Full Disk Access tracks the two-step macOS pane transition live.": Entry(
            zhHant: "點擊按鈕開啟系統設定並在底部停靠引導條；完全磁碟取用權支援 macOS 兩步驟即時狀態感知。",
            ja: "システム設定とドッキングガイドバーを開きます。フルディスクアクセスは2段階の画面遷移をリアルタイム検出します。",
            ko: "시스템 설정과 하단 도킹 가이드 바를 엽니다. 전체 디스크 접근은 2단계 화면 전환을 실시간 감지합니다.",
            es: "Abre Ajustes del Sistema con una barra guía acoplada; Acceso total al disco detecta en vivo la transición de 2 pasos."
        ),
        "Optional (when GEMINI_GATEWAY_API_KEY is set)": Entry(
            zhHant: "選填（僅在設定 GEMINI_GATEWAY_API_KEY 時需要）",
            ja: "任意（GEMINI_GATEWAY_API_KEY 設定時のみ必要）",
            ko: "선택 사항(GEMINI_GATEWAY_API_KEY 설정 시 필요)",
            es: "Opcional (cuando se configura GEMINI_GATEWAY_API_KEY)"
        ),
        "Optional macOS permissions (Full Disk Access / Accessibility) are only used locally for on-demand cookie refresh and auto-approval.": Entry(
            zhHant: "完全磁碟取用權與輔助使用均為選用權限，僅用於本機按需重新整理 Cookie 與自動核准。",
            ja: "macOS 権限（フルディスクアクセス／アクセシビリティ）は任意で、ローカルでの Cookie 更新と自動承認にのみ使用されます。",
            ko: "macOS 권한(전체 디스크 접근/손쉬운 사용)은 선택 사항이며 로컬 쿠키 새로고침 및 자동 승인에만 사용됩니다.",
            es: "Los permisos opcionales de macOS (Acceso total al disco / Accesibilidad) solo se usan localmente para actualizar cookies y aprobar automáticamente."
        ),
        "Overview": Entry(
            zhHant: "概覽",
            ja: "概要",
            ko: "개요",
            es: "Resumen"
        ),
        "PS None": Entry(
            zhHant: "處理序工作階段 無",
            ja: "PS なし",
            ko: "PS 없음",
            es: "PS Ninguno"
        ),
        "Pause": Entry(
            zhHant: "暫停",
            ja: "一時停止",
            ko: "일시 중지",
            es: "Pausar"
        ),
        "Pause live updates to inspect entries": Entry(
            zhHant: "暫停即時更新以便檢視目前項目",
            ja: "項目を確認するためライブ更新を一時停止",
            ko: "항목을 살펴보기 위해 실시간 업데이트 일시 중지",
            es: "Pausar actualizaciones en vivo para inspeccionar entradas"
        ),
        "Paused": Entry(
            zhHant: "已暫停",
            ja: "一時停止中",
            ko: "일시 중지됨",
            es: "En pausa"
        ),
        "Persistent Code Signing Active": Entry(
            zhHant: "持久化程式碼簽章已啟用",
            ja: "永続コード署名が有効",
            ko: "영구 코드 서명 활성",
            es: "Firma de código persistente activa"
        ),
        "Poll Interval": Entry(
            zhHant: "輪詢間隔",
            ja: "ポーリング間隔",
            ko: "폴링 간격",
            es: "Intervalo de sondeo"
        ),
        "Prefer Persistent Allow (Always / Conversation)": Entry(
            zhHant: "優先持久允許（一律允許 / 本對話允許）",
            ja: "永続許可を優先（常に許可／この会話で許可）",
            ko: "영구 허용 우선(항상 허용 / 이 대화에서 허용)",
            es: "Preferir permiso persistente (Siempre / Conversación)"
        ),
        "Prefer \"Allow in this conversation\"": Entry(
            zhHant: "優先選擇「在此對話中允許」",
            ja: "「この会話で許可」を優先",
            ko: "\"이 대화에서 허용\" 우선 선택",
            es: "Preferir \"Permitir en esta conversación\""
        ),
        "Preparing update…": Entry(
            zhHant: "正在準備更新…",
            ja: "アップデートを準備中…",
            ko: "업데이트 준비 중…",
            es: "Preparando actualización…"
        ),
        "Prompt cache TTL": Entry(
            zhHant: "提示詞快取存活時間",
            ja: "プロンプトキャッシュ TTL",
            ko: "프롬프트 캐시 TTL",
            es: "TTL de caché de prompts"
        ),
        "Protected by macOS privacy controls until Full Disk Access is granted.": Entry(
            zhHant: "受 macOS 隱私權保護限制，授權完全磁碟取用權後即可無感讀取。",
            ja: "フルディスクアクセスを許可するまで macOS のプライバシー保護により制限されます。",
            ko: "전체 디스크 접근 권한을 허용하기 전까지 macOS 개인정보 보호로 제한됩니다.",
            es: "Protegido por los controles de privacidad de macOS hasta conceder Acceso total al disco."
        ),
        "Queue": Entry(
            zhHant: "即時佇列",
            ja: "キュー",
            ko: "큐",
            es: "Cola"
        ),
        "Queue & Scheduler": Entry(
            zhHant: "排程與佇列",
            ja: "キューとスケジューラ",
            ko: "큐 및 스케줄러",
            es: "Cola y planificador"
        ),
        "Queue Idle": Entry(
            zhHant: "佇列閒置",
            ja: "キュー待機中",
            ko: "큐 유휴",
            es: "Cola inactiva"
        ),
        "Queue Timeout (s)": Entry(
            zhHant: "排隊逾時（秒）",
            ja: "キュータイムアウト（秒）",
            ko: "큐 시간 초과(초)",
            es: "Tiempo límite de cola (s)"
        ),
        "Quit": Entry(
            zhHant: "結束",
            ja: "終了",
            ko: "종료",
            es: "Salir"
        ),
        "Quota summary": Entry(
            zhHant: "配額摘要",
            ja: "クォータ概要",
            ko: "할당량 요약",
            es: "Resumen de cuota"
        ),
        "Raw local gateway and auto-approver logs (zero prompt or cookie content).": Entry(
            zhHant: "本機閘道與自動核准器原始日誌流（不含任何提示詞或 Cookie 內容）。",
            ja: "ローカルゲートウェイと自動承認の生ログ（プロンプトや Cookie は一切含みません）。",
            ko: "로컬 게이트웨이 및 자동 승인기 원본 로그(프롬프트·쿠키 내용 없음).",
            es: "Registros locales de la puerta de enlace y del aprobador automático (sin prompts ni cookies)."
        ),
        "Ready": Entry(
            zhHant: "已就緒",
            ja: "準備完了",
            ko: "준비됨",
            es: "Listo"
        ),
        "Ready (stdio)": Entry(
            zhHant: "就緒 (stdio)",
            ja: "準備完了 (stdio)",
            ko: "준비됨 (stdio)",
            es: "Listo (stdio)"
        ),
        "Ready to download and relaunch.": Entry(
            zhHant: "準備就緒，可立即下載並重新啟動。",
            ja: "ダウンロードして再起動する準備ができています。",
            ko: "다운로드 후 재시작할 준비가 되었습니다.",
            es: "Listo para descargar y reiniciar."
        ),
        "Real-time gateway request telemetry and latency details (metadata only, zero prompt or cookie content).": Entry(
            zhHant: "即時閘道請求遙測與延遲明細（僅中繼資料，不含任何提示詞或 Cookie 內容）。",
            ja: "リアルタイムのゲートウェイリクエスト計測と遅延詳細（メタデータのみ、プロンプト・Cookie なし）。",
            ko: "실시간 게이트웨이 요청 원격 측정 및 지연 세부 정보(메타데이터 전용, 프롬프트·쿠키 없음).",
            es: "Telemetría y latencia de solicitudes en tiempo real (solo metadatos, sin prompts ni cookies)."
        ),
        "Rebuild from Source": Entry(
            zhHant: "從原始碼重建",
            ja: "ソースから再ビルド",
            ko: "소스에서 재빌드",
            es: "Compilar desde código"
        ),
        "Recent gateway requests appear here in real time (metadata only, zero prompt content).": Entry(
            zhHant: "最近的閘道請求會即時顯示於此處（僅中繼資料，不含任何提示詞內容）。",
            ja: "最近のゲートウェイリクエストがリアルタイムで表示されます（メタデータのみ、プロンプト本文なし）。",
            ko: "최근 게이트웨이 요청이 여기에 실시간으로 표시됩니다(메타데이터 전용, 프롬프트 내용 없음).",
            es: "Las solicitudes recientes aparecen aquí en tiempo real (solo metadatos, sin contenido de prompts)."
        ),
        "Recent:": Entry(
            zhHant: "最近核准：",
            ja: "最近:",
            ko: "최근:",
            es: "Reciente:"
        ),
        "Refresh": Entry(
            zhHant: "重新整理",
            ja: "更新",
            ko: "새로고침",
            es: "Actualizar"
        ),
        "Refresh Browser Cookies": Entry(
            zhHant: "重新整理瀏覽器 Cookie",
            ja: "ブラウザ Cookie を更新",
            ko: "브라우저 쿠키 새로고침",
            es: "Actualizar cookies del navegador"
        ),
        "Refresh Cookies": Entry(
            zhHant: "重新整理 Cookie",
            ja: "Cookie を更新",
            ko: "쿠키 새로고침",
            es: "Actualizar cookies"
        ),
        "Refresh Now": Entry(
            zhHant: "立即重新整理狀態",
            ja: "今すぐ更新",
            ko: "지금 새로고침",
            es: "Actualizar ahora"
        ),
        "Refreshing…": Entry(
            zhHant: "重新整理中…",
            ja: "更新中…",
            ko: "새로고침 중…",
            es: "Actualizando…"
        ),
        "Register in Clients": Entry(
            zhHant: "註冊到用戶端",
            ja: "クライアントに登録",
            ko: "클라이언트에 등록",
            es: "Registrar en clientes"
        ),
        "Registered": Entry(
            zhHant: "已註冊",
            ja: "登録済み",
            ko: "등록됨",
            es: "Registrado"
        ),
        "Reinstall": Entry(
            zhHant: "重新安裝",
            ja: "再インストール",
            ko: "재설치",
            es: "Reinstalar"
        ),
        "Request ID": Entry(
            zhHant: "請求 ID",
            ja: "リクエスト ID",
            ko: "요청 ID",
            es: "ID de solicitud"
        ),
        "Requests": Entry(
            zhHant: "請求記錄",
            ja: "リクエスト",
            ko: "요청",
            es: "Solicitudes"
        ),
        "Require Local-Machine Context Binding": Entry(
            zhHant: "要求綁定本機內容",
            ja: "ローカルマシン文脈の紐付けを必須にする",
            ko: "로컬 머신 컨텍스트 바인딩 필수",
            es: "Requerir vínculo de contexto local"
        ),
        "Reset": Entry(
            zhHant: "重設",
            ja: "リセット",
            ko: "초기화",
            es: "Restablecer"
        ),
        "Restart": Entry(
            zhHant: "重新啟動",
            ja: "再起動",
            ko: "재시작",
            es: "Reiniciar"
        ),
        "Restore Original Sidebar Tab After Background Click": Entry(
            zhHant: "背景點擊後還原原本側邊欄分頁",
            ja: "バックグラウンドクリック後に元のサイドバータブへ戻す",
            ko: "백그라운드 클릭 후 원래 사이드바 탭 복원",
            es: "Restaurar la pestaña lateral original tras clic en segundo plano"
        ),
        "Resume Live": Entry(
            zhHant: "恢復即時",
            ja: "ライブ再開",
            ko: "실시간 재개",
            es: "Reanudar en vivo"
        ),
        "Resume live request tail": Entry(
            zhHant: "恢復即時請求串流更新",
            ja: "リアルタイムリクエスト更新を再開",
            ko: "실시간 요청 스트림 재개",
            es: "Reanudar seguimiento en vivo"
        ),
        "Retries": Entry(
            zhHant: "重試恢復",
            ja: "再試行",
            ko: "재시도",
            es: "Reintentos"
        ),
        "Reveal in Finder": Entry(
            zhHant: "在 Finder 中顯示",
            ja: "Finder で表示",
            ko: "Finder에서 보기",
            es: "Mostrar en Finder"
        ),
        "Run ./scripts/setup_local_signing_cert.sh once in gemini-web-app so future updates preserve permissions.": Entry(
            zhHant: "在 gemini-web-app 中執行一次 ./scripts/setup_local_signing_cert.sh，之後熱更新將自動沿用該憑證。",
            ja: "gemini-web-app で ./scripts/setup_local_signing_cert.sh を一度実行すると、以降の更新でも権限が維持されます。",
            ko: "gemini-web-app에서 ./scripts/setup_local_signing_cert.sh를 한 번 실행하면 이후 업데이트에서도 권한이 유지됩니다.",
            es: "Ejecuta ./scripts/setup_local_signing_cert.sh una vez en gemini-web-app para conservar los permisos al actualizar."
        ),
        "Run Setup in Terminal": Entry(
            zhHant: "在終端機中執行設定",
            ja: "ターミナルで設定を実行",
            ko: "터미널에서 설정 실행",
            es: "Ejecutar configuración en Terminal"
        ),
        "Running": Entry(
            zhHant: "執行中",
            ja: "実行中",
            ko: "실행 중",
            es: "En ejecución"
        ),
        "SHA-256 verified": Entry(
            zhHant: "已通過 SHA-256 驗證",
            ja: "SHA-256 検証済み",
            ko: "SHA-256 검증됨",
            es: "Verificado con SHA-256"
        ),
        "SUCCESS": Entry(
            zhHant: "成功",
            ja: "成功",
            ko: "성공",
            es: "ÉXITO"
        ),
        "Save & Apply": Entry(
            zhHant: "儲存並套用",
            ja: "保存して適用",
            ko: "저장 및 적용",
            es: "Guardar y aplicar"
        ),
        "Save & Restart Approver": Entry(
            zhHant: "儲存並重啟核准器",
            ja: "保存して承認機能を再起動",
            ko: "저장 후 승인기 재시작",
            es: "Guardar y reiniciar aprobador"
        ),
        "Saved Auto-Approver config and restarted service.": Entry(
            zhHant: "已儲存自動核准器設定並重新啟動服務。",
            ja: "自動承認設定を保存し、サービスを再起動しました。",
            ko: "자동 승인기 설정을 저장하고 서비스를 재시작했습니다.",
            es: "Configuración del aprobador guardada y servicio reiniciado."
        ),
        "Saved Auto-Approver config.": Entry(
            zhHant: "已儲存自動核准器設定。",
            ja: "自動承認設定を保存しました。",
            ko: "자동 승인기 설정을 저장했습니다.",
            es: "Configuración del aprobador guardada."
        ),
        "Saved atomically to ~/.config/gemini-auto-approver/config.json": Entry(
            zhHant: "原子寫入至 ~/.config/gemini-auto-approver/config.json",
            ja: "~/.config/gemini-auto-approver/config.json にアトミック保存されます",
            ko: "~/.config/gemini-auto-approver/config.json에 원자적으로 저장됨",
            es: "Guardado atómicamente en ~/.config/gemini-auto-approver/config.json"
        ),
        "Scheduler Settings": Entry(
            zhHant: "排程設定",
            ja: "スケジューラ設定",
            ko: "스케줄러 설정",
            es: "Ajustes del planificador"
        ),
        "Search category or message…": Entry(
            zhHant: "搜尋日誌分類或訊息…",
            ja: "カテゴリまたはメッセージを検索…",
            ko: "카테고리 또는 메시지 검색…",
            es: "Buscar categoría o mensaje…"
        ),
        "Search endpoint, model, or error…": Entry(
            zhHant: "搜尋端點、模型或錯誤碼…",
            ja: "エンドポイント・モデル・エラーを検索…",
            ko: "엔드포인트, 모델 또는 오류 검색…",
            es: "Buscar endpoint, modelo o error…"
        ),
        "Service Logs": Entry(
            zhHant: "檢視日誌",
            ja: "サービスログ",
            ko: "서비스 로그",
            es: "Registros del servicio"
        ),
        "Services": Entry(
            zhHant: "系統與服務",
            ja: "サービス",
            ko: "서비스",
            es: "Servicios"
        ),
        "Session Auth Expired": Entry(
            zhHant: "工作階段 Cookie 已失效",
            ja: "セッション認証の期限切れ",
            ko: "세션 인증 만료",
            es: "Sesión expirada"
        ),
        "Session cookies need refresh": Entry(
            zhHant: "工作階段 Cookie 需重新整理",
            ja: "セッション Cookie の更新が必要",
            ko: "세션 쿠키 새로고침 필요",
            es: "Las cookies de sesión necesitan actualizarse"
        ),
        "Settings": Entry(
            zhHant: "設定與更新",
            ja: "設定",
            ko: "설정",
            es: "Ajustes"
        ),
        "Settings & Updates": Entry(
            zhHant: "設定與更新",
            ja: "設定とアップデート",
            ko: "설정 및 업데이트",
            es: "Ajustes y actualizaciones"
        ),
        "Show Info+ log entries": Entry(
            zhHant: "恢復顯示資訊及以上日誌",
            ja: "情報レベル以上のログを表示",
            ko: "정보+ 로그 항목 표시",
            es: "Mostrar entradas de nivel Info+"
        ),
        "Show Sidebar": Entry(
            zhHant: "展開側邊欄",
            ja: "サイドバーを表示",
            ko: "사이드바 표시",
            es: "Mostrar barra lateral"
        ),
        "Show all request statuses": Entry(
            zhHant: "顯示全部狀態請求",
            ja: "すべてのリクエスト状態を表示",
            ko: "모든 요청 상태 표시",
            es: "Mostrar todos los estados"
        ),
        "Show in Finder": Entry(
            zhHant: "在 Finder 中顯示",
            ja: "Finder で表示",
            ko: "Finder에서 보기",
            es: "Mostrar en Finder"
        ),
        "Skip Clarification / Question Cards": Entry(
            zhHant: "略過澄清 / 提問卡片",
            ja: "質問・確認カードをスキップ",
            ko: "질문/확인 요청 카드 건너뛰기",
            es: "Omitir tarjetas de aclaración o preguntas"
        ),
        "Slow / Stalled Request": Entry(
            zhHant: "存在長耗時停滯請求",
            ja: "遅延・停滞中のリクエスト",
            ko: "지연/정체된 요청",
            es: "Solicitud lenta o bloqueada"
        ),
        "Software Updates & Code Signing": Entry(
            zhHant: "軟體更新與程式碼簽章",
            ja: "ソフトウェア更新とコード署名",
            ko: "소프트웨어 업데이트 및 코드 서명",
            es: "Actualizaciones y firma de código"
        ),
        "Start": Entry(
            zhHant: "啟動",
            ja: "開始",
            ko: "시작",
            es: "Iniciar"
        ),
        "Start Gateway": Entry(
            zhHant: "啟動閘道",
            ja: "ゲートウェイを起動",
            ko: "게이트웨이 시작",
            es: "Iniciar puerta de enlace"
        ),
        "Startup": Entry(
            zhHant: "系統啟動",
            ja: "起動設定",
            ko: "시작 프로그램",
            es: "Inicio"
        ),
        "Step 1 of 2: Click \"Full Disk Access\" in the Privacy & Security list above first, then drag the icon below": Entry(
            zhHant: "第 1 步 / 共 2 步：請先點擊上方清單中的「完全磁碟取用權」，進入後再拖入下方圖示",
            ja: "ステップ 1/2：上の「プライバシーとセキュリティ」一覧から「フルディスクアクセス」をクリックしてから、下のアイコンをドラッグしてください",
            ko: "1/2단계: 위 개인정보 보호 및 보안 목록에서 '전체 디스크 접근 권한'을 먼저 클릭한 뒤 아래 아이콘을 드래그하세요",
            es: "Paso 1 de 2: Haz clic primero en \"Acceso total al disco\" en la lista superior y luego arrastra el icono de abajo"
        ),
        "Sticky Cache": Entry(
            zhHant: "工作階段黏性快取",
            ja: "スティッキーキャッシュ",
            ko: "고정 세션 캐시",
            es: "Caché fija"
        ),
        "Sticky Hit": Entry(
            zhHant: "工作階段命中",
            ja: "キャッシュヒット",
            ko: "캐시 적중",
            es: "Acierto fijo"
        ),
        "Stop": Entry(
            zhHant: "停止",
            ja: "停止",
            ko: "중지",
            es: "Detener"
        ),
        "Stopped": Entry(
            zhHant: "已停止",
            ja: "停止済み",
            ko: "중지됨",
            es: "Detenido"
        ),
        "Success+": Entry(
            zhHant: "成功+",
            ja: "成功+",
            ko: "성공+",
            es: "Éxito+"
        ),
        "Supports interactive and headless --once refresh; Full Disk Access enables zero-prompt background refresh.": Entry(
            zhHant: "支援互動式重新整理與背景無頭 --once 重新整理；授權完全磁碟取用權後可實現零彈窗無感重新整理。",
            ja: "対話型およびヘッドレス --once 更新に対応。フルディスクアクセス許可でプロンプトなしの自動更新が有効になります。",
            ko: "대화형 및 헤드리스 --once 새로고침을 지원하며, 전체 디스크 접근 허용 시 무인 백그라운드 새로고침이 가능합니다.",
            es: "Admite actualización interactiva y sin interfaz (--once); Acceso total al disco habilita la actualización silenciosa en segundo plano."
        ),
        "Switch Light/Dark appearance and UI language live without restarting.": Entry(
            zhHant: "即時切換淺色/深色主題與介面語言，無需重新啟動。",
            ja: "再起動せずにライト／ダーク外観と表示言語をリアルタイムで切り替えます。",
            ko: "재시작 없이 라이트/다크 테마와 UI 언어를 실시간으로 전환합니다.",
            es: "Cambia la apariencia claro/oscuro y el idioma al instante sin reiniciar."
        ),
        "Switch to Native Host": Entry(
            zhHant: "切換至原生託管",
            ja: "ネイティブホストへ切替",
            ko: "네이티브 호스트로 전환",
            es: "Cambiar a host nativo"
        ),
        "Temp Chat OFF": Entry(
            zhHant: "暫時對話 已關",
            ja: "一時チャット OFF",
            ko: "임시 채팅 꺼짐",
            es: "Chat temporal OFF"
        ),
        "Temp Chat ON": Entry(
            zhHant: "暫時對話 已開",
            ja: "一時チャット ON",
            ko: "임시 채팅 켜짐",
            es: "Chat temporal ON"
        ),
        "Test Gateway": Entry(
            zhHant: "測試連通性",
            ja: "接続テスト",
            ko: "게이트웨이 테스트",
            es: "Probar conexión"
        ),
        "Testing…": Entry(
            zhHant: "偵測中…",
            ja: "テスト中…",
            ko: "테스트 중…",
            es: "Probando…"
        ),
        "Theme": Entry(
            zhHant: "外觀主題",
            ja: "テーマ",
            ko: "테마",
            es: "Tema"
        ),
        "Thinking": Entry(
            zhHant: "思考深度",
            ja: "思考レベル",
            ko: "사고 수준",
            es: "Razonamiento"
        ),
        "Tokens": Entry(
            zhHant: "Token 用量",
            ja: "トークン",
            ko: "토큰",
            es: "Tokens"
        ),
        "Transport": Entry(
            zhHant: "傳輸方式",
            ja: "トランスポート",
            ko: "전송 방식",
            es: "Transporte"
        ),
        "Trusted": Entry(
            zhHant: "受信任憑證",
            ja: "信頼済み",
            ko: "신뢰됨",
            es: "De confianza"
        ),
        "URL must start with http:// or https:// and include a valid host": Entry(
            zhHant: "網址必須以 http:// 或 https:// 開頭並包含有效主機名稱",
            ja: "URL は http:// または https:// で始まり、有効なホスト名が必要です",
            ko: "URL은 http:// 또는 https://로 시작하고 유효한 호스트를 포함해야 합니다",
            es: "La URL debe empezar por http:// o https:// e incluir un host válido"
        ),
        "Unavailable": Entry(
            zhHant: "無法使用",
            ja: "利用不可",
            ko: "사용 불가",
            es: "No disponible"
        ),
        "Unbounded FIFO Queue": Entry(
            zhHant: "無界 FIFO 佇列",
            ja: "無制限 FIFO キュー",
            ko: "무제한 FIFO 큐",
            es: "Cola FIFO sin límite"
        ),
        "Uninstall": Entry(
            zhHant: "解除安裝",
            ja: "アンインストール",
            ko: "제거",
            es: "Desinstalar"
        ),
        "Unofficial reverse-engineered Gemini Web session tool (not affiliated with Google; may violate Google ToS — use official Gemini/Vertex AI API for production/ToS-compliant workloads).": Entry(
            zhHant: "非官方 Gemini Web 逆向工具，與 Google 無關，可能違反 Google 服務條款；正式或合規工作負載請使用官方 Gemini / Vertex AI API。",
            ja: "非公式の Gemini Web リバースエンジニアリングツールです（Google とは無関係で、利用規約に抵触する可能性があります。本番・規約準拠の用途には公式 Gemini / Vertex AI API をご利用ください）。",
            ko: "비공식 Gemini Web 리버스 엔지니어링 도구입니다(Google과 무관하며 이용약관에 위배될 수 있습니다. 프로덕션 및 약관 준수 워크로드에는 공식 Gemini/Vertex AI API를 사용하세요).",
            es: "Herramienta no oficial de ingeniería inversa para sesiones de Gemini Web (sin afiliación con Google; puede infringir sus Términos de Servicio; usa la API oficial de Gemini/Vertex AI en producción)."
        ),
        "Unregister": Entry(
            zhHant: "取消註冊",
            ja: "登録解除",
            ko: "등록 해제",
            es: "Anular registro"
        ),
        "Up to Date": Entry(
            zhHant: "已是最新",
            ja: "最新です",
            ko: "최신 버전",
            es: "Actualizado"
        ),
        "Up to date · Checked against GitHub Releases & origin/main": Entry(
            zhHant: "已是最新 · 已核對 GitHub Releases 與 origin/main",
            ja: "最新です · GitHub Releases と origin/main を確認済み",
            ko: "최신 버전 · GitHub Releases 및 origin/main 확인됨",
            es: "Al día · Comprobado con GitHub Releases y origin/main"
        ),
        "Update & Relaunch": Entry(
            zhHant: "更新並重新啟動",
            ja: "更新して再起動",
            ko: "업데이트 및 재시작",
            es: "Actualizar y reiniciar"
        ),
        "Update Available": Entry(
            zhHant: "有新版本可用",
            ja: "アップデートあり",
            ko: "업데이트 가능",
            es: "Actualización disponible"
        ),
        "Upgrade CLI": Entry(
            zhHant: "升級 CLI",
            ja: "CLI を更新",
            ko: "CLI 업그레이드",
            es: "Actualizar CLI"
        ),
        "Verified Cookie Cache": Entry(
            zhHant: "已驗證 Cookie 快取",
            ja: "検証済み Cookie キャッシュ",
            ko: "검증된 쿠키 캐시",
            es: "Caché de cookies verificada"
        ),
        "View JSON Snippet": Entry(
            zhHant: "檢視 JSON 片段",
            ja: "JSON スニペットを表示",
            ko: "JSON 스니펫 보기",
            es: "Ver fragmento JSON"
        ),
        "View Logs": Entry(
            zhHant: "檢視日誌",
            ja: "ログを見る",
            ko: "로그 보기",
            es: "Ver registros"
        ),
        "View on GitHub Releases": Entry(
            zhHant: "在 GitHub Releases 檢視",
            ja: "GitHub Releases で見る",
            ko: "GitHub Releases에서 보기",
            es: "Ver en GitHub Releases"
        ),
        "WARNING": Entry(
            zhHant: "警告",
            ja: "警告",
            ko: "경고",
            es: "ADVERTENCIA"
        ),
        "Warn+": Entry(
            zhHant: "警告+",
            ja: "警告+",
            ko: "경고+",
            es: "Aviso+"
        ),
        "Watching": Entry(
            zhHant: "監聽中",
            ja: "監視中",
            ko: "감시 중",
            es: "Supervisando"
        ),
        "Web Conversation Auto-Approver": Entry(
            zhHant: "網頁對話自動核准器",
            ja: "Web 会話自動承認",
            ko: "웹 대화 자동 승인기",
            es: "Aprobador automático de conversaciones web"
        ),
        "Weekly": Entry(
            zhHant: "每週額度",
            ja: "週間枠",
            ko: "주간 할당량",
            es: "Semanal"
        ),
        "com.google.GeminiMacOS is active on this Mac.": Entry(
            zhHant: "com.google.GeminiMacOS 正在此 Mac 上執行。",
            ja: "com.google.GeminiMacOS はこの Mac で稼働中です。",
            ko: "com.google.GeminiMacOS가 이 Mac에서 실행 중입니다.",
            es: "com.google.GeminiMacOS está activo en este Mac."
        ),
        "default": Entry(
            zhHant: "預設",
            ja: "既定",
            ko: "기본값",
            es: "predeterminado"
        ),
        "false": Entry(
            zhHant: "否",
            ja: "いいえ",
            ko: "아니요",
            es: "falso"
        ),
        "helium & auto share open slots while neon (default 3) and carbon (default 2) run in dedicated per-model lanes.": Entry(
            zhHant: "helium 與 auto 共享開放槽位；neon（預設 3）與 carbon（預設 2）執行於獨立的按模型並行通道。",
            ja: "helium と auto は空きスロットを共有し、neon（既定 3）と carbon（既定 2）はモデル別専用レーンで動作します。",
            ko: "helium과 auto는 공용 슬롯을 공유하며, neon(기본 3)과 carbon(기본 2)은 모델별 전용 레인에서 실행됩니다.",
            es: "helium y auto comparten ranuras abiertas, mientras que neon (3 por defecto) y carbon (2 por defecto) usan carriles dedicados."
        ),
        "macOS Permissions & Native Hosting": Entry(
            zhHant: "macOS 系統權限與原生託管",
            ja: "macOS 権限とネイティブホスト",
            ko: "macOS 권한 및 네이티브 호스팅",
            es: "Permisos de macOS y alojamiento nativo"
        ),
        "macOS system permissions, native auto-approver hosting, and Chrome session cookie credentials.": Entry(
            zhHant: "macOS 系統權限、原生自動核准託管與 Chrome 工作階段 Cookie 憑證管理。",
            ja: "macOS システム権限、ネイティブ自動承認ホスト、Chrome セッション Cookie の管理。",
            ko: "macOS 시스템 권한, 네이티브 자동 승인 호스팅 및 Chrome 세션 쿠키 자격 증명 관리.",
            es: "Permisos del sistema macOS, alojamiento nativo del aprobador y credenciales de cookies de Chrome."
        ),
        "off": Entry(
            zhHant: "已關",
            ja: "オフ",
            ko: "꺼짐",
            es: "desactivado"
        ),
        "on": Entry(
            zhHant: "已開",
            ja: "オン",
            ko: "켜짐",
            es: "activado"
        ),
        "queued": Entry(
            zhHant: "排隊中",
            ja: "待機中",
            ko: "대기 중",
            es: "en cola"
        ),
        "slots": Entry(
            zhHant: "可用槽位",
            ja: "スロット",
            ko: "슬롯",
            es: "ranuras"
        ),
        "true": Entry(
            zhHant: "是",
            ja: "はい",
            ko: "예",
            es: "verdadero"
        ),
        "unbounded": Entry(
            zhHant: "無上限",
            ja: "無制限",
            ko: "무제한",
            es: "sin límite"
        ),
        "unknown": Entry(
            zhHant: "未知",
            ja: "不明",
            ko: "알 수 없음",
            es: "desconocido"
        ),
        "unknown error": Entry(
            zhHant: "未知錯誤",
            ja: "不明なエラー",
            ko: "알 수 없는 오류",
            es: "error desconocido"
        ),
    ]

    public static let patternTranslations: [PatternEntry] = [
        PatternEntry(
            #"^Invalid gateway URL \(must start with http:// or https://\): (.+)$"#,
            zhHant: "閘道網址無效（必須以 http:// 或 https:// 開頭）：$1",
            ja: "ゲートウェイ URL が無効です（http:// または https:// で始めてください）：$1",
            ko: "잘못된 게이트웨이 URL(http:// 또는 https://로 시작해야 함): $1",
            es: "URL de puerta de enlace no válida (debe empezar por http:// o https://): $1"
        ),
        PatternEntry(
            #"^Gateway OK · (\d+)ms · (\d+) models ready \(v([^)]+)\)$"#,
            zhHant: "閘道連線正常 · $1ms · $2 個模型就緒 (v$3)",
            ja: "ゲートウェイ正常 · $1ms · $2 モデル準備完了 (v$3)",
            ko: "게이트웨이 정상 · $1ms · 모델 $2개 준비됨 (v$3)",
            es: "Puerta de enlace OK · $1 ms · $2 modelos listos (v$3)"
        ),
        PatternEntry(
            #"^Updated Web Task Auto-Approval \(enabled=(.+), prefer_conversation_allow=(.+)\)\.$"#,
            zhHant: "已更新網頁任務自動核准（啟用=$1，優先對話允許=$2）。",
            ja: "Web タスク自動承認を更新しました（有効=$1、会話内許可を優先=$2）。",
            ko: "웹 작업 자동 승인을 업데이트했습니다(활성=$1, 대화 허용 우선=$2).",
            es: "Aprobación automática de tareas web actualizada (activo=$1, preferir_conversación=$2)."
        ),
        PatternEntry(
            #"^Updated gateway scheduler \(concurrency=(\d+), max_queue=(.+)\)\.$"#,
            zhHant: "已更新閘道排程原則（最大並行=$1，佇列上限=$2）。",
            ja: "ゲートウェイスケジューラを更新しました（最大同時実行=$1、最大キュー=$2）。",
            ko: "게이트웨이 스케줄러를 업데이트했습니다(동시성=$1, 최대 큐=$2).",
            es: "Planificador actualizado (concurrencia=$1, cola_máx=$2)."
        ),
        PatternEntry(
            #"^Cookie refresh failed: (.+)$"#,
            zhHant: "Cookie 重新整理失敗：$1",
            ja: "Cookie の更新に失敗しました：$1",
            ko: "쿠키 새로고침 실패: $1",
            es: "Error al actualizar las cookies: $1"
        ),
        PatternEntry(
            #"^Update check: (.+)$"#,
            zhHant: "檢查更新失敗：$1",
            ja: "更新確認エラー：$1",
            ko: "업데이트 확인 오류: $1",
            es: "Error al buscar actualizaciones: $1"
        ),
        PatternEntry(
            #"^New release (.+) is ready for one-click hot update\.$"#,
            zhHant: "發現新版本 $1，可一鍵熱更新。",
            ja: "新しいリリース $1 をワンクリックでホット更新できます。",
            ko: "새 릴리스 $1의 원클릭 핫 업데이트가 준비되었습니다.",
            es: "La nueva versión $1 está lista para actualizar en un clic."
        ),
        PatternEntry(
            #"^Update available: (\d+) new commit\(s\) on origin/main\.$"#,
            zhHant: "發現新更新：origin/main 領先 $1 個提交。",
            ja: "アップデートあり：origin/main に $1 件の新しいコミットがあります。",
            ko: "업데이트 가능: origin/main에 새 커밋 $1개가 있습니다.",
            es: "Actualización disponible: $1 commit(s) nuevos en origin/main."
        ),
        PatternEntry(
            #"^Gemini Web Studio is up to date \((.+)\)\.$"#,
            zhHant: "Gemini Web Studio 已是最新 ($1)。",
            ja: "Gemini Web Studio は最新です（$1）。",
            ko: "Gemini Web Studio가 최신 상태입니다($1).",
            es: "Gemini Web Studio está actualizado ($1)."
        ),
        PatternEntry(
            #"^(\d+)s ago$"#,
            zhHant: "$1 秒前",
            ja: "$1秒前",
            ko: "$1초 전",
            es: "hace $1 s"
        ),
        PatternEntry(
            #"^(\d+)m ago$"#,
            zhHant: "$1 分鐘前",
            ja: "$1分前",
            ko: "$1분 전",
            es: "hace $1 min"
        ),
        PatternEntry(
            #"^(\d+)h ago$"#,
            zhHant: "$1 小時前",
            ja: "$1時間前",
            ko: "$1시간 전",
            es: "hace $1 h"
        ),
        PatternEntry(
            #"^Update (.+) Available$"#,
            zhHant: "發現新版本 $1",
            ja: "$1 のアップデートあり",
            ko: "$1 업데이트 가능",
            es: "Actualización $1 disponible"
        ),
        PatternEntry(
            #"^Update (.+)$"#,
            zhHant: "更新至 $1",
            ja: "$1 に更新",
            ko: "$1 업데이트",
            es: "Actualizar a $1"
        ),
        PatternEntry(
            #"^(\d+) errors$"#,
            zhHant: "$1 筆錯誤",
            ja: "$1 件のエラー",
            ko: "오류 $1건",
            es: "$1 errores"
        ),
        PatternEntry(
            #"^(\d+) tools$"#,
            zhHant: "$1 次工具呼叫",
            ja: "ツール $1 回",
            ko: "도구 $1회",
            es: "$1 herramientas"
        ),
        PatternEntry(
            #"^Retried (\d+)x(.*)$"#,
            zhHant: "自癒重試 $1 次$2",
            ja: "$1 回再試行$2",
            ko: "$1회 재시도$2",
            es: "Reintentado $1x$2"
        ),
        PatternEntry(
            #"^(.+) · thinking (.+) · in (.+) / out (.+)$"#,
            zhHant: "$1 · 思考 $2 · 輸入 $3 / 輸出 $4",
            ja: "$1 · 思考 $2 · 入力 $3 / 出力 $4",
            ko: "$1 · 사고 $2 · 입력 $3 / 출력 $4",
            es: "$1 · razonamiento $2 · ent $3 / sal $4"
        ),
        PatternEntry(
            #"^wait (.+)$"#,
            zhHant: "等待 $1",
            ja: "待機 $1",
            ko: "대기 $1",
            es: "espera $1"
        ),
        PatternEntry(
            #"^(\d+) warn/err$"#,
            zhHant: "$1 筆警告/錯誤",
            ja: "警告/エラー $1 件",
            ko: "경고/오류 $1건",
            es: "$1 avisos/err"
        ),
        PatternEntry(
            #"^Adjust the level or search filter, or reveal the raw (.+) log file in Finder\.$"#,
            zhHant: "請調整日誌層級或搜尋條件，或在 Finder 中顯示原始 $1 日誌檔。",
            ja: "ログレベルや検索条件を調整するか、Finder で元の $1 ログファイルを開いてください。",
            ko: "로그 수준 또는 검색 필터를 조정하거나 Finder에서 원본 $1 로그 파일을 확인하세요.",
            es: "Ajusta el nivel o el filtro de búsqueda, o abre el archivo de registro $1 en Finder."
        ),
        PatternEntry(
            #"^(\d+) models$"#,
            zhHant: "$1 個模型",
            ja: "$1 モデル",
            ko: "모델 $1개",
            es: "$1 modelos"
        ),
        PatternEntry(
            #"^(\d+/\d+) · (\d+)q$"#,
            zhHant: "$1 · 排$2",
            ja: "$1 · 待機$2",
            ko: "$1 · 대기 $2",
            es: "$1 · $2 en cola"
        ),
        PatternEntry(
            #"^(\d+) err$"#,
            zhHant: "$1 失敗",
            ja: "エラー $1",
            ko: "오류 $1",
            es: "$1 err"
        ),
        PatternEntry(
            #"^(.+) hit$"#,
            zhHant: "快取 $1",
            ja: "ヒット $1",
            ko: "적중 $1",
            es: "$1 aciertos"
        ),
        PatternEntry(
            #"^Synced (.+)$"#,
            zhHant: "已同步 · $1",
            ja: "同期済み · $1",
            ko: "동기화됨 · $1",
            es: "Sincronizado · $1"
        ),
        PatternEntry(
            #"^Version (.+)$"#,
            zhHant: "目前版本 $1",
            ja: "バージョン $1",
            ko: "버전 $1",
            es: "Versión $1"
        ),
        PatternEntry(
            #"^Install (.+) CLI$"#,
            zhHant: "安裝 $1 CLI",
            ja: "$1 CLI をインストール",
            ko: "$1 CLI 설치",
            es: "Instalar CLI de $1"
        ),
        PatternEntry(
            #"^Last scan (.+)$"#,
            zhHant: "上次掃描 $1",
            ja: "最終スキャン $1",
            ko: "마지막 스캔 $1",
            es: "Último escaneo $1"
        ),
        PatternEntry(
            #"^Local Anthropic & OpenAI HTTP API \((.+)\)$"#,
            zhHant: "本機 Anthropic 與 OpenAI 相容 HTTP API（$1）",
            ja: "ローカル Anthropic / OpenAI 互換 HTTP API（$1）",
            ko: "로컬 Anthropic/OpenAI 호환 HTTP API ($1)",
            es: "API HTTP local compatible con Anthropic y OpenAI ($1)"
        ),
        PatternEntry(
            #"^CLI binary not found at (.+)$"#,
            zhHant: "未在 $1 找到 CLI 執行檔",
            ja: "$1 に CLI バイナリが見つかりません",
            ko: "$1에서 CLI 실행 파일을 찾을 수 없습니다",
            es: "No se encontró el binario CLI en $1"
        ),
        PatternEntry(
            #"^Registered in (\d+) of (\d+) detected MCP client\(s\)$"#,
            zhHant: "已在 $2 個偵測到的 MCP 用戶端中註冊 $1 個",
            ja: "検出された $2 件の MCP クライアント中 $1 件に登録済み",
            ko: "감지된 MCP 클라이언트 $2개 중 $1개에 등록됨",
            es: "Registrado en $1 de $2 cliente(s) MCP detectados"
        ),
        PatternEntry(
            #"^Gateway reported status \"(.+)\"\.$"#,
            zhHant: "閘道目前回傳狀態「$1」。",
            ja: "ゲートウェイはステータス「$1」を返しました。",
            ko: "게이트웨이가 \"$1\" 상태를 보고했습니다.",
            es: "La puerta de enlace devolvió el estado \"$1\"."
        ),
        PatternEntry(
            #"^([a-zA-Z0-9._-]+): (\d+)s$"#,
            zhHant: "$1: $2 秒",
            ja: "$1: $2秒",
            ko: "$1: $2초",
            es: "$1: $2 s"
        ),
        PatternEntry(
            #"^Gateway session auth needs attention \((.+)\) — refresh browser cookies\.$"#,
            zhHant: "閘道工作階段憑證異常（$1），請重新整理瀏覽器 Cookie。",
            ja: "ゲートウェイのセッション認証に注意が必要です（$1）— ブラウザ Cookie を更新してください。",
            ko: "게이트웨이 세션 인증 확인이 필요합니다($1) — 브라우저 쿠키를 새로고침하세요.",
            es: "La autenticación de sesión requiere atención ($1): actualiza las cookies del navegador."
        ),
        PatternEntry(
            #"^max (\d+)$"#,
            zhHant: "上限 $1",
            ja: "上限 $1",
            ko: "최대 $1",
            es: "máx $1"
        ),
        PatternEntry(
            #"^(\d+) queued · (.+)$"#,
            zhHant: "排隊 $1 · $2",
            ja: "待機 $1 · $2",
            ko: "대기 $1 · $2",
            es: "$1 en cola · $2"
        ),
        PatternEntry(
            #"^(\d+) hits · (\d+) misses$"#,
            zhHant: "命中 $1 · 未命中 $2",
            ja: "ヒット $1 · ミス $2",
            ko: "적중 $1 · 미스 $2",
            es: "$1 aciertos · $2 fallos"
        ),
        PatternEntry(
            #"^Reset (.+)$"#,
            zhHant: "重設 $1",
            ja: "リセット $1",
            ko: "초기화 $1",
            es: "Reinicio $1"
        ),
        PatternEntry(
            #"^Up (.+)$"#,
            zhHant: "執行 $1",
            ja: "稼働 $1",
            ko: "가동 $1",
            es: "Activo $1"
        ),
        PatternEntry(
            #"^(.+) credits$"#,
            zhHant: "$1 點數",
            ja: "$1 クレジット",
            ko: "$1 크레딧",
            es: "$1 créditos"
        ),
        PatternEntry(
            #"^(\d+) req · avg (.+)$"#,
            zhHant: "$1 次請求 · 均值 $2",
            ja: "$1 件 · 平均 $2",
            ko: "요청 $1건 · 평균 $2",
            es: "$1 sol. · media $2"
        ),
        PatternEntry(
            #"^(\d+) ok · (\d+) err$"#,
            zhHant: "成功 $1 · 失敗 $2",
            ja: "成功 $1 · 失敗 $2",
            ko: "성공 $1 · 오류 $2",
            es: "$1 ok · $2 err"
        ),
        PatternEntry(
            #"^avg (.+)$"#,
            zhHant: "均值 $1",
            ja: "平均 $1",
            ko: "평균 $1",
            es: "media $1"
        ),
        PatternEntry(
            #"^in (.+) · out (.+) · cached (.+)$"#,
            zhHant: "輸入 $1 · 輸出 $2 · 快取 $3",
            ja: "入力 $1 · 出力 $2 · キャッシュ $3",
            ko: "입력 $1 · 출력 $2 · 캐시 $3",
            es: "ent $1 · sal $2 · caché $3"
        ),
        PatternEntry(
            #"^oldest running (.+)$"#,
            zhHant: "最長執行 $1",
            ja: "最長実行 $1",
            ko: "최장 실행 $1",
            es: "en ejecución más larga $1"
        ),
        PatternEntry(
            #"^oldest queued (.+)$"#,
            zhHant: "最長排隊 $1",
            ja: "最長待機 $1",
            ko: "최장 대기 $1",
            es: "en cola más larga $1"
        ),
        PatternEntry(
            #"^Drag (.+) straight up into Accessibility / System & App Protection above \(if already listed, remove with '-' and re-drop\)\.$"#,
            zhHant: "將下方的 $1 直接向上拖入輔助使用 / 系統與 App 保護覆蓋清單（若已有舊項目未生效，請先點「-」移除再拖入）。",
            ja: "下の $1 を上の「アクセシビリティ」一覧へ真っすぐドラッグしてください（既に項目がある場合は「-」で削除して再度ドロップ）。",
            ko: "아래 $1을 위 손쉬운 사용 목록으로 바로 드래그하세요(이미 목록에 있다면 '-'로 제거 후 다시 드롭).",
            es: "Arrastra $1 hacia arriba a la lista de Accesibilidad (si ya aparece, elimínala con '-' y vuelve a soltarla)."
        ),
        PatternEntry(
            #"^Step 2 of 2: Inside Full Disk Access — drag (.+) straight up into the list$"#,
            zhHant: "第 2 步 / 共 2 步：已進入完全磁碟取用權 — 將下方 $1 向上拖入清單並確認",
            ja: "ステップ 2/2：フルディスクアクセス画面が開きました — 下の $1 を上のリストへドラッグしてください",
            ko: "2/2단계: 전체 디스크 접근 권한 화면입니다 — 아래 $1을 위 목록으로 바로 드래그하세요",
            es: "Paso 2 de 2: Ya estás en Acceso total al disco — arrastra $1 hacia arriba a la lista"
        ),
        PatternEntry(
            #"^If System Settings stopped on Privacy & Security, click \"Full Disk Access\" first, then drag (.+) up into the list\.$"#,
            zhHant: "若系統設定停留在「隱私權與安全性」，請先點進「完全磁碟取用權」，再將下方 $1 向上拖入清單。",
            ja: "システム設定が「プライバシーとセキュリティ」で止まっている場合は、先に「フルディスクアクセス」をクリックしてから $1 を上へドラッグしてください。",
            ko: "시스템 설정이 개인정보 보호 및 보안에 멈춰 있다면 먼저 '전체 디스크 접근 권한'을 클릭한 뒤 $1을 위로 드래그하세요.",
            es: "Si Ajustes se detuvo en Privacidad y seguridad, haz clic primero en \"Acceso total al disco\" y luego arrastra $1 a la lista."
        ),
        PatternEntry(
            #"^Enable (.+) automation access for Gemini in the list above\.$"#,
            zhHant: "在上方自動化清單中開啟 $1 對 Gemini 的控制權限。",
            ja: "上のオートメーション一覧で $1 の Gemini へのアクセスを有効にしてください。",
            ko: "위 자동화 목록에서 Gemini에 대한 $1의 자동화 접근을 활성화하세요.",
            es: "Activa el acceso de automatización de $1 para Gemini en la lista superior."
        ),
        PatternEntry(
            #"^Active \((.+)\) — preserved automatically across hot updates\.$"#,
            zhHant: "已啟用（$1）— 後續熱更新將自動保留系統權限。",
            ja: "有効（$1）— ホット更新時も権限が自動的に引き継がれます。",
            ko: "활성($1) — 핫 업데이트 시 시스템 권한이 자동으로 유지됩니다.",
            es: "Activa ($1): los permisos se conservan automáticamente al actualizar."
        ),
        PatternEntry(
            #"^Granted for (.+)\.$"#,
            zhHant: "已為 $1 授權。",
            ja: "$1 に許可済み。",
            ko: "$1에 허용됨.",
            es: "Concedido para $1."
        ),
        PatternEntry(
            #"^Updated (.+)$"#,
            zhHant: "更新於 $1",
            ja: "更新: $1",
            ko: "업데이트됨: $1",
            es: "Actualizado $1"
        ),
        PatternEntry(
            #"^(.+) · mode=(.+) · verified=(.+)$"#,
            zhHant: "$1 · 模式 $2 · 已驗證 $3",
            ja: "$1 · モード=$2 · 検証=$3",
            ko: "$1 · 모드=$2 · 검증=$3",
            es: "$1 · modo=$2 · verificado=$3"
        ),
        PatternEntry(
            #"^PS (\d+) models$"#,
            zhHant: "處理序工作階段 $1 模型",
            ja: "PS $1 モデル",
            ko: "PS 모델 $1개",
            es: "PS $1 modelos"
        ),
        PatternEntry(
            #"^Active (\d+/\d+)$"#,
            zhHant: "執行中 $1",
            ja: "実行中 $1",
            ko: "활성 $1",
            es: "Activos $1"
        ),
        PatternEntry(
            #"^Queued (\d+)$"#,
            zhHant: "排隊中 $1",
            ja: "待機中 $1",
            ko: "대기 중 $1",
            es: "En cola $1"
        ),
        PatternEntry(
            #"^Running \((\d+)\)$"#,
            zhHant: "執行中 ($1)",
            ja: "実行中 ($1)",
            ko: "실행 중 ($1)",
            es: "En ejecución ($1)"
        ),
        PatternEntry(
            #"^Queued FIFO \((\d+)\)$"#,
            zhHant: "FIFO 排隊中 ($1)",
            ja: "FIFO 待機中 ($1)",
            ko: "FIFO 대기 중 ($1)",
            es: "En cola FIFO ($1)"
        ),
        PatternEntry(
            #"^(.+) · thinking: (.+)$"#,
            zhHant: "$1 · 思考深度：$2",
            ja: "$1 · 思考: $2",
            ko: "$1 · 사고: $2",
            es: "$1 · razonamiento: $2"
        ),
        PatternEntry(
            #"^Running (.+)$"#,
            zhHant: "已執行 $1",
            ja: "実行中 $1",
            ko: "실행 중 $1",
            es: "Ejecutando $1"
        ),
        PatternEntry(
            #"^Waited (.+)$"#,
            zhHant: "已等待 $1",
            ja: "待機済み $1",
            ko: "대기함 $1",
            es: "Esperado $1"
        ),
        PatternEntry(
            #"^helium & auto share open slots; active per-model lane limits: (.+)\.$"#,
            zhHant: "helium 與 auto 共享開放槽位；目前按模型並行通道上限：$1。",
            ja: "helium と auto は空きスロットを共有。現在のモデル別上限：$1。",
            ko: "helium과 auto는 공용 슬롯을 공유합니다. 모델별 레인 제한: $1.",
            es: "helium y auto comparten ranuras abiertas; límites activos por modelo: $1."
        ),
        PatternEntry(
            #"^Hot Update (.*)$"#,
            zhHant: "熱更新 $1",
            ja: "ホット更新 $1",
            ko: "핫 업데이트 $1",
            es: "Actualizar $1"
        ),
        PatternEntry(
            #"^New Release (.*) Available$"#,
            zhHant: "發現新版本 $1",
            ja: "新バージョン $1 が利用可能",
            ko: "새 릴리스 $1 사용 가능",
            es: "Nueva versión $1 disponible"
        ),
        PatternEntry(
            #"^Update Available \((\d+) new commits\)$"#,
            zhHant: "發現新更新（落後 $1 個提交）",
            ja: "アップデートあり（新規コミット $1 件）",
            ko: "업데이트 가능(새 커밋 $1개)",
            es: "Actualización disponible ($1 commits nuevos)"
        ),
        PatternEntry(
            #"^Running build is newer than the latest published GitHub Release (.+)\.$"#,
            zhHant: "目前執行的建置高於已發佈的 GitHub Releases 版本 $1，無需降級。",
            ja: "実行中のビルドは公開済みの最新 GitHub Release $1 より新しいため更新不要です。",
            ko: "실행 중인 빌드가 최신 게시된 GitHub Release $1보다 최신 버전입니다.",
            es: "La compilación actual es más reciente que el último GitHub Release publicado ($1)."
        ),
        PatternEntry(
            #"^Up to date with GitHub Releases (.+)$"#,
            zhHant: "已是 GitHub Releases 最新版本 $1",
            ja: "GitHub Releases 最新版（$1）です",
            ko: "GitHub Releases 최신 버전($1)입니다",
            es: "Al día con GitHub Releases ($1)"
        ),
        PatternEntry(
            #"^Certificate: (.+)\. Future hot updates re-sign with this identity so macOS preserves permissions\.$"#,
            zhHant: "憑證：$1。後續熱更新將自動沿用該身分，macOS 會永久保留輔助使用與完全磁碟取用權。",
            ja: "証明書：$1。今後のホット更新でもこの署名を引き継ぎ、macOS の権限を維持します。",
            ko: "인증서: $1. 향후 핫 업데이트도 이 서명을 재사용하여 macOS 권한이 유지됩니다.",
            es: "Certificado: $1. Las futuras actualizaciones reutilizarán esta identidad para conservar los permisos de macOS."
        ),
        PatternEntry(
            #"^Failed to launch Terminal for signing setup: (.+)$"#,
            zhHant: "無法開啟終端機執行簽章設定：$1",
            ja: "署名設定用のターミナル起動に失敗しました：$1",
            ko: "서명 설정을 위해 터미널을 실행하지 못했습니다: $1",
            es: "No se pudo abrir Terminal para configurar la firma: $1"
        ),
    ]
}
