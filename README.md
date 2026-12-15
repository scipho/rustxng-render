# RustXNG on Render（安全版部署包）

單一容器：Caddy basic-auth 代理綁 `0.0.0.0:$PORT` 為唯一對外入口，
RustXNG 只綁 `127.0.0.1:29483`。`mcp.auth_token` 只保護 `/mcp`，
網頁與 HTTP API 靠 Caddy 這層認證（僅 `/healthz` 放行給 Render health check；
`/mcp` 不走 basic auth，因為單一 Authorization header 不能同時帶 basic 與
Bearer token，該路徑由 RustXNG 的 `mcp.auth_token` 把關）。

## 為什麼不用官方 image

`ghcr.io/sahenjp/rustxng` 只到 0.31.2（2026-12-14 查證，`latest` == 0.31.2），
binary release 已到 0.41.0。本包在 build 時下載官方 release 的 musl 靜態
binary 並驗 SHA-256，版本固定在 Dockerfile 的 `RUSTXNG_VERSION`。

## Render 部署步驟

1. 把這個目錄推到一個 GitHub repo（或用 Render 的 Docker image 部署方式指向自建 image）。
2. Render → New → Web Service → Docker，選該 repo。
3. Environment variables（值自己產生，不要進 repo、不要貼聊天）：
   - `BASIC_AUTH_USER`：網頁／API 登入用戶名
   - `BASIC_AUTH_PASSWORD`：登入密碼（容器啟動時才 hash）
   - `MCP_AUTH_TOKEN`：MCP 獨立 token（建議 32 字元以上隨機）
   - 選填 `RUSTXNG_PROFILE`：`standard`（預設）／`full`／`clean`
   - `PUBLIC_HOST` 不用填，entrypoint 會讀 Render 的 `RENDER_EXTERNAL_HOSTNAME`
     填入 MCP `allowed_hosts`；自訂網域時再手動設。
4. Health Check Path 設 `/healthz`。
5. 部署後跑驗證閘門：
   `BASE=https://<你的服務>.onrender.com BASIC_AUTH_USER=.. BASIC_AUTH_PASSWORD=.. MCP_AUTH_TOKEN=.. ./verify.sh`

## 已知限制

- Render 免費 Web Service：512MB RAM、閒置 15 分鐘休眠、喚醒約一分鐘。
- 機房 IP：`standard` profile 用 API／RSS 端點，較不怕擋；`full` 抓 HTML
  從機房 IP 出去容易被擋或跳 CAPTCHA。
- RustXNG 倉庫 2026-12-13 才建立，成熟度未經時間驗證；更新時改
  Dockerfile 的版本與 SHA-256，重新部署並重跑 verify.sh。
- basic auth 是單一共用密碼，適合個人自用；要多人或更強認證，
  在前面再加 Cloudflare Access 之類的閘道。

## 本機實測（2026-12-14，同一 entrypoint）

通過：binary SHA-256 驗證；RustXNG 只聽 127.0.0.1:29483、Caddy 對外；
未認證打 `/`、`/search`、`/scrape`、`/crawl`、`/stats`、`/metrics`、`/config`
全 401，`/healthz` 200；認證後 `/readyz` 200；MCP 無 token 401、有 token
initialize 200；`--check-config` ready、standard 35 引擎；
記憶體 rustxng 約 17MB、Caddy 約 48MB。

未在本機驗證：真實搜尋回非空結果。本機 VM 出站必須走私有 IP 的 egress
proxy，RustXNG 的 SSRF 防護把 proxy 的非公開 DNS 答案丟棄，引擎全數
transport error；這是本機網路限制，Render 直連出站不經此路徑。
上線後以 verify.sh 的搜尋閘門為準，未過不要當可用。
