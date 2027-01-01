# PULSE iPad 原生壳（UITouch 零延迟直传）

专为 **PULSE v0.9.153+** 打造的极简 iPadOS 原生壳：
- 底层全屏 `WKWebView` 加载你的 PULSE GitHub Pages 网页（以后更新 PULSE 只需继续推网页仓库，**壳子不用重装**）。
- 游玩态（`PLAYING`）自动启用顶层原生 `TouchOverlayView`，直接采集硬件级 `UITouch` 坐标与 `touch.timestamp` 批量传给 JS，彻底绕开 Safari/WebKit 手势识别与双击吞点。
- 自动屏蔽系统边缘误触（`preferredScreenEdgesDeferringSystemGestures = .all`）并开启低延迟 `AVAudioSession`（5ms 缓冲）。
- 菜单 / 暂停 / 结算 / 写谱工坊自动关闭拦截层，所有滚动与按钮 100% 保持原样；局内暂停键区域自动放行。

---

## Windows 零 Mac 云端编译 IPA 步骤

1. 在 GitHub 新建一个仓库（例如 `pulse-ipad-shell`，公开仓库免费不限时长）。
2. 将本压缩包解压后的全部文件（包含 `.github/workflows/build-ipa.yml`、`project.yml`、`Sources/`）上传到该仓库根目录。
3. 打开仓库顶部的 **Actions** 页面 → 左侧点击 **Build PULSE iPad Unsigned IPA** → 点击右侧 **Run workflow**。
   - 可选：在 `pulse_url` 输入框直接填入你的 PULSE GitHub Pages 网址（如 `https://你的用户名.github.io/你的仓库/`），也可留空在首次打开 App 时直接粘贴。
4. 等待约 2–3 分钟编译完成，点进该次运行记录，在底部 **Artifacts** 下载 **`PULSE_iPad_Unsigned_IPA`**，解压得到 `PULSE_iPad_Unsigned.ipa`。

## 安装到 iPad

- **免费验证（SideStore / AltStore / Sideloadly）**：直接把 `PULSE_iPad_Unsigned.ipa` 导入签名安装即可。
- **长期免续签**：用第三方个人证书签名工具或苹果开发者账号签名安装。
- **存档迁移**：由于 `WKWebView` 与 Safari/PWA 存档独立，先在旧版 PULSE 设置里「导出全量存档」，再到原生壳里导入即可。

## 常用操作与验证

- **确认原生直传生效**：更新网页端到 `v0.9.153+` 后，在原生壳里打一局，打开黑匣子诊断报告，看到 **`原生直传=ON`** 即表示所有游玩触控已完全走原生 `UITouch` 通道。
- **修改网址或清缓存**：在非游玩界面（主菜单 / 设置 / 结算页）**三指长按屏幕 1.2 秒**，即可弹出网址修改与清缓存刷新菜单。
