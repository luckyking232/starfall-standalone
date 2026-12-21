# 星落单机版协作约定

- 开工前查看 [STATE.md](STATE.md)、[CORRECTIONS.md](CORRECTIONS.md) 和 [运行合同](config/runtime-contract.json)。当前支持范围见 [README](README.md)。
- 正式打包走 `python -m tools.prepare_resources`、`python -m tools.compose_packed_runtime` 和 `python -m tools.build_packed --build --runtime-source-file .local/packed-build/standalone.lua`。正式 APK 同时包含离线游玩、存档文件导入导出和玩家授权的在线导入。构建需要固定 XL 源码树、JDK 17 和 Android SDK 35。工具配置、签名和测试命令见 [构建手册](docs/build.md)。保留正式 packed 路径和早期 NativeActivity 路径各自用途。
- 固定输入来自主仓库 `base/official-build23` 和主仓库 gitlink 锁定的 `resources/game`。`/base/**` 使用 `binary -filter` 保留原始字节，提交后逐文件核对 Git blob。资源更新时一起验证资源清单、主底包清单和子模块引用。生成的底包、参考 Lua、构建产物和设备证据放在 `.local` 或 `dist`。
- 临时功能分支经 PR 合入 `test`，验证后由同一仓库的 `test` PR 至 `main`。详见 [协作手册](docs/collaboration.md)。
